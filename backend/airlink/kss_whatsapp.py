"""Owner-configured Twilio Verify SMS/WhatsApp signup, with no client-side secrets."""
import json
import math
import re
import secrets
import time
from datetime import timedelta
from typing import Annotated, Literal, Optional
import httpx
from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import AfterValidator, Field, SecretStr
from sqlalchemy import delete, select, update
from sqlalchemy.exc import IntegrityError
from .db import get_db
from .models import KssWhatsAppSignup as Pending, ZosCustomer, ZosSetting, now
from .security import aware, cipher, digest, hasher
from .zos import owner_only, rate, signed_in, text
from .zos_advertisements import StrictInput
from .kss_apps import stage_setting
from .kss_superapp import audit

router = APIRouter(prefix='/api/zos', tags=['KSS phone signup'])
CONFIG = 'kss_whatsapp_verify'
GATE = 'kss_whatsapp_sends'
DEFAULTS = dict(enabled=False, sms_enabled=False, account_sid='', service_sid='', encrypted_token='', checked=False,
                daily_limit=100, phone_daily_limit=5, version=0)


def config(db):
    row = db.get(ZosSetting, CONFIG)
    cfg = {**DEFAULTS, **(json.loads(row.value) if row and row.value else {})}
    # Previously, a successful check required a WhatsApp Messaging Service.
    cfg.setdefault('whatsapp_checked', cfg['checked'])
    return cfg


def ready(db, channel=None):
    cfg = config(db)
    whatsapp = cfg['enabled'] and cfg['whatsapp_checked']
    enabled = cfg['sms_enabled'] if channel == 'sms' else whatsapp if channel == 'whatsapp' else whatsapp or cfg['sms_enabled']
    return bool(enabled and cfg['checked'] and cfg['encrypted_token'])


def public(cfg):
    return {k: cfg[k] for k in ('enabled', 'sms_enabled', 'account_sid', 'service_sid', 'checked', 'whatsapp_checked', 'daily_limit', 'phone_daily_limit', 'version')} | {
        'token_saved': bool(cfg['encrypted_token'])}


class SettingsInput(StrictInput):
    account_sid: str = Field(pattern=r'^AC[0-9a-fA-F]{32}$')
    service_sid: str = Field(pattern=r'^VA[0-9a-fA-F]{32}$')
    auth_token: Optional[SecretStr] = Field(default=None, max_length=256)
    enabled: bool = False
    sms_enabled: Optional[bool] = None  # Older owner clients preserve the SMS setting.
    daily_limit: int = Field(default=100, ge=1, le=5000)
    phone_daily_limit: Optional[int] = Field(default=None, ge=1, le=100)
    version: int = Field(ge=0)


def save(db, before, data):
    stage_setting(db, CONFIG, before, data)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, 'Settings changed. Reload before saving.')


@router.get('/kss/whatsapp/manage')
def settings(ctx=Depends(owner_only), db=Depends(get_db)):
    return public(config(db))


@router.put('/kss/whatsapp/manage')
def configure(data: SettingsInput, ctx=Depends(owner_only), db=Depends(get_db)):
    row = db.get(ZosSetting, CONFIG)
    before = row.value if row else None
    current = config(db)
    if current['version'] != data.version:
        raise HTTPException(409, 'Settings changed. Reload before saving.')
    token = data.auth_token.get_secret_value().strip() if data.auth_token else ''
    changed = bool(token or data.account_sid != current['account_sid'] or data.service_sid != current['service_sid'])
    if data.account_sid != current['account_sid'] and not token:
        raise HTTPException(422, 'Enter the Auth Token for this Twilio account.')
    encrypted = cipher().encrypt(token.encode()).decode() if token else current['encrypted_token']
    if not encrypted:
        raise HTTPException(422, 'Enter the Twilio Auth Token.')
    checked = current['checked'] and not changed
    whatsapp_checked = current['whatsapp_checked'] and checked
    sms_enabled = current['sms_enabled'] if data.sms_enabled is None else data.sms_enabled
    phone_daily_limit = current['phone_daily_limit'] if data.phone_daily_limit is None else data.phone_daily_limit
    if (data.enabled or sms_enabled) and not checked:
        raise HTTPException(409, 'Save and check the Twilio connection before enabling signup.')
    if data.enabled and not whatsapp_checked:
        raise HTTPException(409, 'Connect a WhatsApp sender and Messaging Service in Twilio Verify first.')
    result = {**data.model_dump(exclude={'auth_token'}), 'encrypted_token': encrypted,
              'sms_enabled': sms_enabled, 'phone_daily_limit': phone_daily_limit,
              'checked': checked, 'whatsapp_checked': whatsapp_checked,
              'version': current['version'] + 1}
    audit(db, ctx.staff.id, 'whatsapp.signup.configure')
    save(db, before, result)
    return public(result)


def cloud(cfg, method, suffix='', body=None):
    """Fixed Verify origin; never follow redirects or return provider error bodies."""
    try:
        token = cipher().decrypt(cfg['encrypted_token'].encode()).decode()
        with httpx.Client(timeout=httpx.Timeout(20, connect=5), follow_redirects=False, trust_env=False) as client:
            response = client.request(method, 'https://verify.twilio.com/v2/Services/' + cfg['service_sid'] + suffix,
                                      auth=(cfg['account_sid'], token), data=body)
    except Exception:
        raise HTTPException(503, 'Phone verification is unavailable. Please try again later.') from None
    if response.status_code == 429:
        raise HTTPException(429, 'Please wait before requesting another verification code.', headers={'Retry-After': '60'})
    if response.status_code == 404 and suffix == '/VerificationCheck':
        raise HTTPException(410, 'This verification has expired. Request a new code.')
    if not response.is_success:
        raise HTTPException(503, 'Phone verification is unavailable. Please try again later.')
    try:
        value = response.json()
        if not isinstance(value, dict):
            raise ValueError()
        return value
    except ValueError:
        raise HTTPException(503, 'Phone verification is unavailable. Please try again later.') from None


@router.post('/kss/whatsapp/check')
def check(ctx=Depends(owner_only), db=Depends(get_db)):
    row = db.get(ZosSetting, CONFIG)
    before = row.value if row else None
    cfg = config(db)
    if not cfg['encrypted_token']:
        raise HTTPException(409, 'Save the Twilio credentials first.')
    service = cloud(cfg, 'GET')
    whatsapp = service.get('whatsapp') or {}
    if service.get('sid') != cfg['service_sid'] or service.get('account_sid') != cfg['account_sid']:
        raise HTTPException(409, 'The Verify Service does not match this Twilio account.')
    whatsapp_checked = bool(isinstance(whatsapp, dict) and
                            re.fullmatch(r'MG[0-9a-fA-F]{32}', str(whatsapp.get('msg_service_sid', ''))))
    cfg.update(checked=True, whatsapp_checked=whatsapp_checked,
               enabled=cfg['enabled'] and whatsapp_checked, version=cfg['version'] + 1)
    audit(db, ctx.staff.id, 'whatsapp.signup.check')
    save(db, before, cfg)
    return public(cfg)


def normalize_phone(value):
    value = re.sub(r'[\s()\-]', '', value)
    if value.startswith('00'):
        value = '+' + value[2:]
    if re.fullmatch(r'07[0-9]{9}', value):
        value = '+964' + value[1:]
    elif re.fullmatch(r'9647[0-9]{9}', value):
        value = '+' + value
    if not re.fullmatch(r'\+[1-9][0-9]{7,14}', value):
        raise ValueError('Enter your phone number with its country code, for example +9647501234567.')
    return value


def aliases(phone):
    try:
        normalized = normalize_phone(phone)
    except ValueError:
        return {phone}
    result = {phone, normalized, normalized[1:], '00' + normalized[1:]}
    if normalized.startswith('+9647') and len(normalized) == 14:
        result.add('0' + normalized[4:])
    return result


def taken(db, phone):
    return db.scalar(select(ZosCustomer.id).where(ZosCustomer.phone.in_(aliases(phone)))) is not None


class Start(StrictInput):
    name: text(80)
    phone: Annotated[str, Field(max_length=30), AfterValidator(normalize_phone)]
    password: str = Field(min_length=8, max_length=128)
    consent: Literal[True]
    language: Literal['en', 'ku', 'ckb', 'ar'] = 'en'
    channel: Literal['whatsapp', 'sms'] = 'whatsapp'


class Confirm(StrictInput):
    challenge: str = Field(pattern=r'^[A-Za-z0-9_-]{40,64}$')
    code: str = Field(pattern=r'^[0-9]{4,10}$')


def reserve_send(db, phone, limit, phone_limit=5):
    stamp = time.time()
    day = time.strftime('%Y-%m-%d', time.gmtime(stamp))
    for _ in range(4):
        db.expire_all()
        row = db.get(ZosSetting, GATE)
        before = row.value if row else None
        gate = json.loads(before) if before else {}
        if gate.get('day') != day:
            gate = {'day': day, 'count': 0, 'phones': {}}
        key = digest(phone)
        entry = gate['phones'].get(key, {'last': 0, 'count': 0})
        reset_seconds = math.ceil((math.floor(stamp / 86400) + 1) * 86400 - stamp)
        if entry['count'] >= phone_limit:
            raise HTTPException(429, 'Daily code limit for this phone reached. Try again after 00:00 UTC.',
                                headers={'Retry-After': str(reset_seconds)})
        if gate['count'] >= limit:
            raise HTTPException(429, 'Daily verification limit reached. Try again after 00:00 UTC.',
                                headers={'Retry-After': str(reset_seconds)})
        if stamp - entry['last'] < 60:
            raise HTTPException(429, 'Please wait before requesting another verification code.',
                                headers={'Retry-After': str(math.ceil(60 - (stamp - entry['last'])))})
        gate['count'] += 1
        gate['phones'][key] = {'last': stamp, 'count': entry['count'] + 1}
        value = json.dumps(gate)
        if row:
            if db.execute(update(ZosSetting).where(ZosSetting.key == GATE, ZosSetting.value == before).values(value=value)).rowcount != 1:
                db.rollback()
                continue
        else:
            db.add(ZosSetting(key=GATE, value=value))
        try:
            db.commit()
            return
        except IntegrityError:
            db.rollback()
    raise HTTPException(429, 'Please wait before requesting another verification code.')


@router.post('/customer/phone/start', status_code=202)
@router.post('/customer/whatsapp/start', status_code=202, include_in_schema=False)
def start(data: Start, request: Request, db=Depends(get_db)):
    rate(request, 'whatsapp-send', data.phone)
    cfg = config(db)
    if not ready(db, data.channel):
        raise HTTPException(503, 'This verification method is not enabled. Choose another method.')
    if taken(db, data.phone):
        raise HTTPException(409, 'This phone number already has an account; sign in')
    reserve_send(db, data.phone, cfg['daily_limit'], cfg['phone_daily_limit'])
    challenge = secrets.token_urlsafe(32)
    hashed = digest(challenge)
    db.execute(delete(Pending).where(Pending.expires_at < now()))
    old = db.get(Pending, data.phone)
    if old and old.state == 'checking':
        raise HTTPException(409, 'Verification is in progress. Please wait.')
    values = dict(challenge_digest=hashed, name=data.name, password_hash=hasher.hash(data.password),
                  verification_sid=None, channel=data.channel, config_version=cfg['version'], state='sending', tries=0,
                  expires_at=now()+timedelta(minutes=10))
    if old:
        db.execute(update(Pending).where(Pending.phone == data.phone, Pending.challenge_digest == old.challenge_digest).values(**values))
    else:
        db.add(Pending(phone=data.phone, **values))
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, 'Verification is in progress. Please wait.')
    try:
        response = cloud(cfg, 'POST', '/Verifications', {'To': data.phone, 'Channel': data.channel,
                        'Locale': 'ar' if data.language == 'ar' else 'en'})
        if (response.get('status') != 'pending' or response.get('channel') != data.channel or
                response.get('to') != data.phone or response.get('service_sid') != cfg['service_sid'] or
                response.get('account_sid') != cfg['account_sid'] or
                not re.fullmatch(r'VE[0-9a-fA-F]{32}', str(response.get('sid', '')))):
            raise HTTPException(503, 'Phone verification is unavailable. Please try again later.')
    except HTTPException:
        db.execute(delete(Pending).where(Pending.challenge_digest == hashed))
        db.commit()
        raise
    changed = db.execute(update(Pending).where(Pending.challenge_digest == hashed, Pending.state == 'sending')
                         .values(verification_sid=response['sid'], state='pending')).rowcount
    db.commit()
    if changed != 1:
        raise HTTPException(410, 'This verification has expired. Request a new code.')
    return {'challenge': challenge, 'phone': data.phone, 'channel': data.channel, 'resend_seconds': 60, 'expires_seconds': 600}


@router.post('/customer/phone/confirm', status_code=201)
@router.post('/customer/whatsapp/confirm', status_code=201, include_in_schema=False)
def confirm(data: Confirm, request: Request, db=Depends(get_db)):
    rate(request, 'whatsapp-confirm', data.challenge)
    cfg = config(db)
    if not ready(db):
        raise HTTPException(503, 'Phone signup is not enabled yet.')
    hashed = digest(data.challenge)
    row = db.scalar(select(Pending).where(Pending.challenge_digest == hashed))
    if not row or aware(row.expires_at) <= now() or row.config_version != cfg['version'] or row.tries >= 5:
        raise HTTPException(410, 'This verification has expired. Request a new code.')
    if not ready(db, row.channel):
        raise HTTPException(503, 'This verification method is not enabled. Choose another method.')
    claimed = db.execute(update(Pending).where(Pending.challenge_digest == hashed, Pending.state == 'pending', Pending.tries < 5)
                         .values(state='checking', tries=Pending.tries+1)).rowcount
    if claimed != 1:
        raise HTTPException(409, 'Verification is in progress. Please wait.')
    phone, name, password_hash, sid, channel = row.phone, row.name, row.password_hash, row.verification_sid, row.channel
    db.commit()
    try:
        result = cloud(cfg, 'POST', '/VerificationCheck', {'VerificationSid': sid, 'Code': data.code})
        if result.get('status') != 'approved':
            raise HTTPException(400, 'Incorrect verification code. Please try again.')
        if (result.get('sid') != sid or result.get('to') != phone or result.get('channel') != channel or
                result.get('service_sid') != cfg['service_sid'] or result.get('account_sid') != cfg['account_sid']):
            raise HTTPException(503, 'Phone verification is unavailable. Please try again later.')
        db.expire_all()
        if not ready(db, channel) or config(db)['version'] != cfg['version']:
            raise HTTPException(410, 'This verification has expired. Request a new code.')
        if taken(db, phone):
            raise HTTPException(409, 'This phone number already has an account; sign in')
        consumed = db.execute(delete(Pending).where(Pending.challenge_digest == hashed, Pending.state == 'checking', Pending.expires_at > now())).rowcount
        if consumed != 1:
            raise HTTPException(410, 'This verification has expired. Request a new code.')
        customer = ZosCustomer(name=name, phone=phone, password_hash=password_hash)
        db.add(customer)
        db.flush()
        audit(db, customer.id, 'customer.' + channel + '.signup', kind='customer')
        return signed_in(db, customer)
    except HTTPException:
        db.rollback()
        raise
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, 'This phone number already has an account; sign in')
    finally:
        db.execute(update(Pending).where(Pending.challenge_digest == hashed, Pending.state == 'checking').values(state='pending'))
        db.commit()

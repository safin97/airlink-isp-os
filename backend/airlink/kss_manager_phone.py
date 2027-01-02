"""Manager activation, bound to the owner-assigned phone and signed-in session."""
import re
import secrets
from datetime import timedelta
from typing import Literal

from fastapi import APIRouter, Depends, HTTPException, Request
from sqlalchemy import delete, select, update
from sqlalchemy.exc import IntegrityError

from .db import get_db
from .models import KssManagerPhoneChallenge as Pending, ZosSession, ZosStaff, now
from .security import aware, digest
from . import kss_whatsapp as verify
from .kss_superapp import audit
from .zos import (end_sessions, needs_manager_phone, office_session, office_view,
                  open_session, other_staff, owner_only, rate, staff_view)
from .zos_advertisements import StrictInput
from pydantic import Field

router = APIRouter(prefix='/api/zos', tags=['KSS manager activation'])


def validate_phone(db, role, phone, required):
    if (phone or required) and role != 'manager':
        raise HTTPException(422, 'Phone activation is available for manager accounts only.')
    if required and not phone.strip():
        raise HTTPException(422, 'Enter the manager phone number.')
    try:
        normalized = verify.normalize_phone(phone) if phone.strip() else ''
    except ValueError as error:
        raise HTTPException(422, str(error)) from None
    if required and not verify.ready(db):
        raise HTTPException(409, 'Enable SMS or WhatsApp verification in the owner settings first.')
    return normalized


class PhoneInput(StrictInput):
    phone: str = Field(max_length=30)
    required: bool = True


@router.put('/staff/{staff_id}/phone')
def set_phone(staff_id: str, data: PhoneInput, ctx=Depends(owner_only), db=Depends(get_db)):
    staff = other_staff(db, staff_id)
    phone = validate_phone(db, staff.role, data.phone, data.required)
    if phone != staff.phone or data.required != staff.phone_verification_required:
        if phone != staff.phone or data.required:
            staff.phone_verified_at = None
        staff.phone, staff.phone_verification_required = phone, data.required
        end_sessions(db, 'staff', staff.id)
        db.execute(delete(Pending).where(Pending.staff_id == staff.id))
        audit(db, ctx.staff.id, 'manager.phone.update', subject=staff.id,
              detail={'verification_required': data.required})
        db.commit()
    return staff_view(staff)


def current(db, staff_id, session_digest, require=True):
    session = db.scalar(select(ZosSession).where(
        ZosSession.digest == session_digest, ZosSession.kind == 'staff',
        ZosSession.subject_id == staff_id, ZosSession.expires_at > now()))
    staff = db.scalar(select(ZosStaff).where(ZosStaff.id == staff_id).execution_options(populate_existing=True))
    if not session or not staff or staff.status != 'active' or staff.role != 'manager':
        raise HTTPException(403, 'This manager account cannot be activated. Contact the owner.')
    if require and (not needs_manager_phone(staff) or not staff.phone):
        raise HTTPException(409, 'This account does not need phone activation.')
    return staff


@router.get('/manager/phone/status')
def status(ctx=Depends(office_session), db=Depends(get_db)):
    staff = current(db, ctx.staff.id, ctx.session.digest, require=False)
    return {'phone': staff.phone, 'required': needs_manager_phone(staff),
            'channels': [c for c in ('sms', 'whatsapp') if verify.ready(db, c)]}


class Start(StrictInput):
    channel: Literal['sms', 'whatsapp']
    consent: Literal[True]
    language: Literal['en', 'ku', 'ckb', 'ar'] = 'en'


@router.post('/manager/phone/start', status_code=202)
def start(data: Start, request: Request, ctx=Depends(office_session), db=Depends(get_db)):
    staff_id, session_digest = ctx.staff.id, ctx.session.digest
    staff = current(db, staff_id, session_digest)
    phone = staff.phone
    rate(request, 'manager-phone-send', staff_id)
    cfg = verify.config(db)
    if not verify.ready(db, data.channel):
        raise HTTPException(503, 'This verification method is not enabled. Choose another method.')
    old = db.get(Pending, staff_id)
    if old and old.state in ('checking', 'sending') and aware(old.expires_at) > now():
        raise HTTPException(409, 'Verification is in progress. Please wait.')
    # Shared phone and daily limits include customer and manager sends.
    verify.reserve_send(db, phone, cfg['daily_limit'], cfg['phone_daily_limit'])
    if current(db, staff_id, session_digest).phone != phone:
        raise HTTPException(410, 'This verification has expired. Request a new code.')
    challenge = secrets.token_urlsafe(32)
    hashed = digest(challenge)
    db.execute(delete(Pending).where(Pending.expires_at < now()))
    values = dict(phone=phone, session_digest=session_digest, challenge_digest=hashed,
                  verification_sid=None, channel=data.channel, config_version=cfg['version'],
                  state='sending', tries=0, expires_at=now() + timedelta(minutes=10))
    if db.get(Pending, staff_id):
        db.execute(update(Pending).where(Pending.staff_id == staff_id).values(**values))
    else:
        db.add(Pending(staff_id=staff_id, **values))
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, 'Verification is in progress. Please wait.')
    try:
        result = verify.cloud(cfg, 'POST', '/Verifications', {
            'To': phone, 'Channel': data.channel, 'Locale': 'ar' if data.language == 'ar' else 'en'})
        if (result.get('status') != 'pending' or result.get('channel') != data.channel or
                result.get('to') != phone or result.get('service_sid') != cfg['service_sid'] or
                result.get('account_sid') != cfg['account_sid'] or
                not re.fullmatch(r'VE[0-9a-fA-F]{32}', str(result.get('sid', '')))):
            raise HTTPException(503, 'Phone verification is unavailable. Please try again later.')
        if current(db, staff_id, session_digest).phone != phone:
            raise HTTPException(410, 'This verification has expired. Request a new code.')
        changed = db.execute(update(Pending).where(Pending.challenge_digest == hashed, Pending.state == 'sending')
                             .values(verification_sid=result['sid'], state='pending')).rowcount
        db.commit()
        if changed != 1:
            raise HTTPException(410, 'This verification has expired. Request a new code.')
    except HTTPException:
        db.rollback()
        db.execute(delete(Pending).where(Pending.challenge_digest == hashed))
        db.commit()
        raise
    return {'challenge': challenge, 'phone': phone, 'channel': data.channel,
            'resend_seconds': 60, 'expires_seconds': 600}


@router.post('/manager/phone/confirm')
def confirm(data: verify.Confirm, request: Request, ctx=Depends(office_session), db=Depends(get_db)):
    staff_id, session_digest = ctx.staff.id, ctx.session.digest
    staff = current(db, staff_id, session_digest)
    rate(request, 'manager-phone-confirm', staff_id)
    cfg = verify.config(db)
    hashed = digest(data.challenge)
    row = db.scalar(select(Pending).where(Pending.staff_id == staff_id,
                                         Pending.challenge_digest == hashed, Pending.session_digest == session_digest))
    if (not row or row.phone != staff.phone or aware(row.expires_at) <= now() or
            row.config_version != cfg['version'] or row.tries >= 5):
        raise HTTPException(410, 'This verification has expired. Request a new code.')
    if not verify.ready(db, row.channel):
        raise HTTPException(503, 'This verification method is not enabled. Choose another method.')
    claimed = db.execute(update(Pending).where(Pending.challenge_digest == hashed,
                         Pending.state == 'pending', Pending.tries < 5).values(state='checking', tries=Pending.tries + 1)).rowcount
    if claimed != 1:
        raise HTTPException(409, 'Verification is in progress. Please wait.')
    phone, sid, channel = row.phone, row.verification_sid, row.channel
    db.commit()
    try:
        result = verify.cloud(cfg, 'POST', '/VerificationCheck', {'VerificationSid': sid, 'Code': data.code})
        if result.get('status') != 'approved':
            raise HTTPException(400, 'Incorrect verification code. Please try again.')
        if (result.get('sid') != sid or result.get('to') != phone or result.get('channel') != channel or
                result.get('service_sid') != cfg['service_sid'] or result.get('account_sid') != cfg['account_sid']):
            raise HTTPException(503, 'Phone verification is unavailable. Please try again later.')
        db.expire_all()
        if not verify.ready(db, channel) or verify.config(db)['version'] != cfg['version']:
            raise HTTPException(410, 'This verification has expired. Request a new code.')
        current(db, staff_id, session_digest)
        consumed = db.execute(delete(Pending).where(Pending.challenge_digest == hashed,
                              Pending.state == 'checking', Pending.expires_at > now())).rowcount
        valid_session = select(ZosSession.digest).where(ZosSession.digest == session_digest,
                                                        ZosSession.expires_at > now()).exists()
        changed = db.execute(update(ZosStaff).where(ZosStaff.id == staff_id, ZosStaff.phone == phone,
            ZosStaff.role == 'manager', ZosStaff.status == 'active', ZosStaff.phone_verification_required.is_(True),
            ZosStaff.phone_verified_at.is_(None), valid_session).values(phone_verified_at=now())).rowcount
        if consumed != 1 or changed != 1:
            raise HTTPException(410, 'This verification has expired. Request a new code.')
        end_sessions(db, 'staff', staff_id)
        token = open_session(db, 'staff', staff_id)
        audit(db, staff_id, 'manager.phone.verified', detail={'channel': channel})
        db.commit()
        staff = db.get(ZosStaff, staff_id)
        db.refresh(staff)
        return {'token': token, 'staff': office_view(db, staff)}
    except HTTPException:
        db.rollback()
        raise
    finally:
        db.execute(update(Pending).where(Pending.challenge_digest == hashed, Pending.state == 'checking').values(state='pending'))
        db.commit()

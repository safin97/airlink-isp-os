"""SAS4 access through a KSS identity, retaining provider authorization.

Customers link their subscription with the phone number saved on their AirLink
account and the fixed subscription password (the owner's decision). The phone
must match exactly one subscriber in the portal owner's scope. IP-derived
sessions, cookies and caller-supplied subscriber IDs cannot create a link.
Every account/payment request re-checks the subscriber and that phone.
Several KSS customers may independently link the same AirLink subscription.
Links made earlier with an individual UCP login keep working until they expire.
"""
import json
import secrets
import uuid
from datetime import datetime, timezone
from types import SimpleNamespace
from cryptography.fernet import InvalidToken
from fastapi import APIRouter, Depends, HTTPException, Request, Query
from pydantic import Field, SecretStr
from redis.exceptions import RedisError
from sqlalchemy import update
from sqlalchemy.exc import IntegrityError
from . import client_portal as portal, sas4
from .db import get_db
from .models import KssInternetLink, ZosCustomer, now
from .security import aware, cipher
from .zos import zos_customer
from .zos_advertisements import StrictInput
from .kss_apps import check_app_access
from .kss_superapp import audit

router = APIRouter(prefix='/api/zos/kss/internet', tags=['KSS Internet'])

# The owner's choice: every subscriber links with their phone number and this password.
PHONE_PASSWORD = '123'
NEVER = datetime(9999, 12, 31, tzinfo=timezone.utc)


def available(db, customer):
    check_app_access(db, 'airlink-company', customer=customer)
    return portal.configured(db)


def phone_link(row):
    try:
        return cipher().decrypt(row.encrypted_token.encode()).decode().startswith(portal.PHONE_SESSION_PREFIX)
    except InvalidToken:
        return False


def stale(row, config):
    """Phone links last until the customer disconnects; every request still rechecks the subscriber."""
    if not row or row.owner_id != config.owner_id:
        return True
    return not phone_link(row) and (row.config_version != config.version or aware(row.expires_at) <= now())


def link_view(row):
    return {'linked': bool(row), 'username': row.username if row else None,
            'verified_at': row.verified_at if row else None,
            'expires_at': None if not row or phone_link(row) else row.expires_at}


@router.get('/link')
def linked(customer=Depends(zos_customer), db=Depends(get_db)):
    config, _ = available(db, customer)
    row = db.get(KssInternetLink, customer.id)
    return {**link_view(row), 'verification_required': stale(row, config)}


@router.get('/login-options')
def login_options(request: Request, customer=Depends(zos_customer), db=Depends(get_db)):
    portal.rate(request, 'kss-link-options')
    config, _ = available(db, customer)
    challenge = str(uuid.uuid4())
    from .api import cache
    try:
        cache.set('kss:internet:challenge:' + challenge, customer.id + ':' + config.version, ex=300)
    except RedisError:
        raise HTTPException(503, 'Internet account verification is temporarily unavailable.') from None
    # The app shows only a phone field and sends the fixed password itself.
    return {'challenge_id': challenge, 'captcha_image': None, 'phone_only': True,
            'shared_phone_password': True, 'prefill_phone_password': PHONE_PASSWORD == '123',
            'auto_login': False}


class LinkInput(StrictInput):
    phone: str = Field(min_length=1, max_length=64)
    password: SecretStr = Field(min_length=1, max_length=1024)
    challenge_id: str = Field(pattern=r'^[a-f0-9-]{36}$')
    captcha_text: str = Field(default='', max_length=100)


def phone_token(phone):
    return portal.PHONE_SESSION_PREFIX + json.dumps({'phone': phone, 'password_digest': portal.digest(PHONE_PASSWORD)})


def phone_proof(token):
    """The phone a phone-linked token was issued for, or ValueError."""
    proof = json.loads(token[len(portal.PHONE_SESSION_PREFIX):])
    if (not isinstance(proof, dict) or set(proof) != {'phone', 'password_digest'}
            or not isinstance(proof['phone'], str) or not isinstance(proof['password_digest'], str)
            or not secrets.compare_digest(proof['password_digest'], portal.digest(PHONE_PASSWORD))):
        raise ValueError()
    return proof['phone']


@router.post('/login')
def verify_link(data: LinkInput, request: Request, customer=Depends(zos_customer), db=Depends(get_db)):
    portal.request_guard(request)
    from .customer_telegram import normalized_phone
    phone = normalized_phone(data.phone)
    portal.rate(request, 'kss-link', 'phone:' + (phone or data.phone))
    config, actor = available(db, customer)
    from .api import cache
    try:
        if cache.getdel('kss:internet:challenge:' + data.challenge_id) != customer.id + ':' + config.version:
            raise HTTPException(401, 'Verification expired. Refresh and try again.')
        if not phone or not secrets.compare_digest(data.password.get_secret_value().encode(), PHONE_PASSWORD.encode()):
            raise ValueError()
        subscriber_id, username = portal.phone_login_identity(db, actor, phone)
        record = portal.validate_customer(db, actor, subscriber_id, username)
        if normalized_phone(record.get('phone')) != phone:
            raise ValueError()
        token = phone_token(phone)
    except (sas4.SAS4Error, sas4.httpx.HTTPError, ValueError, TypeError, KeyError):
        raise HTTPException(401, 'No AirLink subscription uses this phone number. Check the number and try again.') from None
    except RedisError:
        raise HTTPException(503, 'Internet account verification is temporarily unavailable.') from None
    # Serialize changes for this KSS identity. Other KSS customers may independently
    # verify and link the same subscriber without replacing this customer's link.
    db.execute(update(ZosCustomer).where(ZosCustomer.id == customer.id).values(name=ZosCustomer.name))
    row = db.get(KssInternetLink, customer.id) or KssInternetLink(customer_id=customer.id)
    row.owner_id, row.subscriber_id, row.username = actor.id, subscriber_id, username
    row.config_version, row.encrypted_token = config.version, cipher().encrypt(token.encode()).decode()
    # The column is required; phone links ignore it and stay until a manual disconnect.
    row.verified_at, row.expires_at = now(), NEVER
    db.add(row)
    audit(db, customer.id, 'internet.link', customer.id)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, 'Verification expired. Refresh and try again.') from None
    return {'authenticated': True, **link_view(row)}


@router.post('/logout')
def unlink(request: Request, customer=Depends(zos_customer), db=Depends(get_db)):
    portal.request_guard(request)
    # Disconnect remains possible if the ISP connection has been disabled.
    row = db.get(KssInternetLink, customer.id)
    if row:
        db.delete(row)
        audit(db, customer.id, 'internet.unlink', customer.id)
        db.commit()
    return {'ok': True}


def current(customer=Depends(zos_customer), db=Depends(get_db)):
    config, actor = available(db, customer)
    row = db.get(KssInternetLink, customer.id)
    if stale(row, config):
        raise HTTPException(401, 'Verify your Internet account to connect it to KSS.')
    from .api import limited
    limited('kss:internet:account:' + customer.id, 180)
    try:
        token = cipher().decrypt(row.encrypted_token.encode()).decode()
        if token.startswith(portal.PHONE_SESSION_PREFIX):
            # Phone link: the subscriber must still carry the phone it was linked with.
            from .customer_telegram import normalized_phone
            phone = phone_proof(token)
            record = portal.validate_customer(db, actor, row.subscriber_id, row.username)
            if normalized_phone(record.get('phone')) != phone:
                raise ValueError()
            can_recharge = True
        else:
            with sas4.httpx.Client(timeout=15, follow_redirects=False, trust_env=False) as remote:
                data = portal.ucp(remote, 'user', token)
            if int(data['data']['id']) != row.subscriber_id or data['data']['username'] != row.username:
                raise ValueError()
            record = portal.validate_customer(db, actor, row.subscriber_id, row.username)
            can_recharge = 'prm_ucp_activate' in (data.get('permissions') or [])
    except sas4.httpx.HTTPError:
        # A network outage must not look like a sign-out.
        raise HTTPException(503, 'AirLink is not reachable right now. Try again shortly.') from None
    except (sas4.SAS4Error, InvalidToken, ValueError, TypeError, KeyError):
        raise HTTPException(401, 'Internet verification expired. Reconnect your account.') from None
    subject = SimpleNamespace(customer_id=row.subscriber_id, username=row.username, kss_customer_id=customer.id)
    return config, actor, subject, record, can_recharge


@router.get('/account')
def account(context=Depends(current), db=Depends(get_db)):
    return portal.account(context, db)


@router.get('/connection')
def connection(context=Depends(current), db=Depends(get_db)):
    return portal.connection_status(context, db)


@router.get('/packages')
def packages(request: Request, customer=Depends(zos_customer), db=Depends(get_db)):
    available(db, customer)
    return portal.public_packages(request, db)


@router.get('/cards')
def cards(request: Request, context=Depends(current), db=Depends(get_db)):
    return portal.cards_catalog(request, context, db)


@router.get('/fib-quote')
def fib_quote(package_profile_id: int = Query(default=None, ge=1), context=Depends(current), db=Depends(get_db)):
    return portal.fib_quote(package_profile_id, context, db)


@router.post('/recharge')
def recharge(data: portal.PinRecharge, request: Request, context=Depends(current), db=Depends(get_db)):
    # PIN entry remains unavailable; new subscription recharges use FIB Bank.
    portal.write_access(request, context)
    raise HTTPException(403, 'Recharge is available only through FIB Bank in AirLink Company.')


@router.post('/wallet-recharge')
def wallet_recharge(data: portal.FibCheckout, request: Request, context=Depends(current), db=Depends(get_db)):
    # Old cached clients may retry a payment whose response was lost. Return
    # their existing record without charging or activating again; block new buys.
    from . import payments
    from .models import RechargePayment
    portal.write_access(request, context)
    row = db.get(RechargePayment, data.transaction_id)
    if (row and row.provider == 'kss_wallet' and row.user_id == context[1].id
            and row.sas4_user_id == context[2].customer_id
            and row.quote.get('wallet_customer_id') == context[2].kss_customer_id):
        return payments.public_order(row)
    raise HTTPException(403, 'KSS Wallet recharge is no longer available for subscriptions. Use FIB Bank.')


@router.get('/payments')
def history(context=Depends(current), db=Depends(get_db)):
    return portal.history(context, db)


@router.post('/payments')
def checkout(data: portal.FibCheckout, request: Request, context=Depends(current), db=Depends(get_db)):
    if not portal.bank_payments_enabled:
        portal.write_access(request, context)
        raise HTTPException(503, 'FIB Bank recharge is not available right now. Please contact AirLink.')
    return portal.checkout(data, request, context, db)


@router.get('/payments/{order_id}')
def payment_status(order_id: str, context=Depends(current), db=Depends(get_db)):
    return portal.payment_status(order_id, context, db)


@router.post('/payments/{order_id}/retry')
def retry_payment(order_id: str, request: Request, context=Depends(current), db=Depends(get_db)):
    return portal.retry_payment(order_id, request, context, db)

"""Integer-IQD wallet with balanced postings and verified FIB funding.

No endpoint sets a balance. Each posted movement updates both accounts in the
same transaction. Unique idempotency/order references prevent repeat charges.
Merchant and clearing balances are accounting accounts, never customer funds.
"""
import asyncio
from datetime import timedelta
from types import SimpleNamespace
from typing import Optional
from uuid import uuid4
import httpx
from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import Field
from sqlalchemy import update
from sqlalchemy.exc import IntegrityError
from . import payments
from .db import get_db, SessionLocal
from .models import (KssWalletAccount as Account, KssWalletTransaction as Transaction,
                     KssWalletPosting as Posting, KssWalletFunding as Funding,
                     KssPaymentRequest as PaymentRequest, KssOrder, ZosCustomer, ZosSetting, now)
from .security import aware
from .zos import zos_customer, owner_only, clean_phone, rate
from .zos_advertisements import StrictInput
from .kss_apps import read, stage_setting, saved_apps
from .kss_superapp import audit

router = APIRouter(prefix='/api/zos/kss/wallet', tags=['KSS wallet'])
KEY = 'kss_wallet'
MAX_BALANCE = 100_000_000
FUNDING_WINDOW = timedelta(minutes=3)


class WalletSettings(StrictInput):
    enabled: bool = False
    deposits: bool = False
    transfers: bool = False
    withdrawals: bool = False
    service_apps: list[str] = Field(default_factory=list, max_length=1000)
    max_transaction_iqd: int = Field(default=1_000_000, ge=1000, le=5_000_000)
    version: int = Field(default=0, ge=0)


def settings(db):
    return read(db, KEY, WalletSettings().model_dump())


def ready(db):
    from .kss_superapp import CONFIG_KEY
    if read(db, CONFIG_KEY, {}).get('maintenance'):
        raise HTTPException(503, 'KSS services are undergoing maintenance.')
    cfg = settings(db)
    if not cfg['enabled']:
        raise HTTPException(409, 'KSS Wallet is not enabled yet.')
    return cfg


def gateway_ready(db):
    gateway = payments.shared_gateway(db, 'fib')
    return gateway if gateway and gateway.environment == 'production' else None


@router.get('/config')
def public_config(db=Depends(get_db)):
    cfg = settings(db)
    return {**cfg, 'provider': 'FIB', 'provider_ready': gateway_ready(db) is not None,
            'currency': 'IQD'}


@router.put('/manage')
def configure(data: WalletSettings, ctx=Depends(owner_only), db=Depends(get_db)):
    old = settings(db)
    if data.version != old['version']:
        raise HTTPException(409, 'Wallet settings changed. Reload before saving.')
    if data.deposits and not gateway_ready(db):
        raise HTTPException(409, 'Configure an enabled production FIB merchant gateway in AirLink payment integrations first.')
    apps = {a['id'] for a in saved_apps(db)['apps'] if a['mode'] not in ('section', 'soon', 'link', 'embedded')}
    if 'zos' in apps: apps.update(('kss-bus','kss-taxi'))
    if not set(data.service_apps) <= apps:
        raise HTTPException(422, 'Choose existing service applications for wallet payments.')
    row = db.get(ZosSetting, KEY)
    result = {**data.model_dump(), 'version': data.version + 1}
    stage_setting(db, KEY, row.value if row else None, result)
    audit(db, ctx.staff.id, 'wallet.configure', detail=result)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, 'Wallet settings changed. Reload before saving.')
    return public_config(db)


def account(db, identity, system=False):
    row = db.get(Account, identity)
    if row is None:
        row = Account(id=identity, customer_id=None if system else identity, system=system, balance_iqd=0, version=0)
        db.add(row)
        db.flush()
    return row


def receipt(db, row, viewer=None):
    postings = db.query(Posting).filter_by(transaction_id=row.id).all()
    if viewer and not any(p.account_id == viewer for p in postings):
        raise HTTPException(404, 'Receipt not found')
    mine = next((p for p in postings if p.account_id == viewer), None)
    return {'id': row.id, 'kind': row.kind, 'amount_iqd': row.amount_iqd,
            'delta_iqd': mine.delta_iqd if mine else None,
            'balance_iqd': mine.balance_iqd if mine else None,
            'target': row.target, 'currency': 'IQD', 'status': 'posted',
            'created_at': row.created_at, 'order_reference': row.order_reference}


def existing(db, customer_id, key, kind, amount, target):
    row = db.query(Transaction).filter_by(customer_id=customer_id, idempotency_key=key).first()
    if row and (row.kind, row.amount_iqd, row.target) != (kind, amount, target):
        raise HTTPException(409, 'This request key was already used for another transaction.')
    return row


def post(db, actor, key, kind, amount, source, destination, target, order_reference=None):
    if amount <= 0 or source == destination:
        raise HTTPException(422, 'Choose a positive amount and a different recipient.')
    previous = existing(db, actor, key, kind, amount, target)
    if previous:
        return previous
    # Lock/update accounts in a stable order. Conditional updates are essential
    # on SQLite as SELECT FOR UPDATE is not supported there.
    accounts = {i: account(db, i, system=i.startswith('__')) for i in sorted((source, destination))}
    row = Transaction(id=str(uuid4()), customer_id=actor, idempotency_key=key,
                      kind=kind, amount_iqd=amount, target=target, order_reference=order_reference)
    db.add(row)
    db.flush()
    for identity in sorted(accounts):
        current = accounts[identity]
        delta = amount if identity == destination else -amount
        balance = current.balance_iqd + delta
        if not current.system and not 0 <= balance <= MAX_BALANCE:
            raise HTTPException(409, 'Insufficient balance or recipient wallet limit reached.')
        changed = db.execute(update(Account).where(Account.id == identity, Account.version == current.version).values(balance_iqd=balance, version=current.version + 1).execution_options(synchronize_session=False)).rowcount
        if changed != 1:
            raise HTTPException(409, 'Wallet changed. Refresh and retry with the same request key.')
        db.add(Posting(transaction_id=row.id, account_id=identity, delta_iqd=delta, balance_iqd=balance))
    audit(db, actor, 'wallet.' + kind, row.id, {'amount_iqd': amount}, kind='customer')
    return row


def charge_subscription(db, customer_id, order):
    """Stage a verified subscription debit with its card hold; caller commits both."""
    cfg = ready(db)
    from .sas4 import money
    value = money(order.amount)
    if order.currency != 'IQD' or value <= 0 or value != value.to_integral_value():
        raise HTTPException(409, 'KSS Wallet recharge requires a positive whole IQD price.')
    if value > cfg['max_transaction_iqd']:
        raise HTTPException(409, 'This recharge exceeds the KSS Wallet transaction limit.')
    return post(db, customer_id, 'internet-' + order.id, 'payment', int(value),
                customer_id, '__merchant__', 'airlink-company', order_reference='internet:' + order.id)


def commit_post(db, *args, **kwargs):
    try:
        row = post(db, *args, **kwargs)
        db.commit()
        return row
    except IntegrityError:
        db.rollback()
        row = existing(db, args[0], args[1], args[2], args[3], kwargs.get('target', args[6] if len(args) > 6 else ''))
        if row:
            return row
        raise HTTPException(409, 'This payment was already processed or the wallet changed. Refresh before retrying.')
    except Exception:
        db.rollback()
        raise


@router.get('')
def wallet(customer=Depends(zos_customer), db=Depends(get_db)):
    from .kss_wallet_withdrawals import customer_history
    row = db.get(Account, customer.id)
    transactions = db.query(Transaction).join(Posting, Posting.transaction_id == Transaction.id).filter(Posting.account_id == customer.id).order_by(Transaction.created_at.desc()).limit(100).all()
    return {'balance_iqd': row.balance_iqd if row else 0, 'currency': 'IQD',
            'config': public_config(db), 'transactions': [receipt(db, t, customer.id) for t in transactions],
            'withdrawals': customer_history(db, customer.id),
            'funding': [funding_view(f) for f in db.query(Funding).filter_by(customer_id=customer.id).order_by(Funding.created_at.desc()).limit(20)]}


@router.get('/receipts/{transaction_id}')
def get_receipt(transaction_id: str, customer=Depends(zos_customer), db=Depends(get_db)):
    row = db.get(Transaction, transaction_id)
    if not row:
        raise HTTPException(404, 'Receipt not found')
    return receipt(db, row, customer.id)


class RecipientInput(StrictInput):
    phone: str = Field(min_length=7, max_length=24)


@router.post('/recipient')
def recipient(data: RecipientInput, request: Request, customer=Depends(zos_customer), db=Depends(get_db)):
    ready(db)
    rate(request, 'wallet-recipient', customer.id)
    phone = clean_phone(data.phone)
    row = db.query(ZosCustomer).filter_by(phone=phone).first()
    if not row or row.id == customer.id:
        raise HTTPException(404, 'No other KSS account was found for this phone number.')
    return {'id': row.id, 'name': row.name, 'phone': row.phone}


class MoneyInput(StrictInput):
    amount_iqd: int = Field(ge=1000, le=5_000_000)
    idempotency_key: str = Field(pattern=r'^[a-zA-Z0-9-]{16,64}$')


class TransferInput(MoneyInput):
    recipient_id: str = Field(min_length=36, max_length=36)
    payment_request: Optional[str] = Field(default=None, min_length=36, max_length=36)


# Kept separate from MoneyInput so clients cannot supply a service's price.
class ServicePaymentInput(StrictInput):
    order_id: str = Field(min_length=36, max_length=36)
    idempotency_key: str = Field(pattern=r'^[a-zA-Z0-9-]{16,64}$')


@router.post('/transfer')
def transfer(data: TransferInput, request: Request, customer=Depends(zos_customer), db=Depends(get_db)):
    cfg = ready(db)
    rate(request, 'wallet-transfer', customer.id)
    if not cfg['transfers'] or data.amount_iqd > cfg['max_transaction_iqd']:
        raise HTTPException(409, 'Transfers are disabled or this amount exceeds the transaction limit.')
    from .models import KssCustomerProfile
    target_profile = db.get(KssCustomerProfile, data.recipient_id)
    if target_profile and target_profile.disabled:
        raise HTTPException(409, 'The recipient account is inactive.')
    if not db.get(ZosCustomer, data.recipient_id):
        raise HTTPException(404, 'Recipient not found')
    old = existing(db, customer.id, data.idempotency_key, 'transfer', data.amount_iqd, data.recipient_id)
    if old:
        return receipt(db, old, customer.id)
    try:
        qr = None
        if data.payment_request:
            value = payment_request_view(db, data.payment_request, customer)
            if value['recipient_id'] != data.recipient_id or value['amount_iqd'] != data.amount_iqd:
                raise HTTPException(409, 'The payment request does not match.')
            qr = db.get(PaymentRequest, data.payment_request)
        row = post(db, customer.id, data.idempotency_key, 'transfer', data.amount_iqd, customer.id, data.recipient_id, data.recipient_id)
        if qr:
            changed = db.execute(update(PaymentRequest).where(PaymentRequest.id == qr.id, PaymentRequest.transaction_id.is_(None)).values(transaction_id=row.id)).rowcount
            if changed != 1:
                raise HTTPException(409, 'This QR request has already been paid.')
        db.commit()
        return receipt(db, row, customer.id)
    except IntegrityError:
        db.rollback()
        old = existing(db, customer.id, data.idempotency_key, 'transfer', data.amount_iqd, data.recipient_id)
        if old:
            return receipt(db, old, customer.id)
        raise HTTPException(409, 'Wallet changed. Refresh before retrying.')
    except Exception:
        db.rollback()
        raise


@router.get('/payable')
def payable(customer=Depends(zos_customer), db=Depends(get_db)):
    cfg = settings(db)
    paid = {r[0] for r in db.query(Transaction.order_reference).filter(Transaction.order_reference.isnot(None)).all()}
    return {'orders': [dict(id=o.id, app_id=o.app_id, amount_iqd=o.total_iqd, status=o.status)
                       for o in db.query(KssOrder).filter(KssOrder.customer_id == customer.id,
                           KssOrder.status == 'accepted', KssOrder.app_id.in_(cfg['service_apps']), KssOrder.total_iqd > 0).limit(100)
                       if 'order:' + o.id not in paid]}


@router.post('/pay')
def pay_service(data: ServicePaymentInput, request: Request, customer=Depends(zos_customer), db=Depends(get_db)):
    cfg = ready(db)
    rate(request, 'wallet-pay', customer.id)
    order = db.get(KssOrder, data.order_id)
    if not order or order.customer_id != customer.id:
        raise HTTPException(404, 'Order not found')
    old = db.query(Transaction).filter_by(order_reference='order:' + order.id).first()
    if old:
        if old.customer_id == customer.id and old.idempotency_key == data.idempotency_key:
            return receipt(db, old, customer.id)
        raise HTTPException(409, 'This order is already paid.')
    if order.app_id not in cfg['service_apps'] or order.status != 'accepted' or not order.total_iqd or order.total_iqd > cfg['max_transaction_iqd']:
        raise HTTPException(409, 'This order is not available for wallet payment.')
    # Lock the accepted order before posting so refusal cannot race the charge.
    locked = db.execute(update(KssOrder).where(KssOrder.id == order.id, KssOrder.status == 'accepted', KssOrder.total_iqd == order.total_iqd).values(updated_at=now())).rowcount
    if locked != 1:
        db.rollback()
        raise HTTPException(409, 'The order changed. Refresh before paying.')
    row = commit_post(db, customer.id, data.idempotency_key, 'payment', order.total_iqd, customer.id, '__merchant__', order.app_id, order_reference='order:' + order.id)
    return receipt(db, row, customer.id)


class RequestInput(StrictInput):
    amount_iqd: int = Field(ge=1000, le=5_000_000)


@router.post('/requests')
def make_request(data: RequestInput, request: Request, customer=Depends(zos_customer), db=Depends(get_db)):
    cfg = ready(db)
    rate(request, 'wallet-qr', customer.id)
    if not cfg['transfers'] or data.amount_iqd > cfg['max_transaction_iqd']:
        raise HTTPException(409, 'Transfers are disabled or the amount exceeds the limit.')
    row = PaymentRequest(customer_id=customer.id, amount_iqd=data.amount_iqd, expires_at=now() + timedelta(minutes=15))
    db.add(row)
    db.commit()
    return {'id': row.id, 'code': 'kss://pay/' + row.id, 'expires_at': row.expires_at}


def payment_request_view(db, identity, customer):
    ready(db)
    row = db.get(PaymentRequest, identity)
    if not row or aware(row.expires_at) <= aware(now()) or row.transaction_id:
        raise HTTPException(409, 'This payment request has expired or has already been paid.')
    receiver = db.get(ZosCustomer, row.customer_id)
    return {'kind': 'payment', 'request_id': row.id, 'recipient_id': row.customer_id,
            'recipient_name': receiver.name, 'amount_iqd': row.amount_iqd, 'currency': 'IQD',
            'expires_at': row.expires_at}


def fib(row):
    return SimpleNamespace(id=row.id, provider='fib', environment=row.environment,
        encrypted_credentials=row.encrypted_credentials, amount=str(row.amount_iqd), currency='IQD',
        provider_id=row.provider_id, checkout=row.checkout, created_at=row.created_at,
        description='KSS Wallet ' + row.id, payment_window=FUNDING_WINDOW)


def funding_view(row):
    deadline = payments.fib_deadline(fib(row))
    return {'id': row.id, 'amount_iqd': row.amount_iqd, 'status': row.status,
            'checkout': row.checkout, 'created_at': row.created_at,
            'expires_at': deadline.isoformat() if deadline else None,
            'server_time': now().isoformat()}


@router.post('/funding')
def funding(data: MoneyInput, request: Request, customer=Depends(zos_customer), db=Depends(get_db)):
    cfg = ready(db)
    rate(request, 'wallet-funding', customer.id)
    old = db.query(Funding).filter_by(customer_id=customer.id, idempotency_key=data.idempotency_key).first()
    if old:
        if old.amount_iqd != data.amount_iqd:
            raise HTTPException(409, 'This request key was already used for another amount.')
        return funding_view(old)
    gateway = gateway_ready(db)
    if not cfg['deposits'] or not gateway or data.amount_iqd > cfg['max_transaction_iqd']:
        raise HTTPException(409, 'FIB funding is not available or the amount exceeds the limit.')
    if db.query(Funding).filter(Funding.customer_id == customer.id, Funding.status.in_(('creating', 'pending', 'payment_unknown'))).count() >= 3:
        raise HTTPException(409, 'Check your pending payments before adding another.')
    row = Funding(customer_id=customer.id, idempotency_key=data.idempotency_key, amount_iqd=data.amount_iqd,
                  status='creating', environment=gateway.environment, encrypted_credentials=gateway.encrypted_credentials)
    db.add(row)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        old = db.query(Funding).filter_by(customer_id=customer.id, idempotency_key=data.idempotency_key).first()
        if old and old.amount_iqd == data.amount_iqd:
            return funding_view(old)
        raise HTTPException(409, 'Payment request changed. Refresh and retry.')
    try:
        row.provider_id, row.checkout = payments.create_provider_payment(fib(row))
        row.status = 'pending'
    except payments.PaymentNotCreated:
        row.status = 'failed'
    except (payments.PaymentError, httpx.HTTPError):
        row.status = 'payment_unknown'
    row.updated_at = now()
    db.commit()
    return funding_view(row)


def reconcile(db, row):
    # Refresh under a lock: a customer check and the worker may race.
    db.refresh(row, with_for_update=True)
    if row.status == 'creating' and aware(row.created_at) <= aware(now()) - FUNDING_WINDOW:
        row.status = 'payment_unknown'
        row.updated_at = now()
        db.commit()
    if row.status != 'pending':
        return
    order = fib(row)
    deadline = payments.fib_deadline(order)
    elapsed = deadline is not None and aware(now()) >= deadline
    try:
        if elapsed:
            # Keep the bank's supported expiry; KSS closes its shorter window
            # through the authenticated cancel endpoint. Never assume a timeout
            # means cancellation: a payment may have won the race.
            try:
                payments.cancel_fib_payment(order)
                state = 'cancelled'
            except (payments.PaymentError, httpx.HTTPError):
                state = payments.verify_provider_payment(order)
        else:
            state = payments.verify_provider_payment(order)
    except (payments.PaymentError, httpx.HTTPError):
        row.updated_at = now()
        db.commit()
        return
    if state == 'pending':
        row.updated_at = now()
        db.commit()
        return
    if state == 'expired' or (elapsed and state == 'declined'):
        state = 'cancelled'
    if state not in ('paid', 'paid_review', 'cancelled', 'declined'):
        return
    # Claim and ledger posting commit together, so concurrent checks cannot
    # credit twice or overwrite a confirmed terminal payment status.
    claimed = db.execute(update(Funding).where(Funding.id == row.id, Funding.status == 'pending')
                         .values(status='credited' if state == 'paid' else state, updated_at=now())).rowcount
    if not claimed:
        db.rollback()
        db.refresh(row)
        return
    if state == 'paid':
        try:
            post(db, row.customer_id, 'funding-' + row.id, 'deposit', row.amount_iqd, '__fib_clearing__', row.customer_id, row.id)
            row.status = 'credited'
            row.updated_at = now()
            db.commit()
        except (IntegrityError, HTTPException):
            db.rollback()
            if db.query(Transaction).filter_by(customer_id=row.customer_id, idempotency_key='funding-' + row.id).first():
                db.refresh(row)
                row.status = 'credited'
                db.commit()
            # Pending is retained for retry; no false failure after payment.
    else:
        db.commit()


def process_pending():
    with SessionLocal() as db:
        rows = db.query(Funding).filter(Funding.status.in_(('pending', 'creating'))).order_by(Funding.updated_at).limit(50).all()
        for row in rows:
            try:
                reconcile(db, row)
            except Exception:
                db.rollback()


async def funding_worker():
    # Independent of browser tabs and slower recharge/flight fulfillment.
    while True:
        try:
            await asyncio.to_thread(process_pending)
        except Exception:
            pass  # Bank/database interruptions retry without creating a payment.
        await asyncio.sleep(5)


@router.get('/funding/{funding_id}')
def funding_status(funding_id: str, customer=Depends(zos_customer), db=Depends(get_db)):
    row = db.get(Funding, funding_id)
    if not row or row.customer_id != customer.id:
        raise HTTPException(404, 'Payment not found')
    return funding_view(row)


@router.post('/funding/{funding_id}/verify')
def verify(funding_id: str, request: Request, customer=Depends(zos_customer), db=Depends(get_db)):
    rate(request, 'wallet-verify', customer.id)
    row = db.get(Funding, funding_id)
    if not row or row.customer_id != customer.id:
        raise HTTPException(404, 'Payment not found')
    reconcile(db, row)
    return funding_view(row)


@router.get('/manage/transactions')
def transactions(offset: int = 0, ctx=Depends(owner_only), db=Depends(get_db)):
    return {'transactions': [receipt(db, t) for t in db.query(Transaction).order_by(Transaction.created_at.desc()).offset(max(0, offset)).limit(100)],
            'funding': [funding_view(f) for f in db.query(Funding).order_by(Funding.created_at.desc()).limit(100)],
            'merchant_balance_iqd': (db.get(Account, '__merchant__').balance_iqd if db.get(Account, '__merchant__') else 0)}


@router.post('/manage/refund/{transaction_id}')
def refund_service(transaction_id: str, ctx=Depends(owner_only), db=Depends(get_db)):
    original = db.get(Transaction, transaction_id)
    if not original or original.kind != 'payment' or not original.order_reference:
        raise HTTPException(404, 'Service payment not found')
    previous = db.query(Transaction).filter_by(order_reference='refund:' + original.id).first()
    if previous:
        return receipt(db, previous, original.customer_id)
    try:
        row = post(db, original.customer_id, 'refund-' + original.id, 'refund', original.amount_iqd,
                   '__merchant__', original.customer_id, original.target, order_reference='refund:' + original.id)
        order = db.get(KssOrder, original.order_reference.removeprefix('order:'))
        if order:
            order.status = 'refused'
            order.updated_at = now()
        audit(db, ctx.staff.id, 'wallet.refund.authorized', original.id)
        db.commit()
        return receipt(db, row, original.customer_id)
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, 'This refund was already processed. Refresh the ledger.')
    except Exception:
        db.rollback()
        raise

"""Customer QR requests; authorized staff confirm cash withdrawals.

Creating/scanning a request never moves funds. The conditional completion and
balanced ledger debit commit together. Expiry is checked against server time.
"""
from datetime import timedelta
from typing import Literal
from urllib.parse import urlparse
from uuid import UUID
from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import Field
from sqlalchemy import update
from sqlalchemy.exc import IntegrityError
from .db import get_db
from .models import (KssWalletWithdrawal as Withdrawal, KssWalletAccount,
                     KssCustomerProfile, ZosCustomer, ZosStaff, now)
from .security import aware
from .zos import zos_customer, office, rate
from .zos_advertisements import StrictInput
from .kss_superapp import audit
from . import kss_wallet as wallet

router = APIRouter(prefix='/api/zos/kss/wallet/withdrawals', tags=['KSS cash withdrawals'])
WINDOW = timedelta(minutes=5)


def cashier(ctx=Depends(office)):
    if ctx.staff.role not in ('owner', 'manager') or not ctx.can('wallet_withdrawals'):
        raise HTTPException(403, 'Cash withdrawal permission is required.')
    return ctx


def enabled(db, amount):
    cfg = wallet.ready(db)
    if not cfg['withdrawals']:
        raise HTTPException(409, 'Cash withdrawals are disabled.')
    if amount > cfg['max_transaction_iqd']:
        raise HTTPException(409, 'This withdrawal exceeds the wallet transaction limit.')


def view(db, row, staff=False):
    status = 'expired' if row.status == 'pending' and aware(row.expires_at) <= aware(now()) else row.status
    result = {'id': row.id, 'amount_iqd': row.amount_iqd, 'currency': 'IQD', 'status': status,
              'created_at': row.created_at, 'expires_at': row.expires_at, 'server_time': now(),
              'completed_at': row.completed_at, 'transaction_id': row.transaction_id,
              'code': 'kss://withdraw/' + row.id if status == 'pending' else None}
    if row.staff_id:
        member = db.get(ZosStaff, row.staff_id)
        result['staff_name'] = member.name if member else ''
    if staff:
        customer = db.get(ZosCustomer, row.customer_id)
        result['customer_name'] = customer.name if customer else ''
        result['phone_ending'] = customer.phone[-4:] if customer and customer.phone else ''
    return result


def customer_history(db, customer_id):
    return [view(db, r) for r in db.query(Withdrawal).filter_by(customer_id=customer_id)
            .order_by(Withdrawal.created_at.desc()).limit(20)]


def own(db, identity, customer):
    row = db.get(Withdrawal, identity)
    if not row or row.customer_id != customer.id:
        raise HTTPException(404, 'Withdrawal not found.')
    return row


@router.post('')
def create(data: wallet.MoneyInput, request: Request, customer=Depends(zos_customer), db=Depends(get_db)):
    rate(request, 'wallet-withdrawal', customer.id)
    old = db.query(Withdrawal).filter_by(customer_id=customer.id, idempotency_key=data.idempotency_key).first()
    if old:
        if old.amount_iqd != data.amount_iqd:
            raise HTTPException(409, 'This request key was already used for another withdrawal.')
        return view(db, old)
    enabled(db, data.amount_iqd)
    balance = db.get(KssWalletAccount, customer.id)
    if not balance or balance.balance_iqd < data.amount_iqd:
        raise HTTPException(409, 'Insufficient wallet balance for this withdrawal.')
    row = Withdrawal(customer_id=customer.id, idempotency_key=data.idempotency_key,
                     amount_iqd=data.amount_iqd, expires_at=now() + WINDOW)
    try:
        db.add(row)
        db.flush()
        audit(db, customer.id, 'wallet.withdrawal.request', row.id, {'amount_iqd': row.amount_iqd}, kind='customer')
        db.commit()
    except IntegrityError:
        db.rollback()
        row = db.query(Withdrawal).filter_by(customer_id=customer.id, idempotency_key=data.idempotency_key).first()
        if not row or row.amount_iqd != data.amount_iqd:
            raise HTTPException(409, 'Withdrawal changed. Refresh and try again.')
    return view(db, row)


@router.get('/{identity}')
def status(identity: str, customer=Depends(zos_customer), db=Depends(get_db)):
    return view(db, own(db, identity, customer))


@router.post('/{identity}/cancel')
def cancel(identity: str, customer=Depends(zos_customer), db=Depends(get_db)):
    row = own(db, identity, customer)
    changed = db.execute(update(Withdrawal).where(Withdrawal.id == row.id, Withdrawal.status == 'pending')
                         .values(status='cancelled').execution_options(synchronize_session=False)).rowcount
    if changed:
        audit(db, customer.id, 'wallet.withdrawal.cancel', row.id, kind='customer')
    db.commit()
    db.refresh(row)
    return view(db, row)


class CodeInput(StrictInput):
    code: str = Field(min_length=1, max_length=100)


class ConfirmInput(CodeInput):
    amount_iqd: int = Field(ge=1000, le=5_000_000)
    confirmed: Literal[True]


def from_code(db, code):
    uri = urlparse(code.strip())
    if uri.scheme != 'kss' or uri.netloc != 'withdraw' or uri.query or uri.fragment:
        raise HTTPException(422, 'Scan a KSS cash withdrawal QR code.')
    identity = uri.path.removeprefix('/')
    try:
        if str(UUID(identity)) != identity:
            raise ValueError()
    except ValueError:
        raise HTTPException(422, 'Scan a KSS cash withdrawal QR code.')
    row = db.get(Withdrawal, identity)
    if not row:
        raise HTTPException(404, 'Withdrawal not found.')
    return row


@router.post('/resolve')
def resolve(data: CodeInput, request: Request, ctx=Depends(cashier), db=Depends(get_db)):
    rate(request, 'wallet-withdrawal-scan', ctx.staff.id)
    return view(db, from_code(db, data.code), staff=True)


@router.post('/{identity}/complete')
def complete(identity: str, data: ConfirmInput, request: Request, ctx=Depends(cashier), db=Depends(get_db)):
    rate(request, 'wallet-withdrawal-complete', ctx.staff.id)
    row = from_code(db, data.code)
    if row.id != identity or row.amount_iqd != data.amount_iqd:
        raise HTTPException(409, 'The withdrawal amount or QR code does not match.')
    if row.status == 'completed':
        return {**view(db, row, staff=True), 'already_completed': True}
    enabled(db, row.amount_iqd)
    profile = db.get(KssCustomerProfile, row.customer_id)
    if not db.get(ZosCustomer, row.customer_id) or profile and profile.disabled:
        raise HTTPException(409, 'The customer account is inactive.')
    try:
        claimed = db.execute(update(Withdrawal).where(Withdrawal.id == row.id, Withdrawal.status == 'pending',
            Withdrawal.expires_at > now()).values(status='completed', staff_id=ctx.staff.id, completed_at=now())
            .execution_options(synchronize_session=False)).rowcount
        if not claimed:
            db.rollback()
            db.refresh(row)
            if row.status == 'completed':
                return {**view(db, row, staff=True), 'already_completed': True}
            raise HTTPException(409, 'This withdrawal has expired or was cancelled.')
        transaction = wallet.post(db, row.customer_id, 'withdrawal-' + row.id, 'withdrawal', row.amount_iqd,
                                  row.customer_id, '__cash_withdrawals__', ctx.staff.id,
                                  order_reference='withdrawal:' + row.id)
        db.execute(update(Withdrawal).where(Withdrawal.id == row.id).values(transaction_id=transaction.id))
        audit(db, ctx.staff.id, 'wallet.withdrawal.confirm', row.id,
              {'amount_iqd': row.amount_iqd, 'transaction_id': transaction.id})
        db.commit()
        db.refresh(row)
        return {**view(db, row, staff=True), 'already_completed': False}
    except Exception:
        db.rollback()
        raise

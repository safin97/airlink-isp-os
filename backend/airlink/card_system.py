"""Owner's encrypted inventory of existing recharge card PINs."""
import hashlib
import hmac
import csv
import io
import re
from typing import Optional
import httpx
from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, ConfigDict, Field, ValidationError, field_validator, model_validator
from sqlalchemy import select, func
from sqlalchemy.exc import IntegrityError
from sqlalchemy.dialects.postgresql import insert as postgres_insert
from sqlalchemy.dialects.sqlite import insert as sqlite_insert
from .config import settings
from .db import get_db
from .models import SavedRechargeCard, RechargeCardReservation, RechargePayment, audit
from .security import owner, cipher
from . import sas4
from .sas4_cards import router as radius_router

router = APIRouter(prefix='/api/card-system', tags=['Card System'])
router.include_router(radius_router)


@router.get('/fib-source')
def fib_source(user=Depends(owner)):
    return {'manager_id': None if settings.fib_shared_stock else settings.fib_card_manager_id or None,
            'manager_name': settings.fib_card_manager_name or str(settings.fib_card_manager_id),
            'saved_pins_allowed': settings.fib_shared_stock or not bool(settings.fib_card_manager_id),
            **({'shared_stock': True} if settings.fib_shared_stock else {})}


class CardProfileInput(BaseModel):
    model_config = ConfigDict(extra='forbid', str_strip_whitespace=True)
    profile_id: Optional[int] = Field(default=None, ge=1)
    price_iqd: Optional[str] = Field(default=None, max_length=40)

    @model_validator(mode='after')
    def valid_price(self):
        if (self.profile_id is None) != (self.price_iqd is None):
            raise ValueError('Choose a profile and set its card price together')
        if self.price_iqd is not None:
            if not re.fullmatch(r'[0-9]+(?:\.[0-9]{1,2})?', self.price_iqd) or sas4.money(self.price_iqd) <= 0:
                raise ValueError('Enter a positive card price in IQD, with at most two decimal places')
            self.price_iqd = str(sas4.money(self.price_iqd))
        return self


class CardInput(CardProfileInput):
    label: str = Field(default='', max_length=120)
    pin: str = Field(min_length=1, max_length=128)

    @field_validator('pin')
    @classmethod
    def valid_pin(cls, value):
        if any(ord(char) < 32 for char in value):
            raise ValueError('Enter a valid card PIN')
        return value


class CardCsvInput(CardProfileInput):
    csv_text: str = Field(min_length=1, max_length=1048576, repr=False)


def pin_fingerprint(user, pin):
    return hmac.new(settings.encryption_key.encode(),
                    ('recharge-card:' + user.id + ':' + pin).encode(), hashlib.sha256).hexdigest()


def csv_cards(data, user, db):
    """Validate the entire file before any writes; never return PINs in errors."""
    try:
        if len(data.csv_text.encode('utf-8')) > 1048576:
            raise HTTPException(422, 'CSV files must be no larger than 1 MiB.')
    except UnicodeEncodeError:
        raise HTTPException(422, 'Use a UTF-8 CSV file.') from None
    reader = csv.reader(io.StringIO(data.csv_text.lstrip('\ufeff'), newline=''), strict=True)
    cards, seen, total = [], set(), 0
    try:
        header = next(reader, [])
        header = [value.strip().lower() for value in header]
        if 'pin' not in header or len(set(header)) != len(header) or set(header) - {'pin', 'label'}:
            raise HTTPException(422, 'CSV needs a pin column and may include a label column. No other columns are supported.')
        for values in reader:
            if not values or all(not value.strip() for value in values):
                continue
            total += 1
            if total > 5000:
                raise HTTPException(422, 'Import at most 5,000 PIN rows at a time.')
            line = reader.line_num
            if len(values) != len(header):
                raise HTTPException(422, f'CSV line {line}: column count does not match the header. No PINs were imported.')
            try:
                card = CardInput(**dict(zip(header, values)), profile_id=data.profile_id, price_iqd=data.price_iqd)
                fingerprint = pin_fingerprint(user, card.pin)
                card.pin.encode('utf-8')
            except (ValidationError, UnicodeEncodeError):
                raise HTTPException(422, f'CSV line {line}: use a PIN of 1–128 characters without control characters and a label of up to 120 characters. No PINs were imported.') from None
            if fingerprint not in seen:
                seen.add(fingerprint)
                cards.append((card, fingerprint))
    except csv.Error:
        raise HTTPException(422, f'Invalid CSV near line {reader.line_num}. Check the quoting and columns. No PINs were imported.') from None
    if not total:
        raise HTTPException(422, 'CSV contains no PIN rows.')
    existing = set()
    fingerprints = list(seen)
    for start in range(0, len(fingerprints), 500):
        existing.update(db.scalars(select(SavedRechargeCard.pin_digest).where(
            SavedRechargeCard.user_id == user.id,
            SavedRechargeCard.pin_digest.in_(fingerprints[start:start + 500]))))
    pending = [(card, fingerprint) for card, fingerprint in cards if fingerprint not in existing]
    return pending, total


@router.post('/import/preview')
def preview_csv(data: CardCsvInput, user=Depends(owner), db=Depends(get_db)):
    pending, total = csv_cards(data, user, db)
    return {'total': total, 'ready': len(pending), 'duplicates': total - len(pending)}


@router.post('/import')
def import_csv(data: CardCsvInput, user=Depends(owner), db=Depends(get_db)):
    pending, total = csv_cards(data, user, db)
    insert = postgres_insert if db.get_bind().dialect.name == 'postgresql' else sqlite_insert
    imported = 0
    encryption = cipher()
    for start in range(0, len(pending), 100):
        rows = [{'user_id': user.id, 'label': card.label, 'profile_id': card.profile_id,
                 'price_iqd': card.price_iqd, 'encrypted_pin': encryption.encrypt(card.pin.encode()).decode(),
                 'pin_digest': fingerprint} for card, fingerprint in pending[start:start + 100]]
        # Concurrent/repeated imports skip existing PINs without overwriting
        # prices, profiles or reservations. Every batch shares one transaction.
        result = db.execute(insert(SavedRechargeCard).values(rows).on_conflict_do_nothing(
            index_elements=['user_id', 'pin_digest']).returning(SavedRechargeCard.id))
        imported += len(result.all())
    audit(db, user, 'card_system.import', f'imported={imported};duplicates={total - imported}')
    db.commit()
    return {'total': total, 'imported': imported, 'duplicates': total - imported}


def public(card, db):
    reservation = db.get(RechargeCardReservation, card.id)
    payment = db.get(RechargePayment, reservation.payment_id) if reservation else None
    state = ('used' if payment and payment.status == 'completed'
             else 'issued' if payment and payment.status == 'pin_ready'
             else 'reserved' if reservation else 'available')
    return {'id': card.id, 'label': card.label, 'profile_id': card.profile_id, 'price_iqd': card.price_iqd,
            'created_at': card.created_at, 'state': state,
            'payment_id': reservation.payment_id if reservation else None}


def owned(db, user, card_id):
    card = db.scalar(select(SavedRechargeCard).where(SavedRechargeCard.id == card_id).with_for_update())
    if card is None or card.user_id != user.id:
        raise HTTPException(404, 'Saved card not found')
    return card


@router.get('')
def list_cards(offset: int = Query(default=0, ge=0), available: bool = False,
               profile_id: Optional[int] = Query(default=None, ge=1), user=Depends(owner), db=Depends(get_db)):
    query = select(SavedRechargeCard).where(SavedRechargeCard.user_id == user.id)
    if profile_id is not None:
        query = query.where(SavedRechargeCard.profile_id == profile_id, SavedRechargeCard.price_iqd.is_not(None))
    if available:
        query = query.where(~select(RechargeCardReservation.card_id).where(
            RechargeCardReservation.card_id == SavedRechargeCard.id).exists())
    total = db.scalar(select(func.count()).select_from(query.subquery()))
    rows = db.scalars(query.order_by(SavedRechargeCard.created_at.desc(), SavedRechargeCard.id).offset(offset).limit(50))
    return {'items': [public(row, db) for row in rows], 'total': total}


@router.get('/profiles')
def profiles(user=Depends(owner), db=Depends(get_db)):
    connection, password = sas4.local_user_connection(db, user)
    try:
        with sas4.sas4_session(connection, password) as (client, headers):
            rows = sas4.response_json(client.get(sas4.DEFAULT_SERVER + sas4.API_PATH + 'list/profile/0', headers=headers)).get('data')
            if not isinstance(rows, list):
                raise sas4.SAS4Error('AirLink profiles are unavailable')
            return [{'id': row['id'], 'name': row.get('name', str(row['id']))} for row in rows
                    if isinstance(row, dict) and type(row.get('id')) is int and row['id'] > 0]
    except (sas4.SAS4Error, httpx.HTTPError) as exc:
        raise HTTPException(502, 'AirLink profiles are unavailable. Check your AirLink connection.') from exc


@router.post('', status_code=201)
def add_card(data: CardInput, user=Depends(owner), db=Depends(get_db)):
    fingerprint = pin_fingerprint(user, data.pin)
    card = SavedRechargeCard(user_id=user.id, label=data.label, profile_id=data.profile_id, price_iqd=data.price_iqd,
        encrypted_pin=cipher().encrypt(data.pin.encode()).decode(), pin_digest=fingerprint)
    db.add(card)
    try:
        db.flush()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, 'This PIN is already saved')
    audit(db, user, 'card_system.add', card.id)
    db.commit()
    return public(card, db)


@router.put('/{card_id}/profile')
def assign_profile(card_id: str, data: CardProfileInput, user=Depends(owner), db=Depends(get_db)):
    card = owned(db, user, card_id)
    if db.get(RechargeCardReservation, card.id):
        raise HTTPException(409, 'Cards reserved or issued for a payment cannot be changed.')
    card.profile_id, card.price_iqd = data.profile_id, data.price_iqd
    audit(db, user, 'card_system.profile', card.id)
    db.commit()
    return public(card, db)


@router.post('/{card_id}/pin')
def read_pin(card_id: str, user=Depends(owner), db=Depends(get_db)):
    card = owned(db, user, card_id)
    if db.get(RechargeCardReservation, card.id):
        raise HTTPException(409, 'This card is assigned to a payment. Get its PIN from the verified payment.')
    try:
        pin = cipher().decrypt(card.encrypted_pin.encode()).decode()
    except Exception as exc:
        raise HTTPException(409, 'This PIN cannot be read. Add the card again with the original PIN.') from exc
    audit(db, user, 'card_system.read_pin', card.id)
    db.commit()
    return {'pin': pin}


@router.delete('/{card_id}', status_code=204)
def delete_card(card_id: str, user=Depends(owner), db=Depends(get_db)):
    card = owned(db, user, card_id)
    if db.get(RechargeCardReservation, card.id):
        raise HTTPException(409, 'Cards reserved or issued for a payment cannot be removed.')
    audit(db, user, 'card_system.delete', card.id)
    db.delete(card)
    db.commit()

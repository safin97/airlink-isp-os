"""Shared FIB stock, with a database-wide hold for every PIN regardless of source."""
import hashlib
import hmac
from sqlalchemy import select
from .config import settings
from .security import cipher
from . import sas4
from .models import (SavedRechargeCard, RechargeCardReservation, RadiusCardReservation,
                     SharedPinReservation, SharedPaymentGateway, User)


def digest(pin):
    return hmac.new(settings.encryption_key.encode(),
                    ('shared-recharge-card:' + sas4.DEFAULT_SERVER + ':' + pin.strip()).encode(), hashlib.sha256).hexdigest()


def pin_held(db, pin, payment_id=None):
    hold = db.get(SharedPinReservation, digest(pin))
    if hold and hold.payment_id != payment_id:
        return True
    # Keep pre-upgrade reservations protected, including duplicate CSV copies.
    for owner_id, stored, order_id in db.execute(select(SavedRechargeCard.user_id, SavedRechargeCard.pin_digest,
            RechargeCardReservation.payment_id).join(RechargeCardReservation,
                RechargeCardReservation.card_id == SavedRechargeCard.id)):
        if order_id == payment_id:
            continue
        candidate = hmac.new(settings.encryption_key.encode(),
            ('recharge-card:' + owner_id + ':' + pin.strip()).encode(), hashlib.sha256).hexdigest()
        if hmac.compare_digest(stored, candidate):
            return True
    legacy = select(RadiusCardReservation).where(~select(SharedPinReservation.payment_id).where(
        SharedPinReservation.payment_id == RadiusCardReservation.payment_id).exists())
    for row in db.scalars(legacy):
        if row.payment_id == payment_id:
            continue
        try:
            old_pin = cipher().decrypt(row.encrypted_pin.encode()).decode()
        except Exception:
            raise sas4.SAS4Error('Existing PIN reservations could not be verified. Provider review is required.') from None
        if hmac.compare_digest(old_pin.strip().encode(), pin.strip().encode()):
            return True
    return False


def source_connection(db, connection, password, owner_id=None):
    if owner_id is None:
        gateway = db.get(SharedPaymentGateway, 'fib')
        owner_id = gateway.user_id if gateway else None
    actor = db.get(User, owner_id) if owner_id else None
    if not actor or not actor.active:
        raise sas4.SAS4Error('The shared FIB stock connection is unavailable. Ask the owner to check Payment setup.')
    source, secret = sas4.local_user_connection(db, actor)
    return source, secret, actor.id


def saved_card(db, profile_id, card_id=None, lock=False):
    query = select(SavedRechargeCard).where(SavedRechargeCard.profile_id == profile_id,
        SavedRechargeCard.price_iqd.is_not(None), ~select(RechargeCardReservation.card_id).where(
            RechargeCardReservation.card_id == SavedRechargeCard.id).exists())
    if card_id:
        query = query.where(SavedRechargeCard.id == card_id)
    query = query.order_by(SavedRechargeCard.created_at, SavedRechargeCard.id)
    if lock:
        query = query.with_for_update()
    for card in db.scalars(query):
        try:
            pin = cipher().decrypt(card.encrypted_pin.encode()).decode().strip()
            if not pin or sas4.money(card.price_iqd) <= 0:
                continue
        except Exception:
            continue
        if not pin_held(db, pin):
            return card, pin
    return None


def quote_card(connection, password, profile_id, actor, db):
    from . import radius_pin
    if not settings.fib_shared_stock:
        return radius_pin.find_card(connection, password, profile_id, db)
    saved = saved_card(db, profile_id)
    if saved:
        card, pin = saved
        return {'id': card.id, 'label': card.label or 'Saved card', 'profile_id': profile_id,
                'price_iqd': card.price_iqd, 'card_source': 'saved_pin', 'pin': pin}
    source, secret, _ = source_connection(db, connection, password)
    card = radius_pin.find_card(source, secret, profile_id, db)
    return {**card, 'card_source': 'radius_pin'} if card else None


def catalog(connection, password, actor, db):
    from .client_catalog import fetch_catalog
    if settings.fib_shared_stock:
        connection, password, _ = source_connection(db, connection, password)
    result = fetch_catalog(connection, password)
    if settings.fib_shared_stock:
        for plan in result['items']:
            if saved_card(db, plan['profile_id']):
                plan['stock_status'] = 'check_required'
    return result

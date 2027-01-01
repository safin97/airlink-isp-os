"""Internal KSS flight search and office-confirmed ticket requests.

Published schedules come from the owner-managed inventory. Published fares are
indicative; the office confirms availability and the final FIB quote before
payment. Issuance remains an explicit office action after verified payment.
"""
import json
import re
from datetime import date, datetime, timedelta
from decimal import ROUND_CEILING, Decimal
from types import SimpleNamespace
from typing import Literal, Optional

import httpx
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator
from sqlalchemy import select, update, or_

from . import payments
from .kss_google_flights import ConnectionInput
from .db import SessionLocal, get_db
from .models import KssFlightOrder, KssServiceResource, ZosSetting, now
from .security import aware, cipher, bearer
from .zos import owner_only, zos_customer, office

router = APIRouter(prefix='/api/zos/kss/flights', tags=['KSS flights'])
SETTINGS_KEY = 'kss_flights'
NAME = re.compile(r"^[A-Za-z][A-Za-z \-']{0,39}$")
ROUND_TO = Decimal(250)  # IQD prices end in 250, 500, 750 or 000
OPEN = ('requested', 'priced', 'price_ended', 'pending', 'paid')


class Strict(BaseModel):
    model_config = ConfigDict(extra='forbid')


def text(limit):
    return Field(default='', max_length=limit)


# ---------- settings ----------

class SettingsInput(Strict):
    markup_percent: Decimal = Field(ge=0, le=50)
    fee_iqd: int = Field(default=0, ge=0, le=1_000_000)
    enabled: bool = False
    version: int = Field(ge=0)


def read_settings(db):
    row = db.get(ZosSetting, SETTINGS_KEY)
    data = json.loads(row.value) if row and row.value else {}
    return {'markup_percent': str(data.get('markup_percent', '5')), 'fee_iqd': int(data.get('fee_iqd', 0)),
            'enabled': bool(data.get('enabled', False)), 'version': int(data.get('version', 0))}


def settings_view(db, settings=None):
    return {**(settings or read_settings(db)), 'fib_ready': payments.shared_gateway(db, 'fib') is not None}


@router.get('/settings')
def get_settings(ctx=Depends(office), db=Depends(get_db)):
    managed_apps(db, ctx)
    return {**settings_view(db), 'can_configure': ctx.staff.role == 'owner'}


@router.put('/settings')
def save_settings(data: SettingsInput, ctx=Depends(owner_only), db=Depends(get_db)):
    current = read_settings(db)
    if data.version != current['version']:
        raise HTTPException(409, 'The flight settings changed. Reload before saving.')
    saved = {'markup_percent': str(data.markup_percent), 'fee_iqd': data.fee_iqd, 'enabled': data.enabled,
             'version': current['version'] + 1}
    row = db.get(ZosSetting, SETTINGS_KEY) or ZosSetting(key=SETTINGS_KEY)
    row.value = json.dumps(saved)
    db.add(row)
    db.commit()
    return settings_view(db, saved)


@router.get('/connection')
def google_connection(ctx=Depends(owner_only), db=Depends(get_db)):
    from .kss_google_flights import connection_view
    return connection_view(db)



@router.put('/connection')
def save_google_connection(data: ConnectionInput, ctx=Depends(owner_only), db=Depends(get_db)):
    from .kss_google_flights import save_connection
    return save_connection(db, data)


@router.get('/config')
def public_config(db=Depends(get_db)):
    return {'open': read_settings(db)['enabled']}


def customer_price(cost_iqd, settings):
    total = Decimal(cost_iqd) * (1 + Decimal(settings['markup_percent']) / 100) + settings['fee_iqd']
    return int((total / ROUND_TO).to_integral_value(rounding=ROUND_CEILING) * ROUND_TO)


# ---------- customer orders ----------

class TripInput(Strict):
    origin: str = Field(min_length=2, max_length=120)
    destination: str = Field(min_length=2, max_length=120)
    departure_date: date
    return_date: Optional[date] = None
    adults: int = Field(default=1, ge=1, le=9)
    children: int = Field(default=0, ge=0, le=8)
    infants: int = Field(default=0, ge=0, le=4)
    cabin: Literal['economy', 'premium_economy', 'business', 'first'] = 'economy'

    @model_validator(mode='after')
    def sensible(self):
        if self.origin.strip().casefold() == self.destination.strip().casefold():
            raise ValueError("Choose different departure and destination airports.")
        today = date.today()
        if not today <= self.departure_date <= today + timedelta(days=360):
            raise ValueError('Choose a departure date from today up to one year ahead.')
        if self.return_date and not self.departure_date <= self.return_date <= today + timedelta(days=360):
            raise ValueError('The return date must be on or after the departure date.')
        if self.infants > self.adults:
            raise ValueError('Each baby needs one adult.')
        if self.adults + self.children > 9:
            raise ValueError('Order at most 9 seats at once.')
        return self


class FlightInput(Strict):
    airline: str = text(60)
    flight_number: str = text(40)
    departs: str = text(120)
    return_flight: str = text(120)
    price_seen: str = text(40)
    note: str = text(500)


class SearchInput(Strict):
    source: Literal['office', 'google'] = 'office'
    outbound_token: Optional[str] = Field(default=None, max_length=60000)
    app_id: str = Field(default='flights', min_length=1, max_length=80)
    trip: TripInput


class FlightReference(Strict):
    id: str = Field(min_length=1, max_length=36)
    version: int = Field(ge=0)


class SelectionInput(Strict):
    outbound: FlightReference
    inbound: Optional[FlightReference] = None


def flight_access(db, app_id, customer=None):
    from .kss_services import access
    cfg = access(db, app_id, customer)
    if cfg['kind'] != 'airport':
        raise HTTPException(422, 'Choose a flight application.')


def airport_matches(stored, requested):
    # Exact IATA identifiers prevent matching IST with SAW in the same city.
    def code(value):
        match = re.search(r'\(([A-Za-z]{3})\)', value)
        return match[1].casefold() if match else (value.casefold() if re.fullmatch(r'[A-Za-z]{3}', value) else None)
    a, b = code(stored), code(requested)
    if a and b:
        return a == b
    def city(value):
        return ' '.join(re.sub(r'\([^)]*\)', '', value).casefold().split())
    return city(stored) == city(requested)


def matches_flight(row, trip, inbound=False):
    if not row or row.kind != 'flight' or not row.active:
        return False
    data = row.data
    try:
        departure = datetime.fromisoformat(data.get('departure_at', '').replace('Z', '+00:00'))
    except (ValueError, TypeError):
        return False
    origin, destination = (trip.destination, trip.origin) if inbound else (trip.origin, trip.destination)
    return bool(departure.tzinfo and departure > now()
                and departure.date() == (trip.return_date if inbound else trip.departure_date)
                and data.get('flight_status') in ('scheduled', 'boarding', 'delayed')
                and data.get('cabin', 'economy') == trip.cabin
                and airport_matches(data.get('origin', ''), origin)
                and airport_matches(data.get('destination', ''), destination))


def published_flight(row):
    # Public inventory only. Never expose passengers or payment credentials.
    return {**row.data, 'id': row.id, 'version': row.version, 'app_id': row.app_id}


@router.post('/search')
def search_flights(data: SearchInput, credentials=Depends(bearer), db=Depends(get_db)):
    flight_access(db, data.app_id, zos_customer(credentials, db) if credentials else None)
    if data.source == 'google':
        from .kss_google_flights import search
        return search(db, data.app_id, data.trip.model_dump(mode='json'), data.outbound_token)
    if data.outbound_token:
        raise HTTPException(422, 'Choose Google Flights for this flight selection.')
    rows = db.scalars(select(KssServiceResource).where(
        KssServiceResource.app_id == data.app_id, KssServiceResource.kind == 'flight',
        KssServiceResource.active.is_(True))).all()
    def leg(inbound):
        found = [published_flight(r) for r in rows if matches_flight(r, data.trip, inbound)]
        found.sort(key=lambda r: datetime.fromisoformat(r['departure_at'].replace('Z', '+00:00')))
        return found
    return {'outbound': leg(False), 'inbound': leg(True) if data.trip.return_date else [],
            'source': 'owner-managed'}


def selected_flight(db, data):
    if data.google_selection:
        from .kss_google_flights import selected_order
        return selected_order(db, data.app_id, data.trip.model_dump(mode='json'), data.google_selection, data.flight.note)
    if not data.selection:
        return {**data.flight.model_dump(mode='json'), 'app_id': data.app_id, 'source': 'custom-request'}
    selection = data.selection
    if bool(selection.inbound) != bool(data.trip.return_date):
        raise HTTPException(422, 'Choose both outbound and return flights.')
    legs = []
    for inbound, ref in ((False, selection.outbound), (True, selection.inbound)):
        if ref is None:
            continue
        row = db.get(KssServiceResource, ref.id)
        if not row or row.app_id != data.app_id or row.version != ref.version or not matches_flight(row, data.trip, inbound):
            raise HTTPException(409, 'This flight changed or is no longer available. Search again.')
        legs.append(published_flight(row))
    if len(legs) == 2:
        end = datetime.fromisoformat((legs[0].get('arrival_at') or legs[0]['departure_at']).replace('Z', '+00:00'))
        start = datetime.fromisoformat(legs[1]['departure_at'].replace('Z', '+00:00'))
        if start <= end:
            raise HTTPException(422, 'The return flight must follow the outbound flight.')
    first = legs[0]
    return {'app_id': data.app_id, 'source': 'owner-managed', 'schedules': legs,
            'airline': first.get('airline') or first.get('title', {}).get('en', ''),
            'flight_number': first['flight_number'],
            'departs': first['departure_at'],
            'return_flight': (legs[1]['flight_number'] + ' · ' + legs[1]['departure_at']) if len(legs) == 2 else '',
            'price_seen': '', 'note': data.flight.note}


class Passport(Strict):
    number: str = Field(pattern=r'^[A-Z0-9]{5,20}$')
    country: str = Field(pattern=r'^[A-Z]{2}$')
    expires_on: date


class PassengerInput(Strict):
    type: Literal['adult', 'child', 'infant']
    title: Literal['mr', 'ms', 'mrs', 'miss']
    given_name: str
    family_name: str
    born_on: date
    passport: Optional[Passport] = None

    @field_validator('given_name', 'family_name')
    @classmethod
    def latin(cls, value):
        value = ' '.join(value.split())
        if not NAME.match(value):
            raise ValueError('Write names in English letters, as in the passport.')
        return value


class GoogleSelectionInput(Strict):
    outbound: str = Field(min_length=1, max_length=60000)
    inbound: Optional[str] = Field(default=None, min_length=1, max_length=60000)


class OrderInput(Strict):
    google_selection: Optional[GoogleSelectionInput] = None
    app_id: str = Field(default='flights', min_length=1, max_length=80)
    selection: Optional[SelectionInput] = None
    trip: TripInput
    flight: FlightInput
    passengers: list[PassengerInput] = Field(min_length=1, max_length=13)
    phone: Optional[str] = Field(default=None, pattern=r'^\+?[0-9 ]{7,20}$')

    @model_validator(mode='after')
    def counts(self):
        if self.selection and self.google_selection:
            raise ValueError('Choose one flight source for this request.')
        kinds = [p.type for p in self.passengers]
        wanted = (['adult'] * self.trip.adults + ['child'] * self.trip.children + ['infant'] * self.trip.infants)
        if sorted(kinds) != sorted(wanted):
            raise ValueError('Fill in every passenger of this trip.')
        return self


def fib(row):
    """The order as the FIB helpers read it: its payment is timed from when it started."""
    return SimpleNamespace(id=row.id, provider='fib', environment=row.environment,
                           encrypted_credentials=row.encrypted_credentials, amount=row.amount, currency=row.currency,
                           provider_id=row.provider_id, checkout=row.checkout, created_at=row.payment_started_at,
                           description='KSS flight ticket ' + row.id[:12])


def passengers_of(row):
    try:
        return json.loads(cipher().decrypt(row.passengers.encode()).decode())
    except Exception:
        return []


def order_view(row, office=False):
    view = {'id': row.id, 'status': row.status, 'trip': row.trip, 'flight': row.flight, 'amount': row.amount,
            'currency': row.currency, 'office_note': row.office_note, 'booking_reference': row.booking_reference,
            'price_valid_until': row.price_valid_until.isoformat() if row.price_valid_until else None,
            'checkout': row.checkout if row.status == 'pending' else None, 'detail': row.detail,
            'created_at': row.created_at.isoformat() if row.created_at else None,
            'deadline': (d.isoformat() if row.status == 'pending' and (d := payments.fib_deadline(fib(row))) else None),
            'passenger_names': [f"{p['given_name']} {p['family_name']}" for p in passengers_of(row)]}
    if office:
        view.update({'cost_iqd': row.cost_iqd, 'markup_percent': row.markup_percent, 'contact': row.contact,
                     'passengers': passengers_of(row), 'customer_id': row.customer_id})
    return view


def check_open(db):
    if not read_settings(db)['enabled']:
        raise HTTPException(503, 'Flight tickets are not open yet.')


@router.post('/orders', status_code=201)
def make_order(data: OrderInput, customer=Depends(zos_customer), db=Depends(get_db)):
    flight_access(db, data.app_id, customer)
    check_open(db)
    if db.scalar(select(KssFlightOrder.id).where(KssFlightOrder.customer_id == customer.id,
                                                 KssFlightOrder.status == 'requested').offset(4)):
        raise HTTPException(429, 'You have 5 orders waiting. Wait for the office to answer them.')
    phone = (data.phone or customer.phone or '').strip()
    if not phone:
        raise HTTPException(422, 'Write a phone number so the office can call you.')
    flight = selected_flight(db, data)
    people = [p.model_dump(mode='json') for p in data.passengers]
    row = KssFlightOrder(customer_id=customer.id, status='requested', trip=data.trip.model_dump(mode='json'),
                         flight=flight, contact={'phone': phone, 'name': customer.name},
                         passengers=cipher().encrypt(json.dumps(people).encode()).decode(), currency='IQD',
                         provider='fib')
    db.add(row)
    db.commit()
    return order_view(row)


@router.get('/orders/mine')
def my_orders(customer=Depends(zos_customer), db=Depends(get_db)):
    rows = db.scalars(select(KssFlightOrder).where(KssFlightOrder.customer_id == customer.id)
                      .order_by(KssFlightOrder.created_at.desc()).limit(50)).all()
    for row in rows:
        reconcile(db, row)
    return {'orders': [order_view(r) for r in rows]}


def own_order(db, customer, order_id):
    row = db.get(KssFlightOrder, order_id)
    if not row or row.customer_id != customer.id:
        raise HTTPException(404, 'Order not found')
    return row


@router.get('/orders/{order_id}')
def order_status(order_id: str, customer=Depends(zos_customer), db=Depends(get_db)):
    row = own_order(db, customer, order_id)
    reconcile(db, row)
    return order_view(row)


@router.post('/orders/{order_id}/pay')
def pay(order_id: str, customer=Depends(zos_customer), db=Depends(get_db)):
    row = own_order(db, customer, order_id)
    reconcile(db, row)
    if row.status == 'pending':
        return order_view(row)
    if row.status != 'priced':
        raise HTTPException(409, 'This order has no price to pay now.')
    gateway = payments.shared_gateway(db, 'fib')
    if not gateway:
        raise HTTPException(503, 'FIB payment is not set up. Ask the office.')
    # Only one tap makes a payment.
    taken = db.execute(update(KssFlightOrder).where(KssFlightOrder.id == row.id, KssFlightOrder.status == 'priced')
                       .values(status='creating', environment=gateway.environment,
                               encrypted_credentials=gateway.encrypted_credentials, payment_started_at=now(),
                               updated_at=now()))
    db.commit()
    db.refresh(row)
    if taken.rowcount != 1:
        return order_view(row)
    try:
        provider_id, checkout = payments.create_provider_payment(fib(row))
    except payments.PaymentNotCreated as exc:
        row.status, row.updated_at = 'priced', now()
        db.commit()
        raise HTTPException(502, str(exc)) from exc
    except (payments.PaymentError, httpx.HTTPError) as exc:
        row.status, row.updated_at = 'payment_unknown', now()
        row.detail = 'FIB payment creation could not be confirmed. The office checks the FIB merchant portal.'
        db.commit()
        raise HTTPException(502, row.detail) from exc
    row.provider_id, row.checkout, row.status, row.detail, row.updated_at = provider_id, checkout, 'pending', None, now()
    db.commit()
    return order_view(row)


@router.post('/orders/{order_id}/cancel')
def cancel(order_id: str, customer=Depends(zos_customer), db=Depends(get_db)):
    row = own_order(db, customer, order_id)
    reconcile(db, row)
    if row.status == 'pending':
        try:
            payments.cancel_fib_payment(fib(row))
        except (payments.PaymentError, httpx.HTTPError):
            raise HTTPException(502, 'FIB did not confirm the cancel. Do not pay; it ends by itself in a few minutes.')
    elif row.status not in ('requested', 'priced', 'price_ended'):
        raise HTTPException(409, 'This order cannot be cancelled now.')
    row.status, row.updated_at = 'cancelled', now()
    db.commit()
    return order_view(row)


# ---------- the office ----------

def managed_apps(db, ctx):
    if ctx.staff.role == 'owner':
        return None
    from .kss_apps import runs_apps, saved_apps
    allowed = set(runs_apps(db, ctx.staff))
    apps = [a['id'] for a in saved_apps(db)['apps'] if a['id'] in allowed and a['mode'] == 'flights']
    if ctx.staff.role != 'manager' or not apps:
        raise HTTPException(403, 'This flight application was not assigned to your account.')
    return apps


def office_order(db, order_id, ctx):
    apps = managed_apps(db, ctx)
    row = db.get(KssFlightOrder, order_id)
    if not row or apps is not None and row.flight.get('app_id', 'flights') not in apps:
        raise HTTPException(404, 'Order not found')
    return row


@router.get('/orders')
def office_orders(app_id: str = '', ctx=Depends(office), db=Depends(get_db)):
    apps = managed_apps(db, ctx)
    if app_id:
        if apps is not None and app_id not in apps:
            raise HTTPException(403, 'This flight application was not assigned to your account.')
        apps = [app_id]
    query = select(KssFlightOrder)
    if apps is not None:
        identity = KssFlightOrder.flight['app_id'].as_string()
        query = query.where(or_(identity.in_(apps), identity.is_(None) if 'flights' in apps else False))
    rows = db.scalars(query.order_by(KssFlightOrder.created_at.desc()).limit(200)).all()
    for row in rows:
        reconcile(db, row)
    return {'orders': [order_view(r, office=True) for r in rows]}


class PriceInput(Strict):
    cost_iqd: int = Field(ge=1000, le=100_000_000)
    valid_hours: int = Field(default=12, ge=1, le=72)
    note: str = text(500)


@router.post('/orders/{order_id}/price')
def set_price(order_id: str, data: PriceInput, ctx=Depends(office), db=Depends(get_db)):
    row = office_order(db, order_id, ctx)
    if row.status not in ('requested', 'priced', 'price_ended'):
        raise HTTPException(409, 'This order cannot get a new price now.')
    settings = read_settings(db)
    row.cost_iqd, row.markup_percent = data.cost_iqd, settings['markup_percent']
    row.amount = str(customer_price(data.cost_iqd, settings))
    row.price_valid_until = now() + timedelta(hours=data.valid_hours)
    row.office_note, row.status, row.updated_at = data.note or None, 'priced', now()
    db.commit()
    return order_view(row, office=True)


class NoteInput(Strict):
    note: str = Field(min_length=2, max_length=500)


@router.post('/orders/{order_id}/refuse')
def refuse(order_id: str, data: NoteInput, ctx=Depends(office), db=Depends(get_db)):
    row = office_order(db, order_id, ctx)
    if row.status not in ('requested', 'priced', 'price_ended'):
        raise HTTPException(409, 'Only an order that is not paid can be refused.')
    row.status, row.office_note, row.updated_at = 'refused', data.note, now()
    db.commit()
    return order_view(row, office=True)


class TicketInput(Strict):
    booking_reference: str = Field(pattern=r'^[A-Za-z0-9]{5,20}$')
    note: str = text(500)


@router.post('/orders/{order_id}/ticket')
def ticket_bought(order_id: str, data: TicketInput, ctx=Depends(office), db=Depends(get_db)):
    row = office_order(db, order_id, ctx)
    reconcile(db, row)
    if row.status != 'paid':
        raise HTTPException(409, 'Buy the ticket only after the customer has paid.')
    row.status, row.booking_reference = 'ticketed', data.booking_reference.upper()
    row.office_note, row.updated_at = data.note or row.office_note, now()
    db.commit()
    return order_view(row, office=True)


@router.post('/orders/{order_id}/cannot-buy')
def cannot_buy(order_id: str, data: NoteInput, ctx=Depends(office), db=Depends(get_db)):
    row = office_order(db, order_id, ctx)
    if row.status != 'paid':
        raise HTTPException(409, 'Only a paid order waits for its ticket.')
    row.status, row.office_note, row.updated_at = 'needs_refund', data.note, now()
    db.commit()
    return order_view(row, office=True)


@router.post('/orders/{order_id}/refunded')
def refunded(order_id: str, ctx=Depends(office), db=Depends(get_db)):
    row = office_order(db, order_id, ctx)
    if row.status not in ('needs_refund', 'payment_unknown'):
        raise HTTPException(409, 'Only an order waiting for its money back can be marked refunded.')
    row.status, row.updated_at = 'refunded', now()
    db.commit()
    return order_view(row, office=True)


# ---------- payment ----------

def reconcile(db, row):
    """End old prices, and check FIB for a waiting payment."""
    if row.status == 'priced' and row.price_valid_until and aware(row.price_valid_until) < aware(now()):
        row.status, row.updated_at = 'price_ended', now()
        db.commit()
    if row.status != 'pending':
        return
    try:
        state = payments.verify_provider_payment(fib(row))
    except (payments.PaymentError, httpx.HTTPError):
        return
    if state == 'pending':
        return
    if state == 'paid':
        row.status, row.paid_at = 'paid', now()
    elif state == 'paid_review':
        row.status, row.paid_at = 'paid', now()
        row.detail = 'Paid after the payment time ended. Check the price is still right before buying.'
    else:
        # Not paid: the customer can try again while the price lasts.
        row.status, row.provider_id, row.checkout = 'priced', None, None
        row.detail = 'The payment time ended.' if state == 'expired' else 'The payment was declined.'
    row.updated_at = now()
    db.commit()


def process_pending():
    with SessionLocal() as db:
        rows = db.scalars(select(KssFlightOrder).where(KssFlightOrder.status.in_(('pending', 'priced')))
                          .order_by(KssFlightOrder.updated_at).limit(50)).all()
        for row in rows:
            try:
                reconcile(db, row)
            except Exception:
                db.rollback()
        stale = now() - timedelta(minutes=5)
        db.execute(update(KssFlightOrder).where(KssFlightOrder.status == 'creating', KssFlightOrder.updated_at < stale)
                   .values(status='payment_unknown', updated_at=now(),
                           detail='FIB payment creation was interrupted. The office checks the FIB merchant portal.'))
        db.commit()

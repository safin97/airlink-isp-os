"""KSS (Kurdistan Smart Services) taxi server.

Three kinds of callers share one database, each with its own sign-in:
- KSS office staff (owner, manager, view only) under /api/zos. These accounts are
  separate from AirLink OS accounts. The owner has full access and chooses what
  every other account may do.
- the driver phone page under /api/zos/driver,
- the customer phone page under /api/zos/customer (phone + password, or Gmail).
The server, never a phone, calculates distance and price.
"""
import json
import math
import os
import re
import secrets
import smtplib
import ssl
import subprocess
import time
from functools import lru_cache
from email.message import EmailMessage
from datetime import datetime, timedelta
from typing import Annotated, List, Literal, Optional

import httpx
import jwt
from fastapi import APIRouter, Depends, HTTPException, Query, Request
from fastapi.security import HTTPAuthorizationCredentials
from pydantic import AfterValidator, BaseModel, Field, model_validator
from sqlalchemy import func, select, update

from .db import get_db
from .models import User, ZosBus, ZosBusLine, ZosCustomer, ZosDriver, ZosEmailCode, ZosOrder, ZosPrice, ZosSession, ZosSetting, ZosStaff, now
from .security import aware, bearer, cipher, digest, dummy_hash, hasher, verify_password

router = APIRouter(prefix='/api/zos', tags=['KSS taxi'])

ZAKHO = (37.1436, 42.6820)
SERVICE_RADIUS_KM = 60  # Points farther than this from Zakho are refused.
DEFAULT_PRICES = {'start_price': 1000, 'per_km': 500, 'minimum': 3000, 'currency': 'IQD'}
GPS_FRESH_SECONDS = 120  # A car whose last GPS is older than this shows as stopped.
SESSION_DAYS = 30
OPEN = ('new', 'sent', 'accepted', 'picked_up')
ON_TRIP = ('accepted', 'picked_up')

# What an office account may do. The owner always has all of them.
STAFF_PERMISSIONS = ('map', 'orders', 'send', 'drivers', 'add_drivers', 'driver_access', 'prices', 'edit_prices',
                     'buses', 'edit_buses', 'vehicle_models', 'edit_vehicle_models', 'wallet_withdrawals')
# Doing something needs seeing it too.
NEEDS = {'send': 'orders', 'add_drivers': 'drivers', 'driver_access': 'drivers', 'edit_prices': 'prices',
         'edit_buses': 'buses', 'edit_vehicle_models': 'vehicle_models'}
# Bus lines are added and changed by the owner, unless the owner gives edit_buses.
# A manager sees only what the owner chooses for that account.
ROLE_DEFAULTS = {'manager': [],
                 'viewer': ['map', 'orders', 'drivers', 'prices', 'buses'], 'bus_driver': []}
# What a driver may do, chosen per driver.
DRIVER_PERMISSIONS = ('customer_phone', 'refuse')
GOOGLE_ISSUERS = ('accounts.google.com', 'https://accounts.google.com')
GOOGLE_CERTS = 'https://www.googleapis.com/oauth2/v3/certs'

StaffPermission = Literal['map', 'orders', 'send', 'drivers', 'add_drivers', 'driver_access', 'prices', 'edit_prices',
                          'buses', 'edit_buses', 'vehicle_models', 'edit_vehicle_models', 'wallet_withdrawals']
DriverPermission = Literal['customer_phone', 'refuse']


# ---------- price and distance ----------

def distance_km(a_lat, a_lng, b_lat, b_lng):
    """Straight-line (great-circle) distance in km."""
    p1, p2 = math.radians(a_lat), math.radians(b_lat)
    dp, dl = p2 - p1, math.radians(b_lng - a_lng)
    h = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 6371.0088 * 2 * math.asin(min(1.0, math.sqrt(h)))


def trip_price(km, prices):
    """The customer pays the bigger of start + km x per km, or the minimum."""
    return max(prices['start_price'] + round(km * prices['per_km']), prices['minimum'])


def price_settings(db):
    row = db.get(ZosPrice, 1)
    if not row:
        return dict(DEFAULT_PRICES)
    return {'start_price': row.start_price, 'per_km': row.per_km, 'minimum': row.minimum, 'currency': row.currency}


def quote(prices, a_lat, a_lng, b_lat, b_lng):
    km = round(distance_km(a_lat, a_lng, b_lat, b_lng), 1)
    return {'km': km, 'price': trip_price(km, prices), 'currency': prices['currency']}


def setting(db, key):
    row = db.get(ZosSetting, key)
    return row.value if row and row.value else None


# ---------- input ----------

def clean_phone(value):
    value = re.sub(r'[\s\-()]', '', value or '')
    if not re.fullmatch(r'\+?\d{7,20}', value):
        raise ValueError('Enter a phone number of 7–20 digits')
    return value


def clean_gmail(value):
    value = (value or '').strip().lower()
    if not re.fullmatch(r'[a-z0-9][a-z0-9.+_-]{0,63}@(gmail|googlemail)\.com', value):
        raise ValueError('Enter a Gmail address, for example name@gmail.com')
    return value


def clean_app_password(value):
    value = re.sub(r'\s', '', value or '')
    if value and not re.fullmatch(r'[A-Za-z0-9]{16}', value):
        raise ValueError('A Gmail app password has 16 letters')
    return value


def clean_text(value):
    value = ' '.join((value or '').split())
    if not value:
        raise ValueError('This field is required')
    return value


def clean_username(value):
    value = (value or '').strip().lower()
    if not re.fullmatch(r'[a-z0-9][a-z0-9._-]{2,31}', value):
        raise ValueError('Use 3–32 letters, digits, dots, dashes or underscores')
    return value


def clean_client_id(value):
    value = (value or '').strip()
    if value and not re.fullmatch(r'[A-Za-z0-9.\-_]{10,200}\.apps\.googleusercontent\.com', value):
        raise ValueError('A Google client ID ends with .apps.googleusercontent.com')
    return value


Phone = Annotated[str, Field(min_length=7, max_length=30), AfterValidator(clean_phone)]
Gmail = Annotated[str, Field(min_length=6, max_length=254), AfterValidator(clean_gmail)]
Username = Annotated[str, Field(min_length=3, max_length=32), AfterValidator(clean_username)]
NewPassword = Annotated[str, Field(min_length=8, max_length=128)]


def text(limit):
    return Annotated[str, Field(min_length=1, max_length=limit), AfterValidator(clean_text)]


class Point(BaseModel):
    lat: float = Field(ge=-90, le=90)
    lng: float = Field(ge=-180, le=180)

    def in_area(self):
        if distance_km(self.lat, self.lng, *ZAKHO) > SERVICE_RADIUS_KM:
            raise HTTPException(422, 'This place is outside the KSS service area')
        return self


class Place(Point):
    name: text(120)


class AccountInput(BaseModel):
    phone: Phone
    password: str = Field(min_length=8, max_length=128)


class DriverSignup(AccountInput):
    name: text(80)
    car: text(80)
    plate: text(24)


class CustomerSignup(AccountInput):
    name: text(80)


class LoginInput(BaseModel):
    """Sign in with a phone number or a Gmail address."""
    phone: Optional[Phone] = None
    email: Optional[Gmail] = None
    password: str = Field(min_length=8, max_length=128)

    @model_validator(mode='after')
    def one_way(self):
        if (self.phone is None) == (self.email is None):
            raise ValueError('Enter your phone number or your Gmail address')
        return self


class EmailSignup(BaseModel):
    name: text(80)
    email: Gmail
    password: str = Field(min_length=8, max_length=128)


class OfficeDriver(DriverSignup):
    """A driver account made in the office; the Gmail is optional."""
    email: Optional[Annotated[str, Field(max_length=254), AfterValidator(
        lambda v: clean_gmail(v) if v.strip() else '')]] = None


class DriverEmailSignup(EmailSignup):
    phone: Phone
    car: text(80)
    plate: text(24)


class EmailCode(BaseModel):
    email: Gmail
    code: str = Field(pattern=r'^\d{6}$')


class PasswordInput(BaseModel):
    password: NewPassword


class ChangePassword(BaseModel):
    current: str = Field(min_length=1, max_length=128)
    password: NewPassword


class PricesInput(BaseModel):
    start_price: int = Field(ge=0, le=10_000_000)
    per_km: int = Field(ge=0, le=10_000_000)
    minimum: int = Field(ge=0, le=10_000_000)
    currency: text(8)


class BusFareInput(BaseModel):
    fare: Optional[int] = Field(ge=0, le=10_000_000)
    currency: text(8)


class Location(Point):
    heading: Optional[float] = Field(default=None, ge=0, le=360)
    speed: Optional[float] = Field(default=None, ge=0, le=100)  # metres per second


class DutyInput(BaseModel):
    on_duty: bool


class SendInput(BaseModel):
    driver_id: str = Field(min_length=1, max_length=36)


class TripInput(BaseModel):
    scheduled_at: Optional[datetime] = None
    payment: Literal['cash', 'wallet'] = 'cash'
    pickup: Place
    destination: Place
    route_preference: Literal['fastest', 'shortest'] = 'fastest'
    mini_app: bool = False
    category: Literal['standard', 'comfort', 'van'] = 'standard'


class QuoteInput(BaseModel):
    pickup: Point
    destination: Point
    route_preference: Literal['fastest', 'shortest'] = 'fastest'
    mini_app: bool = False
    category: Literal['standard', 'comfort', 'van'] = 'standard'


class SetupInput(BaseModel):
    airlink_username: str = Field(min_length=1, max_length=64)
    airlink_password: str = Field(min_length=1, max_length=256)
    name: text(80)
    username: Username
    password: NewPassword


class StaffLogin(BaseModel):
    username: str = Field(min_length=1, max_length=64)
    password: str = Field(min_length=1, max_length=128)


class StaffInput(BaseModel):
    name: text(80)
    username: Username
    password: NewPassword
    role: Literal['manager', 'viewer', 'bus_driver']
    bus_id: Optional[str] = Field(default=None, min_length=1, max_length=36)
    permissions: Optional[List[StaffPermission]] = None
    phone: str = Field(default='', max_length=30)
    require_phone_verification: bool = False


class StaffChange(BaseModel):
    name: Optional[text(80)] = None
    role: Optional[Literal['manager', 'viewer', 'bus_driver']] = None
    bus_id: Optional[str] = Field(default=None, min_length=1, max_length=36)
    permissions: Optional[List[StaffPermission]] = None
    status: Optional[Literal['active', 'stopped']] = None


class DriverAccess(BaseModel):
    permissions: List[DriverPermission]


class SettingsInput(BaseModel):
    """Each field left out keeps its saved value."""
    google_client_id: Optional[Annotated[str, Field(max_length=200), AfterValidator(clean_client_id)]] = None
    mail_from: Optional[Annotated[str, Field(max_length=254), AfterValidator(
        lambda v: clean_gmail(v) if v.strip() else '')]] = None
    mail_password: Optional[Annotated[str, Field(max_length=64), AfterValidator(clean_app_password)]] = None


class GoogleInput(BaseModel):
    credential: str = Field(min_length=20, max_length=4096)


class PhoneInput(BaseModel):
    phone: Phone


class RatingInput(BaseModel):
    stars: int = Field(ge=1, le=5)
    comment: Optional[Annotated[str, Field(max_length=300)]] = None


def staff_permissions(values):
    chosen = set(values)
    for permission, need in NEEDS.items():
        if permission in chosen:
            chosen.add(need)
    return [p for p in STAFF_PERMISSIONS if p in chosen]


# ---------- views ----------

def iso(value):
    return aware(value).isoformat() if value else None


def gps_fresh(driver):
    return driver.located_at is not None and (now() - aware(driver.located_at)).total_seconds() <= GPS_FRESH_SECONDS


def busy_driver_ids(db):
    return set(db.scalars(select(ZosOrder.driver_id).where(ZosOrder.status.in_(ON_TRIP), ZosOrder.driver_id.is_not(None))))


def car_status(driver, busy):
    if driver.id in busy:
        return 'on_trip'
    return 'free' if driver.on_duty and gps_fresh(driver) else 'stopped'


def ratings(db, driver_ids=None):
    """Average stars and count per driver."""
    query = (select(ZosOrder.driver_id, func.avg(ZosOrder.rating), func.count(ZosOrder.rating))
             .where(ZosOrder.rating.is_not(None), ZosOrder.driver_id.is_not(None)).group_by(ZosOrder.driver_id))
    if driver_ids is not None:
        query = query.where(ZosOrder.driver_id.in_(list(driver_ids)))
    return {row[0]: (round(float(row[1]), 1), int(row[2])) for row in db.execute(query)}


def driver_view(driver, busy=(), stars=None):
    from .vehicle_catalog import driver_vehicle
    rating, count = (stars or {}).get(driver.id, (None, 0))
    return {'id': driver.id, 'name': driver.name, 'driver_name': driver.name, 'phone': driver.phone,
            'email': driver.email, 'car': driver.car, 'plate': driver.plate, 'vehicle': driver_vehicle(driver),
            'account': driver.status, 'on_duty': driver.on_duty, 'must_change_password': driver.must_change_password,
            'lat': driver.lat, 'lng': driver.lng, 'heading': driver.heading,
            'permissions': list(driver.permissions or []),
            'rating': rating, 'ratings': count,
            'status': car_status(driver, busy), 'updated_at': iso(driver.located_at), 'created_at': iso(driver.created_at)}


def order_view(order, db=None, with_driver=True):
    from .vehicle_catalog import driver_vehicle
    data = {'id': order.id, 'status': order.status, 'customer_name': order.customer_name, 'customer_phone': order.customer_phone,
            'pickup': {'name': order.pickup_name, 'lat': order.pickup_lat, 'lng': order.pickup_lng},
            'destination': {'name': order.destination_name, 'lat': order.destination_lat, 'lng': order.destination_lng},
            'km': order.km, 'price': order.price, 'currency': order.currency, 'driver_id': order.driver_id,
            'road_route': order.road_route,
            'rating': order.rating, 'rating_comment': order.rating_comment,
            'created_at': iso(order.created_at), 'updated_at': iso(order.updated_at)}
    if with_driver and db is not None and order.driver_id:
        driver = db.get(ZosDriver, order.driver_id)
        if driver:
            from .models import KssDriverPhoto
            photo = db.get(KssDriverPhoto, driver.id)
            data['driver'] = {'id': driver.id, 'avatar': photo.avatar if photo else None, 'vehicle': driver_vehicle(driver), 'name': driver.name, 'phone': driver.phone, 'car': driver.car, 'plate': driver.plate,
                              'lat': driver.lat, 'lng': driver.lng, 'heading': driver.heading,
                              'updated_at': iso(driver.located_at)}
    return data


def kss_apps_given(db, staff):
    """True when the account may open KSS office → Apps."""
    return staff.role in ('owner', 'manager')


def office_view(db, staff):
    """The signed-in account, with whether it has KSS apps to edit."""
    return {**staff_view(staff), 'kss_apps': kss_apps_given(db, staff)}


def staff_view(staff):
    permissions = list(STAFF_PERMISSIONS) if staff.role == 'owner' else staff_permissions(staff.permissions or [])
    if staff.role == 'bus_driver':
        permissions = []
    return {'id': staff.id, 'username': staff.username, 'name': staff.name, 'role': staff.role,
            'bus_id': staff.bus_id, 'phone': staff.phone,
            'phone_verification_required': staff.phone_verification_required,
            'phone_verified': staff.phone_verified_at is not None,
            'needs_phone_verification': needs_manager_phone(staff),
            'permissions': permissions, 'status': staff.status, 'must_change_password': staff.must_change_password,
            'last_login_at': iso(staff.last_login_at), 'created_at': iso(staff.created_at)}


def customer_view(customer):
    return {'id': customer.id, 'name': customer.name, 'phone': customer.phone, 'email': customer.email,
            'needs_phone': not customer.phone}


def touch(order, status, driver_id=...):
    order.status = status
    if driver_id is not ...:
        order.driver_id = driver_id
    order.updated_at = now()


def free_drivers(db, busy=None):
    busy = busy_driver_ids(db) if busy is None else busy
    offered = set(db.scalars(select(ZosOrder.driver_id).where(ZosOrder.status == 'sent', ZosOrder.driver_id.is_not(None))))
    rows = db.scalars(select(ZosDriver).where(ZosDriver.status == 'active', ZosDriver.on_duty.is_(True)))
    return [d for d in rows if d.id not in busy and d.id not in offered and gps_fresh(d) and d.lat is not None]


def nearest_driver(order, drivers):
    candidates = [d for d in drivers if d.id not in (order.refused_by or [])]
    if not candidates:
        return None
    best = min(candidates, key=lambda d: distance_km(d.lat, d.lng, order.pickup_lat, order.pickup_lng))
    return {'id': best.id, 'name': best.name,
            'km': round(distance_km(best.lat, best.lng, order.pickup_lat, order.pickup_lng), 1)}


# ---------- sign-in ----------

def rate(request, action, key=None):
    from .api import limited
    limited('zos:' + action + ':' + str(request.client.host if request.client else '-'), 15)
    if key:
        limited('zos:account:' + digest(key), 10)


def open_session(db, kind, subject_id):
    token = secrets.token_urlsafe(32)
    db.add(ZosSession(digest=digest(token), kind=kind, subject_id=subject_id,
                      expires_at=now() + timedelta(days=SESSION_DAYS)))
    return token


def end_sessions(db, kind, subject_id, keep=None):
    for row in db.scalars(select(ZosSession).where(ZosSession.kind == kind, ZosSession.subject_id == subject_id)):
        if row.digest != keep:
            db.delete(row)


def session_subject(kind, credentials, db):
    if not credentials:
        raise HTTPException(401, 'Sign in required')
    row = db.get(ZosSession, digest(credentials.credentials))
    if not row or row.kind != kind or aware(row.expires_at) <= now():
        raise HTTPException(401, 'Session expired; sign in again')
    return row


def check_login(row, password, wrong='Wrong phone number or password'):
    if not row or not row.password_hash:
        verify_password(password, dummy_hash)  # Same time for unknown accounts.
        raise HTTPException(401, wrong)
    if not verify_password(password, row.password_hash):
        raise HTTPException(401, wrong)


class Office:
    """A signed-in office account and its session."""

    def __init__(self, staff, session):
        self.staff, self.session = staff, session

    def can(self, permission):
        return self.staff.role != 'bus_driver' and (
            self.staff.role == 'owner' or permission in staff_permissions(self.staff.permissions or []))


def needs_manager_phone(staff):
    return staff.role == 'manager' and staff.phone_verification_required and staff.phone_verified_at is None


def office_session(credentials: HTTPAuthorizationCredentials = Depends(bearer), db=Depends(get_db)):
    row = session_subject('staff', credentials, db)
    staff = db.get(ZosStaff, row.subject_id)
    if not staff or staff.status != 'active':
        raise HTTPException(401, 'This KSS account is stopped; ask the owner')
    return Office(staff, row)


def office(ctx=Depends(office_session)):
    if needs_manager_phone(ctx.staff):
        raise HTTPException(403, 'Verify your phone number to activate your manager account.')
    if ctx.staff.must_change_password:
        raise HTTPException(403, 'Change your password first')
    if ctx.staff.role == 'bus_driver':
        raise HTTPException(403, 'Bus drivers can only access their assigned bus')
    return ctx


def allow(*permissions):
    """The account needs at least one of these permissions."""
    def check(ctx=Depends(office)):
        if not any(ctx.can(p) for p in permissions):
            raise HTTPException(403, 'Your KSS account is not allowed to do this')
        return ctx
    return check


def owner_only(ctx=Depends(office)):
    if ctx.staff.role != 'owner':
        raise HTTPException(403, 'Only the KSS owner can do this')
    return ctx


def driver_session(credentials: HTTPAuthorizationCredentials = Depends(bearer), db=Depends(get_db)):
    row = session_subject('driver', credentials, db)
    driver = db.get(ZosDriver, row.subject_id)
    if not driver or driver.status != 'active':
        raise HTTPException(403, 'This driver account is not active')
    return driver


def zos_driver(driver=Depends(driver_session)):
    if driver.must_change_password:
        raise HTTPException(403, 'Change your password first')
    return driver


def zos_customer(credentials: HTTPAuthorizationCredentials = Depends(bearer), db=Depends(get_db)):
    row = session_subject('customer', credentials, db)
    customer = db.get(ZosCustomer, row.subject_id)
    if not customer:
        raise HTTPException(401, 'Session expired; sign in again')
    from .models import KssCustomerProfile
    profile = db.get(KssCustomerProfile, customer.id)
    if profile and profile.disabled:
        raise HTTPException(403, 'This customer account is inactive. Contact KSS support.')
    return customer


# ---------- office sign-in and accounts ----------

def has_owner(db):
    return db.scalar(select(ZosStaff.id).where(ZosStaff.role == 'owner')) is not None


@router.get('/setup')
def setup_state(db=Depends(get_db)):
    return {'needs_owner': not has_owner(db)}


@router.post('/setup', status_code=201)
def setup_owner(data: SetupInput, request: Request, db=Depends(get_db)):
    """Make the first KSS owner. Only the AirLink OS owner can, with their AirLink password."""
    rate(request, 'setup', data.airlink_username)
    if has_owner(db):
        raise HTTPException(409, 'The KSS owner is already made; sign in')
    user = db.scalar(select(User).where(User.username == data.airlink_username))
    if not user or user.role != 'owner' or not user.active:
        verify_password(data.airlink_password, dummy_hash)
        raise HTTPException(401, 'Only the AirLink OS owner can make the KSS owner')
    if not verify_password(data.airlink_password, user.password_hash):
        raise HTTPException(401, 'Only the AirLink OS owner can make the KSS owner')
    staff = ZosStaff(username=data.username, name=data.name, password_hash=hasher.hash(data.password),
                     role='owner', permissions=list(STAFF_PERMISSIONS), status='active', last_login_at=now())
    db.add(staff)
    db.flush()
    token = open_session(db, 'staff', staff.id)
    db.commit()
    return {'token': token, 'staff': office_view(db, staff)}


@router.post('/login')
def staff_login(data: StaffLogin, request: Request, db=Depends(get_db)):
    username = data.username.strip().lower()
    rate(request, 'staff-login', username)
    staff = db.scalar(select(ZosStaff).where(ZosStaff.username == username))
    check_login(staff, data.password, 'Wrong username or password')
    if staff.status != 'active':
        raise HTTPException(403, 'This KSS account is stopped; ask the owner')
    staff.last_login_at = now()
    token = open_session(db, 'staff', staff.id)
    db.commit()
    return {'token': token, 'staff': office_view(db, staff)}


@router.post('/logout')
def staff_logout(ctx=Depends(office_session), db=Depends(get_db)):
    db.delete(ctx.session)
    db.commit()
    return {'ok': True}


@router.get('/me')
def staff_me(ctx=Depends(office_session), db=Depends(get_db)):
    return office_view(db, ctx.staff)


@router.post('/password')
def staff_password(data: ChangePassword, request: Request, ctx=Depends(office_session), db=Depends(get_db)):
    rate(request, 'staff-password', ctx.staff.id)
    if not verify_password(data.current, ctx.staff.password_hash):
        raise HTTPException(401, 'The current password is wrong')
    ctx.staff.password_hash = hasher.hash(data.password)
    ctx.staff.must_change_password = False
    end_sessions(db, 'staff', ctx.staff.id, keep=ctx.session.digest)
    db.commit()
    return office_view(db, ctx.staff)


@router.get('/staff')
def staff_list(ctx=Depends(owner_only), db=Depends(get_db)):
    from .kss_whatsapp import ready
    rows = db.scalars(select(ZosStaff).order_by(ZosStaff.created_at))
    lines = {line.id: line for line in db.scalars(select(ZosBusLine))}
    buses = db.scalars(select(ZosBus).order_by(ZosBus.number))
    return {'staff': [staff_view(s) for s in rows], 'permissions': list(STAFF_PERMISSIONS), 'defaults': ROLE_DEFAULTS,
            'manager_phone_channels': [c for c in ('sms', 'whatsapp') if ready(db, c)],
            'buses': [bus_view(bus, lines) for bus in buses]}


@router.post('/staff', status_code=201)
def staff_create(data: StaffInput, ctx=Depends(owner_only), db=Depends(get_db)):
    from .kss_manager_phone import validate_phone
    phone = validate_phone(db, data.role, data.phone, data.require_phone_verification)
    if db.scalar(select(ZosStaff).where(ZosStaff.username == data.username)):
        raise HTTPException(409, 'This username is already used')
    permissions = ROLE_DEFAULTS[data.role] if data.permissions is None else data.permissions
    validate_staff_bus(db, data.role, data.bus_id, permissions)
    staff = ZosStaff(username=data.username, name=data.name, password_hash=hasher.hash(data.password), role=data.role,
                     bus_id=data.bus_id, permissions=staff_permissions(permissions), status='active', must_change_password=True,
                     phone=phone, phone_verification_required=data.require_phone_verification)
    db.add(staff)
    db.commit()
    return staff_view(staff)


class BusDriverInput(BaseModel):
    name: text(80)
    username: Username
    password: NewPassword
    bus_id: str = Field(min_length=1, max_length=36)


@router.get('/bus-drivers/buses')
def bus_driver_buses(ctx=Depends(allow('add_drivers')), db=Depends(get_db)):
    """The buses a new bus driver can be given, for the Drivers page."""
    lines = {line.id: line for line in db.scalars(select(ZosBusLine))}
    return {'buses': [bus_view(bus, lines) for bus in db.scalars(select(ZosBus).order_by(ZosBus.number))]}


@router.post('/bus-drivers', status_code=201)
def bus_driver_create(data: BusDriverInput, ctx=Depends(allow('add_drivers')), db=Depends(get_db)):
    """A bus driver account: it sees only its own bus and shares GPS from it."""
    if db.scalar(select(ZosStaff).where(ZosStaff.username == data.username)):
        raise HTTPException(409, 'This username is already used')
    validate_staff_bus(db, 'bus_driver', data.bus_id, [])
    staff = ZosStaff(username=data.username, name=data.name, password_hash=hasher.hash(data.password), role='bus_driver',
                     bus_id=data.bus_id, permissions=staff_permissions([]), status='active', must_change_password=True)
    db.add(staff)
    db.commit()
    return staff_view(staff)


def validate_staff_bus(db, role, bus_id, permissions):
    if role == 'bus_driver':
        if permissions:
            raise HTTPException(422, 'Bus drivers can only access their assigned bus')
        if not bus_id or not db.get(ZosBus, bus_id):
            raise HTTPException(422, 'Choose a bus for this driver')
    elif bus_id is not None:
        raise HTTPException(422, 'Only bus driver accounts can be assigned a bus')


def hide_staff_bus(db, staff):
    if staff.role == 'bus_driver' and staff.bus_id:
        bus = db.get(ZosBus, staff.bus_id)
        if bus:
            bus.located_at = None


def other_staff(db, staff_id):
    staff = db.get(ZosStaff, staff_id)
    if not staff:
        raise HTTPException(404, 'Account not found')
    if staff.role == 'owner':
        raise HTTPException(403, 'The owner account always has full access')
    return staff


@router.put('/staff/{staff_id}')
def staff_change(staff_id: str, data: StaffChange, ctx=Depends(owner_only), db=Depends(get_db)):
    staff = other_staff(db, staff_id)
    role = data.role or staff.role
    bus_id = data.bus_id if 'bus_id' in data.model_fields_set else staff.bus_id if role == 'bus_driver' else None
    permissions = data.permissions if data.permissions is not None else (
        ROLE_DEFAULTS[role] if role != staff.role and 'bus_driver' in (role, staff.role) else staff.permissions)
    if data.role is not None or 'bus_id' in data.model_fields_set:
        validate_staff_bus(db, role, bus_id, permissions)
    elif role == 'bus_driver' and permissions:
        raise HTTPException(422, 'Bus drivers can only access their assigned bus')
    if role != staff.role or bus_id != staff.bus_id:
        hide_staff_bus(db, staff)
        end_sessions(db, 'staff', staff.id)
    staff.role, staff.bus_id, staff.permissions = role, bus_id, staff_permissions(permissions or [])
    if data.name is not None:
        staff.name = data.name
    if data.status is not None:
        staff.status = data.status
        if data.status == 'stopped':
            hide_staff_bus(db, staff)
            end_sessions(db, 'staff', staff.id)
    db.commit()
    return staff_view(staff)


@router.post('/staff/{staff_id}/password')
def staff_reset(staff_id: str, data: PasswordInput, ctx=Depends(owner_only), db=Depends(get_db)):
    staff = other_staff(db, staff_id)
    staff.password_hash = hasher.hash(data.password)
    staff.must_change_password = True
    hide_staff_bus(db, staff)
    end_sessions(db, 'staff', staff.id)
    db.commit()
    return staff_view(staff)


def settings_view(db):
    """The app password is never sent back; only whether one is saved."""
    return {'google_client_id': setting(db, 'google_client_id') or '', 'mail_from': setting(db, 'mail_from') or '',
            'mail_password_saved': bool(setting(db, 'mail_password')), 'mail_ready': mail_ready(db)}


def save_setting(db, key, value):
    row = db.get(ZosSetting, key) or ZosSetting(key=key)
    row.value = value or None
    db.add(row)


@router.get('/settings')
def get_settings(ctx=Depends(owner_only), db=Depends(get_db)):
    return settings_view(db)


@router.put('/settings')
def save_settings(data: SettingsInput, ctx=Depends(owner_only), db=Depends(get_db)):
    if data.google_client_id is not None:
        save_setting(db, 'google_client_id', data.google_client_id)
    if data.mail_from is not None:
        if data.mail_from != (setting(db, 'mail_from') or ''):
            save_setting(db, 'mail_password', None)  # a new Gmail needs its own app password
        save_setting(db, 'mail_from', data.mail_from)
    if data.mail_password:
        save_setting(db, 'mail_password', cipher().encrypt(data.mail_password.encode()).decode())
    db.commit()
    return settings_view(db)


@router.post('/settings/mail-test')
def mail_test(ctx=Depends(owner_only), db=Depends(get_db)):
    """Sends a test email to the sending Gmail itself."""
    if not mail_ready(db):
        raise HTTPException(409, 'Save the Gmail address and its app password first')
    to = setting(db, 'mail_from')
    send_mail(db, to, 'KSS test email',
              'KSS can send activation codes from this Gmail.\n\n'
              'KSS دشێت کۆدێن چالاککرنێ ژ ڤی جیمەیلی بهنێریت.\n\n'
              'يستطيع KSS إرسال رموز التفعيل من هذا الجيميل.')
    return {'ok': True, 'sent_to': to}


# ---------- email ----------

CODE_MINUTES = 10
CODE_TRIES = 5
RESEND_SECONDS = 60


def mail_ready(db):
    return bool(setting(db, 'mail_from') and setting(db, 'mail_password'))


def send_mail(db, to, subject, body):
    """Sends one email through Gmail with the owner's app password."""
    sender, sealed = setting(db, 'mail_from'), setting(db, 'mail_password')
    if not (sender and sealed):
        raise HTTPException(503, 'Gmail codes are not set up yet')
    try:
        password = cipher().decrypt(sealed.encode()).decode()
    except Exception:
        raise HTTPException(503, 'Save the Gmail app password again')
    message = EmailMessage()
    message['From'] = f'KSS <{sender}>'
    message['To'] = to
    message['Subject'] = subject
    message.set_content(body)
    try:
        with smtplib.SMTP_SSL('smtp.gmail.com', 465, timeout=15, context=ssl.create_default_context()) as mail:
            mail.login(sender, password)
            mail.send_message(message)
    except smtplib.SMTPAuthenticationError:
        raise HTTPException(502, 'Gmail refused the sign-in; check the Gmail address and its app password')
    except (smtplib.SMTPException, OSError):
        raise HTTPException(502, 'The email could not be sent now; try again')


def code_mail(code):
    return (f'KSS code: {code}',
            f'Your KSS activation code is {code}. It works for {CODE_MINUTES} minutes.\n\n'
            f'کۆدێ چالاککرنا KSS یێ تە {code} یە. بۆ {CODE_MINUTES} خولەکان کار دکەت.\n\n'
            f'رمز تفعيل KSS هو {code}. يعمل لمدة {CODE_MINUTES} دقائق.\n\n'
            'If you did not ask for it, you can ignore this email.')


# ---------- office pages ----------

@router.get('/cars')
def cars(ctx=Depends(allow('map', 'send')), db=Depends(get_db)):
    busy = busy_driver_ids(db)
    rows = list(db.scalars(select(ZosDriver).where(ZosDriver.status == 'active', ZosDriver.lat.is_not(None)).order_by(ZosDriver.name)))
    stars = ratings(db, [d.id for d in rows])
    lines = db.scalars(select(ZosBusLine).order_by(ZosBusLine.name)).all()
    return {'cars': [driver_view(d, busy, stars) for d in rows],
            'bus_lines': [bus_line_view(line) for line in lines], 'observed_at': iso(now())}


@router.get('/drivers')
def drivers(ctx=Depends(allow('drivers')), db=Depends(get_db)):
    busy = busy_driver_ids(db)
    rows = list(db.scalars(select(ZosDriver).order_by(ZosDriver.created_at.desc())))
    stars = ratings(db, [d.id for d in rows])
    return {'drivers': [driver_view(d, busy, stars) for d in rows]}


@router.post('/drivers', status_code=201)
def create_driver(data: OfficeDriver, ctx=Depends(allow('add_drivers')), db=Depends(get_db)):
    driver_taken(db, data.phone, data.email or None)
    driver = ZosDriver(name=data.name, phone=data.phone, email=data.email or None, car=data.car, plate=data.plate,
                       status='active',
                       password_hash=hasher.hash(data.password), must_change_password=True,
                       permissions=list(DRIVER_PERMISSIONS))
    db.add(driver)
    db.commit()
    return driver_view(driver)


def release_offers(db, driver):
    for order in db.scalars(select(ZosOrder).where(ZosOrder.driver_id == driver.id, ZosOrder.status == 'sent')):
        touch(order, 'new', None)


def office_driver(db, ctx, driver_id):
    driver = db.get(ZosDriver, driver_id)
    if not driver:
        raise HTTPException(404, 'Driver not found')
    return driver


@router.post('/drivers/{driver_id}/{action}')
def driver_action(driver_id: str, action: Literal['accept', 'refuse', 'stop', 'start'],
                  ctx=Depends(allow('add_drivers')), db=Depends(get_db)):
    driver = office_driver(db, ctx, driver_id)
    allowed = {'accept': ('pending', 'refused'), 'refuse': ('pending',), 'stop': ('active',), 'start': ('stopped',)}
    if driver.status not in allowed[action]:
        raise HTTPException(409, 'This driver account cannot do that now')
    if action in ('refuse', 'stop') and driver.id in busy_driver_ids(db):
        raise HTTPException(409, 'This driver is on a trip; stop the account after the trip')
    driver.status = {'accept': 'active', 'refuse': 'refused', 'stop': 'stopped', 'start': 'active'}[action]
    if driver.status != 'active':
        driver.on_duty = False
        release_offers(db, driver)
        end_sessions(db, 'driver', driver.id)
    db.commit()
    return driver_view(driver, busy_driver_ids(db), ratings(db, [driver.id]))


@router.put('/drivers/{driver_id}/access')
def driver_access(driver_id: str, data: DriverAccess, ctx=Depends(allow('driver_access')), db=Depends(get_db)):
    driver = office_driver(db, ctx, driver_id)
    driver.permissions = [p for p in DRIVER_PERMISSIONS if p in set(data.permissions)]
    db.commit()
    return driver_view(driver, busy_driver_ids(db), ratings(db, [driver.id]))


@router.get('/prices')
def get_prices(ctx=Depends(allow('prices')), db=Depends(get_db)):
    return price_settings(db)


@router.put('/prices')
def save_prices(data: PricesInput, ctx=Depends(allow('edit_prices')), db=Depends(get_db)):
    row = db.get(ZosPrice, 1) or ZosPrice(id=1)
    row.start_price, row.per_km, row.minimum, row.currency = data.start_price, data.per_km, data.minimum, data.currency
    row.updated_at = now()
    db.add(row)
    db.commit()
    return price_settings(db)


@router.get('/quote')
def manager_quote(km: float = Query(ge=0, le=500), ctx=Depends(allow('prices')), db=Depends(get_db)):
    prices = price_settings(db)
    km = round(km, 1)
    return {'km': km, 'price': trip_price(km, prices), 'currency': prices['currency']}


def bus_fare_view(line):
    return {'id': line.id, 'name': line.name, 'status': line.status,
            'fare': line.fare, 'currency': line.fare_currency}


@router.get('/bus-prices')
def bus_prices(ctx=Depends(allow('prices')), db=Depends(get_db)):
    return {'lines': [bus_fare_view(line) for line in db.scalars(select(ZosBusLine).order_by(ZosBusLine.name))]}


@router.put('/bus-prices/{line_id}')
def save_bus_price(line_id: int, data: BusFareInput, ctx=Depends(allow('edit_prices')), db=Depends(get_db)):
    line = db.get(ZosBusLine, line_id)
    if not line:
        raise HTTPException(404, 'Bus line not found')
    line.fare, line.fare_currency = data.fare, data.currency
    line.updated_at = now()
    db.commit()
    return bus_fare_view(line)


@router.get('/orders')
def orders(ctx=Depends(allow('orders')), db=Depends(get_db)):
    open_rows = list(db.scalars(select(ZosOrder).where(ZosOrder.status.in_(OPEN)).order_by(ZosOrder.created_at.desc()).limit(200)))
    closed = list(db.scalars(select(ZosOrder).where(ZosOrder.status.not_in(OPEN)).order_by(ZosOrder.updated_at.desc()).limit(50)))
    free = free_drivers(db)
    result = []
    for order in open_rows + closed:
        data = order_view(order, db)
        if order.status == 'new':
            data['suggested_driver'] = nearest_driver(order, free)
        result.append(data)
    return {'orders': result}


def office_order(db, ctx, order_id):
    order = db.get(ZosOrder, order_id)
    if not order:
        raise HTTPException(404, 'Order not found')
    return order


@router.post('/orders/{order_id}/send')
def send_car(order_id: int, data: SendInput, ctx=Depends(allow('send')), db=Depends(get_db)):
    order = office_order(db, ctx, order_id)
    if order.status not in ('new', 'sent'):
        raise HTTPException(409, 'A driver already took this order')
    driver = db.get(ZosDriver, data.driver_id)
    if not driver or driver.status != 'active':
        raise HTTPException(404, 'Driver not found')
    # Use the same driver lock as automatic dispatch to prevent double assignment.
    db.execute(update(ZosDriver).where(ZosDriver.id == driver.id).values(on_duty=ZosDriver.on_duty))
    db.refresh(order)
    if order.status not in ('new', 'sent'):
        raise HTTPException(409, 'A driver already took this order')
    if driver.id not in {d.id for d in free_drivers(db)} and driver.id != order.driver_id:
        raise HTTPException(409, 'This car is not free now')
    changed = db.execute(update(ZosOrder).where(ZosOrder.id == order.id,
        ZosOrder.status == order.status, ZosOrder.updated_at == order.updated_at).values(
        status='sent', driver_id=driver.id, updated_at=now()).execution_options(synchronize_session=False)).rowcount
    if changed != 1:
        raise HTTPException(409, 'This order changed. Please reload.')
    db.commit()
    db.refresh(order)
    return order_view(order, db)


@router.post('/orders/{order_id}/cancel')
def manager_cancel(order_id: int, ctx=Depends(allow('send')), db=Depends(get_db)):
    order = office_order(db, ctx, order_id)
    if order.status not in OPEN:
        raise HTTPException(409, 'This order is already closed')
    touch(order, 'cancelled')
    db.commit()
    return order_view(order, db)


# ---------- driver phone page ----------

@router.get('/driver/config')
def driver_config(db=Depends(get_db)):
    """Public: whether drivers can ask for an account with Gmail."""
    return {'email_signup': mail_ready(db)}


@router.post('/driver/signup', status_code=201)
def driver_signup(data: DriverSignup, request: Request, db=Depends(get_db)):
    rate(request, 'signup', data.phone)
    if db.scalar(select(ZosDriver).where(ZosDriver.phone == data.phone)):
        raise HTTPException(409, 'A driver with this phone number already exists')
    db.add(ZosDriver(name=data.name, phone=data.phone, car=data.car, plate=data.plate, status='pending',
                     password_hash=hasher.hash(data.password), permissions=list(DRIVER_PERMISSIONS)))
    db.commit()
    return {'status': 'pending', 'detail': 'The manager must accept your account before you get orders.'}


def driver_taken(db, phone=None, email=None):
    if phone and db.scalar(select(ZosDriver).where(ZosDriver.phone == phone)):
        raise HTTPException(409, 'A driver with this phone number already exists')
    if email and db.scalar(select(ZosDriver).where(ZosDriver.email == email)):
        raise HTTPException(409, 'A driver with this Gmail already exists; sign in')


@router.post('/driver/email/start', status_code=202)
def driver_email_start(data: DriverEmailSignup, request: Request, db=Depends(get_db)):
    """A driver asks for an account with Gmail: first a code to that Gmail."""
    rate(request, 'email', data.email)
    driver_taken(db, data.phone, data.email)
    return send_code(db, 'driver', data, {'phone': data.phone, 'car': data.car, 'plate': data.plate})


@router.post('/driver/email/confirm', status_code=201)
def driver_email_confirm(data: EmailCode, request: Request, db=Depends(get_db)):
    """The right code sends the request to the office, like a phone sign-up."""
    rate(request, 'confirm', data.email)
    row = check_code(db, 'driver', data)
    extra = row.extra or {}
    driver_taken(db, extra.get('phone'), row.email)
    db.add(ZosDriver(name=row.name, email=row.email, phone=extra.get('phone'), car=extra.get('car'),
                     plate=extra.get('plate'), status='pending', password_hash=row.password_hash,
                     permissions=list(DRIVER_PERMISSIONS)))
    db.delete(row)
    db.commit()
    return {'status': 'pending', 'detail': 'The manager must accept your account before you get orders.'}


@router.post('/driver/login')
def driver_login(data: LoginInput, request: Request, db=Depends(get_db)):
    rate(request, 'login', data.phone or data.email)
    where = ZosDriver.phone == data.phone if data.phone else ZosDriver.email == data.email
    driver = db.scalar(select(ZosDriver).where(where))
    check_login(driver, data.password)
    if driver.status == 'pending':
        raise HTTPException(403, 'The manager has not accepted your account yet')
    if driver.status != 'active':
        raise HTTPException(403, 'This driver account is stopped; call the manager')
    token = open_session(db, 'driver', driver.id)
    db.commit()
    return {'token': token, 'driver': driver_view(driver, busy_driver_ids(db), ratings(db, [driver.id]))}


@router.post('/driver/password')
def driver_password(data: PasswordInput, driver=Depends(driver_session), db=Depends(get_db)):
    driver.password_hash = hasher.hash(data.password)
    driver.must_change_password = False
    db.commit()
    return {'ok': True}


@router.post('/driver/logout')
def driver_logout(credentials: HTTPAuthorizationCredentials = Depends(bearer), db=Depends(get_db)):
    row = session_subject('driver', credentials, db)
    db.delete(row)
    db.commit()
    return {'ok': True}


@router.get('/driver/me')
def driver_me(driver=Depends(driver_session), db=Depends(get_db)):
    return driver_view(driver, busy_driver_ids(db), ratings(db, [driver.id]))


@router.post('/driver/location')
def driver_location(data: Location, driver=Depends(zos_driver), db=Depends(get_db)):
    data.in_area()
    driver.lat, driver.lng, driver.heading, driver.speed = data.lat, data.lng, data.heading, data.speed
    driver.located_at = now()
    db.commit()
    return {'ok': True}


@router.post('/driver/location/stop')
def driver_location_stop(driver=Depends(zos_driver), db=Depends(get_db)):
    """The driver turned GPS off: hide the car from the map and from new orders."""
    if driver.id in busy_driver_ids(db):
        raise HTTPException(409, 'Finish the trip first')
    driver.located_at = None
    release_offers(db, driver)
    db.commit()
    return {'ok': True}


@router.post('/driver/duty')
def driver_duty(data: DutyInput, driver=Depends(zos_driver), db=Depends(get_db)):
    if not data.on_duty and driver.id in busy_driver_ids(db):
        raise HTTPException(409, 'Finish the trip first')
    driver.on_duty = data.on_duty
    if not data.on_duty:
        release_offers(db, driver)
    db.commit()
    return driver_view(driver, busy_driver_ids(db), ratings(db, [driver.id]))


def driver_order_row(db, driver):
    return db.scalar(select(ZosOrder).where(ZosOrder.driver_id == driver.id, ZosOrder.status.in_(('sent',) + ON_TRIP))
                     .order_by(ZosOrder.updated_at.desc()))


def driver_order_data(order, driver):
    from sqlalchemy.orm import object_session
    from .kss_taxi import view
    data = order_view(order, with_driver=False)
    db = object_session(order)
    if db is not None: data['mini_app'] = view(db, order)
    if 'customer_phone' not in (driver.permissions or []):
        data['customer_phone'] = None
    if driver.lat is not None:
        data['km_to_pickup'] = round(distance_km(driver.lat, driver.lng, order.pickup_lat, order.pickup_lng), 1)
    return data


@router.get('/driver/order')
def driver_order(driver=Depends(zos_driver), db=Depends(get_db)):
    order = driver_order_row(db, driver)
    return {'order': driver_order_data(order, driver) if order else None}


@router.post('/driver/orders/{order_id}/{action}')
def driver_order_action(order_id: int, action: Literal['accept', 'refuse', 'pickup', 'done'],
                        driver=Depends(zos_driver), db=Depends(get_db)):
    order = db.get(ZosOrder, order_id)
    if not order or order.driver_id != driver.id:
        raise HTTPException(404, 'Order not found')
    if action == 'refuse' and 'refuse' not in (driver.permissions or []):
        raise HTTPException(403, 'The manager does not let you refuse orders')
    step = {'accept': ('sent', 'accepted'), 'refuse': ('sent', 'new'),
            'pickup': ('accepted', 'picked_up'), 'done': ('picked_up', 'done')}[action]
    if order.status != step[0]:
        raise HTTPException(409, 'This order has changed; refresh it')
    if action == 'refuse':
        order.refused_by = list(order.refused_by or []) + [driver.id]
        touch(order, 'new', None)
    else:
        touch(order, step[1])
    db.commit()
    return driver_order_data(order, driver)


# ---------- customer phone page ----------

@router.get('/customer/config')
def customer_config(db=Depends(get_db)):
    """Public: what the sign-in page offers."""
    from .kss_whatsapp import ready
    return {'google_client_id': setting(db, 'google_client_id'), 'email_signup': mail_ready(db),
            'whatsapp_signup': ready(db, 'whatsapp'), 'sms_signup': ready(db, 'sms')}


def signed_in(db, customer):
    from .models import KssCustomerProfile
    profile = db.get(KssCustomerProfile, customer.id)
    if profile and profile.disabled:
        raise HTTPException(403, 'This customer account is inactive. Contact KSS support.')
    token = open_session(db, 'customer', customer.id)
    db.commit()
    return {'token': token, 'customer': customer_view(customer)}


@router.post('/customer/signup', status_code=201)
def customer_signup(data: CustomerSignup, request: Request, db=Depends(get_db)):
    from .kss_whatsapp import config as whatsapp_config, taken
    cfg = whatsapp_config(db)
    if cfg['enabled'] or cfg['sms_enabled']:
        raise HTTPException(409, 'Verify your phone number before creating an account.')
    rate(request, 'signup', data.phone)
    if taken(db, data.phone):
        raise HTTPException(409, 'This phone number already has an account; sign in')
    customer = ZosCustomer(name=data.name, phone=data.phone, password_hash=hasher.hash(data.password))
    db.add(customer)
    db.flush()
    return signed_in(db, customer)


@router.post('/customer/login')
def customer_login(data: LoginInput, request: Request, db=Depends(get_db)):
    rate(request, 'login', data.phone or data.email)
    where = ZosCustomer.phone == data.phone if data.phone else ZosCustomer.email == data.email
    customer = db.scalar(select(ZosCustomer).where(where))
    if not customer and data.phone:
        from .kss_whatsapp import aliases
        matches = list(db.scalars(select(ZosCustomer).where(ZosCustomer.phone.in_(aliases(data.phone)))))
        customer = matches[0] if len(matches) == 1 else None
    check_login(customer, data.password)
    return signed_in(db, customer)


def gmail_taken(db, email):
    if db.scalar(select(ZosCustomer).where(ZosCustomer.email == email)):
        raise HTTPException(409, 'This Gmail already has an account; sign in')


def send_code(db, kind, data, extra=None):
    """Step 1 of a Gmail sign-up: send a 6-digit code to the Gmail."""
    if not mail_ready(db):
        raise HTTPException(503, 'Gmail codes are not set up yet')
    row = db.get(ZosEmailCode, (kind, data.email))
    if row and aware(row.sent_at) > now() - timedelta(seconds=RESEND_SECONDS):
        raise HTTPException(429, 'Wait a minute before asking for a new code')
    code = f'{secrets.randbelow(1_000_000):06d}'
    row = row or ZosEmailCode(kind=kind, email=data.email)
    row.name, row.password_hash, row.extra = data.name, hasher.hash(data.password), extra
    row.code_digest, row.tries = digest(f'{kind}:{data.email}:{code}'), 0
    row.sent_at, row.expires_at = now(), now() + timedelta(minutes=CODE_MINUTES)
    send_mail(db, data.email, *code_mail(code))
    db.add(row)
    db.commit()
    return {'email': data.email, 'minutes': CODE_MINUTES, 'resend_seconds': RESEND_SECONDS}


def check_code(db, kind, data):
    """Step 2: returns the waiting sign-up when the code is right. The caller removes it."""
    row = db.get(ZosEmailCode, (kind, data.email))
    if not row or aware(row.expires_at) < now():
        raise HTTPException(410, 'This code is too old; ask for a new code')
    if row.tries >= CODE_TRIES:
        db.delete(row)
        db.commit()
        raise HTTPException(410, 'Too many wrong codes; ask for a new code')
    if not secrets.compare_digest(row.code_digest, digest(f'{kind}:{data.email}:{data.code}')):
        row.tries += 1
        db.commit()
        raise HTTPException(400, 'Wrong code; check the email and try again')
    return row


@router.post('/customer/email/start', status_code=202)
def customer_email_start(data: EmailSignup, request: Request, db=Depends(get_db)):
    rate(request, 'email', data.email)
    gmail_taken(db, data.email)
    return send_code(db, 'customer', data)


@router.post('/customer/email/confirm', status_code=201)
def customer_email_confirm(data: EmailCode, request: Request, db=Depends(get_db)):
    """The right code makes the account and signs in."""
    rate(request, 'confirm', data.email)
    row = check_code(db, 'customer', data)
    gmail_taken(db, data.email)
    customer = ZosCustomer(name=row.name, email=row.email, password_hash=row.password_hash)
    db.delete(row)
    db.add(customer)
    db.flush()
    return signed_in(db, customer)


_google_keys = None


def google_identity(credential, client_id):
    """Check a Google sign-in token: signed by Google, for this app, email confirmed."""
    global _google_keys
    if _google_keys is None:
        _google_keys = jwt.PyJWKClient(GOOGLE_CERTS, cache_keys=True, lifespan=3600, timeout=10)
    try:
        key = _google_keys.get_signing_key_from_jwt(credential)
    except jwt.PyJWKClientConnectionError:
        raise HTTPException(503, 'Google sign-in cannot be checked now; try again')
    except jwt.PyJWTError:
        raise HTTPException(401, 'Google sign-in failed; try again')
    try:
        claims = jwt.decode(credential, key.key, algorithms=['RS256'], audience=client_id,
                            options={'require': ['iss', 'sub', 'aud', 'exp', 'iat']}, leeway=30)
    except jwt.PyJWTError:
        raise HTTPException(401, 'Google sign-in failed; try again')
    if claims.get('iss') not in GOOGLE_ISSUERS:
        raise HTTPException(401, 'Google sign-in failed; try again')
    if claims.get('email_verified') is not True:
        raise HTTPException(401, 'Your Gmail address is not confirmed by Google')
    return claims


@router.post('/customer/google')
def customer_google(data: GoogleInput, request: Request, db=Depends(get_db)):
    rate(request, 'google')
    client_id = setting(db, 'google_client_id')
    if not client_id:
        raise HTTPException(503, 'Gmail sign-in is not set up yet')
    claims = google_identity(data.credential, client_id)
    customer = db.scalar(select(ZosCustomer).where(ZosCustomer.google_sub == str(claims['sub'])))
    email = str(claims.get('email') or '').strip().lower()[:254]
    if not customer and email:
        # Google confirmed this Gmail, so it opens the account made with it.
        customer = db.scalar(select(ZosCustomer).where(ZosCustomer.email == email))
        if customer and not customer.google_sub:
            customer.google_sub = str(claims['sub'])
    if not customer:
        name = ' '.join(str(claims.get('name') or email.split('@')[0] or 'Customer').split())[:80] or 'Customer'
        customer = ZosCustomer(name=name, email=email or None, google_sub=str(claims['sub']))
        db.add(customer)
        db.flush()
    return signed_in(db, customer)


@router.post('/customer/logout')
def customer_logout(credentials: HTTPAuthorizationCredentials = Depends(bearer), db=Depends(get_db)):
    row = session_subject('customer', credentials, db)
    db.delete(row)
    db.commit()
    return {'ok': True}


@router.get('/customer/me')
def customer_me(customer=Depends(zos_customer)):
    return customer_view(customer)


@router.post('/customer/phone')
def customer_phone(data: PhoneInput, customer=Depends(zos_customer), db=Depends(get_db)):
    other = db.scalar(select(ZosCustomer).where(ZosCustomer.phone == data.phone))
    if other and other.id != customer.id:
        raise HTTPException(409, 'This phone number already has an account')
    customer.phone = data.phone
    db.commit()
    return customer_view(customer)


@router.post('/customer/quote')
def customer_quote(data: QuoteInput, customer=Depends(zos_customer), db=Depends(get_db)):
    a, b = data.pickup.in_area(), data.destination.in_area()
    from .kss_taxi import prices as mini_prices
    if data.mini_app:
        from .kss_services import access
        access(db, 'zos', customer)
    options = customer_route_quotes(mini_prices(db, data.category) if data.mini_app else price_settings(db), a, b)
    return {**options[data.route_preference], 'route_options': list(options.values())}


def customer_order_row(db, customer):
    return db.scalar(select(ZosOrder).where(ZosOrder.customer_id == customer.id, ZosOrder.status.in_(OPEN))
                     .order_by(ZosOrder.created_at.desc()))


@router.post('/customer/orders', status_code=201)
def customer_order(data: TripInput, customer=Depends(zos_customer), db=Depends(get_db)):
    from .kss_apps import check_service_open
    check_service_open(db, 'zos')
    a, b = data.pickup.in_area(), data.destination.in_area()
    if not customer.phone:
        raise HTTPException(409, 'Add your phone number first, so the driver can call you')
    if customer_order_row(db, customer):
        raise HTTPException(409, 'You already have an open order')
    from .kss_taxi import prices as mini_prices
    if data.mini_app:
        from .kss_services import access
        access(db, 'zos', customer)
    if data.scheduled_at and (data.scheduled_at.tzinfo is None or not now()+timedelta(minutes=10) <= data.scheduled_at <= now()+timedelta(days=30)):
        raise HTTPException(422, 'Schedule rides between 10 minutes and 30 days from now.')
    price = customer_route_quotes(mini_prices(db, data.category) if data.mini_app else price_settings(db), a, b)[data.route_preference]
    order = ZosOrder(customer_id=customer.id, customer_name=customer.name, customer_phone=customer.phone,
                     pickup_name=a.name, pickup_lat=a.lat, pickup_lng=a.lng,
                     destination_name=b.name, destination_lat=b.lat, destination_lng=b.lng,
                     km=price['km'], price=price['price'], currency=price['currency'], road_route=price['route'],
                     status='new', refused_by=[])
    db.add(order)
    if data.mini_app:
        from .models import KssTaxiTrip
        from .kss_taxi import match
        db.flush()
        trip = KssTaxiTrip(order_id=order.id, category=data.category, scheduled_at=data.scheduled_at, payment=data.payment, automatic=True)
        db.add(trip); db.flush()
        match(db, order, trip)
    db.commit()
    return customer_order_data(order, db)


def customer_order_data(order, db):
    data = order_view(order, db, with_driver=order.status in ON_TRIP + ('done',))
    data.pop('driver_id', None)
    from .kss_taxi import view
    data['mini_app'] = view(db, order)
    return data


@router.get('/customer/order')
def customer_current(customer=Depends(zos_customer), db=Depends(get_db)):
    """The open order, and the last finished trip still waiting for stars."""
    order = customer_order_row(db, customer)
    unrated = db.scalar(select(ZosOrder).where(ZosOrder.customer_id == customer.id, ZosOrder.status == 'done',
                                               ZosOrder.rating.is_(None), ZosOrder.driver_id.is_not(None),
                                               ZosOrder.updated_at >= now() - timedelta(days=2))
                        .order_by(ZosOrder.updated_at.desc()))
    return {'order': customer_order_data(order, db) if order else None,
            'to_rate': customer_order_data(unrated, db) if unrated else None}


@router.post('/customer/orders/{order_id}/cancel')
def customer_cancel(order_id: int, customer=Depends(zos_customer), db=Depends(get_db)):
    order = db.get(ZosOrder, order_id)
    if not order or order.customer_id != customer.id:
        raise HTTPException(404, 'Order not found')
    if order.status not in ('new', 'sent', 'accepted'):
        raise HTTPException(409, 'This trip has started and cannot be cancelled')
    touch(order, 'cancelled')
    db.commit()
    return customer_order_data(order, db)


@router.post('/customer/orders/{order_id}/rate')
def customer_rate(order_id: int, data: RatingInput, customer=Depends(zos_customer), db=Depends(get_db)):
    order = db.get(ZosOrder, order_id)
    if not order or order.customer_id != customer.id:
        raise HTTPException(404, 'Order not found')
    if order.status != 'done' or not order.driver_id:
        raise HTTPException(409, 'You can give stars after the trip is done')
    if order.rating is not None:
        raise HTTPException(409, 'You already gave stars for this trip')
    order.rating = data.stars
    order.rating_comment = ' '.join((data.comment or '').split())[:300] or None
    order.rated_at = now()
    db.commit()
    return customer_order_data(order, db)


# ---------- bus lines ----------

class Station(Place):
    pass


class BusLineInput(BaseModel):
    name: text(80)
    stations: List[Station] = Field(min_length=2, max_length=60)
    return_stations: Optional[List[Station]] = Field(default=None, min_length=2, max_length=60)
    status: Literal['active', 'stopped'] = 'active'


class BusInput(BaseModel):
    number: text(24)
    plate: text(24)
    line_id: Optional[int] = None
    driver_name: Optional[Annotated[str, Field(max_length=80)]] = None
    driver_phone: Optional[Annotated[str, Field(max_length=30)]] = None
    status: Literal['active', 'stopped'] = 'active'


def path_km(stations):
    return round(sum(distance_km(a['lat'], a['lng'], b['lat'], b['lng']) for a, b in zip(stations, stations[1:])), 1)


# The road service that finds the road path between stations. The free OSRM
# service by default; set ZOS_ROAD_SERVICE to use your own OSRM server.
ROAD_SERVICE = os.environ.get('ZOS_ROAD_SERVICE', 'https://router.project-osrm.org').rstrip('/')


def customer_road_routes(a, b):
    # Reuse a recent preview when the customer books or changes route preference.
    # Failures raise, so a temporary outage is never cached.
    return _customer_road_routes(round(a.lat, 6), round(a.lng, 6), round(b.lat, 6), round(b.lng, 6),
                                 ROAD_SERVICE, int(time.monotonic() // 120))


@lru_cache(maxsize=128)
def _customer_road_routes(a_lat, a_lng, b_lat, b_lng, service, cache_window):
    url = f'{service}/route/v1/driving/{a_lng:.6f},{a_lat:.6f};{b_lng:.6f},{b_lat:.6f}'
    params = {'overview': 'full', 'geometries': 'geojson', 'alternatives': 'true', 'radiuses': '500;500'}
    routes = []
    try:
        try:
            response = httpx.get(url, timeout=12, params=params, headers={'User-Agent': 'KSS customer trips'})
            data = response.json() if response.status_code == 200 else {}
        except httpx.ConnectError as error:
            if 'SSL' not in str(error):
                raise
            data = road_answer_by_curl(str(httpx.URL(url, params=params)))
        if not isinstance(data, dict):
            data = {}
        for route in data.get('routes', []) if data.get('code') == 'Ok' else []:
            try:
                distance, duration = float(route['distance']), float(route['duration'])
                coordinates = route['geometry']['coordinates']
                if not (math.isfinite(distance) and math.isfinite(duration) and distance >= 0 and duration >= 0
                        and 2 <= len(coordinates) <= 20000):
                    continue
                path = [[round(float(lat), 6), round(float(lng), 6)] for lng, lat in coordinates]
                if not all(math.isfinite(lat) and math.isfinite(lng) and -90 <= lat <= 90 and -180 <= lng <= 180
                           for lat, lng in path):
                    continue
                routes.append({'path': path, 'distance_m': distance, 'duration_s': duration})
            except (KeyError, ValueError, TypeError, OverflowError):
                continue
    except (httpx.HTTPError, ValueError, KeyError, TypeError, OSError, subprocess.SubprocessError):
        pass
    if not routes:
        raise HTTPException(502, 'No road route is available. Choose points near a road or try again.')
    return routes


def customer_route_quotes(prices, a, b):
    routes = customer_road_routes(a, b)
    chosen = {'fastest': min(routes, key=lambda route: (route['duration_s'], route['distance_m'])),
              'shortest': min(routes, key=lambda route: (route['distance_m'], route['duration_s']))}
    return {preference: {'km': round(route['distance_m'] / 1000, 1),
                         'price': trip_price(round(route['distance_m'] / 1000, 1), prices),
                         'currency': prices['currency'], 'route': {**route, 'preference': preference}}
            for preference, route in chosen.items()}


def road_path(stations):
    """The driving path through the stations in order, as [[lat, lng], ...], or None."""
    spots = ';'.join(f"{s['lng']:.6f},{s['lat']:.6f}" for s in stations)
    url = f'{ROAD_SERVICE}/route/v1/driving/{spots}'
    params = {'overview': 'full', 'geometries': 'geojson', 'continue_straight': 'true'}
    try:
        try:
            r = httpx.get(url, timeout=12, params=params, headers={'User-Agent': 'KSS bus lines'})
            data = r.json() if r.status_code == 200 else {}
        except httpx.ConnectError as error:
            if 'SSL' not in str(error):
                raise
            data = road_answer_by_curl(str(httpx.URL(url, params=params)))
        coordinates = data['routes'][0]['geometry']['coordinates'] if data.get('code') == 'Ok' else None
    except (httpx.HTTPError, ValueError, KeyError, IndexError, TypeError, OSError, subprocess.SubprocessError):
        return None
    if not coordinates or len(coordinates) < 2:
        return None
    return [[round(float(lat), 6), round(float(lng), 6)] for lng, lat in coordinates[:20000]]


def road_answer_by_curl(url):
    """For a Python whose old TLS library the road service refuses (macOS's own Python)."""
    done = subprocess.run(['curl', '-sf', '-m', '12', '-A', 'KSS bus lines', url],
                          capture_output=True, timeout=15, check=True)
    return json.loads(done.stdout)


def find_roads(line):
    """Asks for both ways: one-way streets can make the way back different."""
    stations = list(line.stations or [])
    line.road_going = road_path(stations) if len(stations) >= 2 else None
    returning = line.return_stations if line.return_stations is not None else list(reversed(stations))
    line.road_back = road_path(returning) if line.road_going else None
    if not line.road_back:
        line.road_going = None
    return line.road_going is not None


def road_km(path):
    return round(sum(distance_km(a[0], a[1], b[0], b[1]) for a, b in zip(path, path[1:])), 1)


def bus_line_view(line, buses=()):
    stations = list(line.stations or [])
    returning = line.return_stations if line.return_stations is not None else list(reversed(stations))
    going, back = line.road_going, line.road_back
    return {'id': line.id, 'name': line.name, 'status': line.status, 'stations': stations,
            'fare': line.fare, 'fare_currency': line.fare_currency,
            'going': stations, 'coming_back': returning, 'return_stations': returning,
            'km': road_km(going) if going else path_km(stations),
            'road_going': going, 'road_back': back, 'roads': bool(going and back),
            'buses': sum(1 for b in buses if b.line_id == line.id), 'updated_at': iso(line.updated_at)}


def bus_spot(bus):
    """Where a working bus is now, or None when its GPS is off or old."""
    if bus.status != 'active' or bus.lat is None or bus.located_at is None:
        return None
    if (now() - aware(bus.located_at)).total_seconds() > GPS_FRESH_SECONDS:
        return None
    return {'lat': bus.lat, 'lng': bus.lng, 'heading': bus.heading, 'direction': bus.direction or 'going',
            'located_at': iso(bus.located_at)}


def bus_view(bus, lines=None):
    line = (lines or {}).get(bus.line_id)
    return {'id': bus.id, 'number': bus.number, 'plate': bus.plate, 'driver_name': bus.driver_name,
            'driver_phone': bus.driver_phone, 'line_id': bus.line_id, 'line_name': line.name if line else None,
            'status': bus.status, 'gps_link': bus.gps_digest is not None, 'live': bus_spot(bus)}


def clean_line(data, db, line_id=None):
    for station in data.stations + (data.return_stations or []):
        station.in_area()
    other = db.scalar(select(ZosBusLine).where(func.lower(ZosBusLine.name) == data.name.lower()))
    if other and other.id != line_id:
        raise HTTPException(409, 'A bus line with this name already exists')
    return [{'name': s.name, 'lat': round(s.lat, 6), 'lng': round(s.lng, 6)} for s in data.stations]


def clean_return_stations(data):
    if data.return_stations is None:
        return None
    return [{'name': s.name, 'lat': round(s.lat, 6), 'lng': round(s.lng, 6)} for s in data.return_stations]


def clean_bus(data, db, bus_id=None):
    if data.line_id is not None and not db.get(ZosBusLine, data.line_id):
        raise HTTPException(404, 'Bus line not found')
    other = db.scalar(select(ZosBus).where(func.lower(ZosBus.number) == data.number.lower()))
    if other and other.id != bus_id:
        raise HTTPException(409, 'A bus with this number already exists')
    phone = (data.driver_phone or '').strip()
    if phone:
        phone = clean_phone(phone)
    return {'number': data.number, 'plate': data.plate, 'line_id': data.line_id, 'status': data.status,
            'driver_name': ' '.join((data.driver_name or '').split()) or None, 'driver_phone': phone or None}


@router.get('/bus-lines')
def bus_lines(ctx=Depends(allow('buses')), db=Depends(get_db)):
    lines = db.scalars(select(ZosBusLine).order_by(ZosBusLine.name)).all()
    buses = db.scalars(select(ZosBus).order_by(ZosBus.number)).all()
    by_id = {line.id: line for line in lines}
    return {'lines': [bus_line_view(line, buses) for line in lines], 'buses': [bus_view(b, by_id) for b in buses]}


class BusRoutePreviewInput(BaseModel):
    points: List[Point] = Field(min_length=2, max_length=60)


@router.post('/bus-lines/preview-route')
def preview_bus_route(data: BusRoutePreviewInput, ctx=Depends(allow('edit_buses'))):
    """Find roads for one draft direction without creating or changing a line."""
    stations = [{'lat': point.in_area().lat, 'lng': point.lng} for point in data.points]
    path = road_path(stations)
    if not path:
        raise HTTPException(502, 'The road route is unavailable. Try again.')
    return {'path': path}


@router.post('/bus-lines', status_code=201)
def create_bus_line(data: BusLineInput, ctx=Depends(allow('edit_buses')), db=Depends(get_db)):
    line = ZosBusLine(name=data.name, stations=clean_line(data, db),
                      return_stations=clean_return_stations(data), status=data.status)
    find_roads(line)
    db.add(line)
    db.commit()
    return bus_line_view(line)


@router.put('/bus-lines/{line_id}')
def edit_bus_line(line_id: int, data: BusLineInput, ctx=Depends(allow('edit_buses')), db=Depends(get_db)):
    line = db.get(ZosBusLine, line_id)
    if not line:
        raise HTTPException(404, 'Bus line not found')
    stations = clean_line(data, db, line.id)
    returning = clean_return_stations(data) if 'return_stations' in data.model_fields_set else line.return_stations
    moved = stations != list(line.stations or []) or returning != line.return_stations
    line.name, line.stations, line.status = data.name, stations, data.status
    line.return_stations = returning
    if moved or not line.road_going:
        find_roads(line)
    line.updated_at = now()
    db.commit()
    return bus_line_view(line, db.scalars(select(ZosBus)).all())


@router.post('/bus-lines/{line_id}/roads')
def find_bus_line_roads(line_id: int, ctx=Depends(allow('edit_buses')), db=Depends(get_db)):
    """Ask the road service again, for example after it was down."""
    line = db.get(ZosBusLine, line_id)
    if not line:
        raise HTTPException(404, 'Bus line not found')
    if not find_roads(line):
        raise HTTPException(502, 'The road service did not answer; the line stays straight. Try again later.')
    line.updated_at = now()
    db.commit()
    return bus_line_view(line, db.scalars(select(ZosBus)).all())


@router.delete('/bus-lines/{line_id}')
def delete_bus_line(line_id: int, ctx=Depends(allow('edit_buses')), db=Depends(get_db)):
    line = db.get(ZosBusLine, line_id)
    if not line:
        raise HTTPException(404, 'Bus line not found')
    for bus in db.scalars(select(ZosBus).where(ZosBus.line_id == line.id)):
        bus.line_id = None  # the bus stays, without a line
    db.delete(line)
    db.commit()
    return {'ok': True}


@router.post('/buses', status_code=201)
def create_bus(data: BusInput, ctx=Depends(allow('edit_buses')), db=Depends(get_db)):
    bus = ZosBus(**clean_bus(data, db))
    db.add(bus)
    db.commit()
    return bus_view(bus, {bus.line_id: db.get(ZosBusLine, bus.line_id)} if bus.line_id else None)


@router.put('/buses/{bus_id}')
def edit_bus(bus_id: str, data: BusInput, ctx=Depends(allow('edit_buses')), db=Depends(get_db)):
    bus = db.get(ZosBus, bus_id)
    if not bus:
        raise HTTPException(404, 'Bus not found')
    for key, value in clean_bus(data, db, bus.id).items():
        setattr(bus, key, value)
    db.commit()
    return bus_view(bus, {bus.line_id: db.get(ZosBusLine, bus.line_id)} if bus.line_id else None)


@router.delete('/buses/{bus_id}')
def delete_bus(bus_id: str, ctx=Depends(allow('edit_buses')), db=Depends(get_db)):
    bus = db.get(ZosBus, bus_id)
    if not bus:
        raise HTTPException(404, 'Bus not found')
    for staff in db.scalars(select(ZosStaff).where(ZosStaff.bus_id == bus.id)):
        staff.bus_id = None
    db.delete(bus)
    db.commit()
    return {'ok': True}


@router.get('/customer/bus-lines')
def customer_bus_lines(customer=Depends(zos_customer), db=Depends(get_db)):
    """Working bus lines for the customer map. Bus and driver details stay in the office."""
    lines = [line for line in db.scalars(select(ZosBusLine).where(ZosBusLine.status == 'active')
                                         .order_by(ZosBusLine.name)) if len(line.stations or []) >= 2]
    working = db.scalars(select(ZosBus).where(ZosBus.status == 'active')).all()
    shown = {line.id for line in lines}
    # Moving buses: only the bus number and where it is. Plate and driver stay in the office.
    live = [{'line_id': bus.line_id, 'number': bus.number, **spot} for bus in working
            if bus.line_id in shown and (spot := bus_spot(bus))]
    return {'lines': [bus_line_view(line, working) for line in lines], 'live': live}


# ---------- bus GPS link ----------

class BusLocation(Location):
    direction: Literal['going', 'back'] = 'going'


def office_bus(db, bus_id):
    bus = db.get(ZosBus, bus_id)
    if not bus:
        raise HTTPException(404, 'Bus not found')
    return bus


@router.post('/buses/{bus_id}/gps-link')
def new_bus_gps_link(bus_id: str, ctx=Depends(allow('edit_buses')), db=Depends(get_db)):
    """A new secret link for the bus driver's phone. The old link stops working."""
    bus = office_bus(db, bus_id)
    key = secrets.token_urlsafe(32)
    bus.gps_digest, bus.gps_key = digest(key), cipher().encrypt(key.encode()).decode()
    bus.located_at = None
    db.commit()
    return {'key': key}


@router.get('/buses/{bus_id}/gps-link')
def bus_gps_link(bus_id: str, ctx=Depends(allow('edit_buses')), db=Depends(get_db)):
    bus = office_bus(db, bus_id)
    try:
        key = cipher().decrypt(bus.gps_key.encode()).decode() if bus.gps_key else None
    except Exception:
        key = None  # made with another server key: make a new link
    return {'key': key}


@router.delete('/buses/{bus_id}/gps-link')
def stop_bus_gps_link(bus_id: str, ctx=Depends(allow('edit_buses')), db=Depends(get_db)):
    bus = office_bus(db, bus_id)
    bus.gps_digest = bus.gps_key = bus.located_at = None
    db.commit()
    return {'ok': True}


def gps_bus(credentials: HTTPAuthorizationCredentials = Depends(bearer), db=Depends(get_db)):
    if not credentials:
        raise HTTPException(401, 'Open the bus GPS link from the office')
    bus = db.scalar(select(ZosBus).where(ZosBus.gps_digest == digest(credentials.credentials)))
    if bus:
        return bus
    # Account sessions use the same bus page, restricted to the saved assignment.
    ctx = office_session(credentials, db)
    if ctx.staff.role != 'bus_driver':
        raise HTTPException(403, 'Only bus driver accounts can use this page')
    if ctx.staff.must_change_password:
        raise HTTPException(403, 'Change your password first')
    bus = db.get(ZosBus, ctx.staff.bus_id) if ctx.staff.bus_id else None
    if not bus:
        raise HTTPException(403, 'No bus is assigned to your account; ask the office')
    return bus


def bus_phone_view(db, bus):
    line = db.get(ZosBusLine, bus.line_id) if bus.line_id else None
    return {'number': bus.number, 'plate': bus.plate, 'status': bus.status, 'direction': bus.direction or 'going',
            'sharing': bus_spot(bus) is not None, 'line': bus_line_view(line) if line else None}


@router.get('/bus/me')
def bus_me(bus=Depends(gps_bus), db=Depends(get_db)):
    return bus_phone_view(db, bus)


@router.post('/bus/location')
def bus_location(data: BusLocation, bus=Depends(gps_bus), db=Depends(get_db)):
    if bus.status != 'active':
        raise HTTPException(403, 'This bus is stopped by the office')
    data.in_area()
    bus.lat, bus.lng, bus.heading, bus.direction = data.lat, data.lng, data.heading, data.direction
    bus.located_at = now()
    db.commit()
    return {'ok': True}


@router.post('/bus/stop')
def bus_stop_sharing(bus=Depends(gps_bus), db=Depends(get_db)):
    bus.located_at = None
    db.commit()
    return {'ok': True}


@router.get('/customer/history')
def customer_history(customer=Depends(zos_customer), db=Depends(get_db)):
    from .kss_taxi import view as mini_view
    rows = db.query(ZosOrder).filter_by(customer_id=customer.id).order_by(ZosOrder.created_at.desc()).limit(100).all()
    return {'orders': [{'id':r.id, 'pickup_name':r.pickup_name, 'destination_name':r.destination_name,
                        'pickup': {'name': r.pickup_name, 'lat': r.pickup_lat, 'lng': r.pickup_lng},
                        'destination': {'name': r.destination_name, 'lat': r.destination_lat, 'lng': r.destination_lng},
                        'km':r.km, 'price':r.price, 'currency':r.currency, 'status':r.status,
                        'rating':r.rating, 'created_at':r.created_at, 'mini_app': mini_view(db, r)} for r in rows]}

"""Mini-app inventory and reservations using KSS identities and the real wallet.

Inventory is entered by assigned operators. No external schedules, positions,
medical approvals or payments are inferred. Resource CAS serializes reservations
on both SQLite and PostgreSQL, including concurrent hotel/date and seat requests.
"""
import base64
import math
from datetime import date, datetime, timedelta
from io import BytesIO
from typing import Literal, Optional
from uuid import uuid4
from PIL import Image, UnidentifiedImageError
from fastapi import APIRouter, Depends, HTTPException, Response
from pydantic import Field, field_validator, model_validator
from sqlalchemy import update, func
from sqlalchemy.exc import IntegrityError
from .db import get_db
from .models import (KssServiceResource as Resource, KssServiceBooking as Booking,
                     KssPrivateDocument as Document, KssServiceProfile as Profile,
                     KssServiceReview as Review, KssOrder, ZosBusLine, ZosBus,
                     ZosDriver, ZosStaff, ZosSetting, KssWalletTransaction, now)
from .security import cipher, aware, bearer
from .zos import zos_customer, office
from .zos_advertisements import StrictInput, blank, localized
from .kss_ads import uploaded_picture
from .kss_apps import assigned_app, check_app_access, read, saved_apps, stage_setting
from .kss_superapp import audit

router = APIRouter(prefix='/api/zos/kss/services', tags=['KSS mini applications'])
KINDS = {'taxi','bus','market','food','delivery','pharmacy','internet','hotels','airport','jobs','wallet','catalog'}
DEFAULT_KIND = {'kss-bus':'bus','kss-taxi':'taxi','kss-wallet':'wallet', 'zos':'taxi', 'airlink-company':'internet', 'restaurant':'food', 'flights':'airport'}


class ServiceSettings(StrictInput):
    kind: Literal['taxi','bus','market','food','delivery','pharmacy','internet','hotels','airport','jobs','wallet','catalog'] = 'catalog'
    color: str = Field(default='', pattern=r'^(#[0-9a-fA-F]{6})?$')
    enabled: bool = True
    boarding_before_minutes: int = Field(default=120, ge=0, le=1440)
    boarding_after_minutes: int = Field(default=180, ge=1, le=1440)
    comfort_percent: int = Field(default=140, ge=100, le=500)
    van_percent: int = Field(default=170, ge=100, le=500)
    service_fee_iqd: int = Field(default=0, ge=0, le=1000000)
    commission_percent: int = Field(default=0, ge=0, le=100)
    delivery_base_iqd: Optional[int] = Field(default=None, ge=0, le=1000000)
    delivery_per_km_iqd: int = Field(default=0, ge=0, le=100000)
    delivery_per_kg_iqd: int = Field(default=0, ge=0, le=100000)
    express_extra_iqd: int = Field(default=0, ge=0, le=1000000)
    pharmacy_license: str = Field(default='', max_length=100)
    license_expires: Optional[date] = None
    pharmacist_ids: list[str] = Field(default_factory=list, max_length=50)
    version: int = Field(default=0, ge=0)


def settings_key(app_id):
    return 'mini:' + app_id


def settings(db, app_id):
    kind = DEFAULT_KIND.get(app_id, app_id if app_id in KINDS else 'catalog')
    if kind == 'catalog' and any(a['id'] == app_id and a['mode'] == 'flights' for a in saved_apps(db)['apps']):
        kind = 'airport'
    defaults = ServiceSettings(kind=kind).model_dump(mode='json')
    return {**defaults, **read(db, settings_key(app_id), defaults)}


def access(db, app_id, customer=None):
    app = check_app_access(db, 'zos' if app_id in ('kss-bus','kss-taxi') else app_id, customer=customer)
    cfg = settings(db, app_id)
    if not cfg['enabled']:
        raise HTTPException(503, 'This service is undergoing maintenance. Please try later.')
    return cfg


def scoped(db, app_id, ctx):
    if ctx.staff.role not in ('owner', 'manager'):
        raise HTTPException(403, 'Editing services requires a manager account.')
    assigned_app(db, 'zos' if app_id in ('kss-bus','kss-taxi') else app_id, ctx.staff)


@router.get('/config')
def configs(db=Depends(get_db)):
    from .kss_superapp import visible_apps
    apps = {a['id']: public_settings(settings(db, a['id'])) for a in visible_apps(db) if a['mode'] != 'section'}
    if 'zos' in apps:
        for identity in ('kss-bus', 'kss-taxi'):
            apps[identity] = public_settings(settings(db, identity))
    return {'apps': apps}


def public_settings(cfg):
    return {k:v for k,v in cfg.items() if k not in ('pharmacist_ids', 'commission_percent')}


@router.get('/{app_id}/manage/settings')
def get_settings(app_id: str, ctx=Depends(office), db=Depends(get_db)):
    scoped(db, app_id, ctx)
    return settings(db, app_id)


@router.put('/{app_id}/manage/settings')
def save_settings(app_id: str, data: ServiceSettings, ctx=Depends(office), db=Depends(get_db)):
    scoped(db, app_id, ctx)
    key = settings_key(app_id)
    stored = db.get(ZosSetting, key)
    before = stored.value if stored else None
    current = settings(db, app_id)
    if data.version != current['version']:
        raise HTTPException(409, 'Settings changed. Reload before saving.')
    values = data.model_dump(mode='json')
    owner_fields = ('boarding_before_minutes','boarding_after_minutes','kind','color','enabled','commission_percent','pharmacist_ids','pharmacy_license','license_expires')
    if ctx.staff.role != 'owner' and any(values[k] != current[k] for k in owner_fields):
        raise HTTPException(403, 'Only the owner can configure permissions, licensing and publishing.')
    for identity in data.pharmacist_ids:
        staff = db.get(ZosStaff, identity)
        if not staff or staff.status != 'active' or staff.role not in ('owner', 'manager'):
            raise HTTPException(422, 'Choose active pharmacy managers.')
        assigned_app(db, app_id, staff)
    values['version'] += 1
    stage_setting(db, key, before, values)
    audit(db, ctx.staff.id, 'mini.settings', app_id)
    db.commit()
    return values


class ResourceInput(StrictInput):
    kind: Literal['provider','departure','room','job','flight']
    title: dict[str,str]
    description: dict[str,str] = Field(default_factory=blank)
    category: str = Field(default='', max_length=80)
    city: str = Field(default='', max_length=80)
    address: str = Field(default='', max_length=300)
    phone: str = Field(default='', pattern=r'^\+?[0-9 ]{0,24}$')
    image: str = Field(default='', max_length=80)
    active: bool = True
    price_iqd: int = Field(default=0, ge=0, le=100000000)
    capacity: int = Field(default=1, ge=1, le=1000)
    guests: int = Field(default=1, ge=1, le=30)
    facilities: list[str] = Field(default_factory=list, max_length=30)
    lat: Optional[float] = Field(default=None, ge=-90, le=90)
    lng: Optional[float] = Field(default=None, ge=-180, le=180)
    provider_id: Optional[str] = Field(default=None, max_length=36)
    line_id: Optional[int] = Field(default=None, ge=1)
    bus_id: Optional[str] = Field(default=None, max_length=36)
    origin: str = Field(default='', max_length=120)
    destination: str = Field(default='', max_length=120)
    departure_at: Optional[datetime] = None
    arrival_at: Optional[datetime] = None
    available_from: Optional[date] = None
    available_until: Optional[date] = None
    airline: str = Field(default='', max_length=60)
    cabin: Literal['economy','premium_economy','business','first'] = 'economy'
    stops: int = Field(default=0, ge=0, le=5)
    baggage: str = Field(default='', max_length=300)
    fare_rules: str = Field(default='', max_length=1000)
    flight_number: str = Field(default='', max_length=20)
    flight_status: Literal['scheduled','boarding','departed','arrived','delayed','cancelled'] = 'scheduled'
    source: str = Field(default='', max_length=200)
    employment: Literal['full-time','part-time','contract','internship'] = 'full-time'
    version: int = Field(default=0, ge=0)
    _words = field_validator('title','description')(localized)
    _picture = field_validator('image')(lambda cls,value: uploaded_picture(value))

    @model_validator(mode='after')
    def valid(self):
        if not self.title['en'].strip():
            raise ValueError('Write an English title.')
        if (self.lat is None) != (self.lng is None):
            raise ValueError('Provide both coordinates.')
        if any(len(x)>100 for x in self.facilities):
            raise ValueError('Facility names are too long.')
        for at in (self.departure_at, self.arrival_at):
            if at and at.tzinfo is None:
                raise ValueError('Include the time zone.')
        if self.arrival_at and self.departure_at and self.arrival_at <= self.departure_at:
            raise ValueError('Arrival must follow departure.')
        if self.available_until and self.available_from and self.available_until < self.available_from:
            raise ValueError('The availability end date must follow its start.')
        if self.kind == 'departure' and self.capacity>200:
            raise ValueError('A bus departure supports up to 200 seats.')
        if self.kind == 'departure' and (not self.line_id or not self.bus_id or not self.departure_at or not self.origin or not self.destination):
            raise ValueError('Choose a bus, route, stations and departure time.')
        if self.kind == 'room' and (not self.available_from or not self.available_until):
            raise ValueError('Set the room inventory availability dates.')
        if self.kind == 'flight' and (not self.flight_number or not self.departure_at or not self.source):
            raise ValueError('Record the flight number, schedule and verified source.')
        return self


def resource_view(db, row):
    data = dict(row.data)
    if data.get('provider_id'):
        provider=db.get(Resource,data['provider_id'])
        if provider and provider.app_id==row.app_id:
            data['provider']={**provider.data,'id':provider.id}
    if row.kind == 'departure':
        bookings = db.query(Booking).filter_by(resource_id=row.id).filter(~Booking.status.in_(['cancelled','rejected'])).all()
        data['reserved_seats'] = [s for b in bookings for s in b.data.get('seats', [])]
        data['available'] = max(0, data['capacity'] - sum(b.units for b in bookings))
    ratings = db.query(func.avg(Review.rating),func.count(Review.id)).filter_by(app_id=row.app_id, target=row.id).first()
    return {**data, 'id':row.id,'app_id':row.app_id,'kind':row.kind,'active':row.active,'version':row.version,
            'rating':round(float(ratings[0]),1) if ratings[1] else None, 'review_count':ratings[1]}


@router.get('/{app_id}/resources')
def resources(app_id: str, q: str = '', kind: str = '', offset: int = 0, credentials=Depends(bearer), db=Depends(get_db)):
    access(db, app_id, zos_customer(credentials,db) if credentials else None)
    query = db.query(Resource).filter_by(app_id=app_id, active=True)
    if kind:
        query = query.filter_by(kind=kind)
    # SQL JSON portability: text search only narrows the listing, never grants access.
    if q:
        from sqlalchemy import cast, String
        query = query.filter(cast(Resource.data, String).ilike('%'+q[:100].replace('%','').replace('_','')+'%'))
    rows = query.order_by(Resource.created_at.desc(), Resource.id).offset(max(0, offset)).limit(100).all()
    return {'resources':[resource_view(db,r) for r in rows], 'settings':public_settings(settings(db,app_id)),
            'source':'owner-managed', 'next_offset':offset+100 if len(rows)==100 else None}


@router.get('/{app_id}/manage/resources')
def manage_resources(app_id: str, offset: int = 0, ctx=Depends(office), db=Depends(get_db)):
    scoped(db, app_id, ctx)
    rows = db.query(Resource).filter_by(app_id=app_id).order_by(Resource.created_at.desc()).offset(max(0,offset)).limit(100).all()
    return {'resources':[resource_view(db,r) for r in rows], 'next_offset':max(0,offset)+100 if len(rows)==100 else None}


def check_resource(db, app_id, data):
    allowed = {'bus':{'departure','provider'},'hotels':{'room','provider'},'jobs':{'job','provider'},'airport':{'flight','provider'}}
    if data.kind not in allowed.get(settings(db,app_id)['kind'], {'provider'}):
        raise HTTPException(422, 'This inventory type does not belong to this application.')
    if data.provider_id:
        provider=db.get(Resource,data.provider_id)
        if not provider or provider.app_id != app_id or provider.kind != 'provider':
            raise HTTPException(422, 'Choose a provider in this application.')
    if data.kind == 'departure':
        line, bus = db.get(ZosBusLine,data.line_id),db.get(ZosBus,data.bus_id)
        if not line or not bus or line.status != 'active' or bus.status != 'active' or bus.line_id != line.id:
            raise HTTPException(422, 'Choose an active bus on this route.')
        stations={s['name'] for s in line.stations + (line.return_stations or [])}
        if data.origin not in stations or data.destination not in stations or data.origin == data.destination:
            raise HTTPException(422, 'Choose different stations on this route.')


@router.post('/{app_id}/manage/resources', status_code=201)
def create_resource(app_id: str, data: ResourceInput, ctx=Depends(office), db=Depends(get_db)):
    scoped(db,app_id,ctx)
    check_resource(db,app_id,data)
    row=Resource(app_id=app_id,kind=data.kind,data=data.model_dump(mode='json'),active=data.active)
    db.add(row); db.flush()
    audit(db,ctx.staff.id,'mini.inventory.create',row.id)
    db.commit()
    return resource_view(db,row)


@router.put('/{app_id}/manage/resources/{identity}')
def edit_resource(app_id: str, identity: str, data: ResourceInput, ctx=Depends(office), db=Depends(get_db)):
    scoped(db,app_id,ctx)
    row=db.get(Resource,identity)
    if not row or row.app_id != app_id:
        raise HTTPException(404,'Inventory not found')
    check_resource(db,app_id,data)
    if row.kind != data.kind:
        raise HTTPException(422,'Keep the inventory type or create a new record.')
    active=db.query(Booking).filter_by(resource_id=identity).filter(~Booking.status.in_(['cancelled','rejected'])).first()
    # Do not move a sold departure or shrink room capacity underneath a reservation.
    fixed=('capacity','departure_at','arrival_at','origin','destination','bus_id','line_id','available_from','available_until')
    values=data.model_dump(mode='json')
    if active and any(values[k] != row.data.get(k) for k in fixed):
        raise HTTPException(409,'This inventory has reservations. Keep its schedule and capacity, or cancel and refund them first.')
    previous_status = row.data.get('flight_status')
    changed=db.execute(update(Resource).where(Resource.id==identity,Resource.version==data.version).values(
        data=values,active=data.active,version=data.version+1)).rowcount
    if changed != 1:
        raise HTTPException(409,'Inventory changed. Reload before saving.')
    if row.kind == 'flight' and previous_status != values['flight_status']:
        notify_flight(db, app_id, identity, values)
    audit(db,ctx.staff.id,'mini.inventory.edit',identity)
    db.commit();db.expire_all()
    return resource_view(db,db.get(Resource,identity))


@router.delete('/{app_id}/manage/resources/{identity}')
def delete_resource(app_id: str, identity: str, ctx=Depends(office), db=Depends(get_db)):
    scoped(db,app_id,ctx)
    row=db.get(Resource,identity)
    if not row or row.app_id!=app_id:
        raise HTTPException(404,'Inventory not found')
    # Archive keeps historical confirmations and references valid.
    row.active=False;row.version+=1
    audit(db,ctx.staff.id,'mini.inventory.archive',identity);db.commit()
    return {'ok':True}


class BookingInput(StrictInput):
    kind: Literal['bus','hotels','jobs','delivery']
    resource_id: Optional[str] = Field(default=None,max_length=36)
    idempotency_key: str = Field(min_length=16,max_length=64,pattern=r'^[A-Za-z0-9-]+$')
    units: int = Field(default=1,ge=1,le=20)
    guests: int = Field(default=1,ge=1,le=100)
    start_date: Optional[date] = None
    end_date: Optional[date] = None
    seats: list[int] = Field(default_factory=list,max_length=20)
    passengers: list[str] = Field(default_factory=list,max_length=20)
    note: str = Field(default='',max_length=1000)
    document_id: Optional[str] = Field(default=None,max_length=36)
    phone: str = Field(default='',max_length=24,pattern=r'^\+?[0-9 ]{0,24}$')
    pickup: str = Field(default='',max_length=300)
    destination: str = Field(default='',max_length=300)
    pickup_lat: Optional[float] = Field(default=None,ge=-90,le=90)
    pickup_lng: Optional[float] = Field(default=None,ge=-180,le=180)
    destination_lat: Optional[float] = Field(default=None,ge=-90,le=90)
    destination_lng: Optional[float] = Field(default=None,ge=-180,le=180)
    weight_kg: float = Field(default=1,gt=0,le=1000)
    size: Literal['small','medium','large'] = 'small'
    speed: Literal['standard','express'] = 'standard'


def delivery_quote(cfg,data):
    if cfg['delivery_base_iqd'] is None:
        raise HTTPException(409,'Delivery prices have not been configured.')
    points=(data.pickup_lat,data.pickup_lng,data.destination_lat,data.destination_lng)
    if any(x is None for x in points) or not data.pickup or not data.destination:
        raise HTTPException(422,'Choose both addresses and their coordinates.')
    a,b,c,d=map(math.radians,points)
    h=math.sin((c-a)/2)**2+math.cos(a)*math.cos(c)*math.sin((d-b)/2)**2
    km=6371*2*math.asin(min(1,math.sqrt(h)))
    if km>500:
        raise HTTPException(422,'This service supports deliveries within 500 km.')
    total=cfg['delivery_base_iqd']+math.ceil(km)*cfg['delivery_per_km_iqd']+math.ceil(data.weight_kg)*cfg['delivery_per_kg_iqd']+cfg['service_fee_iqd']
    if data.speed=='express':total+=cfg['express_extra_iqd']
    return {'total_iqd':total,'distance_km':round(km,2),'distance_basis':'straight-line tariff','currency':'IQD'}


@router.post('/{app_id}/delivery/quote')
def quote_delivery(app_id: str,data: BookingInput,customer=Depends(zos_customer),db=Depends(get_db)):
    cfg=access(db,app_id,customer)
    if cfg['kind']!='delivery' or data.kind!='delivery':raise HTTPException(422,'Choose a delivery application.')
    return delivery_quote(cfg,data)


def lock_resource(db,row):
    if db.execute(update(Resource).where(Resource.id==row.id,Resource.version==row.version).values(version=row.version+1)
                  .execution_options(synchronize_session=False)).rowcount!=1:
        raise HTTPException(409,'Availability changed. Refresh and try again.')


def own_booking(db,identity,customer):
    row=db.get(Booking,identity)
    if not row or row.customer_id!=customer.id:raise HTTPException(404,'Booking not found')
    return row


def booking_view(db,row):
    payment=db.query(KssWalletTransaction).filter_by(order_reference='booking:'+row.id).first()
    refunded=payment and db.query(KssWalletTransaction).filter_by(order_reference='refund:'+payment.id).first()
    data=dict(row.data)
    # A driver location is exposed only to this booking's customer / assigned office.
    driver=db.get(ZosDriver,data.get('driver_id')) if data.get('driver_id') else None
    if driver:
        fresh=driver.located_at and (now()-aware(driver.located_at)).total_seconds()<120
        data['courier']={'name':driver.name,'phone':driver.phone,'plate':driver.plate,
                         'lat':driver.lat if fresh else None,'lng':driver.lng if fresh else None,
                         'located_at':driver.located_at,'heading':driver.heading if fresh else None}
    return {'id':row.id,'app_id':row.app_id,'kind':row.kind,'status':row.status,'data':data,'total_iqd':row.total_iqd,
            'units':row.units,'start_date':row.start_date,'end_date':row.end_date,'created_at':row.created_at,
            'updated_at':row.updated_at,'version':row.version,'wallet_paid':bool(payment and not refunded),'cash_received':bool(row.data.get('boarding',{}).get('cash_received')),
            'qr':'kss://reservation/'+row.id,'tracking_number':'KSS-'+row.id.replace('-','').upper()[:12]}


@router.post('/{app_id}/bookings',status_code=201)
def create_booking(app_id: str,data: BookingInput,customer=Depends(zos_customer),db=Depends(get_db)):
    cfg=access(db,app_id,customer)
    if cfg['kind']!=data.kind:raise HTTPException(422,'Choose the correct service application.')
    prior=db.query(Booking).filter_by(customer_id=customer.id,idempotency_key=data.idempotency_key).first()
    request=data.model_dump(mode='json')
    if prior:
        if prior.app_id!=app_id or prior.data.get('request')!=request:raise HTTPException(409,'Request key already used.')
        return booking_view(db,prior)
    if db.query(Booking).filter_by(customer_id=customer.id).filter(Booking.status.in_(['confirmed','submitted','requested','assigned'])).count()>=30:
        raise HTTPException(429,'You already have 30 active requests.')
    if not (data.phone or customer.phone):raise HTTPException(422,'Add your phone number to continue.')
    snapshot={'request':request,'phone':data.phone or customer.phone,'customer_name':customer.name,'note':data.note,
              'service_fee_iqd':cfg['service_fee_iqd'], 'commission_percent':cfg['commission_percent']}
    total=cfg['service_fee_iqd'];status='confirmed';resource=None
    if data.kind=='delivery':
        snapshot.update(delivery_quote(cfg,data));total=snapshot['total_iqd'];status='requested'
        if data.units!=1:raise HTTPException(422,'Create one parcel per request.')
    else:
        resource=db.get(Resource,data.resource_id)
        expected={'bus':'departure','hotels':'room','jobs':'job'}[data.kind]
        if not resource or resource.app_id!=app_id or resource.kind!=expected or not resource.active:
            raise HTTPException(404,'Inventory unavailable')
        lock_resource(db,resource)
        snapshot['resource']={**resource.data,'id':resource.id}
        inv=resource.data
        query=db.query(Booking).filter_by(resource_id=resource.id).filter(~Booking.status.in_(['cancelled','rejected']))
        if data.kind=='bus':
            if datetime.fromisoformat(inv['departure_at'].replace('Z','+00:00'))<=now():raise HTTPException(409,'This departure is no longer bookable.')
            if len(data.seats)!=data.units or len(set(data.seats))!=data.units or any(s<1 or s>inv['capacity'] for s in data.seats):
                raise HTTPException(422,'Choose one unique seat per passenger.')
            if len(data.passengers)!=data.units or any(not n.strip() or len(n)>80 for n in data.passengers):
                raise HTTPException(422,'Enter each passenger name.')
            used={s for b in query.all() for s in b.data.get('seats',[])}
            if used.intersection(data.seats):raise HTTPException(409,'One of these seats is already reserved.')
            snapshot['seats']=data.seats;snapshot['passengers']=data.passengers
            total+=inv['price_iqd']*data.units
        elif data.kind=='hotels':
            if not data.start_date or not data.end_date or data.start_date<now().date() or data.end_date<=data.start_date or (data.end_date-data.start_date).days>90:
                raise HTTPException(422,'Choose a future stay of 1 to 90 nights.')
            if str(data.start_date)<inv['available_from'] or str(data.end_date)>inv['available_until']:
                raise HTTPException(409,'These dates are outside the published room inventory.')
            if data.guests>data.units*inv['guests']:raise HTTPException(422,'Choose enough rooms for all guests.')
            overlaps=query.filter(Booking.start_date<str(data.end_date),Booking.end_date>str(data.start_date)).all()
            # Count each night, not the sum across non-overlapping stays.
            day=data.start_date
            while day<data.end_date:
                used=sum(b.units for b in overlaps if b.start_date<=str(day)<b.end_date)
                if used+data.units>inv['capacity']:raise HTTPException(409,'Not enough rooms for these dates.')
                day+=timedelta(days=1)
            total+=inv['price_iqd']*data.units*(data.end_date-data.start_date).days
        else:
            if inv.get('available_until') and inv['available_until']<str(now().date()):raise HTTPException(409,'This vacancy has closed.')
            if query.filter_by(customer_id=customer.id).first():raise HTTPException(409,'You already applied for this vacancy.')
            if data.units!=1:raise HTTPException(422,'Submit one application.')
            doc=db.get(Document,data.document_id) if data.document_id else None
            if not doc or doc.customer_id!=customer.id or doc.app_id!=app_id or doc.purpose!='cv':
                raise HTTPException(422,'Upload your CV for this application.')
            total=0;status='submitted';snapshot['document_id']=doc.id;snapshot['service_fee_iqd']=0
    row=Booking(app_id=app_id,customer_id=customer.id,resource_id=resource.id if resource else None,
                kind=data.kind,status=status,data=snapshot,total_iqd=total,units=data.units,
                start_date=str(data.start_date) if data.start_date else None,end_date=str(data.end_date) if data.end_date else None,
                idempotency_key=data.idempotency_key)
    db.add(row);db.flush()
    notify_booking(db,row,'created')
    try:db.commit()
    except IntegrityError:
        db.rollback();raise HTTPException(409,'This request was already submitted. Refresh your bookings.')
    return booking_view(db,row)


@router.get('/{app_id}/bookings')
def mine(app_id: str,customer=Depends(zos_customer),db=Depends(get_db)):
    rows=db.query(Booking).filter_by(app_id=app_id,customer_id=customer.id).order_by(Booking.created_at.desc()).limit(100).all()
    return {'bookings':[booking_view(db,r) for r in rows]}


@router.get('/reservations/{identity}')
def reservation(identity: str,customer=Depends(zos_customer),db=Depends(get_db)):
    return booking_view(db,own_booking(db,identity,customer))


def refund_booking(db,row):
    from .kss_wallet import post
    payment=db.query(KssWalletTransaction).filter_by(order_reference='booking:'+row.id).first()
    if payment:
        post(db,row.customer_id,'refund-'+payment.id,'refund',payment.amount_iqd,'__merchant__',row.customer_id,
             'booking:'+row.id,order_reference='refund:'+payment.id)


def transition(db,row,status):
    changed=db.execute(update(Booking).where(Booking.id==row.id,Booking.version==row.version).values(
        status=status,version=row.version+1,updated_at=now()).execution_options(synchronize_session=False)).rowcount
    if changed!=1:raise HTTPException(409,'Booking changed. Reload before continuing.')


@router.post('/reservations/{identity}/cancel')
def cancel(identity: str,customer=Depends(zos_customer),db=Depends(get_db)):
    row=own_booking(db,identity,customer)
    if row.status=='cancelled':return booking_view(db,row)
    if row.status not in ('confirmed','submitted','requested'):
        raise HTTPException(409,'Contact support to cancel after service has started.')
    r=row.data.get('resource',{})
    if row.kind=='bus' and datetime.fromisoformat(r['departure_at'].replace('Z','+00:00'))<=now():raise HTTPException(409,'This departure has started.')
    if row.kind=='hotels' and row.start_date<str(now().date()):raise HTTPException(409,'This stay has started.')
    transition(db,row,'cancelled');refund_booking(db,row);db.commit();db.refresh(row)
    return booking_view(db,row)


class PaymentInput(StrictInput):
    idempotency_key: str = Field(min_length=16,max_length=64,pattern=r'^[A-Za-z0-9-]+$')


@router.post('/reservations/{identity}/pay')
def pay(identity: str,data: PaymentInput,customer=Depends(zos_customer),db=Depends(get_db)):
    from .kss_wallet import ready, post, receipt
    row=own_booking(db,identity,customer)
    cfg=ready(db)
    if not cfg['enabled'] or row.app_id not in cfg['service_apps']:
        raise HTTPException(409,'Wallet payments are not enabled for this service.')
    if row.data.get('boarding',{}).get('cash_received') or row.status in ('cancelled','rejected') or row.total_iqd<=0 or row.total_iqd>cfg['max_transaction_iqd']:
        raise HTTPException(409,'This booking cannot be paid.')
    transition(db,row,row.status) # Serializes payment with cancellation/refund.
    previous=db.query(KssWalletTransaction).filter_by(order_reference='booking:'+identity).first()
    tx=previous or post(db,customer.id,data.idempotency_key,'service',row.total_iqd,customer.id,'__merchant__',
                       row.app_id,order_reference='booking:'+identity)
    db.commit()
    return receipt(db,tx,customer.id)


@router.get('/{app_id}/manage/bookings')
def manage_bookings(app_id: str,ctx=Depends(office),db=Depends(get_db)):
    scoped(db,app_id,ctx)
    rows=db.query(Booking).filter_by(app_id=app_id).order_by(Booking.updated_at.desc()).limit(100).all()
    return {'bookings':[booking_view(db,r) for r in rows],
            'counts':dict(db.query(Booking.status,func.count()).filter_by(app_id=app_id).group_by(Booking.status).all())}


class BookingAction(StrictInput):
    status: Literal['assigned','in_transit','delivered','checked_in','completed','reviewing','shortlisted','hired','rejected','cancelled']
    version: int = Field(ge=0)
    driver_id: Optional[str] = Field(default=None,max_length=36)
    note: str = Field(default='',max_length=1000)


@router.post('/{app_id}/manage/bookings/{identity}')
def manage_booking(app_id: str,identity: str,data: BookingAction,ctx=Depends(office),db=Depends(get_db)):
    scoped(db,app_id,ctx)
    row=db.get(Booking,identity)
    if not row or row.app_id!=app_id:raise HTTPException(404,'Booking not found')
    if row.version!=data.version:raise HTTPException(409,'Booking changed. Reload before continuing.')
    flow={'delivery':{'requested':['assigned','rejected'],'assigned':['in_transit','cancelled'],'in_transit':['delivered']},
          'bus':{'confirmed':['checked_in','cancelled'],'checked_in':['completed']},
          'hotels':{'confirmed':['checked_in','cancelled'],'checked_in':['completed']},
          'jobs':{'submitted':['reviewing','rejected'],'reviewing':['shortlisted','rejected'],'shortlisted':['hired','rejected']}}
    if data.status not in flow[row.kind].get(row.status,[]):raise HTTPException(409,'This status change is not allowed.')
    payload=dict(row.data)
    if data.status=='assigned':
        driver=db.get(ZosDriver,data.driver_id)
        if not driver or driver.status!='active':raise HTTPException(422,'Choose an active courier driver.')
        payload['driver_id']=driver.id
    payload['operator_note']=data.note
    if data.status=='delivered':
        if not data.note.strip():raise HTTPException(422,'Record who received the parcel.')
        payload['delivered_at']=now().isoformat()
    transition(db,row,data.status);row.data=payload
    if data.status in ('cancelled','rejected'):refund_booking(db,row)
    audit(db,ctx.staff.id,'mini.booking.'+data.status,row.id);notify_booking(db,row,data.status);db.commit();db.refresh(row)
    return booking_view(db,row)


class DocumentInput(StrictInput):
    purpose: Literal['cv','prescription']
    name: str = Field(min_length=1,max_length=100)
    content_base64: str = Field(min_length=1,max_length=7000000)


def document_view(row):
    return {'id':row.id,'purpose':row.purpose,'name':row.name,'status':row.status,'created_at':row.created_at,
            'item_ids':row.item_ids,'quantities':row.quantities,'expires_at':row.expires_at}


@router.post('/{app_id}/documents',status_code=201)
def upload_document(app_id: str,data: DocumentInput,customer=Depends(zos_customer),db=Depends(get_db)):
    cfg=access(db,app_id,customer)
    if cfg['kind']!={'cv':'jobs','prescription':'pharmacy'}[data.purpose]:raise HTTPException(422,'Choose the correct application for this document.')
    if db.query(Document).filter_by(customer_id=customer.id).count()>=100:raise HTTPException(429,'Document limit reached. Contact support.')
    try:raw=base64.b64decode(data.content_base64,validate=True)
    except ValueError:raise HTTPException(422,'Invalid file')
    if not 1<=len(raw)<=5*1024*1024:raise HTTPException(413,'Choose a file up to 5 MB.')
    if raw.startswith(b'%PDF-'):mime='application/pdf'
    else:
        try:
            with Image.open(BytesIO(raw)) as im:
                if im.format not in ('PNG','JPEG','WEBP') or im.width*im.height>16000000:raise ValueError()
                mime=Image.MIME[im.format];im.verify()
        except (ValueError,UnidentifiedImageError,Image.DecompressionBombError,OSError):raise HTTPException(422,'Choose PDF, PNG, JPEG or WebP.')
    row=Document(customer_id=customer.id,app_id=app_id,purpose=data.purpose,mime=mime,
                 name=data.name,content=cipher().encrypt(raw))
    db.add(row);db.commit()
    return document_view(row)


@router.get('/{app_id}/documents')
def documents(app_id: str,customer=Depends(zos_customer),db=Depends(get_db)):
    return {'documents':[document_view(r) for r in db.query(Document).filter_by(customer_id=customer.id,app_id=app_id).order_by(Document.created_at.desc()).limit(100)]}


@router.get('/documents/{identity}/content')
def document_content(identity: str,customer=Depends(zos_customer),db=Depends(get_db)):
    row=db.get(Document,identity)
    if not row or row.customer_id!=customer.id:raise HTTPException(404,'Document not found')
    return Response(cipher().decrypt(row.content),media_type=row.mime,headers={'Cache-Control':'no-store','Content-Disposition':'attachment; filename="document"','X-Content-Type-Options':'nosniff'})


@router.get('/{app_id}/manage/documents/{identity}')
def staff_document(app_id: str,identity: str,ctx=Depends(office),db=Depends(get_db)):
    scoped(db,app_id,ctx)
    row=db.get(Document,identity)
    if not row or row.app_id!=app_id:raise HTTPException(404,'Document not found')
    if row.purpose=='cv' and not any(b.data.get('document_id')==row.id for b in db.query(Booking).filter_by(app_id=app_id,customer_id=row.customer_id).all()):
        raise HTTPException(404,'This CV has not been submitted.')
    if row.purpose=='prescription' and ctx.staff.id not in settings(db,app_id)['pharmacist_ids']:
        raise HTTPException(403,'Only an authorized pharmacist can access prescriptions.')
    audit(db,ctx.staff.id,'mini.document.read',identity);db.commit()
    return {'document':document_view(row),'mime':row.mime,'content_base64':base64.b64encode(cipher().decrypt(row.content)).decode()}


@router.get('/{app_id}/manage/documents')
def pending_documents(app_id: str,ctx=Depends(office),db=Depends(get_db)):
    scoped(db,app_id,ctx)
    if ctx.staff.id not in settings(db,app_id)['pharmacist_ids']:raise HTTPException(403,'Only an authorized pharmacist can access prescriptions.')
    return {'documents':[document_view(r) for r in db.query(Document).filter_by(app_id=app_id,purpose='prescription',status='pending').order_by(Document.created_at).limit(100)]}


class PrescriptionReview(StrictInput):
    status: Literal['approved','rejected']
    item_ids: list[str] = Field(default_factory=list,max_length=50)
    expires_at: Optional[datetime] = None
    quantities: dict[str,int] = Field(default_factory=dict,max_length=50)


@router.post('/{app_id}/manage/documents/{identity}/review')
def review_prescription(app_id: str,identity: str,data: PrescriptionReview,ctx=Depends(office),db=Depends(get_db)):
    scoped(db,app_id,ctx);cfg=settings(db,app_id)
    if ctx.staff.id not in cfg['pharmacist_ids']:raise HTTPException(403,'Only an authorized pharmacist can approve prescriptions.')
    if not cfg['pharmacy_license'] or not cfg['license_expires'] or cfg['license_expires']<str(now().date()):
        raise HTTPException(409,'The pharmacy license has not been verified by the owner or has expired.')
    row=db.get(Document,identity)
    if not row or row.app_id!=app_id or row.purpose!='prescription':raise HTTPException(404,'Prescription not found')
    from .kss_apps import saved_items
    ids={i['id'] for i in saved_items(db,app_id)['items']}
    if data.status=='approved' and (not data.item_ids or not set(data.item_ids)<=ids or not data.expires_at or data.expires_at.tzinfo is None or not now()<data.expires_at<=now()+timedelta(days=30)):
        raise HTTPException(422,'Choose prescribed items and an expiry within 30 days.')
    if row.status!='pending':raise HTTPException(409,'This prescription was already reviewed.')
    quantities={identity:data.quantities.get(identity,1) for identity in data.item_ids}
    if any(isinstance(q,bool) or not 1<=q<=99 for q in quantities.values()) or not set(data.quantities)<=set(data.item_ids):
        raise HTTPException(422,'Specify 1 to 99 units for each approved medicine.')
    changed=db.execute(update(Document).where(Document.id==identity,Document.status=='pending').values(status=data.status,item_ids=data.item_ids,quantities=quantities,expires_at=data.expires_at,reviewer_id=ctx.staff.id)).rowcount
    if changed!=1:raise HTTPException(409,'This prescription was already reviewed.')
    audit(db,ctx.staff.id,'mini.prescription.'+data.status,identity);db.commit()
    return document_view(row)


class ProfileInput(StrictInput):
    headline: str = Field(default='',max_length=160)
    bio: str = Field(default='',max_length=2000)
    skills: list[str] = Field(default_factory=list,max_length=30)
    saved: list[str] = Field(default_factory=list,max_length=300)
    document_id: Optional[str] = Field(default=None,max_length=36)


@router.get('/{app_id}/profile')
def profile(app_id: str,customer=Depends(zos_customer),db=Depends(get_db)):
    row=db.get(Profile,(customer.id,app_id))
    return row.data if row else ProfileInput().model_dump()


@router.put('/{app_id}/profile')
def save_profile(app_id: str,data: ProfileInput,customer=Depends(zos_customer),db=Depends(get_db)):
    access(db,app_id,customer)
    if any(len(x)>100 for x in data.skills+data.saved):raise HTTPException(422,'Profile entries are too long.')
    if data.document_id:
        doc=db.get(Document,data.document_id)
        if not doc or doc.customer_id!=customer.id or doc.app_id!=app_id or doc.purpose!='cv':raise HTTPException(422,'Choose your own CV.')
    row=db.get(Profile,(customer.id,app_id)) or Profile(customer_id=customer.id,app_id=app_id)
    row.data=data.model_dump();db.add(row);db.commit();return row.data


class ReviewInput(StrictInput):
    reference: str = Field(min_length=1,max_length=80)
    target: str = Field(min_length=1,max_length=36)
    rating: int = Field(ge=1,le=5)
    text: str = Field(default='',max_length=1000)


@router.get('/{app_id}/reviews/{target}')
def reviews(app_id: str,target: str,credentials=Depends(bearer),db=Depends(get_db)):
    access(db,app_id,zos_customer(credentials,db) if credentials else None)
    query=db.query(Review).filter_by(app_id=app_id,target=target)
    rating,count=query.with_entities(func.avg(Review.rating),func.count(Review.id)).one()
    return {'rating':round(float(rating),1) if rating is not None else None,'review_count':count,
        'reviews':[{'rating':r.rating,'text':r.text,'created_at':r.created_at} for r in query.order_by(Review.created_at.desc()).limit(100)]}


@router.post('/{app_id}/reviews',status_code=201)
def create_review(app_id: str,data: ReviewInput,customer=Depends(zos_customer),db=Depends(get_db)):
    access(db,app_id,customer)
    row=db.get(Booking,data.reference)
    order=db.get(KssOrder,data.reference)
    valid=(row and row.customer_id==customer.id and row.app_id==app_id and row.resource_id==data.target and row.status=='completed') or (order and order.customer_id==customer.id and order.app_id==app_id and order.status=='done' and (data.target=='app:'+app_id or any(x['item_id']==data.target for x in order.lines)))
    if not valid:raise HTTPException(403,'Only completed purchases can be reviewed.')
    if db.query(Review).filter_by(reference=data.reference+':'+data.target).first():raise HTTPException(409,'This purchase was already reviewed.')
    review=Review(customer_id=customer.id,app_id=app_id,reference=data.reference+':'+data.target,target=data.target,rating=data.rating,text=data.text)
    db.add(review)
    try:db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409,'This purchase was already reviewed.') from None
    return {'ok':True}


def validate_checkout(db,data,customer,items):
    """Shared enforcement for all clients, including old catalog checkout URLs."""
    from .kss_apps import saved_items
    cfg=access(db,data.app_id,customer)
    required={line.item_id for line in data.lines if items.get(line.item_id,{}).get('prescription_required')}
    if required:
        if cfg['kind']!='pharmacy' or not cfg['pharmacy_license'] or not cfg['license_expires'] or cfg['license_expires']<str(now().date()):
            raise HTTPException(409,'Prescription dispensing is unavailable until pharmacy licensing is verified.')
        doc=db.get(Document,data.prescription_id) if data.prescription_id else None
        if not doc or doc.customer_id!=customer.id or doc.app_id!=data.app_id or doc.status!='approved' or not doc.expires_at or aware(doc.expires_at)<=now() or not required<=set(doc.item_ids):
            raise HTTPException(403,'An authorized pharmacist must approve a current prescription for these items.')
        for item_id in required:
            amount=sum(line.quantity for line in data.lines if line.item_id==item_id)
            if amount>(doc.quantities or {}).get(item_id,1):
                raise HTTPException(403,'The requested quantity exceeds the pharmacist approval.')
        # Each approval can be dispensed once; a failed checkout rolls this back.
        if db.execute(update(Document).where(Document.id==doc.id,Document.status=='approved').values(status='dispensed')).rowcount!=1:
            raise HTTPException(409,'This prescription was already used.')
    quantities={}
    for line in data.lines:quantities[line.item_id]=quantities.get(line.item_id,0)+line.quantity
    finite={i for i in quantities if items.get(i,{}).get('stock') is not None}
    if finite:
        key='kss_items:'+data.app_id;stored=db.get(ZosSetting,key)
        current=saved_items(db,data.app_id)
        stage_setting(db,key,stored.value if stored else None,{**current,'version':current['version']+1})
        orders=db.query(KssOrder).filter_by(app_id=data.app_id).filter(~KssOrder.status.in_(['refused','cancelled'])).all()
        for identity in finite:
            sold=sum(line['quantity'] for order in orders for line in order.lines if line['item_id']==identity)
            if sold+quantities[identity]>items[identity]['stock']:
                raise HTTPException(409,'An item does not have enough remaining stock. Refresh your basket.')


STATUS_WORDS = {
    'created': ('Created','هاتە دروستکرن','دروستکرا','تم الإنشاء'),
    'assigned': ('Assigned','هاتە دیارکرن','دیاریکرا','تم التعيين'),
    'in_transit': ('In transit','ل ڕێکێ یە','لە ڕێگایە','قيد النقل'),
    'delivered': ('Delivered','هاتە گەهاندن','گەیەنرا','تم التسليم'),
    'checked_in': ('Checked in','هاتە تۆمارکرن','تۆمارکرا','تم تسجيل الوصول'),
    'completed': ('Completed','تەواو بوو','تەواوکرا','مكتمل'),
    'reviewing': ('Under review','د هەلسەنگاندنێ دا','لە پێداچوونەوەدایە','قيد المراجعة'),
    'shortlisted': ('Shortlisted','هاتە هەلبژارتن','بۆ قۆناغی داهاتوو هەڵبژێردرا','ضمن القائمة المختصرة'),
    'hired': ('Hired','هاتە دامەزراندن','دامەزرا','تم التوظيف'),
    'rejected': ('Rejected','هاتە ڕەتکرن','ڕەتکرایەوە','مرفوض'),
    'cancelled': ('Cancelled','هاتە بەتاڵکرن','هەڵوەشێنرایەوە','ملغى'),
    'scheduled': ('Scheduled','دەم دیارکریە','کاتی دیاریکراو','مجدول'),
    'boarding': ('Boarding','سیاربوون','سواربوون','صعود الركاب'),
    'departed': ('Departed','ب ڕێ کەفت','بەڕێکەوت','غادرت'),
    'arrived': ('Arrived','گەهشت','گەیشت','وصلت'),
    'delayed': ('Delayed','دواکەفتی','دواکەوتوو','متأخرة'),
}


def notify_booking(db,row,status):
    from .models import KssNotification
    title={'en':'Booking update','ku':'نووکرنا ڤەگرتنێ','ckb':'نوێکردنەوەی حجز','ar':'تحديث الحجز'}
    labels=dict(zip(title, STATUS_WORDS.get(status,(status,)*4)))
    text={code:'KSS-'+row.id.replace('-','').upper()[:12]+' · '+labels[code] for code in title}
    db.add(KssNotification(app_id=row.app_id,content={'title':title,'text':text,'recipient_id':row.customer_id,'booking_id':row.id}))


def notify_flight(db,app_id,identity,values):
    from .models import KssNotification
    title={'en':'Flight status update','ku':'نووکرنا ڕەوشا فڕینێ','ckb':'نوێکردنەوەی دۆخی فڕین','ar':'تحديث حالة الرحلة'}
    labels=dict(zip(title,STATUS_WORDS[values['flight_status']]))
    text={code:values['flight_number']+' · '+labels[code] for code in title}
    for profile in db.query(Profile).filter_by(app_id=app_id).yield_per(100):
        if identity in profile.data.get('saved',[]):
            db.add(KssNotification(app_id=app_id,content={'title':title,'text':text,'recipient_id':profile.customer_id,'resource_id':identity}))


@router.get('/{app_id}/manage/report')
def service_report(app_id:str,ctx=Depends(office),db=Depends(get_db)):
    scoped(db,app_id,ctx)
    booking_query=db.query(Booking).filter_by(app_id=app_id)
    order_query=db.query(KssOrder).filter_by(app_id=app_id)
    statuses={status:count for status,count in booking_query.with_entities(Booking.status,func.count(Booking.id)).group_by(Booking.status)}
    order_statuses={status:count for status,count in order_query.with_entities(KssOrder.status,func.count(KssOrder.id)).group_by(KssOrder.status)}
    completed=list(booking_query.filter(Booking.status.in_(['completed','delivered','hired'])))
    orders=list(order_query.filter_by(status='done'))
    fees=sum(b.data.get('service_fee_iqd',0) for b in completed)+sum(o.contact.get('service_fee_iqd',0) for o in orders)
    gross=sum(b.total_iqd for b in completed)+sum(o.total_iqd or 0 for o in orders)
    commission=sum(max(0,b.total_iqd-b.data.get('service_fee_iqd',0))*b.data.get('commission_percent',0)//100 for b in completed)
    commission+=sum(max(0,(o.total_iqd or 0)-o.contact.get('service_fee_iqd',0))*o.contact.get('commission_percent',0)//100 for o in orders)
    return {'bookings':statuses,'orders':order_statuses,'completed_gross_iqd':gross,'completed_fees_iqd':fees,'accrued_commission_iqd':commission,
            'active_resources':db.query(Resource).filter_by(app_id=app_id,active=True).count(),
            'note':'Completed service value; cash settlement and commission payouts are not confirmed by this report.'}


@router.get('/{app_id}/manage/options')
def service_options(app_id:str,ctx=Depends(office),db=Depends(get_db)):
    scoped(db,app_id,ctx)
    result={'owner':ctx.staff.role=='owner','providers':[{'id':r.id,'name':r.data['title']} for r in db.query(Resource).filter_by(app_id=app_id,kind='provider',active=True).limit(1000)],
            'drivers':[{'id':d.id,'name':d.name,'plate':d.plate} for d in db.query(ZosDriver).filter_by(status='active').limit(1000)]}
    if settings(db,app_id)['kind']=='pharmacy':
        from .zos_advertisements import runs_apps
        result['pharmacists']=[{'id':s.id,'name':s.name} for s in db.query(ZosStaff).filter(ZosStaff.status=='active',ZosStaff.role.in_(['owner','manager'])).all() if s.role=='owner' or app_id in runs_apps(db,s)]
    if settings(db,app_id)['kind']=='bus':
        result['lines']=[{'id':l.id,'name':l.name,'stations':l.stations + (l.return_stations or [])} for l in db.query(ZosBusLine).filter_by(status='active').all()]
        result['buses']=[{'id':b.id,'name':b.number,'plate':b.plate,'line_id':b.line_id} for b in db.query(ZosBus).filter_by(status='active').all()]
    return result

"""Optional mini-app taxi orchestration; legacy office dispatch stays available."""
import asyncio
import logging
import secrets
from datetime import timedelta
from fastapi import APIRouter, Depends, HTTPException
from pydantic import Field
from sqlalchemy import update
from .db import get_db, SessionLocal
from .models import KssTaxiTrip as Trip, ZosOrder, ZosDriver, ZosPrice, KssWalletTransaction, now
from .security import aware, digest
from .zos import zos_customer, zos_driver, OPEN, distance_km, GPS_FRESH_SECONDS
from .zos_advertisements import StrictInput
router=APIRouter(prefix='/api/zos/kss/taxi',tags=['KSS Taxi'])
log=logging.getLogger(__name__)


def prices(db,category):
    from .zos import price_settings
    from .kss_services import settings
    cfg=settings(db,'zos')
    # Retain an owner's saved taxi prices. Fresh installations use the requested defaults.
    base=price_settings(db) if db.get(ZosPrice,1) else {'start_price':950,'per_km':450,'minimum':0,'currency':'IQD'}
    multiplier={'standard':100,'comfort':cfg.get('comfort_percent',140),'van':cfg.get('van_percent',170)}[category]
    return {**base,'start_price':round(base['start_price']*multiplier/100), 'per_km':round(base['per_km']*multiplier/100), 'minimum':round(base['minimum']*multiplier/100)}


def category_of(driver):
    snapshot=driver.vehicle_snapshot or {}
    category=str(snapshot.get('category') or snapshot.get('vehicle_category') or '').lower()
    passengers=snapshot.get('passenger_capacity') or snapshot.get('passengers') or 0
    if category=='van' or isinstance(passengers,(int,float)) and passengers>=6:return 'van'
    if category=='luxury':return 'comfort'
    return 'standard'


def match(db,order,trip):
    if not trip.automatic or order.status!='new' or trip.scheduled_at and aware(trip.scheduled_at)>now():return
    candidates=db.query(ZosDriver).filter(ZosDriver.status=='active',ZosDriver.on_duty==True,
        ZosDriver.located_at>=now()-timedelta(seconds=GPS_FRESH_SECONDS),ZosDriver.lat.isnot(None),ZosDriver.lng.isnot(None)).all()
    candidates=[d for d in candidates if d.id not in (order.refused_by or []) and category_of(d)==trip.category
                and distance_km(d.lat,d.lng,order.pickup_lat,order.pickup_lng)<=20]
    candidates.sort(key=lambda d:distance_km(d.lat,d.lng,order.pickup_lat,order.pickup_lng))
    for driver in candidates:
        # Write-lock each actual driver before checking their active assignments.
        db.execute(update(ZosDriver).where(ZosDriver.id==driver.id).values(on_duty=ZosDriver.on_duty))
        if db.query(ZosOrder).filter(ZosOrder.driver_id==driver.id,ZosOrder.status.in_(OPEN)).first():continue
        claimed=db.execute(update(ZosOrder).where(ZosOrder.id==order.id,ZosOrder.status=='new',ZosOrder.driver_id.is_(None)).values(
            status='sent',driver_id=driver.id,updated_at=now()).execution_options(synchronize_session=False)).rowcount
        if claimed:db.expire(order)
        break


async def dispatch_worker():
    while True:
        try:
            with SessionLocal() as db:
                rows=db.query(Trip,ZosOrder).join(ZosOrder,ZosOrder.id==Trip.order_id).filter(Trip.automatic==True,ZosOrder.status.in_(['new','sent'])).limit(100).all()
                for trip,order in rows:
                    if order.status=='sent' and aware(order.updated_at)<now()-timedelta(seconds=90):
                        changed=db.execute(update(ZosOrder).where(ZosOrder.id==order.id,ZosOrder.status=='sent',ZosOrder.updated_at==order.updated_at).values(status='new',driver_id=None,
                            refused_by=list(order.refused_by or [])+[order.driver_id],updated_at=now()).execution_options(synchronize_session=False)).rowcount
                        if changed:db.refresh(order)
                    match(db,order,trip)
                db.commit()
        except asyncio.CancelledError:raise
        except Exception:log.warning('Taxi matching retry pending',exc_info=False)
        await asyncio.sleep(5)


def view(db,order):
    trip=db.get(Trip,order.id)
    if not trip:return {}
    paid=db.query(KssWalletTransaction).filter_by(order_reference='taxi:'+str(order.id)).first()
    return {'category':trip.category,'scheduled_at':trip.scheduled_at.isoformat() if trip.scheduled_at else None,
            'payment':trip.payment,'wallet_paid':bool(paid),'automatic_matching':trip.automatic}


def own(db,identity,customer):
    order=db.get(ZosOrder,identity)
    if not order or order.customer_id!=customer.id:raise HTTPException(404,'Trip not found')
    return order


class KeyInput(StrictInput):
    idempotency_key:str=Field(min_length=16,max_length=64,pattern=r'^[A-Za-z0-9-]+$')


@router.post('/{identity}/pay')
def pay(identity:int,data:KeyInput,customer=Depends(zos_customer),db=Depends(get_db)):
    from .kss_wallet import ready, post, receipt
    order=own(db,identity,customer);cfg=ready(db)
    if 'zos' not in cfg['service_apps'] or order.status!='done' or order.currency!='IQD' or not 0<order.price<=cfg['max_transaction_iqd']:
        raise HTTPException(409,'Wallet payment is available for completed rides when enabled by the owner.')
    db.execute(update(ZosOrder).where(ZosOrder.id==identity,ZosOrder.status=='done').values(updated_at=ZosOrder.updated_at))
    previous=db.query(KssWalletTransaction).filter_by(order_reference='taxi:'+str(identity)).first()
    tx=previous or post(db,customer.id,data.idempotency_key,'service',order.price,customer.id,'__merchant__','zos',order_reference='taxi:'+str(identity))
    db.commit();return receipt(db,tx,customer.id)


class ChatInput(StrictInput):
    text:str=Field(min_length=1,max_length=1000)


def chat(db,order,sender,data=None):
    trip=db.get(Trip,order.id)
    if not trip:raise HTTPException(404,'Trip chat is unavailable')
    if data:
        if order.status not in OPEN:raise HTTPException(409,'This trip has ended.')
        if not data.text.strip():raise HTTPException(422,'Write a message.')
        if len(trip.messages)>=200:raise HTTPException(429,'Message limit reached. Please call instead.')
        messages=[*trip.messages,{'from':sender,'text':data.text.strip(),'at':now().isoformat()}]
        if db.execute(update(Trip).where(Trip.order_id==order.id,Trip.version==trip.version).values(messages=messages,version=trip.version+1)).rowcount!=1:
            raise HTTPException(409,'Chat changed. Refresh and send again.')
        db.commit();db.refresh(trip)
    return {'messages':trip.messages}


@router.get('/{identity}/messages')
def messages(identity:int,customer=Depends(zos_customer),db=Depends(get_db)):
    return chat(db,own(db,identity,customer),'customer')


@router.post('/{identity}/messages')
def send_message(identity:int,data:ChatInput,customer=Depends(zos_customer),db=Depends(get_db)):
    return chat(db,own(db,identity,customer),'customer',data)


@router.get('/driver/{identity}/messages')
def driver_messages(identity:int,driver=Depends(zos_driver),db=Depends(get_db)):
    order=db.get(ZosOrder,identity)
    if not order or order.driver_id!=driver.id:raise HTTPException(404,'Trip not found')
    return chat(db,order,'driver')


@router.post('/driver/{identity}/messages')
def driver_send(identity:int,data:ChatInput,driver=Depends(zos_driver),db=Depends(get_db)):
    order=db.get(ZosOrder,identity)
    if not order or order.driver_id!=driver.id:raise HTTPException(404,'Trip not found')
    return chat(db,order,'driver',data)


@router.post('/{identity}/share')
def share(identity:int,customer=Depends(zos_customer),db=Depends(get_db)):
    order=own(db,identity,customer)
    if order.status not in OPEN:raise HTTPException(409,'Only an active trip can be shared.')
    trip=db.get(Trip,identity)
    if not trip:raise HTTPException(404,'Trip sharing is unavailable')
    token=secrets.token_urlsafe(32);trip.share_digest=digest(token);trip.share_expires=now()+timedelta(hours=4)
    db.commit();return {'code':token,'expires_at':trip.share_expires}


@router.get('/shared/{token}')
def shared(token:str,db=Depends(get_db)):
    if len(token)>100:raise HTTPException(404,'Shared trip expired')
    trip=db.query(Trip).filter_by(share_digest=digest(token)).first()
    if not trip or not trip.share_expires or aware(trip.share_expires)<=now():raise HTTPException(404,'Shared trip expired')
    order=db.get(ZosOrder,trip.order_id)
    if order.status not in OPEN:raise HTTPException(404,'Shared trip has ended')
    driver=db.get(ZosDriver,order.driver_id) if order.driver_id else None
    fresh=driver and driver.located_at and aware(driver.located_at)>=now()-timedelta(seconds=120)
    return {'status':order.status,'pickup':{'lat':order.pickup_lat,'lng':order.pickup_lng},
            'destination':{'lat':order.destination_lat,'lng':order.destination_lng},
            'driver':{'car':driver.car,'plate':driver.plate,'lat':driver.lat if fresh else None,'lng':driver.lng if fresh else None} if driver else None}


@router.get('/{identity}/eta')
def eta(identity:int,customer=Depends(zos_customer),db=Depends(get_db)):
    from .zos import customer_road_routes, Point
    order=own(db,identity,customer);driver=db.get(ZosDriver,order.driver_id) if order.driver_id else None
    if not driver or not driver.located_at or aware(driver.located_at)<now()-timedelta(seconds=120) or order.status not in ('accepted','picked_up'):
        return {'minutes':None,'source':'unavailable'}
    lat,lng=(order.pickup_lat,order.pickup_lng) if order.status=='accepted' else (order.destination_lat,order.destination_lng)
    try:
        routes=customer_road_routes(Point(lat=driver.lat,lng=driver.lng),Point(lat=lat,lng=lng))
        seconds=min(r['duration_s'] for r in routes)
        return {'minutes':max(1,round(seconds/60)),'source':'road-router','located_at':driver.located_at}
    except Exception:return {'minutes':None,'source':'unavailable'}


class DriverPhotoInput(StrictInput):
    avatar: str = Field(max_length=350000)


@router.put('/driver/photo')
def driver_photo(data:DriverPhotoInput,driver=Depends(zos_driver),db=Depends(get_db)):
    from .models import KssDriverPhoto
    from .kss_superapp import ProfileInput
    from pydantic import ValidationError
    try:avatar=ProfileInput(name=driver.name,avatar=data.avatar).avatar
    except ValidationError:raise HTTPException(422,'Choose a PNG, JPEG or WebP profile photo smaller than 250 KB.')
    row=db.get(KssDriverPhoto,driver.id) or KssDriverPhoto(driver_id=driver.id)
    row.avatar=avatar;db.add(row);db.commit();return {'avatar':row.avatar}

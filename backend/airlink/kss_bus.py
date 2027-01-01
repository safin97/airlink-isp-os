"""Assigned bus staff validate real reservations; GPS links cannot read tickets."""
from datetime import datetime, timedelta
from uuid import UUID
from urllib.parse import urlsplit
from fastapi import APIRouter, Depends, HTTPException
from pydantic import Field
from .db import get_db
from .models import ZosBus, KssServiceBooking as Booking, KssServiceResource as Resource, now
from .security import aware
from .zos import office_session
from .zos_advertisements import StrictInput
from .kss_services import settings, booking_view, transition, notify_booking
from .kss_superapp import audit

router = APIRouter(prefix='/api/zos/kss/bus', tags=['KSS bus boarding'])


def assigned_bus(ctx=Depends(office_session), db=Depends(get_db)):
    staff = ctx.staff
    if staff.must_change_password or staff.role != 'bus_driver':
        raise HTTPException(403, 'Sign in with an assigned bus driver account.')
    bus = db.get(ZosBus, staff.bus_id) if staff.bus_id else None
    if not bus or bus.status != 'active':
        raise HTTPException(403, 'Your assigned bus is unavailable.')
    return staff, bus


class TicketInput(StrictInput):
    code: str = Field(min_length=1, max_length=160)


class BoardingInput(TicketInput):
    version: int = Field(ge=0)
    cash_received: bool = False


def ticket(db, code, bus):
    try:
        parsed = urlsplit(code.strip())
        if parsed.scheme != 'kss' or parsed.netloc != 'reservation' or parsed.query or parsed.fragment:
            raise ValueError()
        identity = str(UUID(parsed.path[1:]))
        if parsed.path != '/' + identity:
            raise ValueError()
    except ValueError:
        raise HTTPException(422, 'Scan a KSS bus reservation QR code.') from None
    row = db.get(Booking, identity)
    if not row or row.kind != 'bus' or row.data.get('resource', {}).get('bus_id') != bus.id:
        raise HTTPException(404, 'Ticket not found for your assigned bus.')
    return row


def view(db, row):
    resource = row.data['resource']
    departure = aware(datetime.fromisoformat(resource['departure_at'].replace('Z', '+00:00')))
    cfg = settings(db, row.app_id)
    paid = booking_view(db, row)['wallet_paid']
    current = now()
    window = departure - timedelta(minutes=cfg['boarding_before_minutes']) <= current <= departure + timedelta(minutes=cfg['boarding_after_minutes'])
    return {'id': row.id, 'version': row.version, 'status': row.status,
        'title': resource.get('title', {}), 'origin': resource['origin'], 'destination': resource['destination'],
        'departure_at': resource['departure_at'], 'passengers': row.data.get('passengers', []),
        'seats': row.data.get('seats', []), 'total_iqd': row.total_iqd, 'wallet_paid': paid,
        'cash_received': bool(row.data.get('boarding', {}).get('cash_received')),
        'can_board': row.status == 'confirmed' and window,
        'boarding_window_open': window}


@router.get('/departures')
def departures(ctx=Depends(assigned_bus), db=Depends(get_db)):
    _, bus = ctx
    start, end = now()-timedelta(days=1), now()+timedelta(days=7)
    rows = db.query(Resource).filter(Resource.kind == 'departure', Resource.active.is_(True),
        Resource.data['bus_id'].as_string() == bus.id,
        Resource.data['departure_at'].as_string() >= start.isoformat(),
        Resource.data['departure_at'].as_string() <= end.isoformat()).order_by(Resource.data['departure_at'].as_string()).limit(100).all()
    return {'departures': [{'id':r.id,'title':r.data['title'],'origin':r.data['origin'],
        'destination':r.data['destination'],'departure_at':r.data['departure_at'],
        'capacity':r.data['capacity']} for r in rows]}


@router.post('/tickets/lookup')
def lookup(data: TicketInput, ctx=Depends(assigned_bus), db=Depends(get_db)):
    staff, bus = ctx
    from .api import limited
    limited('kss:bus:lookup:' + staff.id, 120)
    return view(db, ticket(db, data.code, bus))


@router.post('/tickets/check-in')
def check_in(data: BoardingInput, ctx=Depends(assigned_bus), db=Depends(get_db)):
    staff, bus = ctx
    row = ticket(db, data.code, bus)
    if row.version != data.version or row.status != 'confirmed':
        raise HTTPException(409, 'Ticket changed or already used. Scan it again.')
    # Lock the booking before reading payment status; concurrent cancellation/payment uses the same CAS.
    transition(db, row, 'checked_in')
    details = view(db, row)
    if not details['boarding_window_open']:
        raise HTTPException(409, 'This ticket is outside the boarding window.')
    cash_due = row.total_iqd > 0 and not details['wallet_paid']
    if cash_due and not data.cash_received:
        raise HTTPException(409, 'Confirm cash received before boarding this unpaid ticket.')
    row.data = {**row.data, 'boarding': {'at': now().isoformat(), 'staff_id': staff.id,
        'cash_received': bool(cash_due), 'cash_iqd': row.total_iqd if cash_due else 0}}
    audit(db, staff.id, 'bus.ticket.check_in', row.id)
    notify_booking(db, row, 'checked_in')
    db.commit()
    db.refresh(row)
    return view(db, row)

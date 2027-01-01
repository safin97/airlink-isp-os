"""Baskets and orders for KSS app items, with messages between the customer and the item's people.

A customer signs in with their KSS account and orders items of one app. The basket is split so each
order goes to the people who run its items: the managers the owner chose for those items, or, for
items without their own managers, the app's managers. The KSS owner sees every order. Prices are
read again from the saved items, so a page cannot change them. Payment is agreed between the two
(cash on delivery or at the shop); nothing is paid in the app.
"""
from typing import Optional

from fastapi import APIRouter, Depends, HTTPException
from pydantic import Field, field_validator
from sqlalchemy import func, select, update

from .db import get_db
from .kss_apps import current_offer, item_name, items_app, saved_items, check_app_access
from .models import KssOrder, KssOrderMessage, KssWalletTransaction, ZosStaff, now
from .zos import office, zos_customer
from .zos_advertisements import StrictInput, runs_apps

router = APIRouter(prefix='/api/zos/kss/orders', tags=['KSS orders'])
OPEN_ORDERS = 10  # waiting orders one customer may have at once
MAX_MESSAGES = 300


class LineInput(StrictInput):
    item_id: str = Field(min_length=1, max_length=36)
    quantity: int = Field(ge=1, le=99)
    options: list[str] = Field(default_factory=list, max_length=30)


class OrderInput(StrictInput):
    app_id: str = Field(min_length=2, max_length=40)
    lines: list[LineInput] = Field(min_length=1, max_length=50)
    note: str = Field(default='', max_length=500)
    phone: Optional[str] = Field(default=None, pattern=r'^\+?[0-9 ]{7,20}$')
    address: str = Field(default='', max_length=300)
    prescription_id: Optional[str] = Field(default=None, max_length=36)


class MessageInput(StrictInput):
    text: str = Field(min_length=1, max_length=1000)

    @field_validator('text')
    @classmethod
    def words(cls, value):
        value = value.strip()
        if not value:
            raise ValueError('Write a message.')
        return value


class NoteInput(StrictInput):
    note: str = Field(default='', max_length=1000)


def price_of(item):
    """What the customer pays for one: the offer price while the offer lasts."""
    item = current_offer(item)
    offer = item.get('offer_price_iqd')
    return offer if offer is not None else item.get('price_iqd')


def counts(db, order_id):
    rows = db.execute(select(KssOrderMessage.sender, func.count()).where(KssOrderMessage.order_id == order_id)
                      .group_by(KssOrderMessage.sender)).all()
    return dict(rows)


def order_view(db, row, side):
    sent = counts(db, row.id)
    payment = db.query(KssWalletTransaction).filter_by(order_reference='order:' + row.id).first()
    refunded = payment and db.query(KssWalletTransaction).filter_by(order_reference='refund:' + payment.id).first()
    unread = (sent.get('office', 0) - row.customer_seen) if side == 'customer' else \
        (sent.get('customer', 0) - row.office_seen)
    contact = dict(row.contact)
    if contact.get('driver_id'):
        from .models import ZosDriver
        from .security import aware
        driver = db.get(ZosDriver, contact['driver_id'])
        if driver:
            fresh = driver.located_at and (now()-aware(driver.located_at)).total_seconds() < 120
            contact['courier'] = {'name':driver.name,'phone':driver.phone,'plate':driver.plate,
                'lat':driver.lat if fresh else None,'lng':driver.lng if fresh else None,'located_at':driver.located_at}
    return {'id': row.id, 'app_id': row.app_id, 'status': row.status, 'lines': row.lines,
            'wallet_paid': bool(payment is not None and not refunded),
            'total_iqd': row.total_iqd, 'contact': contact, 'note': row.note,
            'unread': max(unread, 0), 'created_at': row.created_at.isoformat(),
            'updated_at': row.updated_at.isoformat()}


def with_messages(db, row, side):
    messages = db.scalars(select(KssOrderMessage).where(KssOrderMessage.order_id == row.id)
                          .order_by(KssOrderMessage.created_at, KssOrderMessage.id)).all()
    names = {}
    for m in messages:
        if m.staff_id and m.staff_id not in names:
            staff = db.get(ZosStaff, m.staff_id)
            names[m.staff_id] = staff.name if staff else ''
    # Reading the order reads its messages.
    sent = counts(db, row.id)
    if side == 'customer':
        row.customer_seen = sent.get('office', 0)
    else:
        row.office_seen = sent.get('customer', 0)
    db.commit()
    view = order_view(db, row, side)
    view['messages'] = [{'id': m.id, 'from': m.sender, 'text': m.text, 'created_at': m.created_at.isoformat(),
                         # The customer sees the shop's staff by first name only.
                         'name': (names.get(m.staff_id, '') if side == 'office'
                                  else names.get(m.staff_id, '').split(' ')[0]) if m.staff_id else ''}
                        for m in messages]
    return view


def add_message(db, row, sender, text, staff_id=None):
    if row.status == 'cancelled':
        raise HTTPException(409, 'This order was cancelled.')
    total = db.scalar(select(func.count()).select_from(KssOrderMessage).where(KssOrderMessage.order_id == row.id))
    if total >= MAX_MESSAGES:
        raise HTTPException(429, 'This order has too many messages. Call instead.')
    db.add(KssOrderMessage(order_id=row.id, sender=sender, staff_id=staff_id, text=text))
    row.updated_at = now()


# ---------- customers ----------

@router.post('', status_code=201)
def make_orders(data: OrderInput, customer=Depends(zos_customer), db=Depends(get_db)):
    check_app_access(db, data.app_id, customer=customer)
    app = items_app(db, data.app_id)
    if not app:
        raise HTTPException(404, 'This app takes no orders.')
    waiting = db.scalar(select(func.count()).select_from(KssOrder).where(
        KssOrder.customer_id == customer.id, KssOrder.status == 'new'))
    if waiting >= OPEN_ORDERS:
        raise HTTPException(429, 'You have 10 orders waiting. Wait for answers first.')
    phone = (data.phone or customer.phone or '').strip()
    if not phone:
        raise HTTPException(422, 'Write a phone number so they can call you.')
    items = {i['id']: i for i in saved_items(db, data.app_id)['items'] if i.get('available')}
    from .kss_services import validate_checkout
    validate_checkout(db, data, customer, items)
    groups = {}
    for line in data.lines:
        item = items.get(line.item_id)
        if not item:
            raise HTTPException(409, 'An item in your basket is not sold now. Refresh the page.')
        price = price_of(item)
        options = {o['id']: o for o in item.get('options', [])}
        chosen = sorted(set(line.options))
        if not set(chosen) <= options.keys():
            raise HTTPException(422, 'Choose available item options.')
        if price is not None:
            price += sum(options[x]['price_iqd'] for x in chosen)
        managers = tuple(sorted(item.get('managers') or []))
        lines = groups.setdefault(managers, [])
        same = next((x for x in lines if x['item_id'] == line.item_id and x.get('options', []) == chosen), None)
        if same:
            same['quantity'] = min(same['quantity'] + line.quantity, 99)
            continue
        lines.append({'item_id': line.item_id, 'name': item_name(item, app), 'price_iqd': price,
                      'quantity': line.quantity, 'image': item.get('image') or '', 'options': chosen, 'option_names': [options[x]['name'] for x in chosen]})
    from .kss_services import settings as service_settings
    service = service_settings(db, data.app_id)
    contact = {'name': customer.name, 'phone': phone, 'address': data.address.strip(), **{k:service[k] for k in ('service_fee_iqd','commission_percent') if service[k]}}
    made = []
    for managers, lines in groups.items():
        known = all(x['price_iqd'] is not None for x in lines)
        row = KssOrder(app_id=data.app_id, customer_id=customer.id, status='new', lines=lines,
                       total_iqd=sum(x['price_iqd'] * x['quantity'] for x in lines) + service['service_fee_iqd'] if known else None,
                       managers=list(managers), contact=contact, note=data.note.strip() or None)
        db.add(row)
        made.append(row)
    db.commit()
    return {'orders': [order_view(db, r, 'customer') for r in made]}


@router.get('/mine')
def my_orders(customer=Depends(zos_customer), db=Depends(get_db)):
    rows = db.scalars(select(KssOrder).where(KssOrder.customer_id == customer.id)
                      .order_by(KssOrder.created_at.desc()).limit(50)).all()
    return {'orders': [order_view(db, r, 'customer') for r in rows]}


def own(db, customer, order_id):
    row = db.get(KssOrder, order_id)
    if not row or row.customer_id != customer.id:
        raise HTTPException(404, 'Order not found')
    return row


@router.get('/mine/{order_id}')
def my_order(order_id: str, customer=Depends(zos_customer), db=Depends(get_db)):
    return with_messages(db, own(db, customer, order_id), 'customer')


@router.post('/mine/{order_id}/messages')
def customer_message(order_id: str, data: MessageInput, customer=Depends(zos_customer), db=Depends(get_db)):
    row = own(db, customer, order_id)
    add_message(db, row, 'customer', data.text)
    db.commit()
    return with_messages(db, row, 'customer')


@router.post('/mine/{order_id}/cancel')
def cancel(order_id: str, customer=Depends(zos_customer), db=Depends(get_db)):
    row = own(db, customer, order_id)
    if row.status != 'new':
        raise HTTPException(409, 'Only an order not answered yet can be cancelled. Send a message instead.')
    row.status, row.updated_at = 'cancelled', now()
    db.commit()
    return with_messages(db, row, 'customer')


# ---------- the people who run the items ----------

def sees(db, staff, row):
    if staff.role == 'owner':
        return True
    if staff.role != 'manager':
        return False
    return row.app_id in runs_apps(db, staff) or staff.id in (row.managers or [])


def visible(db, ctx, order_id):
    row = db.get(KssOrder, order_id)
    if not row or not sees(db, ctx.staff, row):
        raise HTTPException(404, 'Order not found')
    return row


@router.get('/manage')
def office_orders(ctx=Depends(office), db=Depends(get_db)):
    staff = ctx.staff
    query = select(KssOrder).order_by(KssOrder.created_at.desc()).limit(500)
    if staff.role == 'manager':
        apps = runs_apps(db, staff)
        rows = [r for r in db.scalars(query).all() if r.app_id in apps or staff.id in (r.managers or [])]
    elif staff.role == 'owner':
        rows = db.scalars(query).all()
    else:
        rows = []
    views = [order_view(db, r, 'office') for r in rows[:200]]
    return {'orders': views,
            'waiting': sum(1 for v in views if v['status'] == 'new' or v['unread'])}


@router.get('/manage/{order_id}')
def office_order(order_id: str, ctx=Depends(office), db=Depends(get_db)):
    return with_messages(db, visible(db, ctx, order_id), 'office')


@router.post('/manage/{order_id}/messages')
def office_message(order_id: str, data: MessageInput, ctx=Depends(office), db=Depends(get_db)):
    row = visible(db, ctx, order_id)
    add_message(db, row, 'office', data.text, ctx.staff.id)
    db.commit()
    return with_messages(db, row, 'office')


def answer(db, ctx, order_id, data, allowed, status):
    row = visible(db, ctx, order_id)
    if status == 'refused' and db.query(KssWalletTransaction).filter_by(order_reference='order:' + row.id).first():
        raise HTTPException(409, 'This order was paid by wallet. The owner must refund the wallet payment before refusal.')
    if row.status not in allowed:
        raise HTTPException(409, 'This order cannot be changed that way now.')
    statement = update(KssOrder).where(KssOrder.id == row.id, KssOrder.status.in_(allowed))
    if status == 'refused':
        statement = statement.where(~select(KssWalletTransaction.id).where(
            KssWalletTransaction.order_reference == 'order:' + row.id).exists())
    if db.execute(statement.values(status=status, updated_at=now())).rowcount != 1:
        db.rollback()
        raise HTTPException(409, 'The order changed or was paid. Refresh before continuing.')
    db.refresh(row)
    if data.note.strip():
        add_message(db, row, 'office', data.note.strip(), ctx.staff.id)
    db.commit()
    return with_messages(db, row, 'office')


@router.post('/manage/{order_id}/accept')
def accept(order_id: str, data: NoteInput, ctx=Depends(office), db=Depends(get_db)):
    return answer(db, ctx, order_id, data, ('new',), 'accepted')


@router.post('/manage/{order_id}/refuse')
def refuse(order_id: str, data: NoteInput, ctx=Depends(office), db=Depends(get_db)):
    return answer(db, ctx, order_id, data, ('new', 'accepted'), 'refused')


@router.post('/manage/{order_id}/done')
def done(order_id: str, data: NoteInput, ctx=Depends(office), db=Depends(get_db)):
    return answer(db, ctx, order_id, data, ('accepted',), 'done')


class FulfillmentInput(StrictInput):
    driver_id: str = Field(min_length=1,max_length=36)
    estimated_minutes: Optional[int] = Field(default=None,ge=1,le=1440)


@router.post('/manage/{order_id}/courier')
def assign_courier(order_id:str,data:FulfillmentInput,ctx=Depends(office),db=Depends(get_db)):
    from .models import ZosDriver
    row=visible(db,ctx,order_id)
    if ctx.staff.role not in ('owner','manager') or row.status!='accepted':
        raise HTTPException(409,'Accept the order before assigning a courier.')
    driver=db.get(ZosDriver,data.driver_id)
    if not driver or driver.status!='active':raise HTTPException(422,'Choose an active courier driver.')
    row.contact={**row.contact,'driver_id':driver.id,'estimated_minutes':data.estimated_minutes,'assigned_at':now().isoformat()}
    row.updated_at=now();db.commit()
    return with_messages(db,row,'office')

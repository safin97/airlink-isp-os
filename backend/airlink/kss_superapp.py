"""Remote KSS shell configuration, customer tools and owner audit reporting.

All configuration is data, never executable code or client-side credentials.
Existing customer/staff sessions remain the source of identity.
"""
import base64
import json
from datetime import timedelta
from io import BytesIO
from typing import Literal, Optional
from urllib.parse import urlparse
from uuid import uuid4
from PIL import Image, UnidentifiedImageError
from fastapi import APIRouter, Depends, File, HTTPException, Request, Response, UploadFile
from pydantic import Field, StrictBool, field_validator
from sqlalchemy import func, update, or_
from sqlalchemy.exc import IntegrityError
from .db import get_db
from .models import (KssAudit, KssAppVisit, KssCustomerProfile, KssNotification,
                     KssOrder, KssFlightOrder, ZosCustomer, ZosOrder, ZosSession,
                     ZosSetting, ZosAdvertisementAsset, now)
from .security import aware, verify_password, hasher
from .zos import zos_customer, owner_only, customer_view, rate
from .zos_advertisements import StrictInput, blank, localized, upload_image
from .kss_ads import IMAGE_PREFIX, uploaded_picture
from .kss_apps import saved_apps, read, stage_setting

router = APIRouter(prefix='/api/zos/kss/superapp', tags=['KSS super app'])
CONFIG_KEY = 'kss_superapp'


def audit(db, actor, action, subject='', detail=None, kind='staff'):
    db.add(KssAudit(actor_id=actor, actor_kind=kind, action=action,
                    subject=str(subject)[:80], detail=detail or {}))


def visible_apps(db):
    apps = saved_apps(db)['apps']
    blocked = {a['id'] for a in apps if a.get('hidden') or not a.get('active', True)}
    return [a for a in apps if a['id'] not in blocked and a.get('parent') not in blocked]


def available_app(db, app_id):
    # Taxiu shares Transport publishing and access restrictions.
    if app_id == 'kss-taxi':
        app_id = 'zos'
    app = next((a for a in visible_apps(db) if a['id'] == app_id), None)
    if not app:
        raise HTTPException(404, 'Application unavailable')
    if app.get('maintenance'):
        raise HTTPException(503, 'This service is undergoing maintenance. Please try later.')
    return app


class Shortcut(StrictInput):
    id: str = Field(pattern=r'^[a-z0-9-]{2,31}$')
    name: dict[str, str]
    app_id: str = Field(default='', max_length=31)
    # 'section' opens a KSS section page; app_id then holds the section id.
    action: Literal['app', 'taxi', 'bus', 'wallet', 'apps', 'section'] = 'app'
    illustration: int = Field(default=11, ge=0, le=11)
    icon_image: str = Field(default='', max_length=80)
    _words = field_validator('name')(localized)
    _image = field_validator('icon_image')(lambda cls, value: uploaded_picture(value))


class ShellConfig(StrictInput):
    shortcuts: list[Shortcut] = Field(default_factory=list, max_length=60)
    home_visibility: dict[str, StrictBool] = Field(default_factory=dict, max_length=1000)
    popular: list[str] = Field(default_factory=list, max_length=20)
    default_banner: bool = True
    use_popularity: bool = False
    maintenance: bool = False
    maintenance_message: dict[str, str] = Field(default_factory=blank)
    default_appearance: Literal['system', 'day', 'night'] = 'system'
    languages: list[Literal['en', 'ku', 'ckb', 'ar']] = Field(default_factory=lambda: ['en', 'ku', 'ckb', 'ar'])
    version: int = Field(default=0, ge=0)
    _words = field_validator('maintenance_message')(localized)


def defaults(db):
    # Initial editorial choices are server data. Owners can replace/reorder all
    # of them; clients receive only targets that exist in their live catalog.
    apps = visible_apps(db)
    # Internet opens the section that holds AirLink Company, wherever the owner put it.
    internet = next((a['parent'] for a in apps if a['id'] == 'airlink-company' and a.get('parent')), '')
    hotels = next((a['parent'] for a in apps if a['id'] == 'hotels' and a.get('parent')), '')
    # Food opens the section that holds Restaurant, so every food app shows there.
    food = next((a['parent'] for a in apps if a['id'] == 'restaurant' and a.get('parent')), '')
    # Pharmacy opens the section that holds the Pharmacy app, with every pharmacy in it.
    pharmacy = next((a['parent'] for a in apps if a['id'] == 'pharmacy' and a.get('parent')), '')
    choices = [
        ('taxi', 'Taxiu', 'Taxiu', 'Taxiu', 'Taxiu', 'zos', 'taxi', 0),
        ('bus', 'Bus', 'پاس', 'پاس', 'حافلة', 'zos', 'bus', 1),
        ('delivery', 'Delivery', 'گەهاندن', 'گەیاندن', 'التوصيل', 'delivery', 'app', 2),
        ('airport', 'Airport', 'فڕۆکەخانە', 'فڕۆکەخانە', 'المطار', 'flights', 'app', 3),
        ('hotels', 'Motel & Hotel', 'مۆتێل و هوتێل', 'مۆتێل و هوتێل', 'الموتيلات والفنادق', hotels, 'section', 4),
        ('internet', 'Internet', 'ئینتەرنێت', 'ئینتەرنێت', 'الإنترنت', internet, 'section', 5),
        ('market', 'Market', 'مارکێت', 'مارکێت', 'السوق', 'market', 'app', 6),
        ('pharmacy', 'Pharmacy', 'دەرمانخانە', 'دەرمانخانە', 'الصيدلية', pharmacy or 'pharmacy', 'section' if pharmacy else 'app', 7),
        ('food', 'Food', 'خوارن', 'خواردن', 'الطعام', food or 'restaurant', 'section' if food else 'app', 8),
        ('jobs', 'Jobs', 'کار', 'کار', 'الوظائف', 'jobs', 'app', 9),
        ('wallet', 'Wallet', 'جزدان', 'جزدان', 'المحفظة', '', 'wallet', 10),
        ('apps', 'More Apps', 'ئەپێن دی', 'ئەپی زیاتر', 'المزيد', '', 'apps', 11),
    ]
    ids = {a['id'] for a in apps if a.get('mode') != 'soon'}
    shortcuts = [dict(id=i, name=dict(zip(('en', 'ku', 'ckb', 'ar'), (en, ku, ckb, ar))),
                      app_id=app, action=action, illustration=icon)
                 for i, en, ku, ckb, ar, app, action, icon in choices if app in ids or action in ('wallet', 'apps')]
    return ShellConfig(shortcuts=shortcuts, popular=[i for i in ['airport', 'taxi', 'bus', 'hotels'] if i in {s['id'] for s in shortcuts}]).model_dump()


def config(db):
    data = read(db, CONFIG_KEY, defaults(db))
    ids = {a['id'] for a in saved_apps(db)['apps']}
    data['home_visibility'] = {key: value for key, value in data.get('home_visibility', {}).items() if key in ids}
    return data


@router.get('/config')
def public_config(response: Response, db=Depends(get_db)):
    data = config(db)
    ids = {a['id'] for a in visible_apps(db)}
    data['shortcuts'] = [s for s in data['shortcuts'] if
                         (not s['app_id'] or s['app_id'] in ids) and data['home_visibility'].get(s['app_id']) is not False]
    response.headers['Cache-Control'] = 'no-store'
    if data.get('use_popularity'):
        popular = db.query(KssAppVisit.app_id, func.sum(KssAppVisit.count)).group_by(KssAppVisit.app_id).order_by(func.sum(KssAppVisit.count).desc()).limit(20).all()
        data['popular'] = [s['id'] for a, _ in popular for s in data['shortcuts'] if s['app_id'] == a][:8]
    return {**data, 'refresh_seconds': 60}


@router.get('/manage')
def manage_config(ctx=Depends(owner_only), db=Depends(get_db)):
    return config(db)


@router.post('/assets', status_code=201)
async def upload_shortcut_logo(files: list[UploadFile] = File(...), ctx=Depends(owner_only), db=Depends(get_db)):
    return await upload_image(files=files, ctx=ctx, db=db)


@router.put('/manage')
def save_config(data: ShellConfig, ctx=Depends(owner_only), db=Depends(get_db)):
    current = config(db)
    if current['version'] != data.version:
        raise HTTPException(409, 'Settings changed. Reload before saving.')
    ids = {a['id'] for a in saved_apps(db)['apps']}
    if not set(data.home_visibility) <= ids:
        raise HTTPException(422, 'Choose existing sections and apps for the home screen.')
    if len({s.id for s in data.shortcuts}) != len(data.shortcuts) or any(s.app_id and s.app_id not in ids for s in data.shortcuts):
        raise HTTPException(422, 'Choose unique shortcuts and existing applications.')
    if any(s.action in ('app', 'taxi', 'bus') and not s.app_id for s in data.shortcuts):
        raise HTTPException(422, 'Choose an application for this shortcut.')
    if any(s.action in ('taxi', 'bus') and s.app_id != 'zos' for s in data.shortcuts):
        raise HTTPException(422, 'Ride shortcuts must use Transport.')
    sections = {a['id'] for a in saved_apps(db)['apps'] if a['mode'] == 'section'}
    if any((s.action == 'section') != (s.app_id in sections) for s in data.shortcuts):
        raise HTTPException(422, 'Section shortcuts must open a section, and app shortcuts an app.')
    if not set(data.popular) <= {s.id for s in data.shortcuts} or not data.languages:
        raise HTTPException(422, 'Choose existing shortcuts and at least one language.')
    row = db.get(ZosSetting, CONFIG_KEY)
    result = {**data.model_dump(mode='json'), 'version': data.version + 1}
    previous = {s['id']: s for s in current['shortcuts']}
    for shortcut, output in zip(data.shortcuts, result['shortcuts']):
        # Older owner editors omit this new field. Explicit empty text removes it.
        if 'icon_image' not in shortcut.model_fields_set:
            output['icon_image'] = previous.get(shortcut.id, {}).get('icon_image', '')
        picture = output['icon_image']
        if picture and not db.get(ZosAdvertisementAsset, picture[len(IMAGE_PREFIX):]):
            raise HTTPException(422, 'The product image is no longer available. Upload it again.')
    if 'home_visibility' not in data.model_fields_set:
        result['home_visibility'] = current['home_visibility']
    stage_setting(db, CONFIG_KEY, row.value if row else None, result)
    audit(db, ctx.staff.id, 'shell.publish', detail={'version': result['version']})
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, 'Settings changed. Reload before saving.')
    return result


def profile(db, customer):
    row = db.get(KssCustomerProfile, customer.id)
    if not row:
        row = KssCustomerProfile(customer_id=customer.id, preferences={}, version=0)
        db.add(row)
        try:
            db.commit()
        except IntegrityError:
            db.rollback()
            row = db.get(KssCustomerProfile, customer.id)
    return row


class Preferences(StrictInput):
    favorites: list[str] = Field(default_factory=list, max_length=200)
    shortcuts: list[str] = Field(default_factory=list, max_length=60)
    language: Literal['en', 'ku', 'ckb', 'ar'] = 'en'
    appearance: Literal['system', 'day', 'night'] = 'system'
    hide_balance: bool = False
    version: int = Field(ge=0)


@router.get('/me')
def me(customer=Depends(zos_customer), db=Depends(get_db)):
    row = profile(db, customer)
    notifications = personal_notifications(db, customer.id)
    unread = notifications.filter(KssNotification.created_at > row.notifications_seen).count() if row.notifications_seen else notifications.count()
    return {**customer_view(customer), 'avatar': row.avatar,
            'preferences': row.preferences, 'version': row.version,
            'unread': unread,
            'recent': [v.app_id for v in db.query(KssAppVisit).filter_by(customer_id=customer.id).order_by(KssAppVisit.last_at.desc()).limit(12)],
            'bookings': db.query(ZosOrder).filter_by(customer_id=customer.id).count() + db.query(KssFlightOrder).filter_by(customer_id=customer.id).count(),
            'orders': db.query(KssOrder).filter_by(customer_id=customer.id).count()}


@router.put('/preferences')
def preferences(data: Preferences, customer=Depends(zos_customer), db=Depends(get_db)):
    row = profile(db, customer)
    existing_shortcuts = (row.preferences or {}).get('shortcuts', [])
    if 'shortcuts' in data.model_fields_set and data.shortcuts != existing_shortcuts:
        raise HTTPException(403, 'Only the owner can customize the home screen.')
    ids = {a['id'] for a in visible_apps(db)}
    if 'zos' in ids:
        ids.add('kss-taxi')
    if not set(data.favorites) <= ids:
        raise HTTPException(422, 'An application is no longer available. Refresh the catalog.')
    # Retain legacy values for older clients, but Home now follows owner config.
    values = {**data.model_dump(exclude={'version', 'shortcuts'}), 'shortcuts': existing_shortcuts}
    changed = db.execute(update(KssCustomerProfile).where(KssCustomerProfile.customer_id == customer.id, KssCustomerProfile.version == data.version).values(preferences=values, version=data.version + 1)).rowcount
    if changed != 1:
        db.rollback()
        raise HTTPException(409, 'Preferences changed on another device. Refresh and try again.')
    db.commit()
    return me(customer, db)


class ProfileInput(StrictInput):
    name: str = Field(min_length=1, max_length=80)
    avatar: Optional[str] = Field(default=None, max_length=350000)

    @field_validator('avatar')
    @classmethod
    def image(cls, value):
        if not value:
            return None
        try:
            header, encoded = value.split(',', 1)
            if header not in ('data:image/png;base64', 'data:image/jpeg;base64', 'data:image/webp;base64'):
                raise ValueError()
            raw = base64.b64decode(encoded, validate=True)
            with Image.open(BytesIO(raw)) as picture:
                if picture.width * picture.height > 16000000:
                    raise ValueError()
                picture.thumbnail((256, 256))
                out = BytesIO()
                picture.convert('RGB').save(out, 'JPEG', quality=85)
            return 'data:image/jpeg;base64,' + base64.b64encode(out.getvalue()).decode()
        except (ValueError, OSError, UnidentifiedImageError):
            raise ValueError('Choose a PNG, JPEG or WebP profile photo smaller than 250 KB.')


@router.put('/profile')
def edit_profile(data: ProfileInput, customer=Depends(zos_customer), db=Depends(get_db)):
    row = profile(db, customer)
    customer.name = data.name.strip()
    if not customer.name:
        raise HTTPException(422, 'Write your name.')
    if 'avatar' in data.model_fields_set:
        row.avatar = data.avatar
    audit(db, customer.id, 'profile.update', kind='customer')
    db.commit()
    return me(customer, db)


class PasswordInput(StrictInput):
    current: str = Field(max_length=128)
    password: str = Field(min_length=8, max_length=128)


@router.post('/password')
def password(data: PasswordInput, request: Request, customer=Depends(zos_customer), db=Depends(get_db)):
    rate(request, 'kss-password', customer.id)
    if not customer.password_hash or not verify_password(data.current, customer.password_hash):
        raise HTTPException(400, 'The current password is incorrect. Google accounts use their Google security settings.')
    customer.password_hash = hasher.hash(data.password)
    db.query(ZosSession).filter_by(kind='customer', subject_id=customer.id).delete(synchronize_session=False)
    audit(db, customer.id, 'password.change', kind='customer')
    db.commit()
    return {'ok': True, 'sign_in_again': True}


@router.post('/visits/{app_id}')
def visit(app_id: str, customer=Depends(zos_customer), db=Depends(get_db)):
    available_app(db, app_id)
    row = db.get(KssAppVisit, (customer.id, app_id))
    if row:
        # At most one counted launch each minute, and atomic increments.
        if aware(row.last_at) < aware(now()) - timedelta(minutes=1):
            db.execute(update(KssAppVisit).where(KssAppVisit.customer_id == customer.id, KssAppVisit.app_id == app_id, KssAppVisit.last_at == row.last_at).values(count=KssAppVisit.count + 1, last_at=now()))
    else:
        db.add(KssAppVisit(customer_id=customer.id, app_id=app_id))
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
    return {'ok': True}


@router.get('/activity')
def activity(customer=Depends(zos_customer), db=Depends(get_db)):
    rides = [dict(id=str(o.id), kind='taxi', status=o.status, title=o.pickup_name + ' → ' + o.destination_name, amount_iqd=o.price, created_at=o.created_at, app_id='zos') for o in db.query(ZosOrder).filter_by(customer_id=customer.id).order_by(ZosOrder.created_at.desc()).limit(100)]
    orders = [dict(id=o.id, kind='order', status=o.status, title=o.app_id, amount_iqd=o.total_iqd, created_at=o.created_at, app_id=o.app_id) for o in db.query(KssOrder).filter_by(customer_id=customer.id).order_by(KssOrder.created_at.desc()).limit(100)]
    flights = [dict(id=o.id, kind='flight', status=o.status, title=o.booking_reference or 'Flight Tickets', amount_iqd=o.amount, created_at=o.created_at, app_id='flights') for o in db.query(KssFlightOrder).filter_by(customer_id=customer.id).order_by(KssFlightOrder.created_at.desc()).limit(100)]
    from .models import KssServiceBooking
    services = [dict(id=o.id,kind=o.kind,status=o.status,title=o.app_id,amount_iqd=o.total_iqd,created_at=o.created_at,app_id=o.app_id) for o in db.query(KssServiceBooking).filter_by(customer_id=customer.id).order_by(KssServiceBooking.created_at.desc()).limit(100)]
    return {'activity': sorted(rides + orders + flights + services, key=lambda o: o['created_at'], reverse=True)}


class NotificationInput(StrictInput):
    title: dict[str, str]
    text: dict[str, str] = Field(default_factory=blank)
    app_id: str = Field(default='', max_length=31)
    _words = field_validator('title', 'text')(localized)


def notification_view(row):
    return {'id': row.id, **row.content, 'app_id': row.app_id, 'created_at': row.created_at, 'enabled': row.enabled}


@router.get('/notifications')
def notifications(customer=Depends(zos_customer), db=Depends(get_db)):
    return {'notifications': [notification_view(n) for n in personal_notifications(db,customer.id).order_by(KssNotification.created_at.desc()).limit(100)]}


@router.post('/notifications/seen')
def seen(customer=Depends(zos_customer), db=Depends(get_db)):
    profile(db, customer).notifications_seen = now()
    db.commit()
    return {'ok': True}


@router.post('/notifications/manage', status_code=201)
def publish_notification(data: NotificationInput, ctx=Depends(owner_only), db=Depends(get_db)):
    if not data.title['en'].strip():
        raise HTTPException(422, 'Write a notification title.')
    if data.app_id:
        available_app(db, data.app_id)
    row = KssNotification(content=data.model_dump(exclude={'app_id'}), app_id=data.app_id)
    db.add(row)
    audit(db, ctx.staff.id, 'notification.publish')
    db.commit()
    return notification_view(row)


@router.delete('/notifications/manage/{notification_id}')
def withdraw_notification(notification_id: str, ctx=Depends(owner_only), db=Depends(get_db)):
    row = db.get(KssNotification, notification_id)
    if not row:
        raise HTTPException(404, 'Notification not found')
    row.enabled = False
    audit(db, ctx.staff.id, 'notification.withdraw', notification_id)
    db.commit()
    return {'ok': True}


@router.get('/report')
def report(ctx=Depends(owner_only), db=Depends(get_db)):
    apps = saved_apps(db)['apps']
    return {'customers': db.query(ZosCustomer).count(), 'apps': sum(a['mode'] != 'section' for a in apps),
            'sectors': sum(a['mode'] == 'section' for a in apps), 'orders': db.query(KssOrder).count(),
            'bookings': db.query(ZosOrder).count() + db.query(KssFlightOrder).count(),
            'usage': [dict(app_id=a, launches=int(n)) for a, n in db.query(KssAppVisit.app_id, func.sum(KssAppVisit.count)).group_by(KssAppVisit.app_id).order_by(func.sum(KssAppVisit.count).desc()).all()],
            'notifications': [notification_view(n) for n in db.query(KssNotification).order_by(KssNotification.created_at.desc()).limit(100)]}


@router.get('/customers')
def customers(q: str = '', offset: int = 0, ctx=Depends(owner_only), db=Depends(get_db)):
    rows = db.query(ZosCustomer)
    if q:
        term = '%' + q[:80].replace('%', '').replace('_', '') + '%'
        rows = rows.filter(ZosCustomer.name.ilike(term) | ZosCustomer.phone.ilike(term) | ZosCustomer.email.ilike(term))
    return {'total': rows.count(), 'customers': [{**customer_view(c), 'disabled': bool((db.get(KssCustomerProfile, c.id) or KssCustomerProfile()).disabled)} for c in rows.order_by(ZosCustomer.created_at.desc()).offset(max(0, offset)).limit(50)]}


@router.get('/audit')
def audit_log(offset: int = 0, ctx=Depends(owner_only), db=Depends(get_db)):
    return {'entries': [dict(id=a.id, actor_id=a.actor_id, actor_kind=a.actor_kind, action=a.action, subject=a.subject, detail=a.detail, created_at=a.created_at) for a in db.query(KssAudit).order_by(KssAudit.created_at.desc()).offset(max(0, offset)).limit(100)]}


class QrInput(StrictInput):
    code: str = Field(min_length=1, max_length=512)


@router.post('/qr/resolve')
def resolve_qr(data: QrInput, customer=Depends(zos_customer), db=Depends(get_db)):
    uri = urlparse(data.code.strip())
    if uri.scheme != 'kss' or uri.query or uri.fragment or uri.username or uri.password:
        raise HTTPException(422, 'This is not a supported KSS QR code.')
    kind, identity = uri.netloc, uri.path.removeprefix('/')
    if '/' in identity or not identity:
        raise HTTPException(422, 'Invalid KSS code')
    if kind in ('app', 'service'):
        app = available_app(db, identity)
        return {'kind': 'app', 'app_id': app['id'], 'name': app.get('name', {})}
    if kind == 'pay':
        from .kss_wallet import payment_request_view
        return payment_request_view(db, identity, customer)
    if kind == 'reservation':
        from .kss_services import own_booking, booking_view
        row = own_booking(db, identity, customer)
        return {'kind':kind,'id':row.id,'app_id':row.app_id,'status':row.status,'reference':booking_view(db,row)['tracking_number']}
    if kind in ('booking', 'ticket', 'order', 'taxi'):
        model = KssOrder if kind == 'order' else ZosOrder if kind == 'taxi' else KssFlightOrder
        row = db.get(model, int(identity) if kind == 'taxi' and identity.isdigit() else identity)
        if not row or row.customer_id != customer.id:
            raise HTTPException(404, 'This booking is not available to your account.')
        if kind == 'ticket' and not row.booking_reference:
            raise HTTPException(409, 'A ticket has not been issued for this booking.')
        return {'kind': kind, 'id': str(row.id), 'status': row.status,
                'reference': getattr(row, 'booking_reference', None),
                'app_id': row.app_id if kind == 'order' else 'zos' if kind == 'taxi' else 'flights'}
    raise HTTPException(422, 'Unsupported KSS QR code type')


class CustomerStatus(StrictInput):
    disabled: bool


@router.put('/customers/{customer_id}/status')
def customer_status(customer_id: str, data: CustomerStatus, ctx=Depends(owner_only), db=Depends(get_db)):
    customer = db.get(ZosCustomer, customer_id)
    if not customer:
        raise HTTPException(404, 'Customer not found')
    profile(db, customer).disabled = data.disabled
    if data.disabled:
        db.query(ZosSession).filter_by(kind='customer', subject_id=customer_id).delete(synchronize_session=False)
    audit(db, ctx.staff.id, 'customer.disable' if data.disabled else 'customer.enable', customer_id)
    db.commit()
    return {'id': customer_id, 'disabled': data.disabled}


def personal_notifications(db,customer_id):
    recipient=KssNotification.content['recipient_id'].as_string()
    return db.query(KssNotification).filter(KssNotification.enabled==True,or_(recipient.is_(None),recipient==customer_id))

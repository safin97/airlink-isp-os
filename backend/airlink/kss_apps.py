"""KSS sections, apps and items, with scoped manager creation and editing.

The app list is one KSS setting; each app's items are another setting. Both use
version checks. Manager app creation and automatic assignment commit together.
Pictures use the existing scoped upload at /api/zos/airlink/assets.
"""
import json
import re
from datetime import datetime
from typing import Literal, Optional
from uuid import uuid4
from urllib.parse import urlparse
from fastapi import APIRouter, Depends, File, HTTPException, Response, UploadFile
from pydantic import Field, field_validator, model_validator
from sqlalchemy import update
from sqlalchemy.exc import IntegrityError
from .db import get_db
from .kss_ads import IMAGE_PREFIX, moment, uploaded_picture
from .models import ZosAdvertisementAsset, ZosSetting, ZosStaff, now
from .security import aware, bearer
from .zos import office, owner_only, zos_customer
from .zos_advertisements import KSS_MANAGERS_KEY, StrictInput, blank, localized, runs_apps, upload_image

router = APIRouter(prefix='/api/zos/kss/apps', tags=['KSS apps'])
APPS_KEY = 'kss_apps'
ITEMS_PREFIX = 'kss_items:'
# Apps with their own pages: they can be renamed, hidden and moved, not changed.
BUILT_IN = {'airlink-company', 'zos'}
APP_ID = re.compile(r'^[a-z0-9][a-z0-9-]{1,30}$')
ICONS = {'store', 'restaurant', 'cafe', 'pharmacy', 'market', 'cut', 'factory', 'work', 'delivery', 'solar',
         'apartment', 'home', 'hotel', 'flight', 'car', 'school', 'hospital', 'gym', 'phone', 'shopping',
         'build', 'pets', 'event', 'star'}
COLORS = {'blue', 'yellow', 'orange', 'purple', 'sky', 'green', 'pink', 'gold', 'teal', 'lime', 'cyan',
          'peach', 'lavender', 'red', 'grey'}
LINK = re.compile(r'^(https?://[^\s]{3,300}|tel:\+?[0-9 ]{5,20})$')
PHONE = re.compile(r'^\+?[0-9 ]{5,20}$')
MAX_PHOTOS = 8


class KssBusinessDetails(StrictInput):
    """Business information belongs to the app, not each photo/price item."""
    details: Optional[dict[str, str]] = None
    phone: str = Field(default='', max_length=20)
    whatsapp: str = Field(default='', max_length=20)
    address: dict[str, str] = Field(default_factory=blank)
    lat: Optional[float] = Field(default=None, ge=-90, le=90)
    lng: Optional[float] = Field(default=None, ge=-180, le=180)
    offer_text: dict[str, str] = Field(default_factory=blank)
    offer_ends: Optional[datetime] = None

    _business_words = field_validator('address', 'offer_text')(localized)

    @field_validator('details')
    @classmethod
    def detail_words(cls, value):
        # Enough room to retain the details of all 300 legacy items.
        if value is not None and (set(value) != set(blank()) or any(
                not isinstance(v, str) or len(v) > 600000 for v in value.values())):
            raise ValueError('Provide app details in all four languages.')
        return {k: v.strip() for k, v in value.items()} if value is not None else None

    @field_validator('phone', 'whatsapp')
    @classmethod
    def phone_number(cls, value):
        if value and not PHONE.match(value):
            raise ValueError('Write a phone number, for example +9647501234567.')
        return value

    @field_validator('offer_ends')
    @classmethod
    def dated(cls, value):
        if value and value.tzinfo is None:
            raise ValueError('Dates must include their time zone.')
        return value

    @model_validator(mode='after')
    def business_valid(self):
        if (self.lat is None) != (self.lng is None):
            raise ValueError('Choose the location on the map.')
        if self.offer_ends and not self.offer_text['en']:
            raise ValueError('Write the offer text.')
        return self


class KssPresentation(StrictInput):
    icon_image: str = Field(default='', max_length=80)
    cover_image: str = Field(default='', max_length=80)
    illustration: Optional[int] = Field(default=None, ge=0, le=11)
    _images = field_validator('icon_image', 'cover_image')(lambda cls, value: uploaded_picture(value))


class KssPublishing(KssPresentation):
    active: bool = True
    featured: bool = False
    maintenance: bool = False
    access: Literal['public', 'authenticated'] = 'public'
    languages: list[Literal['en', 'ku', 'ckb', 'ar']] = Field(default_factory=lambda: ['en', 'ku', 'ckb', 'ar'])
    route: Literal['', 'taxi', 'bus', 'airlink', 'wallet'] = ''
    integration: Literal['none', 'catalog', 'transport', 'flights', 'airlink', 'fib'] = 'none'
    integration_reference: str = Field(default='', pattern=r'^[a-zA-Z0-9_-]{0,80}$')

    @field_validator('languages')
    @classmethod
    def supported(cls, value):
        if not value or len(value) != len(set(value)):
            raise ValueError('Choose at least one supported language without duplicates.')
        return value


class KssApp(KssBusinessDetails, KssPublishing):
    id: str = Field(default='', max_length=31)
    name: dict[str, str] = Field(default_factory=blank)
    description: dict[str, str] = Field(default_factory=blank)
    icon: str = Field(default='', max_length=20)
    color: str = Field(default='', max_length=20)
    mode: Literal['section', 'built-in', 'items', 'link', 'embedded', 'internal', 'flights', 'soon'] = 'soon'
    link: str = Field(default='', max_length=310)
    hidden: bool = False
    # Apps belong to a root section; items retain their existing app IDs.
    parent: str = Field(default='', max_length=31)
    source_app: str = Field(default='', max_length=31)

    _words = field_validator('name', 'description')(localized)

    @model_validator(mode='after')
    def valid(self):
        if self.id and not APP_ID.match(self.id):
            raise ValueError('Use small letters, numbers and - for the app id.')
        if self.icon and self.icon not in ICONS:
            raise ValueError('Choose an icon from the list.')
        if self.color and self.color not in COLORS:
            raise ValueError('Choose a colour from the list.')
        if (self.mode == 'built-in') != (self.id in BUILT_IN):
            raise ValueError('Only AirLink Company and Transport are built-in apps.')
        if (not self.id or self.id.startswith('app-')) and not self.name['en']:
            raise ValueError('Write the English name of the new app.')
        if self.mode == 'link' and not LINK.match(self.link):
            raise ValueError('Write a website (https://…) or phone (tel:…) link.')
        if self.mode == 'embedded':
            parsed = urlparse(self.link)
            if parsed.scheme != 'https' or not parsed.hostname or parsed.username or parsed.password or parsed.port not in (None, 443):
                raise ValueError('Embedded apps require a public HTTPS website without credentials.')
            host = parsed.hostname.lower()
            if '.' not in host or host.endswith(('.local', '.internal', '.localhost')) or host.replace('.', '').isdigit() or ':' in host:
                raise ValueError('Choose a public HTTPS website.')
        if self.mode == 'internal' and not self.route:
            raise ValueError('Choose an existing internal KSS service.')
        adapters = {
            'catalog': (self.mode == 'items', self.id),
            'transport': (self.id == 'zos' or self.mode == 'internal' and self.route in ('taxi', 'bus'), 'zos'),
            'flights': (self.mode == 'flights', 'kss_flights'),
            'airlink': (self.id == 'airlink-company' or self.mode == 'internal' and self.route == 'airlink', 'airlink'),
            'fib': (self.mode == 'internal' and self.route == 'wallet', 'shared_fib'),
            'none': (True, ''),
        }
        valid, reference = adapters[self.integration]
        if not valid or self.integration_reference and self.integration_reference != reference:
            raise ValueError('Choose the registered server integration for this service. Custom providers need a server adapter.')
        object.__setattr__(self, 'integration_reference', reference)
        return self


class KssAppsInput(StrictInput):
    apps: list[KssApp]
    version: int = Field(default=0, ge=0)


class KssAppDetailsInput(KssBusinessDetails, KssPresentation):
    """Managers edit their app's presentation, not its type or access rules."""
    name: dict[str, str]
    description: dict[str, str]
    icon: str = Field(default='', max_length=20)
    color: str = Field(default='', max_length=20)
    link: str = Field(default='', max_length=310)
    version: int = Field(ge=0)

    _words = field_validator('name', 'description')(localized)


class KssAppCreateInput(KssBusinessDetails, KssPresentation):
    name: dict[str, str]
    description: dict[str, str] = Field(default_factory=blank)
    icon: str = Field(default='', max_length=20)
    color: str = Field(default='', max_length=20)
    mode: Literal['items', 'link', 'flights', 'soon'] = 'items'
    link: str = Field(default='', max_length=310)
    parent: str = Field(min_length=2, max_length=31)

    _words = field_validator('name', 'description')(localized)


class ItemOption(StrictInput):
    id: str = Field(pattern=r'^[a-z0-9-]{1,32}$')
    name: dict[str, str]
    price_iqd: int = Field(default=0, ge=0, le=1000000)
    _words = field_validator('name')(localized)


class KssItem(StrictInput):
    id: str = Field(default='', max_length=36)
    # Legacy metadata is retained for existing orders and older clients.
    # New items need only photos and a price.
    name: dict[str, str] = Field(default_factory=blank)
    text: dict[str, str] = Field(default_factory=blank)
    price_iqd: Optional[int] = Field(default=None, ge=0, le=1000000000)
    # The first photo; kept for older pages. New pages read images.
    image: str = Field(default='', max_length=80)
    images: list[str] = Field(default_factory=list, max_length=MAX_PHOTOS)
    whatsapp: str = Field(default='', max_length=20)
    address: dict[str, str] = Field(default_factory=blank)
    lat: Optional[float] = Field(default=None, ge=-90, le=90)
    lng: Optional[float] = Field(default=None, ge=-180, le=180)
    # An offer: a lower price, a few words such as "Buy 2, get 1 free", and when it ends.
    offer_price_iqd: Optional[int] = Field(default=None, ge=0, le=1000000000)
    offer_text: dict[str, str] = Field(default_factory=blank)
    offer_ends: Optional[datetime] = None
    available: bool = True
    category: str = Field(default='', max_length=80)
    stock: Optional[int] = Field(default=None, ge=0, le=1000000)
    prescription_required: bool = False
    options: list[ItemOption] = Field(default_factory=list, max_length=30)
    # Manager accounts the owner chose to edit this item. Set only by the owner.
    managers: list[str] = Field(default_factory=list, max_length=50)

    _words = field_validator('name', 'text', 'address', 'offer_text')(localized)

    @field_validator('offer_ends')
    @classmethod
    def timezone_required(cls, value):
        if value and value.tzinfo is None:
            raise ValueError('Dates must include their time zone.')
        return value
    _image = field_validator('image')(lambda cls, value: uploaded_picture(value))

    @field_validator('images')
    @classmethod
    def photos(cls, value):
        for picture in value:
            if not picture or uploaded_picture(picture) != picture:
                raise ValueError('Choose an uploaded picture.')
        if len(set(value)) != len(value):
            raise ValueError('The same photo is added twice.')
        return value

    @field_validator('whatsapp')
    @classmethod
    def whatsapp_number(cls, value):
        if value and not PHONE.match(value):
            raise ValueError('Write a phone number, for example +9647501234567.')
        return value

    @model_validator(mode='after')
    def named(self):
        if len({o.id for o in self.options}) != len(self.options):
            raise ValueError("Choose unique option IDs.")
        if (self.lat is None) != (self.lng is None):
            raise ValueError('Choose the location on the map.')
        if self.offer_price_iqd is not None and (self.price_iqd is None or self.offer_price_iqd >= self.price_iqd):
            raise ValueError('The offer price must be lower than the price.')
        if self.offer_ends and self.offer_price_iqd is None and not self.offer_text['en']:
            raise ValueError('Write the offer price or the offer text.')
        # One list of photos: an older page may send only image.
        if not self.images and self.image:
            object.__setattr__(self, 'images', [self.image])
        object.__setattr__(self, 'image', self.images[0] if self.images else '')
        return self


class ManagersInput(StrictInput):
    managers: dict[str, list[str]] = Field(default_factory=dict, max_length=200)
    version: int = Field(default=0, ge=0)


class KssOneItemInput(StrictInput):
    item: KssItem
    version: int = Field(default=0, ge=0)


class KssItemsInput(StrictInput):
    items: list[KssItem] = Field(default_factory=list, max_length=300)
    phone: str = Field(default='', max_length=20)
    whatsapp: str = Field(default='', max_length=20)
    version: int = Field(default=0, ge=0)

    @field_validator('phone', 'whatsapp')
    @classmethod
    def phone_number(cls, value):
        if value and not PHONE.match(value):
            raise ValueError('Write a phone number, for example +9647501234567.')
        return value


def read(db, key, empty):
    row = db.get(ZosSetting, key)
    try:
        data = json.loads(row.value) if row and row.value else {}
    except ValueError:
        data = {}
    return {**empty, **data}


def write(db, key, data):
    row = db.get(ZosSetting, key)
    if row:
        row.value = json.dumps(data, ensure_ascii=False)
    else:
        db.add(ZosSetting(key=key, value=json.dumps(data, ensure_ascii=False)))
    db.commit()
    return data


def section_catalog(apps):
    """Present legacy categories as sections without changing app/item IDs.

    This is a read-only compatibility view until the owner next saves. Existing
    apps, orders, items and manager assignments stay under their original IDs.
    """
    roots = [a for a in apps if not a.get('parent')]
    ids = {a['id'] for a in apps}
    result = []
    for root in roots:
        children = [a for a in apps if a.get('parent') == root['id']]
        if root.get('mode') == 'section':
            result.extend([dict(root), *[dict(a) for a in children]])
            continue
        stem = ('section-' + root['id'])[:31]
        section_id, suffix = stem, 1
        while section_id in ids:
            section_id = stem[:26] + '-' + str(suffix)
            suffix += 1
        ids.add(section_id)
        result.append({**root, 'id': section_id, 'mode': 'section', 'parent': '',
                       'source_app': root['id'], 'link': '', 'integration': 'none', 'integration_reference': '', 'route': ''})
        result.append({**root, 'parent': section_id})
        result.extend({**a, 'parent': section_id} for a in children)
    return result


def saved_apps(db):
    data = read(db, APPS_KEY, {'apps': [], 'version': 0})
    return {**data, 'apps': [business_details(db, a) for a in section_catalog(data['apps'])]}


def business_details(db, app):
    """Read-through migration: retain old item information in editable app details.

    Never choose one conflicting item contact/location over another. Shared
    values become app fields; different values stay in the app's detail text.
    Saving app details makes this view permanent, without deleting source data.
    """
    if app.get('mode') != 'items' or app.get('details') is not None:
        return app
    data = saved_items(db, app['id'])
    # Hidden item descriptions must not become public business information.
    items = [item for item in data['items'] if item.get('available', True)]
    result = {**app, 'details': blank()}
    for key in ('phone', 'whatsapp'):
        values = list(dict.fromkeys(i[key] for i in items if i.get(key)))
        result[key] = app.get(key) or data.get(key) or (values[0] if len(values) == 1 else '')
    addresses = [i['address'] for i in items if any((i.get('address') or {}).values())]
    if not any((app.get('address') or {}).values()) and addresses and all(a == addresses[0] for a in addresses):
        result['address'] = addresses[0]
    places = {(i.get('lat'), i.get('lng')) for i in items if i.get('lat') is not None and i.get('lng') is not None}
    if app.get('lat') is None and len(places) == 1:
        result['lat'], result['lng'] = next(iter(places))
    for lang in blank():
        blocks = []
        for item in items:
            parts = []
            for key in ('name', 'text', 'address'):
                words = item.get(key) or {}
                if key == 'address' and words == result.get('address'):
                    continue
                value = words.get(lang) or words.get('en') or ''
                if value and value not in parts:
                    parts.append(value)
            if item.get('whatsapp') and item['whatsapp'] != result.get('whatsapp'):
                parts.append('WhatsApp: ' + item['whatsapp'])
            if item.get('lat') is not None and (item.get('lat'), item.get('lng')) != (result.get('lat'), result.get('lng')):
                parts.append(f"{item['lat']}, {item.get('lng')}")
            offer = current_offer(item)
            words = offer.get('offer_text') or {}
            text = words.get(lang) or words.get('en') or ''
            if text:
                parts.append(text + (f" ({item['offer_ends'][:10]})" if item.get('offer_ends') else ''))
            block = '\n'.join(parts)
            if block and block not in blocks:
                blocks.append(block)
        result['details'][lang] = '\n\n'.join(blocks)
    return result


def saved_items(db, app_id):
    return read(db, ITEMS_PREFIX + app_id, {'items': [], 'phone': '', 'whatsapp': '', 'version': 0})


def items_app(db, app_id):
    """The app, if it is one whose items are shown to customers."""
    return next((a for a in saved_apps(db)['apps'] if a['id'] == app_id and a['mode'] == 'items'), None)


@router.get('')
def public_apps(response: Response, db=Depends(get_db)):
    """The owner's app list. Empty until the owner first saves it: the page then uses its own list."""
    data = saved_apps(db)
    response.headers['Cache-Control'] = 'no-store'
    hidden = {a['id'] for a in data['apps'] if a.get('hidden') or not a.get('active', True)}
    return {'apps': [a for a in data['apps'] if a['id'] not in hidden and a.get('parent', '') not in hidden],
            'saved': data['version'] > 0}


@router.get('/manage')
def manage_apps(ctx=Depends(owner_only), db=Depends(get_db)):
    return saved_apps(db)


@router.put('/manage')
def save_apps(data: KssAppsInput, ctx=Depends(owner_only), db=Depends(get_db)):
    snapshot = db.get(ZosSetting, APPS_KEY)
    before_value = snapshot.value if snapshot else None
    current = saved_apps(db)
    if data.version != current['version']:
        raise HTTPException(409, 'The app list changed. Reload before saving.')
    apps = []
    for app in data.apps:
        previous = next((a for a in current['apps'] if a['id'] == app.id), {})
        kept = {key: previous[key] for key in (KssBusinessDetails.model_fields.keys() | KssPublishing.model_fields.keys()) if key in previous}
        item = KssApp.model_validate({**kept, **app.model_dump(mode='json', exclude_unset=True)}).model_dump(mode='json')
        item['id'] = app.id or 'app-' + uuid4().hex[:8]
        apps.append(item)
    ids = [a['id'] for a in apps]
    if len(set(ids)) != len(ids):
        raise HTTPException(422, 'Two apps have the same id.')
    if not BUILT_IN <= set(ids):
        raise HTTPException(422, 'AirLink Company and Transport cannot be deleted; hide them instead.')
    by_id = {a['id']: a for a in apps}
    for app in apps:
        if not app['parent']:
            continue
        parent = by_id.get(app['parent'])
        if not parent or parent['id'] == app['id']:
            raise HTTPException(422, 'The app it is inside was not found.')
        # Accept the old item-category format, then normalize it below.
        if parent['mode'] not in ('section', 'items') or parent['parent']:
            raise HTTPException(422, 'Choose a section for this app.')
        if app['mode'] == 'section':
            raise HTTPException(422, 'Sections belong on the KSS home page.')
        if parent['mode'] == 'items' and app['mode'] not in ('items', 'link'):
            raise HTTPException(422, 'An app inside an app shows items or a link.')
    organized = section_catalog(apps)
    for entry in organized:
        validate_artwork(db, entry)
    from .kss_superapp import audit
    audit(db, ctx.staff.id, 'catalog.publish', detail={'version': current['version'] + 1, 'count': len(organized)})
    stage_setting(db, APPS_KEY, before_value, {'apps': organized, 'version': current['version'] + 1})
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, 'The app list changed. Reload before saving.')
    return saved_apps(db)


OFFER_FIELDS = ('offer_price_iqd', 'offer_text', 'offer_ends')


def current_offer(item):
    """The item as customers see it: an offer that has ended is left out."""
    ends = item.get('offer_ends')
    if ends and moment(ends) <= aware(now()):
        return {k: v for k, v in item.items() if k not in OFFER_FIELDS}
    return item


def assignable_app_ids(db):
    return [a['id'] for a in saved_apps(db)['apps'] if a['mode'] != 'section']


def saved_managers(db):
    return read(db, KSS_MANAGERS_KEY, {'managers': {}, 'version': 0})


class ManagerPanelInput(StrictInput):
    title: dict[str, str] = Field(default_factory=blank)
    message: dict[str, str] = Field(default_factory=blank)
    accent: Literal['blue', 'teal', 'purple', 'orange'] = 'blue'
    modules: list[Literal['orders', 'items', 'shop', 'services', 'flights']] = Field(
        default_factory=lambda: ['shop', 'items', 'orders', 'services', 'flights'], max_length=5)
    version: int = Field(default=0, ge=0)
    _words = field_validator('title', 'message')(localized)

    @field_validator('modules')
    @classmethod
    def unique_modules(cls, value):
        if len(value) != len(set(value)):
            raise ValueError('Choose each dashboard tool only once.')
        return value


def manager_panel(db, app_id):
    return read(db, 'kss_manager_panel:' + app_id, ManagerPanelInput().model_dump())


def panel_app(db, app_id):
    if app_id not in assignable_app_ids(db):
        raise HTTPException(404, 'App not found')


@router.get('/{app_id}/panel')
def get_manager_panel(app_id: str, ctx=Depends(owner_only), db=Depends(get_db)):
    panel_app(db, app_id)
    return manager_panel(db, app_id)


@router.put('/{app_id}/panel')
def save_manager_panel(app_id: str, data: ManagerPanelInput, ctx=Depends(owner_only), db=Depends(get_db)):
    """Dashboard presentation only; assignments and permissions stay separate."""
    panel_app(db, app_id)
    key = 'kss_manager_panel:' + app_id
    row = db.get(ZosSetting, key)
    before = row.value if row else None
    current = manager_panel(db, app_id)
    if data.version != current['version']:
        raise HTTPException(409, 'The manager panel changed. Reload before saving.')
    result = {**data.model_dump(), 'version': data.version + 1}
    from .kss_superapp import audit
    try:
        stage_setting(db, key, before, result)
        audit(db, ctx.staff.id, 'manager_panel.update', detail={'app_id': app_id, 'version': result['version']})
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, 'The manager panel changed. Reload before saving.')
    return result


def stage_setting(db, key, before, data):
    """Stage one setting without committing, rejecting a concurrent change."""
    value = json.dumps(data, ensure_ascii=False)
    if before is None:
        db.add(ZosSetting(key=key, value=value))
    else:
        changed = db.execute(update(ZosSetting).where(
            ZosSetting.key == key, ZosSetting.value == before,
        ).values(value=value).execution_options(synchronize_session=False)).rowcount
        if changed != 1:
            db.rollback()
            raise HTTPException(409, 'The app list changed. Try saving again.')


def validate_artwork(db, app):
    for key in ('icon_image', 'cover_image'):
        picture = app.get(key)
        if picture and not db.get(ZosAdvertisementAsset, picture[len(IMAGE_PREFIX):]):
            raise HTTPException(422, 'An uploaded app image was not found.')


@router.post('/assets', status_code=201)
async def upload_app_artwork(files: list[UploadFile] = File(...), ctx=Depends(office), db=Depends(get_db)):
    # Managers can create an app before they have any assignments. Keep the
    # advertisement upload permissions unchanged and reuse its image processing.
    if ctx.staff.role not in ('owner', 'manager'):
        raise HTTPException(403, 'Only owners and managers can upload app artwork.')
    return await upload_image(files=files, ctx=ctx, db=db)


@router.post('', status_code=201)
def create_app(data: KssAppCreateInput, ctx=Depends(office), db=Depends(get_db)):
    if ctx.staff.role not in ('owner', 'manager'):
        raise HTTPException(403, 'Only owners and managers can add apps.')
    current = saved_apps(db)
    section = next((a for a in current['apps'] if a['id'] == data.parent and a['mode'] == 'section'), None)
    if not section or (section.get('hidden') and ctx.staff.role != 'owner'):
        raise HTTPException(422, 'Choose an available section for this app.')
    app_id = 'app-' + uuid4().hex[:24]
    try:
        app = KssApp.model_validate({**data.model_dump(mode='json'), 'id': app_id}).model_dump(mode='json')
    except ValueError:
        raise HTTPException(422, 'Check the app name, icon, colour and link.')
    validate_artwork(db, app)
    catalog_before = db.get(ZosSetting, APPS_KEY).value
    next_apps = section_catalog([*current['apps'], app])
    # The app and its automatic manager assignment are one transaction.
    if ctx.staff.role == 'manager':
        row = db.get(ZosSetting, KSS_MANAGERS_KEY)
        grants_before = row.value if row else None
        grants = saved_managers(db)
        managers = {key: list(ids) for key, ids in grants['managers'].items()}
        if ctx.staff.id not in managers and len(managers) >= 200:
            raise HTTPException(422, 'The manager assignment limit has been reached.')
        managers.setdefault(ctx.staff.id, []).append(app_id)
    try:
        stage_setting(db, APPS_KEY, catalog_before, {
            'apps': next_apps, 'version': current['version'] + 1,
        })
        if ctx.staff.role == 'manager':
            stage_setting(db, KSS_MANAGERS_KEY, grants_before, {
                'managers': managers, 'version': grants['version'] + 1,
            })
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, 'The app list changed. Try saving again.')
    return {'app': {**app, 'scope': 'owner' if ctx.staff.role == 'owner' else 'app'},
            'version': current['version'] + 1}


def item_ids_for(db, app_id, staff):
    """The items of this app the owner chose this manager for."""
    if staff.role != 'manager':
        return set()
    return {i['id'] for i in saved_items(db, app_id)['items'] if staff.id in (i.get('managers') or [])}


def scope(db, app_id, staff):
    """'owner', 'app' (all items), 'items' (only chosen items) or None."""
    if not items_app(db, app_id):
        raise HTTPException(404, 'This app has no items.')
    if staff.role == 'owner':
        return 'owner'
    if app_id in runs_apps(db, staff):
        return 'app'
    return 'items' if item_ids_for(db, app_id, staff) else None


def items_editor(app_id: str, ctx=Depends(office), db=Depends(get_db)):
    """The owner, or a manager the owner gave this app to."""
    if scope(db, app_id, ctx.staff) in ('owner', 'app'):
        return ctx
    raise HTTPException(403, 'This app was not given to your account')


def check_pictures(db, entry):
    for picture in entry.images:
        if not db.get(ZosAdvertisementAsset, picture[len(IMAGE_PREFIX):]):
            raise HTTPException(422, 'A picture was not found. Upload it again.')


def check_managers(db, ids):
    for staff_id in set(ids):
        staff = db.get(ZosStaff, staff_id)
        if not staff or staff.role != 'manager':
            raise HTTPException(422, 'Items can be given only to manager accounts.')


@router.get('/managers')
def manager_apps(ctx=Depends(owner_only), db=Depends(get_db)):
    return saved_managers(db)


@router.put('/managers')
def save_manager_apps(data: ManagersInput, ctx=Depends(owner_only), db=Depends(get_db)):
    current = saved_managers(db)
    if data.version != current['version']:
        raise HTTPException(409, 'The managers changed. Reload before saving.')
    apps = set(assignable_app_ids(db))
    managers = {}
    for staff_id, ids in data.managers.items():
        if not ids:
            continue
        staff = db.get(ZosStaff, staff_id)
        if not staff or staff.role != 'manager':
            raise HTTPException(422, 'Apps can be given only to manager accounts.')
        if len(set(ids)) != len(ids) or not set(ids) <= apps:
            raise HTTPException(422, 'Choose existing apps, not sections.')
        managers[staff_id] = ids
    from .kss_superapp import audit
    audit(db, ctx.staff.id, 'managers.assign', detail={'version': current['version'] + 1})
    return write(db, KSS_MANAGERS_KEY, {'managers': managers, 'version': current['version'] + 1})


@router.get('/mine')
def my_apps(ctx=Depends(office), db=Depends(get_db)):
    """All assigned apps, plus item apps with individually assigned items."""
    owner = ctx.staff.role == 'owner'
    given = set(runs_apps(db, ctx.staff))
    apps = []
    catalog = saved_apps(db)['apps']
    for app in catalog:
        if app['mode'] == 'section':
            continue
        level = 'owner' if owner else 'app' if app['id'] in given else None
        if not level and app['mode'] == 'items' and item_ids_for(db, app['id'], ctx.staff):
            level = 'items'
        if level:
            apps.append({**app, 'scope': level, 'panel': manager_panel(db, app['id'])})
    can_create = ctx.staff.role in ('owner', 'manager')
    return {'owner': owner, 'apps': apps, 'can_create': can_create,
            'can_withdraw': ctx.staff.role in ('owner', 'manager') and ctx.can('wallet_withdrawals'),
            'sections': [a for a in catalog if can_create and a['mode'] == 'section'
                         and (owner or not a.get('hidden'))]}


def assigned_app(db, app_id, staff):
    data = saved_apps(db)
    app = next((a for a in data['apps'] if a['id'] == app_id and a['mode'] != 'section'), None)
    if app is None:
        raise HTTPException(404, 'App not found')
    if staff.role != 'owner' and app_id not in runs_apps(db, staff):
        raise HTTPException(403, 'This app was not given to your account')
    return data, app


@router.get('/{app_id}/manage')
def manage_one_app(app_id: str, ctx=Depends(office), db=Depends(get_db)):
    data, app = assigned_app(db, app_id, ctx.staff)
    return {'app': app, 'version': data['version']}


@router.put('/{app_id}/manage')
def save_one_app(app_id: str, data: KssAppDetailsInput, ctx=Depends(office), db=Depends(get_db)):
    stored = db.get(ZosSetting, APPS_KEY)
    before = stored.value if stored else None
    current, app = assigned_app(db, app_id, ctx.staff)
    if current['version'] != data.version:
        raise HTTPException(409, 'The app list changed. Reload before saving.')
    changes = data.model_dump(mode='json', exclude={'version'}, exclude_unset=True)
    changes['link'] = data.link if app['mode'] in ('link', 'embedded') else app.get('link', '')
    try:
        updated = KssApp.model_validate({**app, **changes}).model_dump(mode='json')
    except ValueError:
        raise HTTPException(422, 'Check the app name, icon, colour and link.')
    validate_artwork(db, updated)
    from .kss_superapp import audit
    audit(db, ctx.staff.id, 'app.edit', app_id)
    saved = {
        'apps': [updated if a['id'] == app_id else a for a in current['apps']],
        'version': current['version'] + 1,
    }
    stage_setting(db, APPS_KEY, before, saved)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, 'The app list changed. Reload before saving.')
    return {'app': updated, 'version': saved['version']}


@router.get('/{app_id}/items')
def public_items(app_id: str, response: Response, credentials=Depends(bearer), db=Depends(get_db)):
    check_app_access(db, app_id, credentials)
    app = items_app(db, app_id)
    if not app:
        raise HTTPException(404, 'This app has no items.')
    data = saved_items(db, app_id)
    response.headers['Cache-Control'] = 'no-store'
    return {'items': [{**{k: v for k, v in current_offer(i).items() if k != 'managers'},
                       'name': item_name(i, app)}
                      for i in data['items'] if i.get('available')],
            'app': current_offer(app),
            'phone': app.get('phone', data['phone']), 'whatsapp': app.get('whatsapp', data['whatsapp'])}


def item_name(item, app):
    """Keep order snapshots identifiable when the item has no user-entered name."""
    if (item.get('name') or {}).get('en'):
        return item['name']
    names = app.get('name') or blank()
    return {lang: (names.get(lang) or names.get('en') or app['id']) + ' · ' + item['id'][:6]
            for lang in blank()}


def item_changes(entry, previous=None):
    """Photo/price-only clients leave legacy details and access settings intact."""
    changes = entry.model_dump(mode='json', exclude_unset=True)
    # Keep the two photo formats synchronized, including removing every photo.
    if 'images' in entry.model_fields_set or 'image' in entry.model_fields_set:
        changes.update(image=entry.image, images=entry.images)
    merged = {**(previous or {}), **changes}
    # An explicitly changed price replaces an old discount. A photo-only edit
    # retains its original pricing and expiration date.
    if previous and 'price_iqd' in changes and 'offer_price_iqd' not in changes:
        merged.update(offer_price_iqd=None)
        if not (merged.get('offer_text') or {}).get('en'):
            merged['offer_ends'] = None
    return KssItem.model_validate(merged).model_dump(mode='json')


@router.get('/{app_id}/items/manage')
def manage_items(app_id: str, ctx=Depends(office), db=Depends(get_db)):
    if not APP_ID.match(app_id):
        raise HTTPException(404, 'App not found')
    level = scope(db, app_id, ctx.staff)
    if not level:
        raise HTTPException(403, 'This app was not given to your account')
    data = saved_items(db, app_id)
    if level == 'items':
        mine = item_ids_for(db, app_id, ctx.staff)
        data = {**data, 'items': [i for i in data['items'] if i['id'] in mine]}
    return {**data, 'scope': level}


@router.put('/{app_id}/items/manage')
def save_items(app_id: str, data: KssItemsInput, ctx=Depends(items_editor), db=Depends(get_db)):
    if not any(a['id'] == app_id for a in saved_apps(db)['apps']):
        raise HTTPException(404, 'Save the app in the app list first.')
    current = saved_items(db, app_id)
    if data.version != current['version']:
        raise HTTPException(409, 'The items changed. Reload before saving.')
    owner = ctx.staff.role == 'owner'
    before = {i['id']: i for i in current['items']}
    items = []
    for entry in data.items:
        check_pictures(db, entry)
        item = item_changes(entry, before.get(entry.id))
        item['id'] = entry.id or str(uuid4())
        if owner:
            check_managers(db, item['managers'])
        else:
            # Only the owner chooses who edits an item.
            item['managers'] = before.get(item['id'], {}).get('managers') or []
        items.append(item)
    if len({i['id'] for i in items}) != len(items):
        raise HTTPException(422, 'Two items have the same id.')
    return {**write(db, ITEMS_PREFIX + app_id, {'items': items, 'phone': data.phone, 'whatsapp': data.whatsapp,
                                                'version': current['version'] + 1}),
            'scope': 'owner' if owner else 'app'}


@router.post('/{app_id}/items/manage', status_code=201)
def create_item(app_id: str, data: KssOneItemInput, ctx=Depends(office), db=Depends(get_db)):
    """Add one item without replacing other managers' items or app settings."""
    level = scope(db, app_id, ctx.staff)
    if not level:
        raise HTTPException(403, 'This app was not given to your account')
    if data.item.id:
        raise HTTPException(422, 'New items cannot specify an existing id.')
    current = saved_items(db, app_id)
    if data.version != current['version']:
        raise HTTPException(409, 'The items changed. Reload before saving.')
    if len(current['items']) >= 300:
        raise HTTPException(422, 'Use no more than 300 items in an app.')
    check_pictures(db, data.item)
    item = {**item_changes(data.item), 'id': str(uuid4())}
    if level == 'owner':
        check_managers(db, item['managers'])
    else:
        # Item-scoped managers keep access to the new item only. App managers
        # continue to use their app assignment, so revocation still removes access.
        item['managers'] = [ctx.staff.id] if level == 'items' else []
    row = db.get(ZosSetting, ITEMS_PREFIX + app_id)
    updated = {**current, 'items': [*current['items'], item], 'version': current['version'] + 1}
    try:
        stage_setting(db, ITEMS_PREFIX + app_id, row.value if row else None, updated)
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, 'The items changed. Reload before saving.')
    if level == 'items':
        updated = {**updated, 'items': [i for i in updated['items']
                                      if ctx.staff.id in (i.get('managers') or [])]}
    return {**updated, 'scope': level}


@router.put('/{app_id}/items/manage/{item_id}')
def save_one_item(app_id: str, item_id: str, data: KssOneItemInput, ctx=Depends(office), db=Depends(get_db)):
    """A manager chosen for one item changes that item only."""
    level = scope(db, app_id, ctx.staff)
    if not level or (level == 'items' and item_id not in item_ids_for(db, app_id, ctx.staff)):
        raise HTTPException(403, 'This item was not given to your account')
    current = saved_items(db, app_id)
    if data.version != current['version']:
        raise HTTPException(409, 'The items changed. Reload before saving.')
    index = next((n for n, i in enumerate(current['items']) if i['id'] == item_id), None)
    if index is None:
        raise HTTPException(404, 'Item not found')
    check_pictures(db, data.item)
    item = {**item_changes(data.item, current['items'][index]), 'id': item_id}
    if level == 'owner':
        check_managers(db, item['managers'])
    else:
        item['managers'] = current['items'][index].get('managers') or []
    items = [*current['items']]
    items[index] = item
    saved = {**current, 'items': items, 'version': current['version'] + 1}
    row = db.get(ZosSetting, ITEMS_PREFIX + app_id)
    stage_setting(db, ITEMS_PREFIX + app_id, row.value, saved)
    db.commit()
    if level == 'items':
        mine = item_ids_for(db, app_id, ctx.staff)
        saved = {**saved, 'items': [i for i in saved['items'] if i['id'] in mine]}
    return {**saved, 'scope': level}


def check_app_access(db, app_id, credentials=None, customer=None):
    from .kss_superapp import available_app, config
    if config(db).get('maintenance'):
        raise HTTPException(503, 'KSS services are undergoing maintenance.')
    app = available_app(db, app_id)
    if app.get('access') == 'authenticated' and customer is None:
        zos_customer(credentials, db)
    return app


def check_service_open(db, app_id):
    """Apply publishing controls to legacy entry points without creating a catalog."""
    from .kss_superapp import config
    if config(db).get('maintenance'):
        raise HTTPException(503, 'KSS services are undergoing maintenance.')
    row = db.get(ZosSetting, APPS_KEY)
    if row and any(a['id'] == app_id for a in saved_apps(db)['apps']):
        check_app_access(db, app_id, customer=True)

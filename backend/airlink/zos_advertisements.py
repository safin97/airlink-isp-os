"""Public AirLink promotions, managed only by the existing KSS owner."""
import json
from datetime import datetime
from io import BytesIO
from typing import Optional, Literal
from uuid import UUID
from fastapi import APIRouter, Depends, File, HTTPException, Response, UploadFile
from PIL import Image, UnidentifiedImageError
from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator
from sqlalchemy import select, update, delete
from .db import get_db
from .models import ZosAdvertisement, ZosAdvertisementAsset, ZosAirLinkPackage, ZosSetting, now
from .security import aware, current_user
from .zos import office, owner_only

# Which KSS apps each manager runs: {"managers": {staff id: [app ids]}, "version": n}.
KSS_MANAGERS_KEY = 'kss_app_managers'


def runs_apps(db, staff):
    """The app ids a manager was given; the owner is not listed here."""
    if staff.role != 'manager':
        return []
    row = db.get(ZosSetting, KSS_MANAGERS_KEY)
    try:
        data = json.loads(row.value) if row and row.value else {}
    except ValueError:
        data = {}
    return list((data.get('managers') or {}).get(staff.id) or [])


def edits_some_item(db, staff):
    """True when the owner chose this manager for at least one item."""
    if staff.role != 'manager':
        return False
    for row in db.scalars(select(ZosSetting).where(ZosSetting.key.like('kss_items:%'))):
        try:
            items = json.loads(row.value or '{}').get('items') or []
        except ValueError:
            continue
        if any(staff.id in (item.get('managers') or []) for item in items):
            return True
    return False


def picture_uploader(ctx=Depends(office), db=Depends(get_db)):
    """The owner, or a manager who runs an app or an item, may upload pictures."""
    if ctx.staff.role != 'owner' and not runs_apps(db, ctx.staff) and not edits_some_item(db, ctx.staff):
        raise HTTPException(403, 'Only the KSS owner can do this')
    return ctx

router = APIRouter(prefix='/api/zos/airlink', tags=['AirLink advertisements'])
LANGUAGES = {'en', 'ku', 'ckb', 'ar'}
BUILTIN_IMAGES = {'asset:litebeam-m5.png', 'asset:tenda-f3.png', 'asset:ethernet-cable.png', ''}
CONTACTS = {'phones': ['07501033002', '07501033004'],
            'telephone': ['+9647501033002', '+9647501033004'],
            'whatsapp': 'https://wa.me/9647501033002'}


class StrictInput(BaseModel):
    model_config = ConfigDict(extra='forbid', str_strip_whitespace=True)


def localized(value):
    if set(value) != LANGUAGES or any(not isinstance(v, str) or len(v) > 400 for v in value.values()):
        raise ValueError('Provide English, Badini, Sorani and Arabic text (maximum 400 characters each).')
    return {k: v.strip() for k, v in value.items()}


class OfferItem(StrictInput):
    name: dict[str, str]
    quantity: int = Field(ge=1, le=10000)
    unit: Literal['item', 'm', 'month'] = 'item'
    image: str = Field(default='', max_length=160)

    _names = field_validator('name')(localized)

    @field_validator('image')
    @classmethod
    def image_reference(cls, value):
        if value in BUILTIN_IMAGES:
            return value
        prefix = '/api/zos/airlink/assets/'
        if value.startswith(prefix):
            try:
                if str(UUID(value[len(prefix):])) == value[len(prefix):]:
                    return value
            except ValueError:
                pass
        raise ValueError('Choose an uploaded product image.')


class AdvertisementInput(StrictInput):
    title: dict[str, str]
    description: dict[str, str]
    price_iqd: int = Field(ge=1, le=1000000000)
    items: list[OfferItem] = Field(min_length=1, max_length=12)
    enabled: bool = False
    claims_verified: bool = False
    verification_note: str = Field(default='', max_length=2000)
    starts_at: Optional[datetime] = None
    expires_at: Optional[datetime] = None
    version: Optional[int] = Field(default=None, ge=1)

    _titles = field_validator('title', 'description')(localized)

    @field_validator('starts_at', 'expires_at')
    @classmethod
    def timezone_required(cls, value):
        if value and value.tzinfo is None:
            raise ValueError('Dates must include their time zone.')
        return value

    @model_validator(mode='after')
    def publishing(self):
        if self.starts_at and self.expires_at and self.starts_at >= self.expires_at:
            raise ValueError('Expiration must be after the start date.')
        if self.enabled:
            if not self.claims_verified or not self.verification_note:
                raise ValueError('Confirm the offer claims and record their source before publishing.')
            if not all(self.title.values()) or any(not all(item.name.values()) for item in self.items):
                raise ValueError('Published offers need a title and item names in all four languages.')
        return self


def available(row, instant):
    return (row.enabled and row.claims_verified and
            (not row.starts_at or aware(row.starts_at) <= instant) and
            (not row.expires_at or aware(row.expires_at) > instant))


def view(row, admin=False):
    result = {'id': row.id, **row.content, 'version': row.version,
              'starts_at': aware(row.starts_at).isoformat() if row.starts_at else None,
              'expires_at': aware(row.expires_at).isoformat() if row.expires_at else None,
              'updated_at': aware(row.updated_at).isoformat()}
    if admin:
        result.update(enabled=row.enabled, claims_verified=row.claims_verified,
                      verification_note=row.verification_note,
                      published=available(row, now()))
    return result


def fields(data, actor):
    content = data.model_dump(mode='json', include={'title', 'description', 'price_iqd', 'items'})
    return dict(content=content, enabled=data.enabled, claims_verified=data.claims_verified,
                verification_note=data.verification_note, starts_at=data.starts_at,
                expires_at=data.expires_at, updated_by=actor.staff.id, updated_at=now())


def check_images(data, db):
    for item in data.items:
        if item.image.startswith('/api/') and not db.get(ZosAdvertisementAsset, item.image.rsplit('/', 1)[-1]):
            raise HTTPException(422, 'The product image is no longer available. Upload it again.')


# ---------- monthly packages ----------

PACKAGE_COLORS = ('blue', 'green', 'orange', 'purple', 'navy')
PACKAGE_ICONS = ('wifi', 'router', 'tower', 'home', 'business', 'bolt')


def blank():
    return {code: '' for code in LANGUAGES}


class PackageInput(StrictInput):
    name: dict[str, str]
    description: dict[str, str] = Field(default_factory=blank)
    # Only benefits the owner has checked; the page never adds its own.
    benefits: list[dict[str, str]] = Field(default_factory=list, max_length=8)
    price_iqd: int = Field(ge=1, le=1000000000)
    color: Literal[PACKAGE_COLORS] = 'blue'
    icon: Literal[PACKAGE_ICONS] = 'wifi'
    featured: bool = False
    badge: dict[str, str] = Field(default_factory=blank)
    enabled: bool = False
    sort: int = Field(default=0, ge=0, le=1000)
    version: Optional[int] = Field(default=None, ge=1)

    _texts = field_validator('name', 'description', 'badge')(localized)

    @field_validator('benefits')
    @classmethod
    def benefit_texts(cls, value):
        return [localized(benefit) for benefit in value]

    @model_validator(mode='after')
    def publishing(self):
        if not self.name['en']:
            raise ValueError('Give the package an English name.')
        if any(not benefit['en'] for benefit in self.benefits):
            raise ValueError('Each benefit needs English text.')
        if self.featured and not self.badge['en']:
            raise ValueError('Write the featured badge text.')
        return self


def package_view(row, admin=False):
    result = {'id': row.id, **row.content, 'price_iqd': row.price_iqd, 'sort': row.sort, 'version': row.version,
              'updated_at': aware(row.updated_at).isoformat()}
    if admin:
        result['enabled'] = row.enabled
    return result


def package_fields(data, staff_id=None):
    content = data.model_dump(mode='json', include={'name', 'description', 'benefits', 'color', 'icon',
                                                    'featured', 'badge'})
    return dict(content=content, price_iqd=data.price_iqd, enabled=data.enabled, sort=data.sort,
                updated_by=staff_id, updated_at=now())


def ordered_packages(db):
    return db.scalars(select(ZosAirLinkPackage).order_by(ZosAirLinkPackage.sort, ZosAirLinkPackage.price_iqd)).all()


def list_packages(db):
    return {'packages': [package_view(row, True) for row in ordered_packages(db)]}


def add_package(db, data, staff_id=None):
    row = ZosAirLinkPackage(**package_fields(data, staff_id), version=1)
    db.add(row)
    db.commit()
    return package_view(row, True)


def change_package(db, package_id, data, staff_id=None):
    if data.version is None:
        raise HTTPException(409, 'Reload this package before saving.')
    changed = db.execute(update(ZosAirLinkPackage).where(ZosAirLinkPackage.id == package_id,
                         ZosAirLinkPackage.version == data.version)
                         .values(**package_fields(data, staff_id), version=data.version + 1)).rowcount
    if not changed:
        db.rollback()
        raise HTTPException(409, 'This package changed or was deleted. Reload before saving.')
    db.commit()
    return package_view(db.get(ZosAirLinkPackage, package_id), True)


def drop_package(db, package_id, version):
    changed = db.execute(delete(ZosAirLinkPackage).where(ZosAirLinkPackage.id == package_id,
                         ZosAirLinkPackage.version == version)).rowcount
    if not changed:
        db.rollback()
        raise HTTPException(409, 'This package changed or was deleted. Reload before deleting.')
    db.commit()
    return Response(status_code=204)


# The KSS owner manages packages under /api/zos/airlink/packages ...
@router.get('/packages')
def packages(ctx=Depends(owner_only), db=Depends(get_db)):
    return list_packages(db)


@router.post('/packages', status_code=201)
def create_package(data: PackageInput, ctx=Depends(owner_only), db=Depends(get_db)):
    return add_package(db, data, ctx.staff.id)


@router.put('/packages/{package_id}')
def edit_package(package_id: str, data: PackageInput, ctx=Depends(owner_only), db=Depends(get_db)):
    return change_package(db, package_id, data, ctx.staff.id)


@router.delete('/packages/{package_id}', status_code=204)
def remove_package(package_id: str, version: int, ctx=Depends(owner_only), db=Depends(get_db)):
    return drop_package(db, package_id, version)


# ... and the AirLink OS owner manages the same packages under /api/airlink-packages.
os_router = APIRouter(prefix='/api/airlink-packages', tags=['AirLink packages'])


def os_owner(user=Depends(current_user)):
    # Prices customers see: never delegated through access roles.
    if user.role != 'owner':
        raise HTTPException(403, 'Only the AirLink OS owner can change AirLink packages')
    return user


@os_router.get('')
def os_packages(user=Depends(os_owner), db=Depends(get_db)):
    return list_packages(db)


@os_router.post('', status_code=201)
def os_create_package(data: PackageInput, user=Depends(os_owner), db=Depends(get_db)):
    return add_package(db, data)


@os_router.put('/{package_id}')
def os_edit_package(package_id: str, data: PackageInput, user=Depends(os_owner), db=Depends(get_db)):
    return change_package(db, package_id, data)


@os_router.delete('/{package_id}', status_code=204)
def os_remove_package(package_id: str, version: int, user=Depends(os_owner), db=Depends(get_db)):
    return drop_package(db, package_id, version)


# ---------- network coverage ----------

COVERAGE_KEY = 'airlink_coverage'


class CoverageInput(StrictInput):
    areas: list[dict[str, str]] = Field(default_factory=list, max_length=80)
    note: dict[str, str] = Field(default_factory=blank)
    version: int = Field(default=0, ge=0)

    _note = field_validator('note')(localized)

    @field_validator('areas')
    @classmethod
    def area_names(cls, value):
        areas = [localized(area) for area in value]
        if any(not area['en'] for area in areas):
            raise ValueError('Each area needs an English name.')
        return areas


def coverage(db):
    row = db.get(ZosSetting, COVERAGE_KEY)
    try:
        data = json.loads(row.value) if row and row.value else {}
    except ValueError:
        data = {}
    return {'areas': data.get('areas', []), 'note': data.get('note', blank()), 'version': data.get('version', 0)}


@router.get('/coverage')
def get_coverage(ctx=Depends(owner_only), db=Depends(get_db)):
    return coverage(db)


@router.put('/coverage')
def save_coverage(data: CoverageInput, ctx=Depends(owner_only), db=Depends(get_db)):
    current = coverage(db)
    if data.version != current['version']:
        raise HTTPException(409, 'The coverage list changed. Reload before saving.')
    saved = {'areas': data.areas, 'note': data.note, 'version': current['version'] + 1}
    row = db.get(ZosSetting, COVERAGE_KEY)
    if row:
        row.value = json.dumps(saved, ensure_ascii=False)
    else:
        db.add(ZosSetting(key=COVERAGE_KEY, value=json.dumps(saved, ensure_ascii=False)))
    db.commit()
    return saved


@router.get('/offers')
def public_offers(response: Response, db=Depends(get_db)):
    instant = now()
    rows = db.scalars(select(ZosAdvertisement).order_by(ZosAdvertisement.created_at.desc())).all()
    response.headers['Cache-Control'] = 'no-store'
    area = coverage(db)
    return {'offers': [view(row) for row in rows if available(row, instant)],
            'packages': [package_view(row) for row in ordered_packages(db) if row.enabled],
            'coverage': {'areas': area['areas'], 'note': area['note']},
            'contacts': CONTACTS, 'server_time': instant.isoformat(), 'refresh_seconds': 15}


@router.get('/advertisements')
def advertisements(ctx=Depends(owner_only), db=Depends(get_db)):
    return {'offers': [view(row, True) for row in db.scalars(select(ZosAdvertisement)
                     .order_by(ZosAdvertisement.created_at.desc()))]}


@router.post('/advertisements', status_code=201)
def create(data: AdvertisementInput, ctx=Depends(owner_only), db=Depends(get_db)):
    check_images(data, db)
    row = ZosAdvertisement(**fields(data, ctx))
    db.add(row)
    db.commit()
    return view(row, True)


@router.put('/advertisements/{offer_id}')
def edit(offer_id: str, data: AdvertisementInput, ctx=Depends(owner_only), db=Depends(get_db)):
    check_images(data, db)
    if data.version is None:
        raise HTTPException(409, 'Reload this offer before saving.')
    changed = db.execute(update(ZosAdvertisement).where(ZosAdvertisement.id == offer_id,
                         ZosAdvertisement.version == data.version)
                         .values(**fields(data, ctx), version=data.version + 1)).rowcount
    if not changed:
        db.rollback()
        raise HTTPException(409, 'This offer changed or was deleted. Reload before saving.')
    db.commit()
    return view(db.get(ZosAdvertisement, offer_id), True)


@router.delete('/advertisements/{offer_id}', status_code=204)
def remove(offer_id: str, version: int, ctx=Depends(owner_only), db=Depends(get_db)):
    changed = db.execute(delete(ZosAdvertisement).where(ZosAdvertisement.id == offer_id,
                         ZosAdvertisement.version == version)).rowcount
    if not changed:
        db.rollback()
        raise HTTPException(409, 'This offer changed or was deleted. Reload before deleting.')
    db.commit()
    return Response(status_code=204)


@router.post('/assets', status_code=201)
async def upload_image(files: list[UploadFile] = File(...), ctx=Depends(picture_uploader), db=Depends(get_db)):
    if len(files) != 1:
        raise HTTPException(422, 'Upload one image at a time.')
    raw = await files[0].read(8 * 1024 * 1024 + 1)
    if len(raw) > 8 * 1024 * 1024:
        raise HTTPException(413, 'Use an image smaller than 8 MB.')
    try:
        with Image.open(BytesIO(raw)) as source:
            if source.format not in ('PNG', 'JPEG', 'WEBP') or source.width * source.height > 24000000:
                raise ValueError()
            source.load()
            source.thumbnail((1600, 1600))
            output = BytesIO()
            source.convert('RGBA').save(output, format='WEBP', quality=88)
    except (UnidentifiedImageError, OSError, ValueError, Image.DecompressionBombError):
        raise HTTPException(422, 'Use a valid PNG, JPEG or WebP product image.') from None
    row = ZosAdvertisementAsset(data=output.getvalue(), mime='image/webp')
    db.add(row)
    db.commit()
    return {'image': '/api/zos/airlink/assets/' + row.id}


@router.get('/assets/{asset_id}')
def product_image(asset_id: str, db=Depends(get_db)):
    # Uploaded advertisement photography is public; identifiers are unguessable,
    # and there is no public asset index or caller-controlled filesystem path.
    row = db.get(ZosAdvertisementAsset, asset_id)
    if not row:
        raise HTTPException(404, 'Image not found')
    return Response(row.data, media_type=row.mime, headers={'Cache-Control': 'public, max-age=86400',
                    'X-Content-Type-Options': 'nosniff'})

"""KSS home-page and TV-screen advertisements, managed only by the KSS owner.

The whole list is one KSS setting (like the coverage list), saved with a
version number so two owners editing at once cannot overwrite each other.
Pictures use the existing owner-only upload at /api/zos/airlink/assets.
"""
import json
from datetime import datetime
from typing import Literal, Optional
from uuid import UUID, uuid4
from fastapi import APIRouter, Depends, HTTPException, Response
from pydantic import Field, field_validator, model_validator
from .db import get_db
from .models import ZosAdvertisementAsset, ZosSetting, now
from .security import aware
from .zos import owner_only
from .zos_advertisements import StrictInput, blank, localized

router = APIRouter(prefix='/api/zos/kss', tags=['KSS advertisements'])
ADS_KEY = 'kss_ads'
IMAGE_PREFIX = '/api/zos/airlink/assets/'
APPS = Literal['', 'airlink-company', 'transport']


def uploaded_picture(value):
    """'' or the address of a picture uploaded through /api/zos/airlink/assets."""
    if value == '':
        return value
    try:
        if value.startswith(IMAGE_PREFIX) and str(UUID(value[len(IMAGE_PREFIX):])) == value[len(IMAGE_PREFIX):]:
            return value
    except ValueError:
        pass
    raise ValueError('Choose an uploaded picture.')


class KssAd(StrictInput):
    id: str = Field(default='', max_length=36)
    title: dict[str, str]
    text: dict[str, str] = Field(default_factory=blank)
    image: str = Field(default='', max_length=80)
    app: str = Field(default='', pattern=r'^[a-z0-9-]{0,31}$')
    enabled: bool = True
    starts_at: Optional[datetime] = None
    expires_at: Optional[datetime] = None

    _words = field_validator('title', 'text')(localized)

    _image = field_validator('image')(lambda cls, value: uploaded_picture(value))

    @field_validator('starts_at', 'expires_at')
    @classmethod
    def timezone_required(cls, value):
        if value and value.tzinfo is None:
            raise ValueError('Dates must include their time zone.')
        return value

    @model_validator(mode='after')
    def complete(self):
        if not self.title['en']:
            raise ValueError('Write the English title.')
        if self.starts_at and self.expires_at and self.starts_at >= self.expires_at:
            raise ValueError('The end date must be after the start date.')
        return self


class KssAdsInput(StrictInput):
    ads: list[KssAd] = Field(default_factory=list, max_length=30)
    seconds_per_ad: int = Field(default=8, ge=4, le=60)
    version: int = Field(default=0, ge=0)


def saved_ads(db):
    row = db.get(ZosSetting, ADS_KEY)
    try:
        data = json.loads(row.value) if row and row.value else {}
    except ValueError:
        data = {}
    return {'ads': data.get('ads', []), 'seconds_per_ad': data.get('seconds_per_ad', 8),
            'version': data.get('version', 0)}


def moment(value):
    return aware(datetime.fromisoformat(value.replace('Z', '+00:00')))


def showing(ad, instant):
    if not ad.get('enabled'):
        return False
    start, end = ad.get('starts_at'), ad.get('expires_at')
    if start and moment(start) > instant:
        return False
    return not (end and moment(end) <= instant)


@router.get('/ads')
def public_ads(response: Response, db=Depends(get_db)):
    data, instant = saved_ads(db), now()
    response.headers['Cache-Control'] = 'no-store'
    ads = [{k: v for k, v in ad.items() if k not in ('enabled', 'starts_at', 'expires_at')}
           for ad in data['ads'] if showing(ad, instant)]
    return {'ads': ads, 'seconds_per_ad': data['seconds_per_ad'], 'refresh_seconds': 60}


@router.get('/ads/manage')
def manage_ads(ctx=Depends(owner_only), db=Depends(get_db)):
    return saved_ads(db)


@router.put('/ads/manage')
def save_ads(data: KssAdsInput, ctx=Depends(owner_only), db=Depends(get_db)):
    from .kss_apps import saved_apps, stage_setting
    snapshot = db.get(ZosSetting, ADS_KEY)
    before = snapshot.value if snapshot else None
    targets = {'', 'airlink-company', 'transport', 'zos'} | {a['id'] for a in saved_apps(db)['apps']}
    if any(ad.app not in targets for ad in data.ads):
        raise HTTPException(422, 'Choose an existing KSS application for the banner.')
    current = saved_ads(db)
    if data.version != current['version']:
        raise HTTPException(409, 'The ads changed. Reload before saving.')
    ads = []
    for ad in data.ads:
        if ad.image and not db.get(ZosAdvertisementAsset, ad.image[len(IMAGE_PREFIX):]):
            raise HTTPException(422, 'A picture was not found. Upload it again.')
        item = ad.model_dump(mode='json')
        item['id'] = ad.id or str(uuid4())
        ads.append(item)
    if len({ad['id'] for ad in ads}) != len(ads):
        raise HTTPException(422, 'Two ads have the same id.')
    saved = {'ads': ads, 'seconds_per_ad': data.seconds_per_ad, 'version': current['version'] + 1}
    from .kss_superapp import audit
    audit(db, ctx.staff.id, 'banners.publish', detail={'version': saved['version']})
    stage_setting(db, ADS_KEY, before, saved)
    from sqlalchemy.exc import IntegrityError
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, 'The ads changed. Reload before saving.')
    return saved

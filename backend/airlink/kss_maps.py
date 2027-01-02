"""Public OpenStreetMap configuration and bounded, cached Photon address search."""
import hashlib
import json
import math
import os
import time
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode, urlsplit
from urllib.request import Request as UrlRequest, build_opener, HTTPRedirectHandler

from fastapi import APIRouter, Depends, HTTPException, Query
from sqlalchemy import delete, select, update
from sqlalchemy.exc import IntegrityError
from .db import get_db
from .models import ZosSetting

router = APIRouter(prefix='/api/zos/maps', tags=['OpenStreetMap'])
TILE_URL = os.environ.get('KSS_OSM_TILE_URL', 'https://tile.openstreetmap.org/{z}/{x}/{y}.png')
SEARCH_URL = os.environ.get('KSS_PHOTON_URL', 'https://photon.komoot.io/api/')
USER_AGENT = 'KSS/1.0 (+https://kss.airlinkcom.online; OpenStreetMap search)'
CACHE_PREFIX = 'kss_osm_cache:'
GATE_KEY = 'kss_osm_search_usage'
DAILY_LIMIT = max(1, int(os.environ.get('KSS_MAP_SEARCH_DAILY_LIMIT', '1000')))


@router.get('/config')
def public_config():
    url = urlsplit(TILE_URL)
    if url.scheme != 'https' or not url.hostname or not all(x in TILE_URL for x in ('{z}', '{x}', '{y}')):
        raise HTTPException(503, 'The map provider configuration is invalid.')
    return {'provider': 'OpenStreetMap', 'tile_url': TILE_URL, 'max_zoom': 19,
            'attribution': os.environ.get('KSS_OSM_ATTRIBUTION', '© OpenStreetMap contributors'),
            'attribution_url': 'https://www.openstreetmap.org/copyright',
            'search_url': '/api/zos/maps/search', 'search_provider': 'Photon · OpenStreetMap',
            'routing_provider': 'OSRM · OpenStreetMap', 'requires_api_key': False}


def reserve_search(db):
    """A persisted global one-request/second limit across API workers."""
    stamp = time.time()
    day = time.strftime('%Y-%m-%d', time.gmtime(stamp))
    for _ in range(5):
        db.expire_all()
        row = db.get(ZosSetting, GATE_KEY)
        before = row.value if row else None
        saved = json.loads(before) if before else {}
        if stamp - saved.get('last', 0) < 1.1:
            raise HTTPException(429, 'Please wait a moment before searching again.', headers={'Retry-After': '2'})
        count = saved.get('count', 0) if saved.get('day') == day else 0
        if count >= DAILY_LIMIT:
            raise HTTPException(429, 'Address search has reached its daily limit. Choose a point on the map.')
        value = json.dumps({'last': stamp, 'day': day, 'count': count + 1})
        if row:
            if db.execute(update(ZosSetting).where(ZosSetting.key == GATE_KEY, ZosSetting.value == before)
                          .values(value=value)).rowcount != 1:
                db.rollback()
                continue
        else:
            db.add(ZosSetting(key=GATE_KEY, value=value))
        try:
            db.commit()
            return
        except IntegrityError:
            db.rollback()
    raise HTTPException(429, 'Please wait a moment before searching again.', headers={'Retry-After': '2'})


def photon(params):
    class NoRedirect(HTTPRedirectHandler):
        def redirect_request(self, *args, **kwargs):
            return None
    url = SEARCH_URL + ('&' if '?' in SEARCH_URL else '?') + urlencode(params)
    req = UrlRequest(url, headers={'User-Agent': USER_AGENT, 'Accept': 'application/json'})
    try:
        with build_opener(NoRedirect).open(req, timeout=10) as response:
            raw = response.read(1024 * 1024 + 1)
        if len(raw) > 1024 * 1024:
            raise ValueError('Oversized response')
        data = json.loads(raw)
        if not isinstance(data, dict) or not isinstance(data.get('features'), list):
            raise ValueError('Invalid response')
        return data['features']
    except (HTTPError, URLError, TimeoutError, OSError, ValueError):
        raise HTTPException(502, 'Address search is unavailable. Try again or choose a point on the map.')


def places(features):
    result = []
    seen = set()
    for feature in features[:30]:
        try:
            point, props = feature['geometry'], feature['properties']
            if not isinstance(point, dict) or not isinstance(props, dict):
                continue
            if point['type'] != 'Point':
                continue
            lng, lat = map(float, point['coordinates'][:2])
            if not (math.isfinite(lat) and math.isfinite(lng) and -90 <= lat <= 90 and -180 <= lng <= 180):
                continue
            name = str(props.get('name') or props.get('street') or props.get('city') or '').strip()[:120]
            if not name:
                continue
            parts = list(dict.fromkeys(str(props[k])[:120] for k in
                         ('housenumber', 'street', 'district', 'city', 'state', 'country') if props.get(k)))
            identity = (name, lat, lng)
            if identity in seen:
                continue
            seen.add(identity)
            result.append({'name': name, 'address': ', '.join(parts)[:350], 'lat': lat, 'lng': lng})
        except (TypeError, ValueError, KeyError, IndexError, OverflowError):
            continue
        if len(result) == 6:
            break
    return result


@router.get('/search')
def search(q: str = Query(min_length=3, max_length=120),
           lat: float = Query(default=37.144, ge=-90, le=90, allow_inf_nan=False),
           lng: float = Query(default=42.682, ge=-180, le=180, allow_inf_nan=False), db=Depends(get_db)):
    query = ' '.join(q.split())
    if len(query) < 3:
        raise HTTPException(422, 'Enter at least three characters.')
    # Approximate map center is sufficient for ranking; no GPS feed is sent.
    params = {'q': query, 'lat': round(lat, 3), 'lon': round(lng, 3), 'limit': 6}
    identity = json.dumps([SEARCH_URL, query.casefold(), params['lat'], params['lon']])
    # ZosSetting.key is VARCHAR(40) on production databases.
    cache_key = CACHE_PREFIX + hashlib.sha256(identity.encode()).hexdigest()[:40 - len(CACHE_PREFIX)]
    row = db.get(ZosSetting, cache_key)
    cached = json.loads(row.value) if row else {}
    if cached.get('expires', 0) > time.time():
        return cached['data']
    reserve_search(db)
    data = {'places': places(photon(params)), 'attribution': '© OpenStreetMap contributors', 'provider': 'Photon'}
    value = json.dumps({'expires': time.time() + 86400, 'data': data}, ensure_ascii=False)
    row = db.get(ZosSetting, cache_key)
    if row:
        row.value = value
    else:
        db.add(ZosSetting(key=cache_key, value=value))
    # Bound storage; expired entries are removed before older unexpired results.
    rows = list(db.scalars(select(ZosSetting).where(ZosSetting.key.startswith(CACHE_PREFIX, autoescape=True))))
    expired = [r.key for r in rows if json.loads(r.value).get('expires', 0) < time.time()]
    extra = sorted((r for r in rows if r.key not in expired), key=lambda r: json.loads(r.value).get('expires', 0))[:-499]
    remove = set(expired + [r.key for r in extra]) - {cache_key}
    if remove:
        db.execute(delete(ZosSetting).where(ZosSetting.key.in_(remove)))
    db.commit()
    return data

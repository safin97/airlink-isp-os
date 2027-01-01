"""Google Flights result adapter through SerpApi, with office-only purchasing.

Uses the provider's documented API; never automates Google pages or a purchase.
Only trip search fields go to the provider. Secrets remain on the server.
"""
import copy
import hashlib
import json
import re
import time
from collections import OrderedDict
from datetime import datetime, timedelta
from threading import Lock, BoundedSemaphore
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import Request, urlopen
from uuid import uuid4
from typing import Optional

from cryptography.fernet import InvalidToken
from fastapi import HTTPException
from pydantic import BaseModel, ConfigDict, Field
from sqlalchemy import update
from sqlalchemy.exc import IntegrityError

from .models import ZosSetting, now
from .security import cipher

KEY = 'kss_google_flights'
USAGE_KEY = 'kss_google_flights_usage'
SOURCE = 'google-flights'
OFFER_TTL = 1200
_cache = OrderedDict()
_cache_lock = Lock()
_slots = BoundedSemaphore(3)


class ConnectionInput(BaseModel):
    model_config = ConfigDict(extra='forbid')
    enabled: bool = False
    api_key: Optional[str] = Field(default=None, min_length=20, max_length=256, pattern=r'^[A-Za-z0-9_-]+$')
    clear_key: bool = False
    daily_limit: int = Field(default=50, ge=1, le=10000)
    version: int = Field(ge=0)


def read_connection(db):
    row = db.get(ZosSetting, KEY)
    return json.loads(row.value) if row and row.value else {}


def connection_view(db):
    saved = read_connection(db)
    usage = db.get(ZosSetting, USAGE_KEY)
    used = json.loads(usage.value) if usage and usage.value else {}
    return {'enabled': bool(saved.get('enabled')), 'key_saved': bool(saved.get('encrypted_key')),
            'daily_limit': saved.get('daily_limit', 50), 'version': saved.get('version', 0),
            'searches_today': used.get('count', 0) if used.get('day') == str(now().date()) else 0,
            'provider': 'SerpApi', 'currency': 'USD'}


def save_connection(db, data):
    row = db.get(ZosSetting, KEY)
    before = row.value if row else None
    saved = json.loads(before) if before else {}
    if data.version != saved.get('version', 0):
        raise HTTPException(409, 'Flight connection changed. Reload before saving.')
    if data.clear_key and data.api_key:
        raise HTTPException(422, 'Save a key or remove it, not both.')
    encrypted = '' if data.clear_key else saved.get('encrypted_key', '')
    if data.api_key:
        encrypted = cipher().encrypt(data.api_key.encode()).decode()
    if data.enabled and not encrypted:
        raise HTTPException(422, 'Add the SerpApi key before enabling Google Flights.')
    value = json.dumps({'enabled': data.enabled, 'encrypted_key': encrypted,
                       'daily_limit': data.daily_limit, 'version': data.version + 1})
    if row:
        changed = db.execute(update(ZosSetting).where(ZosSetting.key == KEY, ZosSetting.value == before).values(value=value)).rowcount
        if changed != 1:
            raise HTTPException(409, 'Flight connection changed. Reload before saving.')
    else:
        db.add(ZosSetting(key=KEY, value=value))
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, 'Flight connection changed. Reload before saving.')
    db.expire_all()
    with _cache_lock:
        _cache.clear()
    return connection_view(db)


def active_connection(db):
    cfg = read_connection(db)
    if not cfg.get('enabled') or not cfg.get('encrypted_key'):
        raise HTTPException(503, 'Google Flights is not connected yet. You can request a flight from the manager.')
    return cfg


def spend_search(db, limit):
    """Persist an atomic daily cap, including failed provider attempts."""
    for _ in range(5):
        db.expire_all()
        row = db.get(ZosSetting, USAGE_KEY)
        before = row.value if row else None
        used = json.loads(before) if before else {}
        count = used.get('count', 0) if used.get('day') == str(now().date()) else 0
        if count >= limit:
            raise HTTPException(429, 'The daily flight search limit has been reached. Please contact the manager.')
        value = json.dumps({'day': str(now().date()), 'count': count + 1})
        if row:
            changed = db.execute(update(ZosSetting).where(ZosSetting.key == USAGE_KEY, ZosSetting.value == before).values(value=value)).rowcount
            if not changed:
                db.rollback()
                continue
        else:
            db.add(ZosSetting(key=USAGE_KEY, value=value))
        try:
            db.commit()
            return
        except IntegrityError:
            db.rollback()
    raise HTTPException(429, 'Flight search is busy. Please try again shortly.')


def airport_code(value):
    value = value.strip()
    match = re.search(r'\(([A-Za-z]{3})\)$', value)
    code = match[1] if match else value
    if not re.fullmatch(r'[A-Za-z]{3}', code):
        raise HTTPException(422, 'Choose an airport suggestion or enter its three-letter airport code.')
    return code.upper()


def provider_request(params, api_key):
    # urllib does not log request URLs (the provider requires the key as a query parameter).
    request = Request('https://serpapi.com/search.json?' + urlencode({**params, 'api_key': api_key}),
                      headers={'Accept': 'application/json', 'User-Agent': 'KSS-ALFlightTicket/1.0'})
    try:
        with urlopen(request, timeout=20) as response:
            raw = response.read(2_000_001)
        if len(raw) > 2_000_000:
            raise ValueError()
        result = json.loads(raw)
    except HTTPError as exc:
        if exc.code == 429:
            raise HTTPException(503, 'The flight provider search allowance is exhausted. Please contact the manager.') from None
        if exc.code in (401, 403):
            raise HTTPException(503, 'The flight connection needs attention from the owner.') from None
        raise HTTPException(502, 'Google Flights results could not be loaded. Try again shortly.') from None
    except (URLError, TimeoutError, OSError, ValueError):
        raise HTTPException(502, 'Google Flights results could not be loaded. Try again shortly.') from None
    if not isinstance(result, dict) or result.get('error') or not isinstance(result.get('search_metadata', {}), dict) or result.get('search_metadata', {}).get('status') == 'Error':
        raise HTTPException(502, 'Google Flights results could not be loaded. Try again shortly.')
    return result


def seal(payload):
    return cipher().encrypt(json.dumps({'purpose': 'kss-flight-offer', **payload}, separators=(',', ':')).encode()).decode()


def unseal(token, app_id, trip, version):
    try:
        payload = json.loads(cipher().decrypt(token.encode(), ttl=OFFER_TTL))
        if (payload.get('purpose') != 'kss-flight-offer' or payload['app_id'] != app_id
                or payload['trip'] != trip or payload['version'] != version):
            raise ValueError()
        return payload
    except (InvalidToken, ValueError, KeyError, TypeError):
        raise HTTPException(409, 'This flight search expired or changed. Search again before ordering.') from None


def plain(value, limit=300):
    return str(value or '')[:limit]


def items(value):
    return value if isinstance(value, list) else []


def normalize(option, trip, returning, fetched_at):
    segments = option.get('flights')
    if not isinstance(segments, list) or not 1 <= len(segments) <= 8:
        return None
    clean = []
    for segment in segments:
        if not isinstance(segment, dict):
            return None
        out, into = segment.get('departure_airport', {}), segment.get('arrival_airport', {})
        if not isinstance(out, dict) or not isinstance(into, dict):
            return None
        try:
            departure = datetime.fromisoformat(out['time'])
            arrival = datetime.fromisoformat(into['time'])
        except (ValueError, KeyError, TypeError):
            return None
        clean.append({'origin': plain(out.get('id'), 3), 'destination': plain(into.get('id'), 3),
                      'departure_at': departure.isoformat(), 'arrival_at': arrival.isoformat(),
                      'airline': plain(segment.get('airline'), 80), 'flight_number': plain(segment.get('flight_number'), 40),
                      'aircraft': plain(segment.get('airplane'), 80), 'cabin_label': plain(segment.get('travel_class'), 40),
                      'details': [plain(x) for x in items(segment.get('extensions'))[:12] if isinstance(x, str)]})
    wanted_from, wanted_to = (trip['destination'], trip['origin']) if returning else (trip['origin'], trip['destination'])
    if (clean[0]['origin'] != airport_code(wanted_from) or clean[-1]['destination'] != airport_code(wanted_to)
            or clean[0]['departure_at'][:10] != trip['return_date' if returning else 'departure_date']):
        return None
    if any(clean[i]['destination'] != clean[i + 1]['origin'] for i in range(len(clean) - 1)):
        return None
    price = option.get('price')
    if not isinstance(price, (int, float)) or isinstance(price, bool) or not 0 < price < 100_000_000:
        price = None
    duration = option.get('total_duration')
    if not isinstance(duration, int) or not 0 < duration < 100000:
        duration = None
    return {'id': uuid4().hex, 'source_kind': SOURCE, 'source': 'Google Flights via SerpApi',
            'origin': f"{wanted_from}", 'destination': f"{wanted_to}", 'airline': ' / '.join(dict.fromkeys(s['airline'] for s in clean)),
            'flight_number': ' / '.join(s['flight_number'] for s in clean), 'segments': clean,
            'departure_at': clean[0]['departure_at'], 'arrival_at': clean[-1]['arrival_at'],
            'time_basis': 'airport-local', 'duration_minutes': duration,
            'stops': len(clean) - 1, 'cabin': trip['cabin'], 'fare_amount': price, 'fare_currency': 'USD',
            'fare_scope': 'round_trip' if trip.get('return_date') else 'one_way',
            'extensions': [plain(x) for x in items(option.get('extensions'))[:12] if isinstance(x, str)],
            'layovers': [{'airport': plain(x.get('name')), 'code': plain(x.get('id'), 3), 'duration_minutes': x.get('duration')}
                         for x in items(option.get('layovers'))[:7] if isinstance(x, dict)],
            'retrieved_at': fetched_at, 'expires_at': (now() + timedelta(seconds=OFFER_TTL)).isoformat()}


def search(db, app_id, trip, outbound_token=None):
    cfg = active_connection(db)
    params = {'engine': 'google_flights', 'departure_id': airport_code(trip['origin']),
              'arrival_id': airport_code(trip['destination']), 'outbound_date': trip['departure_date'],
              'type': 1 if trip.get('return_date') else 2, 'currency': 'USD', 'hl': 'en',
              'adults': trip['adults'], 'children': trip['children'], 'infants_on_lap': trip['infants'],
              'travel_class': {'economy': 1, 'premium_economy': 2, 'business': 3, 'first': 4}[trip['cabin']]}
    if params['departure_id'] == params['arrival_id']:
        raise HTTPException(422, 'Choose different departure and destination airports.')
    parent = None
    if trip.get('return_date'):
        params['return_date'] = trip['return_date']
    if outbound_token:
        parent = unseal(outbound_token, app_id, trip, cfg['version'])
        if not trip.get('return_date') or parent.get('parent_id') or not parent.get('departure_token'):
            raise HTTPException(422, 'Choose an outbound flight before searching for a return.')
        params['departure_token'] = parent['departure_token']
    key = hashlib.sha256(json.dumps([cfg['version'], params], sort_keys=True).encode()).hexdigest()
    with _cache_lock:
        hit = _cache.get(key)
        if hit and hit[0] > time.monotonic():
            result, fetched_at = copy.deepcopy(hit[1]), hit[2]
        else:
            result = None
    if result is None:
        if not _slots.acquire(blocking=False):
            raise HTTPException(429, 'Flight search is busy. Please try again shortly.')
        try:
            spend_search(db, cfg.get('daily_limit', 50))
            try:
                secret = cipher().decrypt(cfg['encrypted_key'].encode()).decode()
            except (InvalidToken, ValueError):
                raise HTTPException(503, 'The flight connection needs attention from the owner.') from None
            result = provider_request(params, secret)
            fetched_at = now().isoformat()
            with _cache_lock:
                _cache[key] = (time.monotonic() + 300, copy.deepcopy(result), fetched_at)
                while len(_cache) > 128:
                    _cache.popitem(last=False)
        finally:
            _slots.release()
    rows, seen = [], set()
    if not isinstance(result, dict) or not any(isinstance(result.get(key), list) for key in ('best_flights', 'other_flights')):
        raise HTTPException(502, 'Google Flights results could not be loaded. Try again shortly.')
    for option in items(result.get('best_flights')) + items(result.get('other_flights')):
        if not isinstance(option, dict):
            continue
        row = normalize(option, trip, parent is not None, fetched_at)
        if row is None:
            continue
        signature = json.dumps([row['segments'], row['fare_amount']], sort_keys=True)
        if signature in seen:
            continue
        seen.add(signature)
        departure_token = option.get('departure_token')
        if trip.get('return_date') and parent is None and not departure_token:
            continue
        row['offer_token'] = seal({'app_id': app_id, 'trip': trip, 'version': cfg['version'],
            'offer': row.copy(), 'parent_id': parent['offer']['id'] if parent else None,
            'departure_token': plain(departure_token, 12000)})
        rows.append(row)
        if len(rows) == 60:
            break
    return {'source': SOURCE, 'outbound': [] if parent else rows, 'inbound': rows if parent else [],
            'retrieved_at': fetched_at, 'currency': 'USD', 'return_requires_selection': bool(trip.get('return_date'))}


def selected_order(db, app_id, trip, selection, note):
    cfg = active_connection(db)
    first = unseal(selection.outbound, app_id, trip, cfg['version'])
    if first.get('parent_id') or bool(selection.inbound) != bool(trip.get('return_date')):
        raise HTTPException(422, 'Choose both outbound and return flights.')
    legs = [first['offer']]
    if selection.inbound:
        second = unseal(selection.inbound, app_id, trip, cfg['version'])
        if second.get('parent_id') != first['offer']['id']:
            raise HTTPException(409, 'This return flight belongs to another outbound flight. Search again.')
        legs.append(second['offer'])
    fare = legs[-1]
    return {'app_id': app_id, 'source': SOURCE, 'schedules': legs, 'airline': legs[0]['airline'],
            'flight_number': legs[0]['flight_number'], 'departs': legs[0]['departure_at'],
            'return_flight': (legs[1]['flight_number'] + ' · ' + legs[1]['departure_at']) if len(legs) == 2 else '',
            'google_fare': {key: fare[key] for key in ('fare_amount', 'fare_currency', 'fare_scope', 'retrieved_at')},
            'price_seen': '', 'note': note}

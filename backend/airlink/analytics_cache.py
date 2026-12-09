"""Small permission-scoped cache reader; no CUDA imports in web processes."""
import json
import time
from redis.exceptions import RedisError

KEY = 'airlink:analytics:v1'
STATUS_KEY = KEY + ':status'
MAX_AGE = 90


def read(cache, ids):
    try:
        values = cache.hmget(KEY, ['_meta', *ids])
        meta = json.loads(values[0]) if values and values[0] else None
        if not meta or meta.get('version') != 1 or not 0 <= time.time() - meta['as_of'] <= MAX_AGE:
            return None
        if any(v is None for v in values[1:]):
            return None  # newly added device: authoritative SQL until next refresh
        return meta, {key: json.loads(value) for key, value in zip(ids, values[1:])}
    except (RedisError, ValueError, TypeError, KeyError):
        return None


def availability(cache, ids):
    try:
        values = cache.hmget(KEY, ['_meta', *('availability:' + key for key in ids)])
        meta = json.loads(values[0]) if values and values[0] else None
        if not meta or meta.get('version') != 1 or not 0 <= time.time() - meta['as_of'] <= MAX_AGE:
            return None
        if any(v is None for v in values[1:]):
            return None
        counts = [json.loads(value) for value in values[1:]]
        if any(len(v) != 2 or any(type(n) is not int for n in v) or not 0 <= v[1] <= v[0] for v in counts):
            return None
        return sum(v[0] for v in counts), sum(v[1] for v in counts), meta['as_of']
    except (RedisError, ValueError, TypeError, KeyError):
        return None


def status(cache):
    try:
        value = cache.get(STATUS_KEY)
        data = json.loads(value) if value else None
        if data and 0 <= time.time() - data['observed_at'] <= MAX_AGE:
            return data
    except (RedisError, ValueError, TypeError, KeyError):
        pass
    return {'status': 'unavailable', 'backend': 'sql', 'cuda_available': False}


if __name__ == '__main__':
    from redis import Redis
    from .config import settings
    # Maintenance invalidation; no user data is removed from PostgreSQL.
    client = Redis.from_url(settings.redis_url, socket_connect_timeout=2, socket_timeout=2)
    try:
        client.delete(KEY, STATUS_KEY)
    except RedisError:
        # If Redis is unavailable, cache reads already fail closed to SQL.
        pass

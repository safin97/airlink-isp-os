"""Read the manager directory visible to the signed-in user's AirLink connection."""
import math
from decimal import Decimal, InvalidOperation

from cryptography.fernet import InvalidToken
from fastapi import APIRouter, Depends, HTTPException, Query

from . import sas4
from .db import get_db
from .models import SAS4UserConnection, now
from .security import cipher
from .sas4_manager_actions import action_permissions, local_permissions

router = APIRouter(prefix='/api/integrations/sas4/managers', tags=['AirLink'])


def text(value, limit=255):
    return value[:limit] if isinstance(value, str) else None


def amount(value):
    if isinstance(value, bool) or not isinstance(value, (str, int, float)):
        return None
    value = str(value)
    if len(value) > 100:
        return None
    try:
        return value if Decimal(value).is_finite() else None
    except InvalidOperation:
        return None


def manager_record(row):
    if not isinstance(row, dict) or not sas4.summary_number(row.get('id')) or not isinstance(row.get('username'), str):
        raise sas4.SAS4Error('AirLink returned an invalid manager record.')

    def related(key, field):
        details = row.get(key)
        return text(details.get(field)) if isinstance(details, dict) else None

    # Only directory fields reach the browser. Never forward credentials or arbitrary upstream data.
    return {
        'id': sas4.summary_number(row['id']), 'username': text(row['username'], 128),
        'name': ' '.join(filter(None, (text(row.get('firstname')), text(row.get('lastname'))))).strip(),
        'enabled': sas4.flag(row.get('enabled')),
        'balance': amount(row.get('balance')), 'loan_balance': amount(row.get('loan_balance')),
        'users_count': sas4.summary_number(row.get('users_count')),
        'parent': related('parent_details', 'username'),
        'role': related('acl_group_details', 'name'),
        'group': related('group_details', 'group_name'),
        'site': related('site_details', 'site_name'),
        'phone': text(row.get('phone')), 'city': text(row.get('city')),
        'reward_points': sas4.summary_number(row.get('reward_points')),
        'created_at': text(row.get('created_at'), 64),
    }


def fetch_managers(connection, password, page=1, search='', count=25, transport=None):
    query = {'page': page, 'count': count, 'sortBy': 'username', 'direction': 'asc', 'search': search}
    with sas4.sas4_session(connection, password, transport) as (client, headers):
        actions = action_permissions(sas4.user_permissions(client, headers))
        result = sas4.response_json(client.post(
            sas4.DEFAULT_SERVER + sas4.API_PATH + 'index/manager',
            headers=headers, json=sas4.wire_payload(query)))
    rows = result.get('data')
    if not isinstance(rows, list) or len(rows) > 500:
        raise sas4.SAS4Error('AirLink returned an unexpected manager list.')
    total = sas4.summary_number(result.get('total'))
    current = sas4.summary_number(result.get('current_page', page))
    per_page = sas4.summary_number(result.get('per_page', count))
    if total is None or not current or not per_page:
        raise sas4.SAS4Error('AirLink returned invalid manager pagination.')
    return {'managers': [manager_record(row) for row in rows], 'actions': actions, 'total': total, 'page': current,
            'per_page': per_page, 'last_page': max(1, math.ceil(total / per_page)),
            'fetched_at': now().isoformat()}


@router.get('')
def read_managers(page: int = Query(1, ge=1, le=1000000), search: str = Query('', max_length=200),
                  count: int = Query(25, ge=1, le=100),
                  user=Depends(sas4.sas4_access), db=Depends(get_db)):
    connection = db.get(SAS4UserConnection, user.id)
    if not connection or not connection.encrypted_password:
        raise HTTPException(409, 'Open AirLink connection below Settings to set up your connection.')
    try:
        password = cipher().decrypt(connection.encrypted_password.encode()).decode()
        result = fetch_managers(connection, password, page, search.strip(), count)
        result['actions'] = local_permissions(result.get('actions', {}), user)
        return result
    except InvalidToken as exc:
        raise HTTPException(503, 'Save your AirLink password again in AirLink connection below Settings.') from exc
    except sas4.SAS4Error as exc:
        raise HTTPException(502, str(exc)) from exc

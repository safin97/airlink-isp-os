"""Read-only, account-scoped SAS4 RADIUS sessions and connection history."""
import math
from typing import Literal
from fastapi import APIRouter, Depends, HTTPException, Query
from . import sas4
from .db import get_db
from .models import now

router = APIRouter(prefix='/api/integrations/sas4', tags=['SAS4 sessions'])
SESSION_PERMISSION = 'prm_users_sessions_index'


def can_view(permissions):
    return SESSION_PERMISSION in permissions or 'prm_managers_sysadmin' in permissions


def text(value):
    if isinstance(value, (str, int)) and not isinstance(value, bool):
        value = str(value).strip()
        return value[:512] or None
    return None


def integer(value):
    if type(value) is int and 0 <= value <= 2**64 - 1:
        return value
    if isinstance(value, str) and value.isascii() and value.isdigit() and len(value) <= 20:
        parsed = int(value)
        return parsed if parsed <= 2**64 - 1 else None
    return None


def timestamp(value):
    value = text(value)
    return None if value in ('0000-00-00 00:00:00', '0000-00-00', 'null') else value


def accounting_fields(row, online=False):
    stopped = timestamp(row.get('acctstoptime'))
    active = not stopped if online or 'acctstoptime' in row else None
    return {'accounting_id': text(row.get('radacctid')),
            'radius_session_id': text(row.get('acctsessionid')),
            'started_at': timestamp(row.get('acctstarttime')),
            'ended_at': stopped,
            'duration_seconds': integer(row.get('acctsessiontime')),
            'download_bytes': integer(row.get('acctoutputoctets')),
            'upload_bytes': integer(row.get('acctinputoctets')),
            'nas_ip': text(row.get('nasipaddress')), 'nas_port': text(row.get('nasportid')),
            'service': text(row.get('calledstationid')),
            'termination_cause': text(row.get('acctterminatecause')),
            'session_state': 'active' if active is True else 'ended' if active is False else 'unknown'}


def history_record(row, username):
    if not isinstance(row, dict) or (row.get('username') is not None and row['username'] != username):
        raise sas4.SAS4Error('SAS4 returned a session outside the selected subscriber.')
    profile = row.get('profile_details')
    nas = row.get('nas_details')
    return {**accounting_fields(row), 'username': username,
            'ip_address': text(row.get('framedipaddress')),
            'mac_address': text(row.get('callingstationid')),
            'profile': text(profile.get('name')) if isinstance(profile, dict) else None,
            'nas': text(nas.get('shortname')) if isinstance(nas, dict) else None}


def authorize(client, headers, user_id):
    if not can_view(sas4.user_permissions(client, headers)):
        raise HTTPException(403, 'Your SAS4 account needs Users — Show Sessions permission.')
    record = sas4.raw_user(client, headers, user_id)
    if not isinstance(record.get('username'), str) or not record['username']:
        raise sas4.SAS4Error('SAS4 did not identify the selected subscriber.')
    return record['username']


def pagination(data, page, count):
    rows = data.get('data')
    total = integer(data.get('total'))
    actual_page = integer(data.get('current_page'))
    actual_count = integer(data.get('per_page'))
    if (not isinstance(rows, list) or len(rows) > count or total is None or
            total < len(rows) or actual_page != page or actual_count != count):
        raise sas4.SAS4Error('SAS4 returned invalid sessions pagination.')
    return rows, total


def fetch_history(connection, password, user_id, page=1, count=10, transport=None):
    with sas4.sas4_session(connection, password, transport) as (client, headers):
        username = authorize(client, headers, user_id)
        response = sas4.response_json(client.post(
            sas4.DEFAULT_SERVER + sas4.API_PATH + f'index/UserSessions/{user_id}', headers=headers,
            json=sas4.wire_payload({'page': page, 'count': count, 'sortBy': 'acctstarttime',
                                    'direction': 'desc', 'search': ''})))
        rows, total = pagination(response, page, count)
        return {'sessions': [history_record(row, username) for row in rows],
                'username': username, 'view': 'history', 'total': total, 'page': page,
                'per_page': count, 'last_page': max(1, math.ceil(total / count)),
                'collection_status': 'available', 'fetched_at': now().isoformat()}


# Re-allowlist cached online rows so device probe data and future private fields
# cannot accidentally become session information.
CURRENT_FIELDS = ('accounting_id', 'radius_session_id', 'started_at', 'ended_at',
    'duration_seconds', 'download_bytes', 'upload_bytes', 'nas_ip', 'nas_port',
    'service', 'termination_cause', 'session_state', 'username', 'ip_address',
    'mac_address', 'profile', 'nas')


def current_page(snapshot, username, user_id, page, count):
    result = {'sessions': [], 'username': username, 'view': 'current', 'total': None,
              'page': page, 'per_page': count, 'last_page': 1,
              'collection_status': 'warming', 'fetched_at': None}
    if snapshot is None:
        return result
    rows = [row for row in snapshot['clients'] if row.get('username') == username and
            (row.get('id') is None or str(row['id']) == str(user_id))]
    return {**result, 'sessions': [{key: row.get(key) for key in CURRENT_FIELDS}
                                 for row in rows[(page - 1) * count:page * count]],
            'total': len(rows), 'last_page': max(1, math.ceil(len(rows) / count)),
            'collection_status': snapshot['collection_status'], 'fetched_at': snapshot['fetched_at']}


@router.get('/users/{user_id}/sessions')
def get_sessions(user_id: int, view: Literal['current', 'history'] = 'current',
                 page: int = Query(1, ge=1, le=1000000), count: int = Query(10, ge=1, le=100),
                 user=Depends(sas4.sas4_access), db=Depends(get_db)):
    if user_id < 1:
        raise HTTPException(422, 'Invalid SAS4 user ID')
    connection, password = sas4.local_user_connection(db, user)
    try:
        if view == 'history':
            from .session_telemetry import attach_history
            return attach_history(db, user, fetch_history(connection, password, user_id, page, count))
        with sas4.sas4_session(connection, password) as (client, headers):
            username = authorize(client, headers, user_id)
        from .online_sessions import service
        snapshot = service.snapshot(db, user)
        result = current_page(snapshot, username, user_id, page, count)
        if snapshot is None:
            # Keep warming/unavailable distinct from a measured zero-session list.
            result['collection_status'] = service.page(db, user, count=1)['collection_status']
            if not service.running:
                result['collection_status'] = 'unavailable'
        return result
    except sas4.SAS4Error as exc:
        raise HTTPException(502, str(exc)) from exc

"""Permission-checked manager actions using the same API as the vendor UI."""
import hashlib
import json
import re
import uuid
from decimal import Decimal, InvalidOperation
from typing import Any, Literal

import httpx
from fastapi import APIRouter, Depends, HTTPException, Path
from pydantic import BaseModel, ConfigDict, Field
from redis.exceptions import RedisError

from . import sas4, section_access
from .db import get_db
from .models import audit

router = APIRouter(prefix='/api/integrations/sas4/managers', tags=['AirLink'])
PERMISSIONS = {
    'create': 'prm_managers_create', 'edit': 'prm_managers_update',
    'enable': 'prm_managers_update', 'disable': 'prm_managers_update',
    'rename': 'prm_managers_rename', 'delete': 'prm_managers_delete',
    'deposit': 'prm_managers_deposit', 'withdraw': 'prm_managers_withdrawal',
    'pay_debt': 'prm_managers_deposit',
    'add_reward_points': 'prm_manager_add_reward_points',
    'deduct_reward_points': 'prm_manager_deduct_reward_points',
    'assign_group': 'prm_groups_assign', 'assign_site': 'prm_sites_management',
}
LABELS = {'create': 'Add manager', 'edit': 'Edit manager', 'enable': 'Enable manager',
          'disable': 'Disable manager', 'rename': 'Rename manager', 'delete': 'Delete manager',
          'deposit': 'Deposit', 'withdraw': 'Withdraw', 'pay_debt': 'Pay debt',
          'add_reward_points': 'Add reward points', 'deduct_reward_points': 'Deduct reward points',
          'assign_group': 'Assign group', 'assign_site': 'Assign site'}
PROFILE = {
    'firstname': 'First name', 'lastname': 'Last name', 'company': 'Company',
    'email': 'Email', 'phone': 'Phone', 'city': 'City', 'address': 'Address', 'notes': 'Notes',
}
FINANCIAL = {'deposit', 'withdraw', 'pay_debt'}
REWARDS = {'add_reward_points', 'deduct_reward_points'}


def action_permissions(permissions):
    admin = 'prm_managers_sysadmin' in permissions
    return {action: admin or permission in permissions for action, permission in PERMISSIONS.items()}


def local_permissions(actions, user):
    edit = user.role == 'owner' or 'isp_card' in section_access.editable(user)
    delete = user.role == 'owner' or 'isp_card' in section_access.deletable(user)
    return {action: bool(allowed and (delete if action == 'delete' else edit)) for action, allowed in actions.items()}


def require_action(action, permissions, user):
    if action not in PERMISSIONS:
        raise HTTPException(404, 'Unknown manager action.')
    section_access.require_any(user, ('isp_card',), write=action != 'delete', delete=action == 'delete')
    if not action_permissions(permissions)[action]:
        raise HTTPException(403, 'Your AirLink API account does not allow this manager action.')


def read(client, headers, route):
    return sas4.response_json(client.get(sas4.DEFAULT_SERVER + sas4.API_PATH + route, headers=headers))


def raw_manager(client, headers, manager_id):
    response = read(client, headers, f'manager/{manager_id}')
    data = response.get('data')
    if response.get('status') not in (200, '200') or not isinstance(data, dict) or str(data.get('id')) != str(manager_id) or not isinstance(data.get('username'), str):
        raise HTTPException(404, 'This manager is unavailable to your AirLink account.')
    return data


def options(client, headers, route, label, *, exclude=None, none=False):
    rows = read(client, headers, route).get('data')
    if not isinstance(rows, list) or len(rows) > 10000:
        raise sas4.SAS4Error('AirLink manager form choices are unavailable.')
    choices = []
    for row in rows:
        if not isinstance(row, dict):
            continue
        key = sas4.summary_number(row.get('id'))
        if key and key != exclude and isinstance(row.get(label), str):
            choices.append({'value': key, 'label': row[label][:255]})
    if none:
        choices.insert(0, {'value': -1, 'label': 'None'})
    return choices


def field(key, label, kind='text', value=None, required=False, **extra):
    return {'key': key, 'label': label, 'kind': kind, 'value': value, 'required': required, **extra}


def action_form(client, headers, action, record):
    fields = []
    if action in ('create', 'edit'):
        if action == 'create':
            fields += [field('username', 'Username', required=True, max_length=128),
                       field('password', 'Password', 'password', required=True, max_length=128),
                       field('confirm_password', 'Confirm password', 'password', required=True, max_length=128)]
        fields.append(field('enabled', 'Enabled', 'bool', sas4.flag(record.get('enabled', 1))))
        for key, label in PROFILE.items():
            fields.append(field(key, label, 'multiline' if key == 'notes' else 'text', record.get(key),
                                key in ('firstname', 'lastname'), max_length=2000 if key == 'notes' else 255))
        for key, label, route, name in [('acl_group_id', 'Security group', 'index/acl', 'name'),
                                       ('parent_id', 'Parent manager', 'index/manager', 'username')]:
            choices = options(client, headers, route, name, exclude=record.get('id') if key == 'parent_id' else None)
            current = record.get(key)
            if current is not None and current not in [c['value'] for c in choices]:
                choices.append({'value': current, 'label': f'Current selection ({current})'})
            fields.append(field(key, label, 'select', current, True, options=choices))
    elif action == 'rename':
        fields.append(field('username', 'New username', value=record['username'], required=True, max_length=128))
    elif action in FINANCIAL | REWARDS:
        fields.append(field('amount', 'Points' if action in REWARDS else 'Amount', 'integer' if action in REWARDS else 'money', required=True))
        if action in FINANCIAL:
            fields.append(field('comment', 'Comment', max_length=500))
        if action == 'deposit':
            fields.append(field('is_loan', 'Deposit as loan', 'bool', False))
    elif action in ('assign_group', 'assign_site'):
        kind = 'group' if action == 'assign_group' else 'site'
        fields.append(field(kind + '_id', kind.title(), 'select', record.get(kind + '_id') or -1, True,
                            options=options(client, headers, kind, 'name', none=True)))
        fields += [field('propagate_managers', 'Apply to sub-managers', 'bool', False),
                   field('propagate_users', 'Apply to users', 'bool', False)]
    elif action == 'delete':
        fields.append(field('confirm_username', 'Type the manager username to confirm', required=True, max_length=128))
    return fields


def safe_amount(value):
    if isinstance(value, bool) or not isinstance(value, (str, int, float)) or len(str(value)) > 100:
        return None
    try:
        return str(value) if Decimal(str(value)).is_finite() else None
    except InvalidOperation:
        return None


def prepare(connection, password, user, action, manager_id=None, transport=None):
    with sas4.sas4_session(connection, password, transport) as (client, headers):
        permissions = sas4.user_permissions(client, headers)
        require_action(action, permissions, user)
        record = raw_manager(client, headers, manager_id) if manager_id else {}
        fields = action_form(client, headers, action, record)
        summary = {'balance': safe_amount(record.get('balance')), 'loan_balance': safe_amount(record.get('loan_balance'))}
        if action == 'pay_debt':
            debt = read(client, headers, f'manager/debt/{manager_id}').get('data')
            if not isinstance(debt, dict):
                raise sas4.SAS4Error('AirLink manager debt is unavailable.')
            for name, source in [('debt', 'total'), ('debt_for_me', 'debt_for_me')]:
                value = safe_amount(debt.get(source))
                summary[name] = str(abs(Decimal(value))) if value is not None else None
        return {'action': action, 'title': LABELS[action], 'manager_id': manager_id,
                'username': record.get('username'), 'fields': fields, 'summary': summary,
                'request_id': uuid.uuid4().hex}


class ActionInput(BaseModel):
    model_config = ConfigDict(extra='forbid')
    request_id: str = Field(pattern=r'^[a-f0-9]{32}$')
    confirmed: Literal[True]
    values: dict[str, Any] = Field(default_factory=dict, max_length=32)


def validate_values(action, values, fields, record):
    definitions = {f['key']: f for f in fields}
    if set(values) - definitions.keys():
        raise HTTPException(422, 'The form contains unsupported manager fields.')
    clean = {}
    for key, spec in definitions.items():
        if key not in values:
            if action == 'edit':
                continue  # Edits are partial; unrelated profile values are preserved.
            value = spec['value']
        else:
            value = values[key]
        if spec['kind'] == 'bool':
            if not isinstance(value, bool):
                raise HTTPException(422, 'Choose a valid switch value.')
        elif spec['kind'] == 'select':
            if isinstance(value, bool) or not isinstance(value, int) or value not in [o['value'] for o in spec['options']]:
                raise HTTPException(422, 'Choose an available ' + spec['label'].lower() + '.')
        elif spec['kind'] in ('money', 'integer'):
            raw = str(value)
            pattern = r'[0-9]{1,12}' if spec['kind'] == 'integer' else r'[0-9]{1,12}(?:\.[0-9]{1,2})?'
            if not re.fullmatch(pattern, raw) or Decimal(raw) <= 0:
                raise HTTPException(422, 'Enter a positive amount' + (' in whole points.' if spec['kind'] == 'integer' else ' with at most two decimal places.'))
            value = int(raw) if spec['kind'] == 'integer' else raw
        else:
            if value is None and not spec['required']:
                value = ''
            if not isinstance(value, str) or len(value) > spec.get('max_length', 255):
                raise HTTPException(422, 'Check the ' + spec['label'].lower() + ' value.')
            if spec['kind'] != 'password':
                value = value.strip()
            if spec['required'] and not value:
                raise HTTPException(422, spec['label'] + ' is required.')
            if key == 'username' and not re.fullmatch(r'[a-zA-Z.@_0-9]+', value):
                raise HTTPException(422, 'Username may contain letters, numbers, dots, @ and underscores.')
        clean[key] = value
    if action == 'create' and clean.get('password') != clean.get('confirm_password'):
        raise HTTPException(422, 'Passwords do not match.')
    if action == 'delete' and clean.get('confirm_username') != record['username']:
        raise HTTPException(422, 'Enter the exact manager username to confirm deletion.')
    return clean


def cached_result(cache, key, fingerprint):
    previous = cache.get(key)
    if previous is None:
        return None
    previous = json.loads(previous)
    if previous.get('fingerprint') != fingerprint:
        raise HTTPException(409, 'This request reference has already been used for a different action.')
    if previous.get('state') == 'complete':
        return {'ok': True}
    raise HTTPException(409, 'This action was already submitted. Refresh the manager before starting another action.')


def execute(connection, password, user, db, action, manager_id, data, cache, transport=None):
    fingerprint = hashlib.sha256(json.dumps([action, manager_id, data.values], sort_keys=True).encode()).hexdigest()
    key = f'sas4:manager-action:{user.id}:{data.request_id}'
    started = False
    try:
        with sas4.sas4_session(connection, password, transport) as (client, headers):
            require_action(action, sas4.user_permissions(client, headers), user)
            previous = cached_result(cache, key, fingerprint)
            if previous:
                return previous
            record = raw_manager(client, headers, manager_id) if manager_id else {}
            values = validate_values(action, data.values, action_form(client, headers, action, record), record)
            route = f'manager/{manager_id}'
            method, payload = 'PUT', values
            if action == 'create':
                method, route = 'POST', 'manager'
            elif action == 'edit':
                payload = {key: record[key] for key in (*PROFILE, 'enabled', 'acl_group_id', 'parent_id') if key in record}
                payload.update(values)
            elif action in ('enable', 'disable'):
                payload = {'enabled': 1 if action == 'enable' else 0}
            elif action == 'delete':
                method, payload = 'DELETE', None
            elif action in FINANCIAL | REWARDS:
                method = 'POST'
                route = 'manager/' + {'pay_debt': 'payDebt', 'add_reward_points': 'addRewardPoints', 'deduct_reward_points': 'deductRewardPoints'}.get(action, action)
                payload = {'manager_id': manager_id, **values}
                if action in FINANCIAL:
                    payload.update(manager_username=record['username'], transaction_id=data.request_id,
                                   is_loan=values.get('is_loan', False))
            elif action in ('assign_group', 'assign_site'):
                method, route, payload = 'POST', 'manager/' + action.removeprefix('assign_'), {'manager_id': manager_id, **values}
            if payload is not None:
                payload = {key: int(value) if isinstance(value, bool) and action in ('create', 'edit') else value for key, value in payload.items()}
            marker = json.dumps({'state': 'pending', 'fingerprint': fingerprint})
            if not cache.set(key, marker, nx=True, ex=86400):
                return cached_result(cache, key, fingerprint)
            # Record intent before the only outbound mutation. Never replay an uncertain write.
            audit(db, user, 'sas4.manager.' + action + '.requested', str(manager_id or 'new') + ':' + data.request_id)
            db.commit()
            started = True
            response = client.request(method, sas4.DEFAULT_SERVER + sas4.API_PATH + route,
                                      headers=headers, **({'json': sas4.wire_payload(payload)} if payload is not None else {}))
            result = sas4.response_json(response)
            if result.get('status') not in (200, '200'):
                raise sas4.SAS4Error('AirLink did not confirm the manager change.')
            audit(db, user, 'sas4.manager.' + action + '.completed', str(manager_id or 'new') + ':' + data.request_id)
            db.commit()
            try:
                cache.set(key, json.dumps({'state': 'complete', 'fingerprint': fingerprint}), ex=86400)
            except RedisError:
                pass  # Pending marker still prevents automatic retries.
            return {'ok': True}
    except RedisError as exc:
        raise HTTPException(503, 'Manager action protection is unavailable. Try again later.') from exc
    except (sas4.SAS4Error, httpx.HTTPError) as exc:
        if started:
            raise HTTPException(502, 'The change was not confirmed. Refresh the manager and check its balance or history before trying again.') from exc
        raise HTTPException(502, str(exc)) from exc


@router.get('/new')
def new_manager_form(user=Depends(sas4.sas4_access), db=Depends(get_db)):
    connection, password = sas4.local_user_connection(db, user)
    try:
        return prepare(connection, password, user, 'create')
    except sas4.SAS4Error as exc:
        raise HTTPException(502, str(exc)) from exc


@router.get('/{manager_id}/actions/{action}')
def manager_form(action: str, manager_id: int = Path(ge=1), user=Depends(sas4.sas4_access), db=Depends(get_db)):
    if action == 'create':
        raise HTTPException(404, 'Use Add manager to create an account.')
    connection, password = sas4.local_user_connection(db, user)
    try:
        return prepare(connection, password, user, action, manager_id)
    except sas4.SAS4Error as exc:
        raise HTTPException(502, str(exc)) from exc


def perform(data, user, db, action, manager_id=None):
    from .api import cache
    connection, password = sas4.local_user_connection(db, user)
    return execute(connection, password, user, db, action, manager_id, data, cache)


@router.post('/new')
def create_manager(data: ActionInput, user=Depends(sas4.sas4_access), db=Depends(get_db)):
    return perform(data, user, db, 'create')


@router.post('/{manager_id}/actions/{action}')
def change_manager(action: str, data: ActionInput, manager_id: int = Path(ge=1), user=Depends(sas4.sas4_access), db=Depends(get_db)):
    if action in ('create', 'delete'):
        raise HTTPException(405, 'Use the dedicated create or delete endpoint.')
    return perform(data, user, db, action, manager_id)


@router.delete('/{manager_id}')
def delete_manager(data: ActionInput, manager_id: int = Path(ge=1), user=Depends(sas4.sas4_access), db=Depends(get_db)):
    return perform(data, user, db, 'delete', manager_id)

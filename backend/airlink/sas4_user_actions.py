"""Native subscriber-list actions, using the connected operator's SAS4 account."""
import hashlib
import json
import re
import uuid
from concurrent.futures import ThreadPoolExecutor
from decimal import Decimal
from typing import List

import httpx
from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import Field, StrictInt
from redis.exceptions import RedisError

from . import sas4, section_access
from .db import get_db
from .models import audit
from .sas4_manager_actions import ActionInput, field, local_permissions, options, read, safe_amount

router = APIRouter(prefix='/api/integrations/sas4/user-actions', tags=['AirLink'])
PERMISSIONS = {
    'create': 'prm_users_create', 'edit': 'prm_users_update',
    'edit_new_tab': 'prm_users_update', 'rename': 'prm_users_rename',
    'add_traffic': 'prm_users_add_traffic', 'activate': 'prm_users_activate',
    'extend': 'prm_users_extend', 'change_password': 'prm_users_update',
    'compensate': 'prm_users_compensate', 'addon': 'prm_users_addon',
    'profile': 'prm_users_change_profile', 'deposit': 'prm_users_deposit',
    'withdraw': 'prm_users_withdrawal', 'pay_debt': 'prm_any',
    'enable': 'prm_users_enable_disable', 'disable': 'prm_users_enable_disable',
    'cancel': 'prm_users_cancel', 'delete': 'prm_users_delete',
}
LABELS = {'create': 'Add user', 'edit': 'Edit user', 'edit_new_tab': 'Edit in new tab',
          'rename': 'Rename user', 'add_traffic': 'Add traffic', 'activate': 'Activate',
          'extend': 'Extend subscription', 'change_password': 'Change password',
          'compensate': 'Compensate', 'addon': 'Purchase add-on', 'profile': 'Change profile',
          'deposit': 'Deposit', 'withdraw': 'Withdraw', 'pay_debt': 'Pay debt',
          'enable': 'Enable user', 'disable': 'Disable user',
          'cancel': 'Cancel subscription', 'delete': 'Delete user'}
BULK = {'activate', 'enable', 'disable', 'delete', 'compensate'}
FINANCIAL = {'deposit', 'withdraw', 'pay_debt'}
CREATE_TEXT = {'firstname': 'First name', 'lastname': 'Last name', 'company': 'Company',
               'email': 'Email', 'phone': 'Phone', 'city': 'City', 'address': 'Address',
               'apartment': 'Apartment', 'street': 'Street', 'contract_id': 'Contract ID',
               'national_id': 'National ID', 'notes': 'Notes'}


def allowed(permissions, permission):
    return permission == 'prm_any' or permission in permissions or 'prm_managers_sysadmin' in permissions


def capabilities(permissions, user):
    return local_permissions({key: allowed(permissions, permission) for key, permission in PERMISSIONS.items()}, user)


def require_action(action, permissions, user):
    if action not in PERMISSIONS:
        raise HTTPException(404, 'Unknown user action.')
    section_access.require_any(user, ('isp_card',), write=action != 'delete', delete=action == 'delete')
    if not allowed(permissions, PERMISSIONS[action]):
        raise HTTPException(403, 'Your AirLink API account does not allow this user action.')


def validate_ids(action, ids):
    if len(ids) > 50 or len(set(ids)) != len(ids) or any(type(i) is not int or i < 1 for i in ids):
        raise HTTPException(422, 'Select up to 50 distinct users.')
    if (action == 'create' and ids) or (action != 'create' and not ids):
        raise HTTPException(422, 'Check the selected users.')
    if len(ids) > 1 and action not in BULK:
        raise HTTPException(422, 'This action requires one user.')
    if action in ('edit', 'edit_new_tab', 'extend'):
        raise HTTPException(422, 'Open the user editor or recharge screen for this action.')


def enum_field(key, label, pairs, value=None):
    return field(key, label, 'select', value, True, options=[{'value': v, 'label': l} for v, l in pairs])


def amount(value):
    try:
        return str(sas4.money(value))
    except ValueError as exc:
        raise sas4.SAS4Error('AirLink could not provide a valid price. Reopen this form.') from exc


def data_dict(client, headers, route):
    result = read(client, headers, route)
    if result.get('status') not in (200, '200') or not isinstance(result.get('data'), dict):
        raise sas4.SAS4Error('This action is unavailable for the selected user.')
    return result['data']


def context(client, headers, action, ids, permissions, auth):
    # Bounded parallel reads keep bulk review responsive; mutations are sequential.
    def get_record(user_id):
        row = sas4.raw_user(client, headers, user_id)
        if not isinstance(row.get('username'), str):
            raise sas4.SAS4Error('The selected user is unavailable.')
        return row
    with ThreadPoolExecutor(max_workers=6) as pool:
        records = list(pool.map(get_record, ids))
    record = records[0] if records else {}
    fields, summary, quote = [], {}, {}
    targets = [{key: row.get(key) for key in ('id', 'username', 'profile_id', 'expiration')} for row in records]
    if len(records) == 1:
        summary = {'Profile': record.get('profile_name'), 'Expiration': record.get('expiration')}
    if action == 'create':
        fields = [field('username', 'Username', required=True, max_length=128),
                  field('enabled', 'Enabled', 'bool', True),
                  field('password', 'Password', 'password', max_length=128),
                  field('confirm_password', 'Confirm password', 'password', max_length=128),
                  field('profile_id', 'Service profile', 'select', required=True,
                        options=options(client, headers, 'list/profile/0', 'name'))]
        if allowed(permissions, 'prm_users_change_parent'):
            fields.append(field('parent_id', 'Manager', 'select', required=True,
                                options=options(client, headers, 'index/manager', 'username')))
        else:
            parent_id = auth.get('client', {}).get('id')
            if type(parent_id) is not int or parent_id < 1:
                raise sas4.SAS4Error('The current manager is unavailable.')
            quote['parent_id'] = parent_id
        for key, label, permission in [('site_id', 'Site', 'prm_sites_management'), ('group_id', 'Group', 'prm_groups_assign')]:
            if allowed(permissions, permission):
                fields.append(field(key, label, 'select', -1, options=options(client, headers, key[:-3], 'name', none=True)))
        for key, label in CREATE_TEXT.items():
            fields.append(field(key, label, 'multiline' if key == 'notes' else 'text', max_length=2000 if key == 'notes' else 255))
        for key, label, permission in [('mac_auth', 'MAC lock', 'prm_users_mac_lock'),
                                       ('auto_renew', 'Auto renew', 'prm_users_auto_renew'),
                                       ('use_separate_portal_password', 'Separate portal password', 'prm_any')]:
            if allowed(permissions, permission):
                fields.append(field(key, label, 'bool', False))
        fields.append(field('portal_password', 'Portal password', 'password', max_length=128))
    elif action == 'rename':
        fields = [field('username', 'New username', value=record['username'], required=True, max_length=128)]
    elif action == 'change_password':
        fields = [field('password', 'New password', 'password', required=True, max_length=128),
                  field('confirm_password', 'Confirm password', 'password', required=True, max_length=128)]
    elif action in FINANCIAL:
        summary['Balance'] = safe_amount(record.get('balance'))
        fields = [field('amount', 'Amount', 'money', required=True), field('comment', 'Comment', max_length=500)]
        if action == 'pay_debt':
            debt = data_dict(client, headers, f'user/debt/{ids[0]}')
            for name, source in [('Total debt', 'total'), ('Debt to you', 'debt_for_me')]:
                raw = safe_amount(debt.get(source))
                if raw is None:
                    raise sas4.SAS4Error('AirLink debt information is unavailable.')
                summary[name] = str(abs(Decimal(raw)))
            quote['debt_for_me'] = summary['Debt to you']
    elif action == 'add_traffic':
        fields = [enum_field('target', 'Traffic counter', [('rxtx_mbytes', 'Download + upload (MB)'),
                  ('rx_mbytes', 'Download (MB)'), ('tx_mbytes', 'Upload (MB)')], 'rxtx_mbytes'),
                  field('amount', 'Traffic (MB)', 'integer', required=True), field('comment', 'Comment', max_length=500)]
    elif action == 'compensate':
        fields = [enum_field('target', 'Compensation type', [('days', 'Days'), ('traffic', 'Traffic (MB)'), ('uptime', 'Uptime (hours)')], 'days'),
                  field('amount', 'Amount in the selected unit', 'integer', required=True), field('comment', 'Comment', max_length=500)]
    elif action == 'profile':
        if not sas4.can_change_current_profile(record, permissions):
            raise HTTPException(403, 'Your AirLink account cannot change the profile of an active user.')
        active = sas4.flag((record.get('status') or {}).get('expiration')) is not False
        fields = [field('profile_id', 'New service profile', 'select', required=True,
                        options=options(client, headers, 'list/profile/0', 'name', exclude=record.get('profile_id'))),
                  enum_field('change_type', 'When to change', [('immediate', 'Immediately')] +
                             ([('schedule', 'At expiration')] if active else []), 'schedule' if active else 'immediate')]
        scheduled = record.get('profileChange')
        if isinstance(scheduled, dict):
            summary['Scheduled change'] = f"{scheduled.get('profile_name', '')} / {scheduled.get('due_date', '')}"
    elif action == 'addon':
        addons = read(client, headers, 'Addon').get('data')
        if not isinstance(addons, list):
            raise sas4.SAS4Error('Add-ons are unavailable.')
        activation = sas4.activation_info(client, headers, ids[0])
        choices = []
        quote['prices'] = {}
        for addon in addons:
            if not isinstance(addon, dict) or type(addon.get('id')) is not int or addon['id'] < 1:
                continue
            price = sas4.money(amount(addon.get('price')))
            if str(addon.get('pricing_type')) == '0':
                price *= sas4.money(amount(activation.get('n_required_amount')))
            elif str(addon.get('pricing_type')) != '1':
                raise sas4.SAS4Error('This add-on price type is unsupported.')
            quote['prices'][str(addon['id'])] = str(price)
            choices.append({'value': addon['id'], 'label': f"{addon.get('name', addon['id'])} — {price}"})
        fields = [field('addon_id', 'Add-on and price', 'select', required=True, options=choices)]
    elif action == 'cancel':
        refund = data_dict(client, headers, f'user/refundData/{ids[0]}')
        quote['refund_amount'] = amount(refund.get('refund_amount'))
        quote['created_at'] = refund.get('created_at')
        summary.update({'Activated at': refund.get('created_at'), 'Last price': safe_amount(refund.get('price')),
                        'Remaining days': safe_amount(refund.get('remaining_days')), 'Refund amount': quote['refund_amount']})
        fields = [field('refund_comment', 'Cancellation comment', max_length=500)]
    elif action == 'delete':
        confirmation = record['username'] if len(ids) == 1 else f'DELETE {len(ids)} USERS'
        fields = [field('confirmation', f'Type {confirmation} to confirm deletion', required=True, max_length=128)]
        quote['confirmation'] = confirmation
    elif action == 'activate':
        sas4.require_recharge(permissions, 'credit')
        with ThreadPoolExecutor(max_workers=6) as pool:
            activations = list(pool.map(lambda i: sas4.activation_info(client, headers, i), ids))
        quote['activations'] = [{k: data.get(k) for k in ('units', 'user_price')} | {'cost': amount(data.get('n_required_amount'))} for data in activations]
        for row, activation in zip(records, quote['activations']):
            summary[row['username'] + ' — activation'] = activation['cost']
        summary['Total activation cost'] = str(sum((Decimal(q['cost']) for q in quote['activations']), Decimal(0)))
    if action in FINANCIAL | {'addon', 'cancel', 'activate'}:
        currency = read(client, headers, 'resources/login').get('data', {}).get('site_currency')
        if not isinstance(currency, str) or not currency:
            raise sas4.SAS4Error('AirLink currency is unavailable.')
        summary['Currency'] = currency
        quote['currency'] = currency
    return {'fields': fields, 'summary': {k: v for k, v in summary.items() if v is not None},
            'targets': targets, 'quote': quote}


class UserActionInput(ActionInput):
    user_ids: List[StrictInt] = Field(default_factory=list, max_length=50)


def validate_values(action, values, fields, quote):
    definitions = {f['key']: f for f in fields}
    if values.keys() - definitions.keys():
        raise HTTPException(422, 'The form contains unsupported user fields.')
    clean = {}
    for key, spec in definitions.items():
        value = values.get(key, spec.get('value'))
        kind = spec['kind']
        if kind == 'bool':
            valid = type(value) is bool
        elif kind == 'select':
            valid = type(value) in (str, int) and any(type(value) is type(o['value']) and value == o['value'] for o in spec['options'])
        elif kind in ('integer', 'money'):
            pattern = r'[0-9]{1,12}' + (r'(?:\.[0-9]{1,2})?' if kind == 'money' else '')
            valid = type(value) in (str, int) and re.fullmatch(pattern, str(value)) and Decimal(str(value)) > 0
            if valid:
                value = int(value) if kind == 'integer' else str(value)
        else:
            value = '' if value is None and not spec['required'] else value
            valid = isinstance(value, str) and len(value) <= spec.get('max_length', 255) and not any(ord(c) < 32 and c not in '\n\t' for c in value)
            if valid and kind != 'password':
                value = value.strip()
            valid = valid and (not spec['required'] or bool(value))
        if not valid:
            raise HTTPException(422, 'Enter a valid ' + spec['label'].lower() + '.')
        clean[key] = value
    if 'username' in clean and not re.fullmatch(r'[a-zA-Z.@_0-9:-]+', clean['username']):
        raise HTTPException(422, 'Username contains unsupported characters.')
    if action in ('create', 'change_password') and clean['password'] != clean['confirm_password']:
        raise HTTPException(422, 'Passwords do not match.')
    if clean.get('use_separate_portal_password') and not clean.get('portal_password'):
        raise HTTPException(422, 'Enter the separate portal password.')
    if action == 'delete' and clean['confirmation'] != quote['confirmation']:
        raise HTTPException(422, 'Enter the exact deletion confirmation.')
    if action == 'pay_debt' and Decimal(clean['amount']) > Decimal(quote['debt_for_me']):
        raise HTTPException(422, 'The amount exceeds the debt owed to you.')
    return clean


def command(action, ids, values, current, request_id):
    record = current['targets'][0] if ids else {}
    user_id = ids[0] if ids else None
    if action == 'create':
        payload = {k: int(v) if type(v) is bool else v for k, v in values.items()}
        payload.update({k: v for k, v in current['quote'].items() if k == 'parent_id'})
        for key in ('site_id', 'group_id'):
            if payload.get(key) == -1:
                payload[key] = None
        return 'POST', 'user', payload
    if action == 'rename':
        return 'POST', f'user/rename/{user_id}', {'new_username': values['username']}
    if action == 'change_password':
        return 'POST', 'user/password', {'user_id': user_id, 'new_password': values['password'], 'confirm_password': values['confirm_password']}
    if action in FINANCIAL | {'add_traffic'}:
        route = {'pay_debt': 'payDebt', 'add_traffic': 'addTraffic'}.get(action, action)
        payload = {'user_id': user_id, 'transaction_id': request_id, **values}
        payload['user_username' if action in ('deposit', 'withdraw') else 'username'] = record['username']
        if action == 'pay_debt':
            payload['is_loan'] = False
        return 'POST', 'user/' + route, payload
    if action in ('enable', 'disable'):
        return 'POST', 'user/' + action, {'user_ids': ids}
    if action == 'delete':
        return ('DELETE', f'user/{user_id}', None) if len(ids) == 1 else ('POST', 'user/bulkDelete', ids)
    if action == 'compensate':
        return 'POST', 'compensation', {'user_ids': ids, 'days': 0, 'traffic': 0, 'uptime': 0,
                                        **values, values['target']: values['amount']}
    if action == 'profile':
        return 'POST', 'user/changeProfile', {'user_id': user_id, **values}
    if action == 'addon':
        return 'POST', 'user/addon', {'user_id': user_id, **values}
    if action == 'cancel':
        return 'POST', 'user/refund', {'user_id': user_id, **values}
    raise HTTPException(404, 'Unknown user action.')


def cache_key(user, request_id):
    return f'sas4:user-action:{user.id}:{request_id}'


def prepare(connection, password, user, action, ids, cache):
    validate_ids(action, ids)
    with sas4.sas4_session(connection, password) as (client, headers):
        auth = read(client, headers, 'auth')
        permissions = set(auth.get('permissions') or [])
        require_action(action, permissions, user)
        current = context(client, headers, action, ids, permissions, auth)
    request_id = uuid.uuid4().hex
    cache.set(cache_key(user, request_id) + ':review', json.dumps({'action': action, 'ids': ids, **current}), ex=900)
    return {'action': action, 'title': LABELS[action], 'user_ids': ids, 'request_id': request_id,
            'fields': current['fields'], 'summary': current['summary'], 'targets': current['targets'],
            'confirmation': current['quote'].get('confirmation')}


def execute(connection, password, user, db, action, data, cache):
    ids = data.user_ids
    validate_ids(action, ids)
    key = cache_key(user, data.request_id)
    fingerprint = hashlib.sha256(json.dumps([action, ids, data.values], sort_keys=True).encode()).hexdigest()
    with sas4.sas4_session(connection, password) as (client, headers):
        auth = read(client, headers, 'auth')
        permissions = set(auth.get('permissions') or [])
        require_action(action, permissions, user)
        previous = cache.get(key)
        if previous:
            previous = json.loads(previous)
            if previous.get('fingerprint') != fingerprint:
                raise HTTPException(409, 'This request reference was already used for a different action.')
            if previous.get('result'):
                return previous['result']
            raise HTTPException(409, 'This action was already submitted. Refresh the users and check their history before trying again.')
        reviewed = cache.get(key + ':review')
        if not reviewed:
            raise HTTPException(409, 'This review expired. Reopen the action to review current information.')
        reviewed = json.loads(reviewed)
        if reviewed['action'] != action or reviewed['ids'] != ids:
            raise HTTPException(409, 'The selected action or users changed. Reopen the form.')
        current = context(client, headers, action, ids, permissions, auth)
        if current['targets'] != reviewed['targets'] or current['quote'] != reviewed['quote']:
            raise HTTPException(409, 'The user, price or refund changed. Reopen the action to review it.')
        values = validate_values(action, data.values, current['fields'], current['quote'])
        if not cache.set(key, json.dumps({'fingerprint': fingerprint}), nx=True, ex=86400):
            raise HTTPException(409, 'This action is already being submitted.')
        audit(db, user, 'sas4.user.' + action + '.requested', ','.join(map(str, ids)) + ':' + data.request_id)
        db.commit()
        targets = current['targets'] or [{'id': None, 'username': values.get('username')}]
        results = [{**{k: row[k] for k in ('id', 'username')}, 'status': 'not_started'} for row in targets]
        commands = []
        if action == 'activate':
            for i, user_id in enumerate(ids):
                activation = current['quote']['activations'][i]
                commands.append(('POST', 'user/activate', {'method': 'credit', 'user_id': user_id,
                                 'units': 1, 'activation_units': 1,
                                 'issue_invoice': True, 'transaction_id': uuid.uuid5(uuid.UUID(data.request_id), str(user_id)).hex,
                                 'money_collected': 0, 'user_price': activation.get('user_price'), 'comments': ''}, [i]))
        else:
            method, route, payload = command(action, ids, values, current, data.request_id)
            commands.append((method, route, payload, list(range(len(results)))))
        for method, route, payload, indices in commands:
            try:
                response = sas4.response_json(client.request(method, sas4.DEFAULT_SERVER + sas4.API_PATH + route,
                    headers=headers, **({'json': sas4.wire_payload(payload)} if payload is not None else {})))
                if response.get('status') not in (200, '200'):
                    raise sas4.SAS4Error('AirLink did not confirm this action.')
            except (sas4.SAS4Error, httpx.HTTPError):
                for i in indices:
                    results[i]['status'] = 'unconfirmed'
                break  # Never retry uncertain writes or continue spending after a failure.
            for i in indices:
                results[i]['status'] = 'completed'
                audit(db, user, 'sas4.user.' + action + '.completed', str(results[i]['id'] or 'new') + ':' + data.request_id)
            db.commit()
        result = {'ok': all(r['status'] == 'completed' for r in results), 'results': results}
        try:
            cache.set(key, json.dumps({'fingerprint': fingerprint, 'result': result}), ex=86400)
        except RedisError:
            pass  # The pending marker still prevents another outbound write.
        return result


def run(user, db, operation):
    from .api import cache
    connection, password = sas4.local_user_connection(db, user)
    try:
        return operation(connection, password, cache)
    except RedisError as exc:
        raise HTTPException(503, 'User action protection is unavailable. Try again later.') from exc
    except (sas4.SAS4Error, httpx.HTTPError) as exc:
        raise HTTPException(502, 'AirLink could not load this action. Check the connection and user eligibility.') from exc


@router.get('')
def get_capabilities(user=Depends(sas4.sas4_access), db=Depends(get_db)):
    def load(connection, password, cache):
        with sas4.sas4_session(connection, password) as (client, headers):
            permissions = sas4.user_permissions(client, headers)
        actions = capabilities(permissions, user)
        return {'actions': actions, 'bulk_actions': [a for a in PERMISSIONS if a in BULK and actions[a]
                and (a != 'activate' or sas4.recharge_permissions(permissions)['credit'])]}
    return run(user, db, load)


@router.get('/{action}')
def get_form(action: str, ids: str = Query('', max_length=600), user=Depends(sas4.sas4_access), db=Depends(get_db)):
    if ids and not re.fullmatch(r'[0-9]+(?:,[0-9]+)*', ids):
        raise HTTPException(422, 'Invalid user selection.')
    user_ids = [int(i) for i in ids.split(',')] if ids else []
    return run(user, db, lambda c, p, cache: prepare(c, p, user, action, user_ids, cache))


@router.post('/{action}')
def submit_action(action: str, data: UserActionInput, user=Depends(sas4.sas4_access), db=Depends(get_db)):
    if action == 'delete':
        raise HTTPException(405, 'Use the delete endpoint.')
    return run(user, db, lambda c, p, cache: execute(c, p, user, db, action, data, cache))


@router.delete('/delete')
def delete_users(data: UserActionInput, user=Depends(sas4.sas4_access), db=Depends(get_db)):
    return run(user, db, lambda c, p, cache: execute(c, p, user, db, 'delete', data, cache))

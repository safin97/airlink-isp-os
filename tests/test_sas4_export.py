import io
import json
import threading
import time
from types import SimpleNamespace
from xml.etree import ElementTree as ET
from zipfile import ZipFile

import httpx
import pytest

from airlink import sas4, sas4_export as exports
from airlink.db import SessionLocal
from airlink.models import AuditLog
from test_api import user

SETTINGS = {'username': 'radius-reader', 'password': 'Synthetic-SAS4-login'}
NS = {'s': 'http://schemas.openxmlformats.org/spreadsheetml/2006/main'}


def sheet(data, number=1):
    with ZipFile(io.BytesIO(data)) as archive:
        root = ET.fromstring(archive.read(f'xl/worksheets/sheet{number}.xml'))
        return [[cell.find('s:is/s:t', NS).text or '' for cell in row] for row in root.findall('s:sheetData/s:row', NS)]


def fixture_transport(monkeypatch, *, permissions=None, change=None):
    monkeypatch.setattr(sas4, 'wire_payload', lambda data: data)
    calls = []
    records = [
        {'id': i, 'username': f'000{i}', 'firstname': 'علي', 'lastname': 'Name',
         'profile_name': 'Home 20M', 'parent_username': 'manager1', 'phone': '00123456789',
         'expiration': '2027-01-31 23:59:59', 'enabled': 0 if i == 2 else 1,
         'notes': 'Do not export arbitrary fields', 'password': 'NOT-THE-OVERVIEW-PASSWORD',
         'portal_password': 'NEVER-EXPORT-PORTAL', 'balance': 500,
         'contract_id': '=SUM(1,2)', 'address': 'Street & <Main>'}
        for i in range(1, 4)]
    permissions = ['prm_users_export', 'prm_users_show_password'] if permissions is None else permissions

    def handler(request):
        path = request.url.path.split('/api/')[-1]
        calls.append((request.method, path))
        if path == 'login':
            return httpx.Response(200, json={'token': 'synthetic-token'})
        assert request.headers['Authorization'] == 'Bearer synthetic-token'
        if path == 'auth':
            result = {'permissions': permissions}
        elif path == 'index/user':
            payload = json.loads(request.content)
            assert payload['search'] == '' and payload['sortBy'] == 'id'
            page = payload['page']
            result = {'total': 3, 'current_page': page, 'per_page': 2,
                      'data': records[(page - 1) * 2:page * 2]}
        elif path.startswith('user/overview/'):
            uid = int(path.rsplit('/', 1)[1])
            result = {'status': 200, 'data': {'username': f'000{uid}', 'password': '0000-Synthetic-password'}}
        elif path.startswith('user/'):
            uid = int(path.rsplit('/', 1)[1])
            result = {'status': 200, 'data': dict(records[uid - 1])}
        else:
            raise AssertionError(path)
        if change:
            change(path, result, calls)
        return httpx.Response(200, json=result)
    return httpx.MockTransport(handler), calls


def collect(monkeypatch, **kwargs):
    transport, calls = fixture_transport(monkeypatch, **kwargs)
    progress = []
    data = exports.export_data(SimpleNamespace(**SETTINGS), SETTINGS['password'], True,
        lambda processed, total: progress.append((processed, total)), transport=transport)
    return data, calls, progress


def test_export_all_pages_is_literal_excel_and_recovery_columns(monkeypatch):
    data, calls, progress = collect(monkeypatch)
    rows = sheet(data)
    assert rows[0] == list(exports.COLUMNS)
    assert [row[0] for row in rows[1:]] == ['0001', '0002', '0003']
    assert rows[1][1:5] == ['0000-Synthetic-password', 'Home 20M', 'manager1', '2027-01-31 23:59:59']
    assert rows[1][5] == 'علي' and rows[1][7] == '00123456789'
    assert rows[1][11] == 'Street & <Main>' and rows[1][12] == '=SUM(1,2)'
    assert sheet(data, 3)[2][1] == 'No'
    assert progress[-1] == (3, 3)
    assert calls.count(('POST', 'index/user')) == 4  # Collection plus final consistency check.
    assert all(method == 'GET' or path in ('login', 'index/user') for method, path in calls)
    with ZipFile(io.BytesIO(data)) as archive:
        assert archive.testzip() is None
        contents = ''.join(archive.read(name).decode() for name in archive.namelist())
        assert '<f>' not in contents and '<hyperlink' not in contents
        assert 'NEVER-EXPORT-PORTAL' not in contents
        assert 'NOT-THE-OVERVIEW-PASSWORD' not in contents and SETTINGS['password'] not in contents
        assert 'r:id="rId1"' in archive.read('xl/workbook.xml').decode()
        for name in archive.namelist():
            ET.fromstring(archive.read(name))


def test_report_never_requests_or_exports_passwords(monkeypatch):
    transport, calls = fixture_transport(monkeypatch, permissions=['prm_users_export'])
    data = exports.export_data(SimpleNamespace(**SETTINGS), SETTINGS['password'], False,
        lambda *args: None, transport=transport)
    assert all(row[1] == '' for row in sheet(data)[1:])
    assert not any('/overview/' in path for _, path in calls)
    assert 'NOT INCLUDED' in str(sheet(data, 2))


@pytest.mark.parametrize('permissions', [[], ['prm_users_index'], ['prm_users_export']])
@pytest.mark.parametrize('include_passwords', [False, True])
def test_visible_users_export_without_vendor_export_or_password_permission_flags(monkeypatch, permissions, include_passwords):
    transport, calls = fixture_transport(monkeypatch, permissions=permissions)
    data = exports.export_data(SimpleNamespace(**SETTINGS), SETTINGS['password'], include_passwords,
        lambda *args: None, transport=transport)
    assert len(sheet(data)) == 4
    assert ('GET', 'auth') not in calls
    assert bool(sheet(data)[1][1]) is include_passwords


@pytest.mark.parametrize('fault', ['duplicate', 'short_page', 'total_change', 'wrong_page', 'renamed', 'masked', 'empty_password', 'profile', 'expiry', 'invalid_xml', 'late_change'])
def test_incomplete_or_unrecoverable_export_fails_closed(monkeypatch, fault):
    def change(path, result, calls):
        if path == 'index/user':
            page = result['current_page']
            if fault == 'duplicate' and page == 2:
                result['data'][0] = {'id': 1, 'username': '0001'}
            if fault == 'short_page' and page == 1:
                result['data'] = result['data'][:1]
            if fault == 'total_change' and page == 2:
                result['total'] = 4
            if fault == 'wrong_page':
                result['current_page'] = 5
            if fault == 'late_change' and calls.count(('POST', 'index/user')) > 2:
                result['data'][0] = {'id': 9, 'username': 'changed'}
            if fault == 'profile':
                for row in result['data']:
                    row['profile_name'] = None
        if path == 'user/1':
            if fault == 'renamed':
                result['data']['username'] = 'renamed'
            if fault == 'profile':
                result['data']['profile_name'] = None
            if fault == 'expiry':
                result['data']['expiration'] = 'wrong date'
            if fault == 'invalid_xml':
                result['data']['firstname'] = 'A\x01B'
        if path == 'user/overview/1':
            if fault == 'masked':
                result['data']['password'] = '********'
            if fault == 'empty_password':
                result['data']['password'] = ''
    with pytest.raises(exports.ExportProblem):
        collect(monkeypatch, change=change)


def test_job_cancel_expiry_and_bound_concurrency(monkeypatch):
    jobs = exports.ExportJobs()
    started, proceed = threading.Event(), threading.Event()
    def slow(connection, password, include, progress):
        started.set()
        proceed.wait(3)
        progress(1, 1)
        return b'example'
    monkeypatch.setattr(exports, 'export_data', slow)
    try:
        token = jobs.start(('user', 'credentials'), SimpleNamespace(**SETTINGS), SETTINGS['password'], False)
        assert started.wait(2)
        with pytest.raises(exports.HTTPException) as busy:
            jobs.start(('user', 'credentials'), SimpleNamespace(**SETTINGS), SETTINGS['password'], False)
        assert busy.value.status_code == 409
        with pytest.raises(exports.HTTPException):
            jobs.get(token, ('other', 'credentials'))
        jobs.forget(token)
        proceed.set()
        with pytest.raises(exports.HTTPException):
            jobs.get(token, ('user', 'credentials'))
    finally:
        proceed.set()
        jobs.stop()


def ready_job(monkeypatch, key, include=True):
    token = 'test-export'
    exports.service.entries[token] = {
        'key': key, 'status': 'ready', 'data': exports.workbook([], [], include, 'radius-reader'),
        'processed': 0, 'total': 0, 'include_passwords': include,
        'filename': 'airlink-users-test.xlsx', 'expires': time.monotonic() + 100,
    }
    return token


def test_endpoints_scope_permissions_credentials_and_no_secret_status(client, owner, monkeypatch):
    mid, manager = user(client, owner, 'manager', 'export-manager')
    _, viewer = user(client, owner, 'viewer', 'export-viewer')
    for headers in (owner, manager):
        assert client.put('/api/integrations/sas4', headers=headers, json=SETTINGS).status_code == 200
    assert client.put(f'/api/users/{mid}/sections', headers=owner, json={
        'sections': ['isp_card', 'isp_user_export'], 'editable_sections': ['isp_card']}).status_code == 200
    captured = []
    def start(key, connection, password, include):
        assert password == SETTINGS['password']
        captured.append(key)
        return ready_job(monkeypatch, key, include)
    monkeypatch.setattr(exports.service, 'start', start)
    path = '/api/integrations/sas4/client-exports'
    assert client.post(path, headers=viewer, json={}).status_code == 403
    assert client.post(path, json={}).status_code == 401
    assert client.post(path, headers=manager, json={'include_passwords': True, 'user_id': 'other'}).status_code == 422
    assert client.post(path, headers=manager, json={'include_passwords': 'yes'}).status_code == 422
    result = client.post(path, headers=manager, json={'include_passwords': True})
    assert result.status_code == 202, result.text
    token = result.json()['id']
    assert client.get(path + '/' + token, headers=owner).status_code == 404
    status = client.get(path + '/' + token, headers=manager)
    assert status.status_code == 200 and 'data' not in status.json()
    assert SETTINGS['password'] not in status.text
    transport, _ = fixture_transport(monkeypatch)
    original = sas4.sas4_session
    monkeypatch.setattr(sas4, 'sas4_session', lambda connection, password: original(connection, password, transport))
    download = client.get(path + '/' + token + '/file', headers=manager)
    assert download.status_code == 200, download.text[:100]
    assert download.headers['content-type'] == exports.MIME
    assert download.headers['cache-control'] == 'no-store'
    assert sheet(download.content)[0] == list(exports.COLUMNS)
    # Changing credentials prevents access to the old export even with the same manager ID.
    client.put('/api/integrations/sas4', headers=manager, json={**SETTINGS, 'password': 'Another-password'})
    assert client.get(path + '/' + token + '/file', headers=manager).status_code == 404
    with SessionLocal() as db:
        assert all(SETTINGS['password'] not in (row.target or '') for row in db.query(AuditLog).all())


def test_completed_download_needs_no_vendor_request(client, owner, monkeypatch):
    client.put('/api/integrations/sas4', headers=owner, json=SETTINGS)
    monkeypatch.setattr(exports.service, 'start', lambda key, connection, password, include: ready_job(monkeypatch, key))
    path = '/api/integrations/sas4/client-exports'
    token = client.post(path, headers=owner, json={}).json()['id']
    def no_upstream(*args, **kwargs):
        pytest.fail('A completed AirLink export must download without AirLink permission or network requests')
    monkeypatch.setattr(sas4, 'sas4_session', no_upstream)
    result = client.get(path + '/' + token + '/file', headers=owner)
    assert result.status_code == 200 and result.headers['content-type'] == exports.MIME
    assert sheet(result.content)[0] == list(exports.COLUMNS)


@pytest.mark.parametrize('blocked_path', ['index/user', 'user/1', 'user/overview/1'])
def test_source_denial_still_stops_export(monkeypatch, blocked_path):
    transport, calls = fixture_transport(monkeypatch, permissions=[])
    def restricted(request):
        if request.url.path.endswith('/' + blocked_path):
            return httpx.Response(403)
        return transport.handle_request(request)
    with pytest.raises(sas4.SAS4Error, match='rejected access'):
        exports.export_data(SimpleNamespace(**SETTINGS), SETTINGS['password'], True,
            lambda *args: None, httpx.MockTransport(restricted))
    assert ('GET', 'auth') not in calls


def test_explicit_export_grant_can_export_and_cancel_but_revocation_blocks(client, owner, monkeypatch):
    mid, manager = user(client, owner, 'manager', 'read-only-export')
    client.put('/api/integrations/sas4', headers=manager, json=SETTINGS)
    assert client.put(f'/api/users/{mid}/sections', headers=owner, json={
        'sections': ['isp_card', 'isp_user_export'], 'editable_sections': [], 'deletable_sections': []}).status_code == 200
    monkeypatch.setattr(exports.service, 'start', lambda key, connection, password, include: ready_job(monkeypatch, key))
    path = '/api/integrations/sas4/client-exports'
    assert client.post(path, headers=manager, json={}).status_code == 202
    assert client.post(path + '/test-export/cancel', headers=manager).status_code == 204
    assert client.get(path + '/test-export', headers=manager).status_code == 404
    client.post(path, headers=manager, json={})
    client.put(f'/api/users/{mid}/sections', headers=owner, json={'sections': ['isp_card']})
    for suffix in ('/test-export', '/test-export/file'):
        assert client.get(path + suffix, headers=manager).status_code == 403
    assert client.post(path, headers=manager, json={}).status_code == 403
    assert client.post(path + '/test-export/cancel', headers=manager).status_code == 403


def test_profile_and_manager_names_fall_back_to_user_list(monkeypatch):
    def change(path, result, calls):
        if path.startswith('user/'):
            result['data'].pop('profile_name', None)
            result['data'].pop('parent_username', None)
    data, _, _ = collect(monkeypatch, change=change)
    assert sheet(data)[1][2:4] == ['Home 20M', 'manager1']


def test_bounds_and_progress_cancel_abort_without_partial_file(monkeypatch):
    transport, _ = fixture_transport(monkeypatch)
    def cancelled(*args):
        raise exports.ExportProblem('Cancelled')
    with pytest.raises(exports.ExportProblem, match='Cancelled'):
        exports.export_data(SimpleNamespace(**SETTINGS), SETTINGS['password'], True, cancelled, transport)
    monkeypatch.setattr(exports, 'MAX_BYTES', 10)
    with pytest.raises(exports.ExportProblem, match='data limit'):
        exports.export_data(SimpleNamespace(**SETTINGS), SETTINGS['password'], True, lambda *a: None, transport)
    monkeypatch.setattr(exports, 'MAX_SECONDS', -1)
    with pytest.raises(exports.ExportProblem, match='exceeded 30 minutes'):
        exports.export_data(SimpleNamespace(**SETTINGS), SETTINGS['password'], True, lambda *a: None, transport)


def test_excel_escape_notation_is_literal_and_expired_jobs_are_unavailable():
    xml = exports.worksheet([['_x0041_', '+123', '@user', '  password  ']], [25, 25, 25, 25])
    assert '_x005F_x0041_' in xml
    assert '<f>' not in xml and '  password  </t>' in xml
    jobs = exports.ExportJobs()
    jobs.entries['expired'] = {'key': ('user', 'credential'), 'expires': time.monotonic() - 1}
    with pytest.raises(exports.HTTPException) as exc:
        jobs.get('expired', ('user', 'credential'))
    assert exc.value.status_code == 404


def test_export_requires_explicit_access_role_and_rechecks_revocation(client, owner, monkeypatch):
    mid, manager = user(client, owner, 'manager', 'export-role-staff')
    assert client.put('/api/integrations/sas4', headers=manager, json=SETTINGS).status_code == 200
    path = '/api/integrations/sas4/client-exports'
    calls = []
    def start(key, connection, password, include):
        calls.append(key)
        return ready_job(monkeypatch, key, include)
    monkeypatch.setattr(exports.service, 'start', start)
    # Existing managers and ordinary ISP Card roles get no implicit export grant.
    assert client.post(path, headers=manager, json={}).status_code == 403
    assert not calls
    role = {'name': 'Export staff', 'sections': ['isp_card'],
            'editable_sections': [], 'deletable_sections': []}
    created = client.post('/api/access-roles', headers=owner, json=role)
    assert created.status_code == 201, created.text
    rid = created.json()['id']
    assert client.put('/api/users/' + mid, headers=owner,
        json={'username': 'export-role-staff', 'access_role_id': rid}).status_code == 200
    assert client.post(path, headers=manager, json={}).status_code == 403
    role['sections'].append('isp_user_export')
    assert client.put('/api/access-roles/' + rid, headers=owner, json=role).status_code == 200
    me = client.get('/api/auth/me', headers=manager).json()
    assert 'isp_user_export' in me['sections'] and me['editable_sections'] == []
    assert client.post(path, headers=manager, json={}).status_code == 202
    assert client.get(path + '/test-export/file', headers=manager).status_code == 200
    role['sections'].remove('isp_user_export')
    assert client.put('/api/access-roles/' + rid, headers=owner, json=role).status_code == 200
    for method, suffix in [('POST', ''), ('GET', '/test-export'),
                           ('GET', '/test-export/file'), ('POST', '/test-export/cancel')]:
        assert client.request(method, path + suffix, headers=manager, **({'json': {}} if method == 'POST' else {})).status_code == 403
    # Export capability alone never grants access to subscriber data.
    role['sections'] = ['isp_user_export']
    assert client.put('/api/access-roles/' + rid, headers=owner, json=role).status_code == 200
    assert client.post(path, headers=manager, json={}).status_code == 403
    assert len(calls) == 1

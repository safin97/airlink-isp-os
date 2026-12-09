from dataclasses import replace
from starlette.requests import Request
from fastapi import Response
from airlink import api
from conftest import PASSWORD


def request(scheme):
    return Request({'type':'http', 'scheme':scheme, 'path':'/api/auth/login',
                    'headers':[(b'host', b'airlink.local')]})


def test_opt_in_uses_distinct_cookie_and_preserves_secure_https(monkeypatch):
    monkeypatch.setattr(api, 'settings', replace(api.settings, dashboard_http_enabled=True, secure_cookies=True))
    for scheme, name, secure in [('http','airlink_refresh_http',False), ('https','airlink_refresh',True)]:
        response = Response()
        api.refresh_cookie(response, 'test-only-cookie', request(scheme))
        header = response.headers['set-cookie']
        assert header.startswith(name+'=')
        assert ('; Secure' in header) is secure
        assert 'HttpOnly' in header and 'SameSite=strict' in header and 'Path=/api/auth' in header
    monkeypatch.setattr(api, 'settings', replace(api.settings, dashboard_http_enabled=False))
    assert api.auth_cookie(request('http')) == ('airlink_refresh', True)


def test_http_login_refresh_and_logout_with_existing_secure_cookie(client, owner, monkeypatch):
    monkeypatch.setattr(api, 'settings', replace(api.settings, dashboard_http_enabled=True, secure_cookies=True))
    client.cookies.clear()
    client.cookies.set('airlink_refresh', 'old-secure-cookie')
    login = client.post('/api/auth/login', json={'username':'owner','password':PASSWORD})
    assert login.status_code == 200
    assert login.headers['set-cookie'].startswith('airlink_refresh_http=')
    assert '; Secure' not in login.headers['set-cookie']
    refresh = client.post('/api/auth/refresh', headers={'X-AirLink-Request':'1'})
    assert refresh.status_code == 200, refresh.text
    logout = client.post('/api/auth/logout', headers={'Authorization':'Bearer '+refresh.json()['access_token']})
    assert logout.status_code == 200
    assert logout.headers['set-cookie'].startswith('airlink_refresh_http=')
    assert client.post('/api/auth/refresh', headers={'X-AirLink-Request':'1'}).status_code == 401

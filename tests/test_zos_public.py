import json

import httpx
from fastapi.testclient import TestClient

from scripts.zos_public import create_app


def test_public_map_api_keeps_relative_links_and_search_errors(tmp_path):
    seen = []
    def upstream(request):
        seen.append(str(request.url))
        if request.url.path.endswith('/config'):
            return httpx.Response(200, stream=httpx.ByteStream(b'{"provider":"OpenStreetMap","search_url":"/api/zos/maps/search"}'), headers={'Content-Type':'application/json'})
        return httpx.Response(429, stream=httpx.ByteStream(b'{"detail":"Wait before searching"}'), headers={'Retry-After':'2'})
    with gateway(tmp_path, upstream) as client:
        response=client.get('/api/zos/maps/config')
        assert response.json()['search_url']=='/api/zos/maps/search'
        response=client.get('/api/zos/maps/search?q=Zakho')
        assert response.status_code==429 and response.headers['retry-after']=='2'
        assert seen[-1].endswith('/api/zos/maps/search?q=Zakho')


def gateway(tmp_path, handler):
    (tmp_path / 'index.html').write_text('<html>ZOS</html>')
    (tmp_path / 'main.dart.js').write_text('/* Flutter build */')
    return TestClient(create_app(tmp_path, transport=httpx.MockTransport(handler)))


def test_public_gateway_exposes_only_zos_and_required_assets(tmp_path):
    def upstream(request):
        raise AssertionError('Blocked routes must never reach the shared server')

    with gateway(tmp_path, upstream) as client:
        assert client.get('/', follow_redirects=False).headers['location'] == '/KSS/customer'
        for path in ['/KSS', '/KSS/manage', '/kss/office', '/KSS/customer', '/KSS/customer/zos', '/KSS/driver', '/KSS/bus?key=test', '/KSS/airlink-company', '/KSS/customer/airlink-company']:
            response = client.get(path)
            assert response.status_code == 200
            assert response.headers['referrer-policy'] == 'strict-origin-when-cross-origin'
        # The old /ZOS address forwards to /KSS.
        for old, new in [('/ZOS', '/KSS'), ('/ZOS/manage', '/KSS/manage'), ('/zos/driver', '/KSS/driver'), ('/ZOS/bus?key=test', '/KSS/bus?key=test')]:
            assert client.get(old, follow_redirects=False).headers['location'] == new
        assert client.get('/main.dart.js').status_code == 200
        for path in ['/airlink', '/client', '/index.html', '/docs', '/openapi.json', '/api/users', '/api/auth/login', '/api/integrations/sas4/users', '/.env', '/api/zos/%252e%252e/auth/login']:
            for method in ['GET', 'POST']:
                assert client.request(method, path).status_code == 404
        assert client.post('/api/zos/setup').status_code == 404
        assert client.post('/api/zos/setup/').status_code == 404
        assert client.get('/assets/%2e%2e/.env').status_code == 404


def test_public_gateway_preserves_zos_auth_and_response_status(tmp_path):
    seen = []

    def upstream(request):
        seen.append(request)
        if request.url.path.endswith('/login'):
            assert json.loads(request.content) == {'username': 'test', 'password': 'test-only'}
            return httpx.Response(401, stream=httpx.ByteStream(b'{"detail":"Wrong username or password"}'), headers={'Content-Type': 'application/json'})
        return httpx.Response(200, stream=httpx.ByteStream(b'{"ok":true}'), headers={'Content-Type': 'application/json'})

    with gateway(tmp_path, upstream) as client:
        response = client.post('/api/zos/login', json={'username': 'test', 'password': 'test-only'})
        assert response.status_code == 401
        assert response.headers['cache-control'] == 'no-store'
        assert response.headers['referrer-policy'] == 'no-referrer'
        response = client.get('/api/zos/customer/me', headers={
            'Authorization': 'Bearer test-session', 'Cookie': 'airlink=private',
            'CF-Connecting-IP': '8.8.8.8', 'X-Forwarded-For': '1.1.1.1',
        })
        assert response.json() == {'ok': True}
        assert seen[-1].headers['authorization'] == 'Bearer test-session'
        assert seen[-1].headers['x-forwarded-for'] == '8.8.8.8'
        assert 'cookie' not in seen[-1].headers
        assert client.post('/api/zos/customer/login', content=b'x' * (512 * 1024 + 1)).status_code == 413
        assert len(seen) == 2


def test_public_gateway_handles_origin_failure_and_uploads(tmp_path):
    def upstream(request):
        raise httpx.ConnectError('Origin stopped', request=request)

    with gateway(tmp_path, upstream) as client:
        assert client.get('/api/zos/customer/config').status_code == 503
        assert client.post('/api/zos/vehicle-models/test/assets/model').status_code == 401
        assert client.post('/api/zos/vehicle-models/test/assets/model', headers={
            'Authorization': 'Bearer test-session', 'Content-Length': str(32 * 1024 * 1024),
        }).status_code == 413


def test_customer_gateway_sessions_are_isolated_and_secure(tmp_path):
    seen = []
    def upstream(request):
        seen.append(request)
        if request.url.path.endswith('/login'):
            return httpx.Response(200, stream=httpx.ByteStream(b'{"authenticated":true}'), headers=[
                ('set-cookie', 'airlink_client=customer-one; Path=/api/client; HttpOnly'),
                ('set-cookie', 'airlink_refresh=STAFF; Path=/api/auth'),
            ])
        return httpx.Response(200, stream=httpx.ByteStream(b'{}'))
    with gateway(tmp_path, upstream) as client:
        client.base_url = 'https://testserver'
        response = client.post('/api/client/login', headers={
            'X-AirLink-Request': '1', 'Origin': 'https://testserver',
            'Authorization': 'Bearer STAFF', 'Cookie': 'airlink_refresh=STAFF',
        }, json={})
        cookies = response.headers.get_list('set-cookie')
        assert len(cookies) == 1 and 'airlink_client=' in cookies[0]
        assert '; Secure' in cookies[0] and 'HttpOnly' in cookies[0] and 'SameSite=Strict' in cookies[0]
        assert seen[-1].headers['host'] == 'testserver'
        assert seen[-1].headers['origin'] == 'https://testserver'
        assert 'authorization' not in seen[-1].headers and 'cookie' not in seen[-1].headers
        client.get('/api/client/account')
        assert seen[-1].headers['cookie'] == 'airlink_client=customer-one'
        # A second visitor must never inherit the upstream HTTP client's session.
        client.cookies.clear()
        client.get('/api/client/account')
        assert 'cookie' not in seen[-1].headers
        client.get('/api/zos/customer/config')
        assert 'cookie' not in seen[-1].headers


def test_customer_gateway_blocks_staff_routes_wrong_methods_and_cross_origin(tmp_path):
    seen = []
    def upstream(request):
        seen.append(request)
        return httpx.Response(401, stream=httpx.ByteStream(b'{"detail":"Sign in"}'))
    with gateway(tmp_path, upstream) as client:
        for path in ['/api/client-portal', '/api/client/auto-login', '/api/client/settings', '/api/auth/login']:
            for method in ['GET', 'POST', 'PUT']:
                assert client.request(method, path).status_code == 404
        assert client.post('/api/client/packages').status_code == 404
        assert client.get('/api/client/login').status_code == 404
        assert client.post('/api/client/recharge', json={}).status_code == 403
        assert client.post('/api/client/login', headers={'X-AirLink-Request': '1', 'Origin': 'https://evil.example'}, json={}).status_code == 403
        assert seen == []
        for path in ['/api/client/account', '/api/client/cards', '/api/client/payments/abc-123']:
            assert client.get(path).status_code == 401
        assert client.post('/api/client/payments/abc-123/retry', headers={'X-AirLink-Request': '1'}, json={}).status_code == 401


def test_advertisement_upload_has_own_limit_and_keeps_owner_token(tmp_path):
    seen = []
    def upstream(request):
        seen.append(request)
        return httpx.Response(201, stream=httpx.ByteStream(b'{"image":"/api/zos/airlink/assets/test"}'))
    with gateway(tmp_path, upstream) as client:
        path = '/api/zos/airlink/assets'
        assert client.post(path, content=b'image').status_code == 401
        assert client.post(path, headers={'Authorization': 'Bearer owner',
            'Content-Length': str(10 * 1024 * 1024)}).status_code == 413
        response = client.post(path, headers={'Authorization': 'Bearer owner',
            'Content-Type': 'multipart/form-data; boundary=example'}, content=b'a' * 600000)
        assert response.status_code == 201
        assert len(seen) == 1 and len(seen[0].content) == 600000
        assert seen[0].headers['authorization'] == 'Bearer owner'


def test_kss_internet_forwarding_preserves_shared_identity_without_isp_cookies(tmp_path):
    seen = []
    def upstream(request):
        seen.append(request)
        return httpx.Response(200, stream=httpx.ByteStream(b'{"ok":true}'))
    with gateway(tmp_path, upstream) as client:
        path = '/api/zos/kss/internet/login'
        assert client.post(path, json={}).status_code == 403
        assert client.post(path, headers={'X-AirLink-Request':'1','Origin':'https://evil.example'},json={}).status_code==403
        assert seen == []
        assert client.post(path, headers={'Authorization':'Bearer KSS-CUSTOMER','X-AirLink-Request':'1',
            'Origin':'http://testserver','Cookie':'airlink_client=ISP; airlink_refresh=STAFF'},json={}).status_code==200
        assert seen[-1].headers['authorization']=='Bearer KSS-CUSTOMER'
        assert seen[-1].headers['x-airlink-request']=='1'
        assert seen[-1].headers['origin']=='http://testserver'
        assert seen[-1].headers['host']=='testserver'
        assert 'cookie' not in seen[-1].headers

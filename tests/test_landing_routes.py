import pytest


@pytest.mark.parametrize('url,target', [
    ('/client','/'), ('/client/','/'), ('/airlink/','/airlink'),
    ('/client?from=bookmark','/?from=bookmark'),
    ('/airlink/?from=bookmark','/airlink?from=bookmark'),
])
def test_legacy_links_and_trailing_slash_use_canonical_urls(client, url, target):
    response = client.get(url, follow_redirects=False)
    assert response.status_code == 302
    assert response.headers['location'] == target


def test_dashboard_route_does_not_replace_api_authentication(client):
    assert client.get('/api/auth/me').status_code == 401
    # This empty fixture has no customer-portal configuration. The API must
    # remain an unavailable JSON endpoint rather than falling through to HTML.
    response = client.get('/api/client/account')
    assert response.status_code == 503
    assert response.headers['content-type'].startswith('application/json')


def test_zos_address_serves_the_dashboard(client, tmp_path, monkeypatch):
    for path in ('/KSS', '/kss', '/KSS/manage', '/kss/manage', '/KSS/office', '/kss/office', '/KSS/customer', '/kss/customer', '/KSS/customer/zos', '/kss/customer/zos', '/KSS/driver', '/kss/driver', '/KSS/bus', '/kss/bus', '/KSS/airlink-company', '/kss/airlink-company', '/KSS/customer/airlink-company', '/kss/customer/airlink-company', '/admin', '/KSS/admin', '/kss/admin'):
        response = client.get(path, follow_redirects=False)
        # The page itself, or 503 where this checkout has no web build: never a redirect or the API.
        assert response.status_code in (200, 503)
        if response.status_code == 200:
            assert response.headers['content-type'].startswith('text/html')


def test_old_zos_addresses_move_to_kss(client):
    for old, new in (('/ZOS', '/KSS'), ('/ZOS/manage', '/KSS/manage'), ('/zos/driver', '/KSS/driver'), ('/ZOS/customer/airlink-company', '/KSS/customer/airlink-company'),
                     ('/ZOS/bus?key=abc', '/KSS/bus?key=abc')):
        r = client.get(old, follow_redirects=False)
        assert r.status_code == 308 and r.headers['location'] == new, (old, r.status_code)
    assert client.get('/api/zos/setup').status_code == 200  # the server paths stay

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

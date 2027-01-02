"""Loopback gateway for KSS and customer-only AirLink services."""
import argparse
import ipaddress
import re
from http.cookies import SimpleCookie
from urllib.parse import urlsplit
from contextlib import asynccontextmanager
from pathlib import Path

import httpx
from fastapi import FastAPI, Request
from starlette.background import BackgroundTask
from starlette.responses import FileResponse, RedirectResponse, Response, StreamingResponse
from starlette.staticfiles import StaticFiles


ROOT = Path(__file__).resolve().parents[1]
PAGE_PARTS = ('', '/manage', '/office', '/customer', '/customer/zos', '/driver', '/bus', '/airlink-company', '/customer/airlink-company')
PAGES = {'/kss' + part for part in PAGE_PARTS}
OLD_PAGES = {'/zos' + part for part in PAGE_PARTS}  # KSS's old address forwards to /KSS.
STATIC_FILES = {
    'flutter.js', 'flutter_bootstrap.js', 'flutter_service_worker.js', 'main.dart.js',
    'manifest.json', 'version.json', 'favicon.svg', 'airlink-horizontal.png',
}
RESPONSE_HEADERS = {
    'content-type', 'content-length', 'content-disposition', 'content-range',
    'accept-ranges', 'cache-control', 'expires', 'age', 'etag', 'last-modified', 'location', 'retry-after', 'vary',
}


CLIENT_READS = {'login-options', 'packages', 'account', 'connection', 'cards', 'fib-quote', 'payments'}
CLIENT_WRITES = {'login', 'logout', 'recharge', 'payments'}
CLIENT_COOKIES = {'airlink_client', 'airlink_client_http'}


def customer_route(path, method):
    if not path.startswith('/api/client/'):
        return False
    action = path[len('/api/client/'):]
    return ((method == 'GET' and (action in CLIENT_READS or re.fullmatch(r'payments/[a-zA-Z0-9-]{1,64}', action)))
            or (method == 'POST' and (action in CLIENT_WRITES or re.fullmatch(r'payments/[a-zA-Z0-9-]{1,64}/retry', action))))


def create_app(web=ROOT / 'frontend/build/web', upstream='http://127.0.0.1:18080', transport=None):
    @asynccontextmanager
    async def lifespan(app):
        async with httpx.AsyncClient(
            base_url=upstream, transport=transport, trust_env=False,
            timeout=httpx.Timeout(90, connect=5), follow_redirects=False,
        ) as client:
            app.state.upstream = client
            yield

    app = FastAPI(lifespan=lifespan, docs_url=None, redoc_url=None, openapi_url=None)
    static = StaticFiles(directory=web)

    @app.middleware('http')
    async def security_headers(request, call_next):
        response = await call_next(request)
        response.headers['X-Content-Type-Options'] = 'nosniff'
        # Browser map requests must identify the site to the tile provider.
        # Keep API responses private; cross-origin assets receive only the origin.
        response.headers['Referrer-Policy'] = (
            'no-referrer' if request.url.path.startswith('/api/') and not request.url.path.startswith('/api/zos/vehicle-renderer/') else 'strict-origin-when-cross-origin'
        )
        response.headers['X-Frame-Options'] = 'SAMEORIGIN'
        response.headers['Content-Security-Policy'] = "frame-ancestors 'self'"
        response.headers['Cache-Control'] = 'no-store' if request.url.path.startswith('/api/') else 'no-cache'
        return response

    @app.api_route('/{path:path}', methods=['GET', 'HEAD', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS'])
    async def serve(request: Request, path: str):
        url_path = '/' + path
        # Reject ambiguities before either httpx or the origin normalizes paths.
        if '\\' in path or '%' in path or any(piece in ('.', '..') for piece in path.split('/')):
            return Response('Not found', status_code=404)
        customer = customer_route(url_path, request.method)
        linked_internet = url_path.startswith('/api/zos/kss/internet/')
        if (customer or linked_internet) and request.method == 'POST':
            origin = request.headers.get('origin')
            if (request.headers.get('x-airlink-request') != '1' or
                    (origin and (urlsplit(origin).scheme not in ('http', 'https') or
                                 urlsplit(origin).netloc != request.headers.get('host')))):
                return Response('{"detail":"Same-origin request required"}', status_code=403, media_type='application/json')
        if customer or url_path.startswith('/api/zos/'):
            # First-owner creation is a local administrative operation.
            if url_path.rstrip('/') == '/api/zos/setup' and request.method not in ('GET', 'HEAD'):
                return Response('Not found', status_code=404)
            offer_upload = url_path == '/api/zos/airlink/assets'
            upload = offer_upload or (url_path.startswith('/api/zos/vehicle-models/') and '/assets/' in url_path)
            if upload and request.method == 'POST' and not request.headers.get('authorization', '').lower().startswith('bearer '):
                return Response('{"detail":"Sign in required"}', status_code=401, media_type='application/json')
            limit = (9 if offer_upload else 31) * 1024 * 1024 if upload else 512 * 1024
            try:
                if int(request.headers.get('content-length', '0')) > limit:
                    return Response('Request too large', status_code=413)
            except ValueError:
                return Response('Invalid request length', status_code=400)
            body = bytearray()
            async for chunk in request.stream():
                body.extend(chunk)
                if len(body) > limit:
                    return Response('Request too large', status_code=413)
            headers = {
                name: request.headers[name] for name in
                ('authorization', 'content-type', 'accept', 'range', 'if-none-match', 'if-modified-since')
                if name in request.headers
            }
            headers['accept-encoding'] = 'identity'
            if linked_internet:
                headers['host'] = request.headers['host']
                for name in ('origin', 'x-airlink-request'):
                    if name in request.headers:
                        headers[name] = request.headers[name]
            if customer:
                headers.pop('authorization', None)
                headers['host'] = request.headers['host']
                for name in ('origin', 'x-airlink-request'):
                    if name in request.headers:
                        headers[name] = request.headers[name]
                cookie = '; '.join(f'{name}={value}' for name, value in request.cookies.items()
                                   if name in CLIENT_COOKIES and re.fullmatch(r'[A-Za-z0-9_-]{1,256}', value))
                if cookie:
                    headers['cookie'] = cookie
            # Cloudflare supplies this header; caller-supplied forwarding headers
            # and staff cookies are deliberately not passed to the origin.
            try:
                address = ipaddress.ip_address(request.headers.get('cf-connecting-ip', ''))
                if address.is_global:
                    headers['x-forwarded-for'] = str(address)
            except ValueError:
                pass
            target = url_path + ('?' + request.url.query if request.url.query else '')
            client = request.app.state.upstream
            try:
                # Construct directly: never merge the shared HTTP client's cookie jar.
                outgoing = httpx.Request(request.method, upstream + target, headers=headers, content=bytes(body))
                result = await client.send(outgoing, stream=True)
                client.cookies.clear()
            except httpx.HTTPError:
                return Response('{"detail":"KSS is temporarily unavailable."}', status_code=503, media_type='application/json')
            response_headers = {name: value for name, value in result.headers.items() if name in RESPONSE_HEADERS}
            location = response_headers.get('location', '')
            if location.startswith(upstream + '/'):
                response_headers['location'] = location[len(upstream):]
            response = StreamingResponse(
                result.aiter_raw(), status_code=result.status_code, headers=response_headers,
                background=BackgroundTask(result.aclose),
            )
            if customer:
                for header in result.headers.get_list('set-cookie'):
                    cookies = SimpleCookie()
                    cookies.load(header)
                    for name, cookie in cookies.items():
                        if name not in CLIENT_COOKIES:
                            continue
                        cookie['path'] = '/api/client'
                        cookie['domain'] = ''
                        cookie['secure'] = True
                        cookie['httponly'] = True
                        cookie['samesite'] = 'Strict'
                        response.headers.append('set-cookie', cookie.OutputString())
            return response
        if request.method not in ('GET', 'HEAD'):
            return Response('Not found', status_code=404)
        if url_path == '/':
            return RedirectResponse('/KSS/customer', status_code=307)
        if url_path.lower().rstrip('/') in OLD_PAGES:
            target = '/KSS' + url_path.rstrip('/')[4:]
            return RedirectResponse(target + ('?' + request.url.query if request.url.query else ''), status_code=308)
        if url_path.lower().rstrip('/') in PAGES:
            return FileResponse(web / 'index.html', media_type='text/html')
        if path in STATIC_FILES or path.startswith(('assets/', 'canvaskit/', 'icons/')):
            return await static.get_response(path, request.scope)
        return Response('Not found', status_code=404)

    return app


if __name__ == '__main__':
    import uvicorn
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--port', type=int, default=18082)
    args = parser.parse_args()
    uvicorn.run(create_app(), host='127.0.0.1', port=args.port, access_log=False, proxy_headers=False)

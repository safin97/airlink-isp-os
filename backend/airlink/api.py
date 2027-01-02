import asyncio
import csv
import io
import json
import secrets
import socket
import jwt
from contextlib import asynccontextmanager, suppress
import os
from datetime import timedelta
from typing import Optional
from fastapi import FastAPI, Depends, HTTPException, Request, Response, WebSocket, WebSocketDisconnect, Query
from fastapi.encoders import jsonable_encoder
from fastapi.exceptions import RequestValidationError
from fastapi.exception_handlers import request_validation_exception_handler
from fastapi.responses import JSONResponse
from sqlalchemy import select, func, text, delete, update, or_, case
from sqlalchemy.exc import IntegrityError
from redis import Redis
from redis.exceptions import RedisError
from .availability import status_fresh
from . import device_management, device_access, online_device, snmp_visibility, device_login_profiles
from . import ttlock, ttlock_mobile, ttlock_bridge, towers_device_access, file_restore, download_backups, mega_backups, deye, customer_telegram, telegram_account, recharge_telegram, twilio_whatsapp
from .deye_monitor import service as deye_monitor_service
from . import __version__, discovery, sas4, payments, tower_api, section_access, manager_places, access_roles, manager_parents, sas4_reports
from . import card_system, client_portal, device_telemetry, ethernet_history
from . import system_terminal, remote_ssh, service_controls, performance_settings, sas4_sessions
from . import analytics_cache, trading, zos, zos_vehicles, zos_advertisements, kss_ads, kss_apps, kss_flights, kss_orders
from . import sas4_export, sas4_managers, sas4_manager_actions, sas4_user_actions
from .models import DeviceTelemetrySnapshot
from .customer_probes import service as customer_probe_service
from .customer_collector import service as customer_collector_service
from .registration_usernames import service as registration_username_service
from .registration_usernames import enrich as enrich_registration_usernames
from .wireless_clients import registration_state
from . import snmp_discovery
from .schemas import SNMPDiscoveryInput, SNMPPublicProfileInput, DeviceSNMPAssignment, DeviceEthernetDisplay, DeviceEthernetResolve
from .system_stats import service as system_stats_service
from .vendor_identity import VENDOR_LABELS
from .config import settings
from .db import get_db, SessionLocal
from .models import (User, Role, Initialization, LoginSession, RefreshToken, Tower, Place, TowerPlace, ManagerPlace, Sector, Device, DeviceOutage,
                     AccessRole, UserSectionAccess, UserSectionEdits, UserSectionDeletes, UserManagerRole, UserAccessRole, DeviceAssignment, SNMPProfile, Metric, Alert, Interface, NetworkLink, UpdateHistory, AuditLog, now, audit)
from .security import (hasher, dummy_hash, verify_password, digest, aware, access_token, issue_refresh,
                       current_user, owner, settings_access, updates_access, resolve_user, cipher, bearer)
from .schemas import WirelessSSIDInput, SNMPDiscoveryProfileInput, Login, Setup, UserInput, PlaceInput, TowerInput, SectorInput, DeviceInput, ProfileInput, LinkInput, DiscoveryInput, ManagerUpdate, PasswordChange, SectionAccessInput

cache = Redis.from_url(settings.redis_url, decode_responses=True, socket_connect_timeout=2, socket_timeout=2)


@asynccontextmanager
async def lifespan(app):
    settings.validate()
    taxi_dispatch = None if os.environ.get('AIRLINK_TESTING') == 'true' else asyncio.create_task(kss_taxi.dispatch_worker())
    task = None if os.environ.get('AIRLINK_TESTING') == 'true' else asyncio.create_task(payments.payment_worker())
    wallet_payments = None if os.environ.get('AIRLINK_TESTING') == 'true' else asyncio.create_task(kss_wallet.funding_worker())
    customer_messages = None if os.environ.get('AIRLINK_TESTING') == 'true' else asyncio.create_task(customer_telegram.worker())
    twilio_whatsapp_messages = None if os.environ.get('AIRLINK_TESTING') == 'true' else asyncio.create_task(twilio_whatsapp.worker())
    if os.environ.get('AIRLINK_TESTING') != 'true':
        customer_probe_service.start()
        customer_collector_service.start()
        system_stats_service.start()
        deye_monitor_service.start()
        trading.service.start()
    try:
        yield
    finally:
        if wallet_payments:
            wallet_payments.cancel()
            with suppress(asyncio.CancelledError):
                await wallet_payments
        if taxi_dispatch:
            taxi_dispatch.cancel()
            with suppress(asyncio.CancelledError):
                await taxi_dispatch
        if twilio_whatsapp_messages:
            twilio_whatsapp_messages.cancel()
            with suppress(asyncio.CancelledError):
                await twilio_whatsapp_messages
        if customer_messages:
            customer_messages.cancel()
            with suppress(asyncio.CancelledError):
                await customer_messages
        trading.service.stop()
        deye_monitor_service.stop()
        customer_collector_service.stop()
        registration_username_service.stop()
        customer_probe_service.stop()
        system_stats_service.stop()
        sas4_export.service.stop()
        if task:
            task.cancel()
            with suppress(asyncio.CancelledError):
                await task


app = FastAPI(title="AirLink ISP OS", version=__version__, lifespan=lifespan)
app.include_router(device_access.router)
app.include_router(online_device.router)
app.include_router(snmp_visibility.router)
app.include_router(device_login_profiles.router)
app.include_router(towers_device_access.router)
app.include_router(file_restore.router)
app.include_router(download_backups.router)
app.include_router(mega_backups.router)
app.include_router(deye.router)
app.include_router(ttlock.router)
app.include_router(ttlock_mobile.router)
app.include_router(ttlock_bridge.router)
app.include_router(customer_telegram.router)
app.include_router(telegram_account.router)
app.include_router(recharge_telegram.router)
app.include_router(twilio_whatsapp.router)
app.include_router(sas4.router)
app.include_router(sas4_export.router)
app.include_router(sas4_reports.router)
app.include_router(sas4_managers.router)
app.include_router(sas4_manager_actions.router)
app.include_router(sas4_user_actions.router)
app.include_router(payments.router)
app.include_router(card_system.router)
app.include_router(client_portal.router)
app.include_router(client_portal.settings_router)
app.include_router(access_roles.router)
app.include_router(system_terminal.router)
app.include_router(trading.router)
app.include_router(zos.router)
app.include_router(zos_advertisements.router)
app.include_router(kss_ads.router)
app.include_router(kss_apps.router)
app.include_router(kss_flights.router)
app.include_router(kss_orders.router)
from . import kss_maps
app.include_router(kss_maps.router)
from . import kss_whatsapp
app.include_router(kss_whatsapp.router)
from . import kss_manager_phone
app.include_router(kss_manager_phone.router)
from . import kss_superapp, kss_wallet, kss_services, kss_taxi, kss_internet, kss_bus
app.include_router(kss_superapp.router)
app.include_router(kss_wallet.router)
from . import kss_wallet_withdrawals
app.include_router(kss_wallet_withdrawals.router)
app.include_router(kss_services.router)
app.include_router(kss_taxi.router)
app.include_router(kss_internet.router)
app.include_router(kss_bus.router)
app.include_router(zos_advertisements.os_router)
app.include_router(zos_vehicles.router)
app.add_middleware(zos_vehicles.VehicleUploadLimitMiddleware)
app.include_router(remote_ssh.router)
app.include_router(service_controls.router)
app.include_router(performance_settings.router)
app.include_router(sas4_sessions.router)


@app.middleware("http")
async def headers(request, call_next):
    response = await call_next(request)
    response.headers["Cache-Control"] = "no-store"
    response.headers["X-Content-Type-Options"] = "nosniff"
    return response


@app.exception_handler(RequestValidationError)
async def safe_device_login_validation(request, exc):
    if request.url.path.startswith('/api/integrations/sas4/user-actions'):
        return JSONResponse(status_code=422, content={'detail': 'Check the user form values and try again.'})
    if request.url.path.startswith('/api/integrations/sas4/managers'):
        return JSONResponse(status_code=422, content={'detail': 'Check the manager form values and try again.'})
    if request.url.path == '/api/users' or request.url.path.startswith('/api/users/'):
        # Account forms can include both login and remote connection passwords.
        # Preserve field errors without echoing rejected credentials or objects.
        return JSONResponse(status_code=422, content={'detail': [
            {key: error[key] for key in ('loc', 'msg', 'type')}
            for error in exc.errors()]}, headers={'Cache-Control': 'no-store'})
    if request.url.path.startswith(('/api/system/terminal', '/api/system/ssh')):
        return JSONResponse(status_code=422, content={'detail': 'Invalid remote access request'},
                            headers={'Cache-Control': 'no-store'})
    if request.url.path.startswith('/api/zos'):
        # Sign-in forms carry passwords; never echo the rejected input.
        return JSONResponse(status_code=422, content={'detail': [
            {key: error[key] for key in ('loc', 'msg', 'type')}
            for error in exc.errors()]}, headers={'Cache-Control': 'no-store'})
    if request.url.path.startswith('/api/client'):
        return JSONResponse(status_code=422, content={'detail': 'Check the sign-in or recharge details and try again.'})
    if request.url.path.startswith('/api/card-system'):
        return JSONResponse(status_code=422, content={'detail': 'Enter a PIN of 1–128 characters and a label of up to 120 characters.'})
    if request.url.path.startswith('/api/integrations/twilio-whatsapp'):
        return JSONResponse(status_code=422, content={'detail': 'Check the Twilio Account SID, Auth Token, WhatsApp sender, Content SIDs and timezone.'})
    if request.url.path.startswith('/api/integrations/telegram-account'):
        return JSONResponse(status_code=422, content={'detail': 'Check the Telegram API ID, API hash, phone, code or password.'})
    if request.url.path.startswith('/api/integrations/customer-telegram'):
        return JSONResponse(status_code=422, content={'detail': 'Check the bot token, timezone and notification language.'})
    if request.url.path.startswith('/api/integrations/ttlock'):
        return JSONResponse(status_code=422, content={'detail': 'Check the TTLock region, app account, Client ID, Client Secret and requested action.'},
                            headers={'Cache-Control': 'no-store'})
    if request.url.path.startswith('/api/integrations/deye'):
        return JSONResponse(status_code=422, content={'detail': 'Check the Deye Cloud account, region and application credentials.'},
                            headers={'Cache-Control': 'no-store'})
    if request.url.path.startswith('/api/backups/'):
        return JSONResponse(status_code=422, content={'detail': 'Invalid backup settings. Use a password with 12–1024 characters and check the required fields.'},
                            headers={'Cache-Control': 'no-store'})
    if request.url.path.rstrip('/') == '/api/integrations/sas4/device-access':
        return JSONResponse(status_code=422, content={
            'detail': 'Invalid device login settings. Check the username, password and connection options.'},
            headers={'Cache-Control': 'no-store'})
    return await request_validation_exception_handler(request, exc)


@app.exception_handler(IntegrityError)
async def conflict(request, exc):
    from fastapi.responses import JSONResponse
    return JSONResponse(status_code=409, content={"detail": "Conflict: duplicate value or resource still has dependents"})


def limited(key, limit=8, seconds=300):
    try:
        count = cache.incr("rate:" + key)
        if count == 1:
            cache.expire("rate:" + key, seconds)
        if count > limit:
            raise HTTPException(429, "Too many attempts; wait five minutes")
    except RedisError:
        raise HTTPException(503, "Authentication rate limiter unavailable")


def public(obj):
    hidden = {"password_hash", "encrypted_credentials"}
    result = {c.name: getattr(obj, c.name) for c in obj.__table__.columns if c.name not in hidden}
    if isinstance(obj, User):
        from . import deye_access
        result['show_deye_solar'] = deye_access.visible(obj)
        result['show_snmp_profiles'] = snmp_visibility.visible(obj)
        if section_access.has_capability(obj, 'snmp_sharing'):
            result['default_snmp_profile_visibility'] = snmp_visibility.new_account_default(obj)
        if obj.role == 'owner':
            result['visible_sections'] = section_access.owner_visibility(obj)
        result['sections'] = section_access.effective(obj)
        result['editable_sections'] = section_access.editable(obj)
        result['deletable_sections'] = section_access.deletable(obj)
        result.update(access_roles.user_role(obj))
        result['place_ids'] = manager_places.public_places(obj)
        result.update(manager_parents.public_parent(obj))
    return result


def commit(db, user, action, target=None):
    audit(db, user, action, target)
    db.commit()


def get(db, model, key):
    obj = db.get(model, key)
    if obj is None:
        raise HTTPException(404, "Resource not found")
    return obj


def tower_ids(db, user):
    if user.role in ("owner", "viewer"):
        return select(Tower.id)
    if user.role == "manager":
        return manager_places.managed_towers(user.id)
    return select(Device.tower_id).join(DeviceAssignment, DeviceAssignment.device_id == Device.id).where(DeviceAssignment.user_id == user.id)


def devices_query(db, user):
    q = select(Device)
    if user.role == "technician":
        return q.join(DeviceAssignment, DeviceAssignment.device_id == Device.id).where(DeviceAssignment.user_id == user.id)
    return q.where(Device.tower_id.in_(tower_ids(db, user)))


def sectors_query(db, user):
    query = select(Sector).where(Sector.tower_id.in_(tower_ids(db, user)))
    if user.role == 'technician':
        query = query.where(Sector.id.in_(devices_query(db, user).with_only_columns(Device.sector_id)))
    return query


def check_tower(db, user, tower_id, write=False):
    tower = get(db, Tower, tower_id)
    if write and user.role not in ("owner", "manager") and section_access.role_policy(user, db) is None:
        raise HTTPException(403, "Inventory write access required")
    if tower_id not in db.scalars(tower_ids(db, user)).all():
        raise HTTPException(404, "Resource not found")
    return tower


def check_device(db, user, device_id):
    obj = db.scalar(devices_query(db, user).where(Device.id == device_id))
    if not obj:
        raise HTTPException(404, "Resource not found")
    return obj


def auth_cookie(request=None):
    # Keep HTTPS cookies Secure; HTTP opt-in uses a separate name so an existing
    # Secure cookie cannot prevent the browser from saving its HTTP counterpart.
    if request is not None and settings.dashboard_http_enabled and request.url.scheme == 'http':
        return 'airlink_refresh_http', False
    return 'airlink_refresh', settings.secure_cookies


def refresh_cookie(response, value, request=None):
    name, secure = auth_cookie(request)
    response.set_cookie(name, value, httponly=True, secure=secure,
                        samesite="strict", path="/api/auth", max_age=7 * 86400)


def session_response(db, user, response, request=None):
    session = LoginSession(user_id=user.id, expires_at=now() + timedelta(days=7))
    db.add(session)
    db.flush()
    refresh_cookie(response, issue_refresh(db, session), request)
    commit(db, user, "auth.login")
    return {"access_token": access_token(user, session), "expires_in": settings.access_seconds, "user": public(user)}


@app.get("/api/health")
def health(db=Depends(get_db)):
    try:
        db.execute(text("SELECT 1"))
        cache.ping()
    except Exception:
        raise HTTPException(503, "Database or Redis unavailable")
    return {"status": "ok", "version": __version__}


@app.get("/api/setup/status")
def setup_status(db=Depends(get_db)):
    return {"initialized": db.get(Initialization, 1) is not None}


@app.post("/api/setup", status_code=201)
def setup(data: Setup, request: Request, db=Depends(get_db)):
    limited("setup:" + request.client.host)
    if not settings.bootstrap_token or not secrets.compare_digest(data.token, settings.bootstrap_token):
        raise HTTPException(403, "Invalid local setup token")
    if db.get(Initialization, 1):
        raise HTTPException(409, "Owner already initialized")
    user = User(username=data.username, password_hash=hasher.hash(data.password), role="owner")
    db.add(user)
    db.flush()
    # Singleton primary key makes concurrent first-owner requests atomic.
    db.add(Initialization(id=1, owner_id=user.id))
    commit(db, user, "system.initialize")
    return public(user)


@app.post("/api/auth/login")
def login(data: Login, request: Request, response: Response, db=Depends(get_db)):
    limited("ip:" + request.client.host, 30)
    limited("user:" + digest(data.username.lower()), 10)
    user = db.scalar(select(User).where(User.username == data.username))
    valid = verify_password(data.password, user.password_hash if user else dummy_hash)
    if not valid or not user or not user.active:
        audit(db, None, "auth.failed")
        db.commit()
        raise HTTPException(401, "Invalid username or password")
    if hasher.check_needs_rehash(user.password_hash):
        user.password_hash = hasher.hash(data.password)
    return session_response(db, user, response, request)


@app.post("/api/auth/refresh")
def refresh(request: Request, response: Response, db=Depends(get_db)):
    if request.headers.get("X-AirLink-Request") != "1":
        raise HTTPException(403, "Same-origin request header required")
    raw = request.cookies.get(auth_cookie(request)[0], "")
    token = db.scalar(select(RefreshToken).where(RefreshToken.digest == digest(raw)).with_for_update())
    if not token:
        raise HTTPException(401, "Session expired")
    session = db.scalar(select(LoginSession).where(LoginSession.id == token.session_id).with_for_update())
    if token.consumed:
        session.revoked = True
        commit(db, None, "auth.refresh_reuse", session.id)
        raise HTTPException(401, "Refresh token reused; session revoked")
    user = get(db, User, session.user_id)
    if session.revoked or aware(session.expires_at) <= now() or not user.active:
        raise HTTPException(401, "Session expired")
    token.consumed = True
    refresh_cookie(response, issue_refresh(db, session), request)
    db.commit()
    return {"access_token": access_token(user, session), "expires_in": settings.access_seconds, "user": public(user)}


@app.post("/api/auth/logout")
def logout(request: Request, response: Response, credentials=Depends(bearer), user=Depends(current_user), db=Depends(get_db)):
    claims = jwt.decode(credentials.credentials, settings.secret, algorithms=["HS256"],
                        audience="airlink-dashboard", issuer="airlink")
    session = get(db, LoginSession, claims["sid"])
    session.revoked = True
    cookie_name, secure = auth_cookie(request)
    response.delete_cookie(cookie_name, path="/api/auth", secure=secure, httponly=True, samesite='strict')
    commit(db, user, "auth.logout")
    return {"ok": True}


@app.get("/api/auth/me")
def me(user=Depends(current_user)):
    return public(user)


@app.put("/api/auth/password")
def change_password(data: PasswordChange, credentials=Depends(bearer), user=Depends(current_user), db=Depends(get_db)):
    limited("password-change:" + user.id, limit=8)
    db.refresh(user, with_for_update=True)
    if not verify_password(data.current_password, user.password_hash):
        raise HTTPException(403, "Current password is incorrect")
    claims = jwt.decode(credentials.credentials, settings.secret, algorithms=["HS256"],
                        audience="airlink-dashboard", issuer="airlink")
    prepared = broker('ssh.password.prepare', {'owner_id': user.id, 'ssh_password': data.new_password}) if user.role == 'owner' else {}
    user.password_hash = hasher.hash(data.new_password)
    db.execute(update(LoginSession).where(LoginSession.user_id == user.id,
        LoginSession.id != claims['sid']).values(revoked=True))
    commit(db, user, "auth.password_change", user.id)
    if prepared.get('prepared'):
        try:
            broker('ssh.password.finish', {'owner_id': user.id, 'token': prepared['token'],
                                         'ssh_password': data.new_password})
        except Exception:
            # The dashboard password is committed. The SSH account stays locked
            # if synchronization fails; never silently retain the old credential.
            return {'ok': True, 'ssh_sync_pending': True,
                    'message': 'Your login password changed. SSH password synchronization needs attention. Open Settings → SSH remote access and save using your new login password.'}
    return {"ok": True}


def manageable_account(db, actor, target):
    """Delegated administrators cannot take over more privileged accounts."""
    if actor.role == 'owner':
        return True
    if actor.id == target.id or target.role != 'manager':
        return False
    from types import SimpleNamespace
    policy = SimpleNamespace(sections=section_access.effective(target, db),
        editable_sections=section_access.editable(target, db),
        deletable_sections=section_access.deletable(target, db))
    return (access_roles.grantable(db, actor, policy)
            and set(manager_places.public_places(target)).issubset(manager_places.public_places(actor))
            and set(db.scalars(tower_ids(db, target))).issubset(db.scalars(tower_ids(db, actor))))


def require_manageable_account(db, actor, target):
    if not manageable_account(db, actor, target):
        raise HTTPException(403, 'You can manage only other managers within your permissions and inventory scope')


def account_public(db, account):
    result = public(account)
    if account.role == 'manager':
        result['airlink_connection'] = sas4.connection_status(db.get(sas4.SAS4UserConnection, account.id))
    return result


def configure_account_connection(db, actor, account, data):
    if data.airlink_connection is None:
        return
    if account.role != 'manager':
        raise HTTPException(422, 'AirLink connection settings apply to manager accounts')
    sas4.configure_connection(db, account.id, data.airlink_connection)
    audit(db, actor, 'sas4.configure_account', account.id)


@app.get("/api/users")
def users(user=Depends(owner), db=Depends(get_db)):
    return [{**account_public(db, x), "can_manage": manageable_account(db, user, x)} for x in db.scalars(select(User).order_by(User.username))
            if user.role == "owner" or manageable_account(db, user, x)]


@app.get('/api/users/access-options')
def assignable_account_roles(user=Depends(owner), db=Depends(get_db)):
    return [access_roles.public(db, row, user) for row in db.scalars(select(AccessRole).order_by(AccessRole.name))
            if access_roles.grantable(db, user, row)]


@app.post("/api/users", status_code=201)
def add_user(data: UserInput, user=Depends(owner), db=Depends(get_db)):
    manager_parents.lock(db)
    if user.role != 'owner' and (data.role != 'manager' or not (data.access_role_id or data.manager_role_id)):
        raise HTTPException(403, 'Choose a manager account with an explicit access role within your permissions')
    obj = User(username=data.username, password_hash=hasher.hash(data.password), role=data.role)
    db.add(obj)
    db.flush()
    manager_places.save(db, obj, data.place_ids)
    access_roles.assign_input(db, obj, data)
    manager_parents.save(db, obj, data)
    if user.role != 'owner' and data.show_snmp_profiles is not None:
        section_access.require_any(user, ('snmp_sharing',), db, write=True)
    snmp_visibility.save(db, obj, data.show_snmp_profiles)
    require_manageable_account(db, user, obj)
    configure_account_connection(db, user, obj, data)
    commit(db, user, "user.create", obj.id)
    return account_public(db, obj)


@app.put("/api/users/{user_id}")
def edit_account(user_id: str, data: ManagerUpdate, user=Depends(owner), db=Depends(get_db)):
    manager_parents.lock(db)
    obj = get(db, User, user_id)
    require_manageable_account(db, user, obj)
    if obj.role == "owner":
        raise HTTPException(409, "Owner accounts cannot be edited here")
    next_role = data.role or obj.role
    role_changed = next_role != obj.role
    changed = obj.username != data.username or data.password is not None or role_changed
    if role_changed:
        previous_role = obj.role
        if previous_role == 'manager':
            manager_parents.clear(db, obj.id)
            db.execute(update(Tower).where(Tower.manager_id == obj.id).values(manager_id=None))
            db.execute(delete(ManagerPlace).where(ManagerPlace.user_id == obj.id))
            db.execute(delete(UserManagerRole).where(UserManagerRole.user_id == obj.id))
            db.execute(delete(UserAccessRole).where(UserAccessRole.user_id == obj.id))
        if previous_role == 'technician':
            db.execute(delete(DeviceAssignment).where(DeviceAssignment.user_id == obj.id))
        obj.role = next_role
        audit(db, user, 'user.role_change', f'{obj.id}:{previous_role}->{next_role}')
    manager_places.save(db, obj, data.place_ids)
    access_roles.assign_input(db, obj, data)
    manager_parents.save(db, obj, data)
    if user.role != 'owner' and data.show_snmp_profiles is not None:
        section_access.require_any(user, ('snmp_sharing',), db, write=True)
    snmp_visibility.save(db, obj, data.show_snmp_profiles)
    obj.username = data.username
    if data.password is not None:
        obj.password_hash = hasher.hash(data.password)
    if changed:
        db.execute(update(LoginSession).where(LoginSession.user_id == obj.id).values(revoked=True))
    require_manageable_account(db, user, obj)
    configure_account_connection(db, user, obj, data)
    commit(db, user, "user.update", obj.id)
    return account_public(db, obj)


@app.put("/api/users/{user_id}/sections")
def set_user_sections(user_id: str, data: SectionAccessInput, user=Depends(owner), db=Depends(get_db)):
    obj = get(db, User, user_id)
    require_manageable_account(db, user, obj)
    if obj.role == 'owner':
        raise HTTPException(409, 'Owner accounts always have full access')
    if obj.role != 'manager':
        raise HTTPException(422, 'Section permissions apply to manager accounts')
    if section_access.role_policy(obj, db) is not None:
        raise HTTPException(409, 'This account uses a role. Edit its access group in Access Roles.')
    row = db.get(UserSectionAccess, obj.id)
    if row is None:
        row = UserSectionAccess(user_id=obj.id)
        db.add(row)
    row.sections = [key for key in section_access.ASSIGNABLE if key in data.sections]
    edits = db.get(UserSectionEdits, obj.id)
    if data.editable_sections is not None:
        if edits is None:
            edits = UserSectionEdits(user_id=obj.id)
            db.add(edits)
        edits.sections = [key for key in row.sections if key in data.editable_sections]
    elif edits is not None:
        edits.sections = [key for key in row.sections if key in edits.sections]
    deletes = db.get(UserSectionDeletes, obj.id)
    if data.deletable_sections is not None:
        if deletes is None:
            deletes = UserSectionDeletes(user_id=obj.id)
            db.add(deletes)
        deletes.sections = [key for key in row.sections if key in data.deletable_sections]
    elif deletes is not None:
        deletes.sections = [key for key in row.sections if key in deletes.sections]
    db.flush()
    require_manageable_account(db, user, obj)
    commit(db, user, 'user.sections', obj.id + ':view=' + ','.join(row.sections)
           + ';edit=' + ','.join(edits.sections if edits is not None else row.sections)
           + ';delete=' + ','.join(deletes.sections if deletes is not None else (edits.sections if edits is not None else row.sections)))
    return public(obj)


@app.delete("/api/users/{user_id}", status_code=204)
def delete_account(user_id: str, user=Depends(owner), db=Depends(get_db)):
    manager_parents.lock(db)
    obj = get(db, User, user_id)
    require_manageable_account(db, user, obj)
    if obj.role == "owner":
        raise HTTPException(409, "Owner accounts cannot be deleted here")
    # Preserve inventory and audit history while removing credentials and sessions.
    db.execute(update(Tower).where(Tower.manager_id == obj.id).values(manager_id=None))
    db.execute(delete(DeviceAssignment).where(DeviceAssignment.user_id == obj.id))
    db.execute(delete(RefreshToken).where(RefreshToken.session_id.in_(
        select(LoginSession.id).where(LoginSession.user_id == obj.id))))
    db.execute(delete(LoginSession).where(LoginSession.user_id == obj.id))
    db.execute(update(AuditLog).where(AuditLog.user_id == obj.id).values(user_id=None))
    target = f"{obj.id}:{obj.username}"
    db.delete(obj)
    commit(db, user, "user.delete", target)


@app.post("/api/users/{user_id}/disable")
def disable_user(user_id: str, user=Depends(owner), db=Depends(get_db)):
    manager_parents.lock(db)
    obj = get(db, User, user_id)
    require_manageable_account(db, user, obj)
    if obj.id == user.id or obj.role == "owner":
        raise HTTPException(409, "Cannot disable owner accounts")
    obj.active = False
    for session in db.scalars(select(LoginSession).where(LoginSession.user_id == obj.id)):
        session.revoked = True
    commit(db, user, "user.disable", obj.id)
    return public(obj)


@app.put("/api/users/{user_id}/devices/{device_id}")
def assign_device(user_id: str, device_id: str, user=Depends(owner), db=Depends(get_db)):
    technician = get(db, User, user_id)
    require_manageable_account(db, user, technician)
    get(db, Device, device_id)
    if technician.role != "technician":
        raise HTTPException(422, "Device assignments apply to technicians")
    db.merge(DeviceAssignment(user_id=user_id, device_id=device_id))
    commit(db, user, "device.assign", device_id)
    return {"ok": True}


@app.get("/api/places")
def places(user=Depends(current_user), db=Depends(get_db)):
    counts = (select(TowerPlace.place_id, func.count().label('total'))
              .where(TowerPlace.tower_id.in_(tower_ids(db, user)))
              .group_by(TowerPlace.place_id).subquery())
    query = select(Place, counts.c.total).outerjoin(counts, counts.c.place_id == Place.id)
    if user.role == 'manager':
        query = query.where(or_(counts.c.total > 0, Place.id.in_(manager_places.assigned_places(user.id))))
    elif user.role not in ('owner', 'viewer'):
        query = query.where(counts.c.total > 0)
    return [{**public(place), 'tower_count': count or 0} for place, count in db.execute(query.order_by(Place.name))]


@app.post("/api/places", status_code=201)
def add_place(data: PlaceInput, user=Depends(owner), db=Depends(get_db)):
    obj = Place(name=data.name)
    db.add(obj)
    db.flush()
    if user.role != 'owner':
        db.add(ManagerPlace(user_id=user.id, place_id=obj.id))
    commit(db, user, 'place.create', obj.id)
    return {**public(obj), 'tower_count': 0}


@app.put("/api/places/{place_id}")
def edit_place(place_id: str, data: PlaceInput, user=Depends(owner), db=Depends(get_db)):
    obj = get(db, Place, place_id)
    if user.role != 'owner' and place_id not in manager_places.public_places(user):
        raise HTTPException(404, 'Place not found')
    obj.name = data.name
    commit(db, user, 'place.update', obj.id)
    return public(obj)


@app.delete("/api/places/{place_id}", status_code=204)
def delete_place(place_id: str, user=Depends(owner), db=Depends(get_db)):
    obj = get(db, Place, place_id)
    if user.role != 'owner' and place_id not in manager_places.public_places(user):
        raise HTTPException(404, 'Place not found')
    if db.scalar(select(TowerPlace.tower_id).where(TowerPlace.place_id == place_id).limit(1)):
        raise HTTPException(409, 'Move or remove the towers in this place first')
    db.delete(obj)
    commit(db, user, 'place.delete', place_id)


def tower_place(db, tower_id):
    membership = db.get(TowerPlace, tower_id)
    return membership.place_id if membership else None


def save_tower_place(db, tower_id, data, user):
    if 'place_id' not in data.model_fields_set:
        return
    membership = db.get(TowerPlace, tower_id)
    previous = membership.place_id if membership else None
    if previous == data.place_id:
        return
    section_access.require_any(user, ('inventory_admin',), db, write=True)
    if user.role != 'owner' and data.place_id and data.place_id not in manager_places.public_places(user):
        raise HTTPException(403, 'Choose one of your assigned places')
    if data.place_id:
        get(db, Place, data.place_id)
        if membership:
            membership.place_id = data.place_id
        else:
            db.add(TowerPlace(tower_id=tower_id, place_id=data.place_id))
    elif membership:
        db.delete(membership)


@app.get("/api/towers")
def towers(user=Depends(current_user), db=Depends(get_db)):
    scope = tower_ids(db, user)
    counts = (select(Sector.tower_id, func.count().label('total')).where(Sector.tower_id.in_(scope))
              .group_by(Sector.tower_id).subquery())
    query = (select(Tower, TowerPlace.place_id, counts.c.total)
             .outerjoin(TowerPlace, TowerPlace.tower_id == Tower.id)
             .outerjoin(counts, counts.c.tower_id == Tower.id)
             .where(Tower.id.in_(scope)).order_by(Tower.name))
    # A technician's tower status must still reflect only their assigned devices.
    statuses = {}
    stamp = now()
    for device in db.scalars(devices_query(db, user)):
        online = status_fresh(device, stamp) and device.status == 'online'
        statuses[device.tower_id] = statuses.get(device.tower_id, True) and online
    configs = tower_api.configurations(db, scope) if section_access.has_capability(user, 'towers_api', db) else {}
    return [{**public(tower), 'place_id': place, 'sector_count': count or 0,
             'status': 'online' if statuses.get(tower.id, False) else 'offline',
             **(tower_api.public_configuration(configs.get(tower.id, tower_api.DEFAULTS))
                if section_access.has_capability(user, 'towers_api', db) else {})}
            for tower, place, count in db.execute(query)]


def manager_check(db, manager_id):
    if manager_id:
        manager = get(db, User, manager_id)
        if manager.role != "manager" or not manager.active:
            raise HTTPException(422, "Assigned user must be an active manager")


@app.post("/api/towers", status_code=201)
def add_tower(data: TowerInput, user=Depends(owner), db=Depends(get_db)):
    manager_check(db, data.manager_id)
    if user.role != 'owner' and data.manager_id != user.id:
        raise HTTPException(403, 'New towers must be assigned to your account')
    obj = Tower(**data.model_dump(exclude=tower_api.FIELDS | {"place_id"}))
    db.add(obj)
    db.flush()
    save_tower_place(db, obj.id, data, user)
    tower_api.save(db, obj.id, data, user)
    commit(db, user, "tower.create", obj.id)
    return {**public(obj), "place_id": tower_place(db, obj.id), **tower_api.public_settings(db, obj.id, user)}


@app.post("/api/towers/{tower_id}/discover")
def discover_tower(tower_id: str, data: DiscoveryInput, user=Depends(current_user), db=Depends(get_db)):
    tower = check_tower(db, user, tower_id, write=True)
    try:
        network = discovery.management_network(tower.management_ip, data.prefix)
    except ValueError as exc:
        raise HTTPException(422, str(exc)) from exc
    # One scan at a time per tower, including across API workers.
    try:
        lock = cache.lock("discovery:" + tower_id, timeout=60, blocking=False)
        if not lock.acquire(blocking=False):
            raise HTTPException(409, "Discovery is already running for this tower")
    except RedisError as exc:
        raise HTTPException(503, "Discovery coordination is unavailable") from exc
    try:
        commit(db, user, "tower.discover", f"{tower_id}:{network}")
        try:
            addresses = discovery.scan(network)
        except (RuntimeError, OSError) as exc:
            raise HTTPException(503, str(exc)) from exc
        existing = set(db.scalars(select(Device.ip_address).where(Device.ip_address.in_(addresses))))
        return {"network": str(network), "scanned": len(list(network.hosts())),
                "hosts": [{"ip_address": ip, "already_added": ip in existing} for ip in addresses]}
    finally:
        try:
            if lock.owned():
                lock.release()
        except RedisError:
            pass


@app.post('/api/towers/{tower_id}/discover-snmp')
def discover_tower_snmp(tower_id: str, data: SNMPDiscoveryInput, user=Depends(owner), db=Depends(get_db)):
    tower = check_tower(db, user, tower_id, write=True)
    try:
        network = discovery.management_network(tower.management_ip, data.prefix)
        profiles = snmp_discovery.candidates(db, data.profile_id)
    except ValueError as exc:
        raise HTTPException(422, str(exc)) from exc
    addresses = [str(address) for address in network.hosts()]
    batch = addresses[data.offset:data.offset + snmp_discovery.BATCH_SIZE]
    try:
        lock = cache.lock('discovery:' + tower_id, timeout=45, blocking=False)
        if not lock.acquire(blocking=False):
            raise HTTPException(409, 'Discovery is already running for this tower')
    except RedisError as exc:
        raise HTTPException(503, 'Discovery coordination is unavailable') from exc
    try:
        if data.offset == 0:
            commit(db, user, 'tower.discover_snmp', f'{tower_id}:{network}')
        hosts, timed_out = asyncio.run(snmp_discovery.scan_batch(batch, profiles))
        existing = {device.ip_address: device for device in db.scalars(select(Device).where(Device.ip_address.in_([h['ip_address'] for h in hosts])))}
        for host in hosts:
            device = existing.get(host['ip_address'])
            host['already_added'] = device is not None
            host['device_id'] = device.id if device else None
            host['device_tower_id'] = device.tower_id if device else None
            host['assigned_snmp_profile_id'] = device.snmp_profile_id if device else None
            host['snmp_applied'] = bool(device and host.get('snmp_profile_id') and device.snmp_profile_id == host['snmp_profile_id'])
        scanned = min(data.offset + len(batch), len(addresses))
        return {'network': str(network), 'scanned': scanned, 'total': len(addresses),
                'next_offset': scanned if scanned < len(addresses) else None,
                'hosts': hosts, 'timed_out': timed_out}
    finally:
        try:
            if lock.owned():
                lock.release()
        except RedisError:
            pass


@app.put("/api/towers/{tower_id}")
def edit_tower(tower_id: str, data: TowerInput, user=Depends(current_user), db=Depends(get_db)):
    obj = check_tower(db, user, tower_id, write=True)
    if 'manager_id' in data.model_fields_set:
        if user.role != "owner" and data.manager_id != obj.manager_id:
            raise HTTPException(403, "Only owner can reassign towers")
        manager_check(db, data.manager_id)
    save_tower_place(db, obj.id, data, user)
    tower_api.save(db, obj.id, data, user)
    excluded = tower_api.FIELDS | {"place_id"}
    if 'manager_id' not in data.model_fields_set:
        excluded = excluded | {'manager_id'}
    for key, value in data.model_dump(exclude=excluded).items():
        setattr(obj, key, value)
    commit(db, user, "tower.update", obj.id)
    return {**public(obj), "place_id": tower_place(db, obj.id), **tower_api.public_settings(db, obj.id, user)}


@app.delete("/api/towers/{tower_id}", status_code=204)
def delete_tower(tower_id: str, user=Depends(current_user), db=Depends(get_db)):
    obj = check_tower(db, user, tower_id, write=True)
    # Legacy managers keep their previous owner-only tower deletion restriction.
    if user.role != 'owner' and section_access.role_policy(user, db) is None:
        raise HTTPException(403, 'Owner or role delete access required')
    db.delete(obj)
    commit(db, user, "tower.delete", tower_id)


@app.get("/api/sectors")
def sectors(user=Depends(current_user), db=Depends(get_db)):
    q = sectors_query(db, user)
    return [public(x) for x in db.scalars(q.order_by(Sector.name))]


@app.post("/api/sectors", status_code=201)
def add_sector(data: SectorInput, user=Depends(current_user), db=Depends(get_db)):
    check_tower(db, user, data.tower_id, write=True)
    obj = Sector(**data.model_dump())
    db.add(obj)
    db.flush()
    commit(db, user, "sector.create", obj.id)
    return public(obj)


@app.put("/api/sectors/{sector_id}")
def edit_sector(sector_id: str, data: SectorInput, user=Depends(current_user), db=Depends(get_db)):
    obj = get(db, Sector, sector_id)
    check_tower(db, user, obj.tower_id, write=True)
    check_tower(db, user, data.tower_id, write=True)
    if obj.tower_id != data.tower_id and db.scalar(select(func.count()).select_from(Device).where(Device.sector_id == sector_id)):
        raise HTTPException(409, "Move sector devices first")
    for key, value in data.model_dump().items():
        setattr(obj, key, value)
    commit(db, user, "sector.update", obj.id)
    return public(obj)


@app.delete("/api/sectors/{sector_id}", status_code=204)
def delete_sector(sector_id: str, user=Depends(current_user), db=Depends(get_db)):
    obj = get(db, Sector, sector_id)
    check_tower(db, user, obj.tower_id, write=True)
    db.delete(obj)
    commit(db, user, "sector.delete", sector_id)


def device_status_fresh(device):
    return status_fresh(device, now())


def effective_status(device):
    # Public availability is binary; retain internal polling state for alert thresholds.
    return "online" if device_status_fresh(device) and device.status == "online" else "offline"


def snmp_status(device, metric):
    if not device.snmp_profile_id:
        return "not_configured"
    if not device.enabled:
        return "disabled"
    if not device.last_poll or not metric:
        return "pending"
    if (now() - aware(metric.collected_at)).total_seconds() > device.poll_interval * 3 + 30:
        return "stale"
    result = metric.values.get("snmp_up")
    return "connected" if result is True else "failed" if result is False else "pending"


@app.get("/api/devices")
def devices(user=Depends(current_user), db=Depends(get_db)):
    latest = (select(Metric.id).where(Metric.device_id == Device.id)
              .order_by(Metric.collected_at.desc(), Metric.id.desc()).limit(1).correlate(Device).scalar_subquery())
    query = (devices_query(db, user).add_columns(Metric, DeviceTelemetrySnapshot)
             .outerjoin(Metric, Metric.id == latest)
             .outerjoin(DeviceTelemetrySnapshot, DeviceTelemetrySnapshot.device_id == Device.id).order_by(Device.name))
    result = []
    configs = tower_api.configurations(db, devices_query(db, user).with_only_columns(Device.tower_id).distinct())
    for device, metric, snapshot in db.execute(query):
        status = 'not_configured'
        fresh = bool(device.enabled and device.last_poll and metric and
                     (now() - aware(metric.collected_at)).total_seconds() <= device.poll_interval * 3 + 30)
        if configs.get(device.tower_id, tower_api.DEFAULTS)['enabled']:
            status = ('disabled' if not device.enabled else 'pending' if not device.last_poll or not metric
                      else 'stale' if not fresh else metric.values.get('api_status', 'pending'))
        detected = metric.values.get('detected_vendor') if metric and device.last_poll else None
        detected = detected if detected in VENDOR_LABELS and detected != 'generic' else None
        effective_vendor = device.vendor if device.vendor != 'generic' else detected or 'generic'
        device_status = effective_status(device)
        downtime = (max(0, int((now() - aware(device.down_since)).total_seconds()))
                    if device_status_fresh(device) and device.status == 'offline' and device.down_since else None)
        result.append({**public(device), 'detected_vendor': detected,
                       'vendor_label': VENDOR_LABELS.get(effective_vendor, effective_vendor),
                       'vendor_auto': device.vendor == 'generic',
                       'status': device_status, 'downtime_seconds': downtime,
                       'snmp_status': snmp_status(device, metric),
                       'api_status': status,
                       'registration_counts': registration_state(device, metric, snapshot, now())['counts'],
                       **device_telemetry.display(device, metric, snapshot, fresh, effective_vendor)})
    return result


def device_validate(db, user, data, existing=None):
    check_tower(db, user, data.tower_id, write=True)
    if data.sector_id and get(db, Sector, data.sector_id).tower_id != data.tower_id:
        raise HTTPException(422, "Sector must belong to device tower")
    if not section_access.has_capability(user, 'inventory_admin', db, write=True):
        expected = (existing.snmp_profile_id, existing.poll_interval, existing.connection_timeout, existing.retries, existing.failure_threshold, existing.cpu_threshold) if existing else (None, 60, 2, 2, 3, 90)
        if (data.snmp_profile_id, data.poll_interval, data.connection_timeout, data.retries, data.failure_threshold, data.cpu_threshold) != expected:
            raise HTTPException(403, "Only owner configures monitoring credentials and thresholds")
    if data.snmp_profile_id:
        get(db, SNMPProfile, data.snmp_profile_id)


@app.post("/api/devices", status_code=201)
def add_device(data: DeviceInput, user=Depends(current_user), db=Depends(get_db)):
    device_validate(db, user, data)
    obj = Device(**data.model_dump())
    db.add(obj)
    db.flush()
    commit(db, user, "device.create", obj.id)
    return {**public(obj), "status": effective_status(obj)}


@app.put("/api/devices/{device_id}")
def edit_device(device_id: str, data: DeviceInput, user=Depends(current_user), db=Depends(get_db)):
    obj = check_device(db, user, device_id)
    check_tower(db, user, obj.tower_id, write=True)
    device_validate(db, user, data, obj)
    if (obj.ip_address, obj.snmp_profile_id, obj.enabled, obj.tower_id, obj.vendor, obj.connection_timeout, obj.poll_interval, obj.retries) != (data.ip_address, data.snmp_profile_id, data.enabled, data.tower_id, data.vendor, data.connection_timeout, data.poll_interval, data.retries):
        obj.last_poll = None
        obj.last_availability_check = None
        obj.status = "unknown"
        obj.failures = 0
        obj.down_since = None
    for key, value in data.model_dump().items():
        setattr(obj, key, value)
    commit(db, user, "device.update", obj.id)
    return {**public(obj), "status": effective_status(obj)}


@app.put('/api/devices/{device_id}/snmp-profile')
def assign_device_snmp(device_id: str, data: DeviceSNMPAssignment, user=Depends(owner), db=Depends(get_db)):
    obj = check_device(db, user, device_id)
    if obj.tower_id != data.tower_id or obj.ip_address != data.expected_ip_address:
        raise HTTPException(409, 'Device location or IP changed. Discover this tower again.')
    if obj.snmp_profile_id != data.previous_snmp_profile_id:
        raise HTTPException(409, 'Device SNMP profile changed. Discover this tower again.')
    get(db, SNMPProfile, data.snmp_profile_id)
    if obj.snmp_profile_id != data.snmp_profile_id:
        obj.snmp_profile_id = data.snmp_profile_id
        obj.last_poll = None
        obj.last_availability_check = None
        obj.status = 'unknown'
        obj.failures = 0
        obj.down_since = None
    commit(db, user, 'device.snmp_profile.assign', obj.id)
    return {'id': obj.id, 'snmp_profile_id': obj.snmp_profile_id}


@app.delete("/api/devices/{device_id}", status_code=204)
def delete_device(device_id: str, user=Depends(current_user), db=Depends(get_db)):
    obj = check_device(db, user, device_id)
    check_tower(db, user, obj.tower_id, write=True)
    db.delete(obj)
    commit(db, user, "device.delete", device_id)


@app.post('/api/snmp-profiles/discovery-public')
def discovery_public_profile(data: SNMPPublicProfileInput, user=Depends(owner), db=Depends(get_db)):
    for profile in db.scalars(select(SNMPProfile)):
        try:
            credentials = json.loads(cipher().decrypt(profile.encrypted_credentials.encode()))
        except Exception:
            continue
        if credentials.get('version') == data.version and credentials.get('community') == 'public':
            return {**public(profile), 'version': data.version}
    profile = SNMPProfile(name=f'Discovery public v{data.version} {secrets.token_hex(3)}',
        encrypted_credentials=cipher().encrypt(json.dumps({'version':data.version, 'community':'public'}).encode()).decode())
    db.add(profile)
    db.flush()
    commit(db, user, 'snmp.create', profile.id)
    return {**public(profile), 'version': data.version}


@app.post('/api/snmp-profiles/discovery-match')
def discovery_matched_profile(data: SNMPDiscoveryProfileInput, user=Depends(owner), db=Depends(get_db)):
    source = get(db, SNMPProfile, data.source_profile_id)
    secret = json.loads(cipher().decrypt(source.encrypted_credentials.encode()))
    if secret.get('version') not in ('1', '2', '2c') or not secret.get('community'):
        raise HTTPException(422, 'A saved community profile is required')
    for profile in db.scalars(select(SNMPProfile)):
        credentials = json.loads(cipher().decrypt(profile.encrypted_credentials.encode()))
        if credentials.get('version') == data.version and credentials.get('community') == secret['community']:
            return {**public(profile), 'version': data.version}
    profile = SNMPProfile(name=f'{source.name[:70]} v{data.version} {secrets.token_hex(3)}',
        encrypted_credentials=cipher().encrypt(json.dumps({'version': data.version,
            'community': secret['community']}).encode()).decode())
    db.add(profile)
    db.flush()
    commit(db, user, 'snmp.create', profile.id)
    return {**public(profile), 'version': data.version}


@app.get("/api/snmp-profiles")
def profiles(user=Depends(current_user), db=Depends(get_db)):
    snmp_visibility.require(user, db)
    result = []
    for profile in db.scalars(select(SNMPProfile)):
        item = public(profile)
        try:
            item['version'] = json.loads(cipher().decrypt(profile.encrypted_credentials.encode())).get('version', '3')
        except Exception:
            item['version'] = 'unknown'
        result.append(item)
    return result


@app.post("/api/snmp-profiles", status_code=201)
def add_profile(data: ProfileInput, user=Depends(settings_access), db=Depends(get_db)):
    secret = cipher().encrypt(json.dumps(data.model_dump(exclude={"name"}, exclude_none=True)).encode()).decode()
    obj = SNMPProfile(name=data.name, encrypted_credentials=secret)
    db.add(obj)
    db.flush()
    commit(db, user, "snmp.create", obj.id)
    return {**public(obj), "version": data.version}


@app.get("/api/devices/{device_id}/metrics")
def metrics(device_id: str, hours: int = Query(24, ge=1, le=720), user=Depends(current_user), db=Depends(get_db)):
    check_device(db, user, device_id)
    rows = db.scalars(select(Metric).where(Metric.device_id == device_id, Metric.collected_at >= now() - timedelta(hours=hours))
                      .order_by(Metric.collected_at.desc()).limit(2000)).all()
    return [public(x) for x in reversed(rows)]


@app.get("/api/devices/{device_id}/outages")
def device_outages(device_id: str, limit: int = Query(100, ge=1, le=500), include_current: bool = False,
                   user=Depends(current_user), db=Depends(get_db)):
    device = check_device(db, user, device_id)
    rows = db.scalars(select(DeviceOutage).where(DeviceOutage.device_id == device_id)
                      .order_by(DeviceOutage.ended_at.desc(), DeviceOutage.id.desc()).limit(limit))
    history = [{**public(row), 'duration_seconds': max(0, int((aware(row.ended_at) - aware(row.started_at)).total_seconds()))}
               for row in rows]
    if include_current and device_status_fresh(device) and device.status == 'offline' and device.down_since:
        history.insert(0, {'device_id': device_id, 'started_at': aware(device.down_since), 'ended_at': None,
                           'duration_seconds': max(0, int((now() - aware(device.down_since)).total_seconds()))})
    return history


@app.get("/api/devices/{device_id}/interfaces")
def interfaces(device_id: str, user=Depends(current_user), db=Depends(get_db)):
    check_device(db, user, device_id)
    return [public(x) for x in db.scalars(select(Interface).where(Interface.device_id == device_id))]


def wireless_management_context(db, user, device_id):
    device = check_device(db, user, device_id)
    metric = db.scalar(select(Metric).where(Metric.device_id == device_id)
                      .order_by(Metric.collected_at.desc(), Metric.id.desc()).limit(1))
    vendor = device.vendor if device.vendor != 'generic' else (metric.values.get('detected_vendor', 'generic') if metric else 'generic')
    return device, metric, vendor


@app.get('/api/devices/{device_id}/ethernet-ports')
def device_ethernet_ports(device_id: str, user=Depends(current_user), db=Depends(get_db)):
    device, metric, _ = wireless_management_context(db, user, device_id)
    snapshot = db.get(DeviceTelemetrySnapshot, device.id)
    status = snmp_status(device, metric)
    profile = db.get(SNMPProfile, device.snmp_profile_id) if device.snmp_profile_id else None
    version = json.loads(cipher().decrypt(profile.encrypted_credentials.encode())).get('version', '3') if profile else None
    # Ethernet interface tables are standard across vendors and SNMP versions.
    supported = version in ('1', '2', '2c', '3')
    fresh = supported and status == 'connected'
    source, connection_status = 'SNMP', status
    ports = []
    # Use the latest poll only: failed polls must not reuse old link states or rates.
    values = metric.values if metric and device.last_poll and supported else {}
    for index, port in sorted(values.get('interfaces', {}).items(), key=lambda item: int(item[0])):
        if port.get('type') != 6:
            continue  # IF-MIB Ethernet (including Ethernet SFP), not bridges/VLANs/radios.
        state = ('disabled' if port.get('admin_status') == 2 else
                 {1: 'connected', 2: 'disconnected', 3: 'testing', 5: 'dormant',
                  6: 'not_present', 7: 'lower_layer_down'}.get(port.get('status'), 'unknown')) if fresh else 'unknown'
        ports.append({'if_index': int(index), 'name': port.get('name', index), 'state': state,
                      'speed_mbps': port.get('speed_mbps') if fresh and state == 'connected' else None,
                      'rx_bps': port.get('rx_bps') if fresh else None,
                      'tx_bps': port.get('tx_bps') if fresh else None})
    api_values = metric.values if metric and device.last_poll else {}
    api_ports = api_values.get('ethernet_port_states')
    if isinstance(api_ports, list) and (not fresh or not ports):
        supported = True
        fresh = bool(device.enabled and api_values.get('api_up') and
                     (now() - aware(metric.collected_at)).total_seconds() <= device.poll_interval * 3 + 30)
        source = 'API'
        connection_status = 'connected' if fresh else 'stale'
        values = api_values
        ports = []
        for port in api_ports:
            if not isinstance(port, dict) or port.get('type') != 6:
                continue
            state = ('disabled' if port.get('admin_status') == 2 else
                     {1: 'connected', 2: 'disconnected'}.get(port.get('status'), 'unknown')) if fresh else 'unknown'
            ports.append({'name': port.get('name', ''), 'state': state,
                          'speed_mbps': port.get('speed_mbps') if fresh and state == 'connected' else None,
                          'rx_bps': None, 'tx_bps': None})
    usage = ethernet_history.remember(snapshot.fields if snapshot else {}, api_values,
                                      metric.collected_at if metric else None, device.ip_address)
    usage_matches_device = usage.get('address') == device.ip_address
    usage_fresh = bool(fresh and usage_matches_device and metric and
                       usage.get('observed_at') == aware(metric.collected_at).isoformat())
    can_edit = user.role == 'owner' or (
        (user.role == 'manager' or section_access.role_policy(user, db) is not None)
        and 'towers' in section_access.editable(user, db))
    for port in ports:
        history = usage.get('ports', {}).get(port['name'], {})
        port.update(usage_status=ethernet_history.status(history) if usage_fresh else 'unknown',
                    down_since=history.get('down_since'), resolved_at=history.get('resolved_at'),
                    can_resolve=bool(can_edit and usage_matches_device and history.get('down_since')
                                     and not history.get('resolved_at')))
    return {'supported': supported, 'snmp_status': status, 'snmp_version': version,
            'source': source, 'connection_status': connection_status,
            'speed_port': device.ethernet_speed_port,
            'speed_port_choices': device_telemetry.port_choices(device, metric, snapshot),
            'can_select_speed_port': can_edit,
            'collected_at': metric.collected_at if values else None,
            'poll_interval': device.poll_interval, 'ports': ports}


@app.post('/api/devices/{device_id}/ethernet-ports/resolve')
def resolve_ethernet_port(device_id: str, data: DeviceEthernetResolve,
                          user=Depends(current_user), db=Depends(get_db)):
    device = check_device(db, user, device_id)
    check_tower(db, user, device.tower_id, write=True)
    section_access.require_any(user, ['towers'], db, write=True)
    snapshot = db.scalar(select(DeviceTelemetrySnapshot).where(
        DeviceTelemetrySnapshot.device_id == device.id).with_for_update().execution_options(populate_existing=True))
    metric = db.scalar(select(Metric).where(Metric.device_id == device_id)
                       .order_by(Metric.collected_at.desc(), Metric.id.desc()).limit(1))
    fields = dict(snapshot.fields) if snapshot else {}
    usage = ethernet_history.remember(fields, metric.values if metric and device.last_poll else {},
                                      metric.collected_at if metric else None, device.ip_address)
    port = usage.get('ports', {}).get(data.port, {})
    if (usage.get('address') != device.ip_address or not port.get('used') or
            port.get('down_since') != data.down_since):
        raise HTTPException(409, 'This port outage changed. Refresh the port list before resolving it.')
    port['resolved_at'] = port.get('resolved_at') or now().isoformat()
    fields[ethernet_history.KEY] = usage
    fields['ethernet_port_counts'] = ethernet_history.counts_entry(usage)
    if snapshot:
        snapshot.fields = fields
    else:
        db.add(DeviceTelemetrySnapshot(device_id=device.id, fields=fields))
    commit(db, user, 'device.ethernet_outage.resolve', f'{device.id}:{data.port}')
    return {'port': data.port, 'resolved_at': port['resolved_at']}


@app.put('/api/devices/{device_id}/ethernet-display')
def select_device_ethernet_speed(device_id: str, data: DeviceEthernetDisplay,
                                 user=Depends(current_user), db=Depends(get_db)):
    device, metric, _ = wireless_management_context(db, user, device_id)
    check_tower(db, user, device.tower_id, write=True)
    section_access.require_any(user, ['towers'], db, write=True)
    snapshot = db.get(DeviceTelemetrySnapshot, device.id)
    if data.port is not None and data.port not in device_telemetry.port_choices(device, metric, snapshot):
        raise HTTPException(422, 'Choose a reported Ethernet port or Automatic')
    device.ethernet_speed_port = data.port
    commit(db, user, 'device.ethernet_display', device.id)
    return {'id': device.id, 'ethernet_speed_port': device.ethernet_speed_port}


@app.get('/api/devices/{device_id}/wireless-settings')
def device_wireless_settings(device_id: str, user=Depends(current_user), db=Depends(get_db)):
    device, metric, vendor = wireless_management_context(db, user, device_id)
    if vendor != 'mikrotik':
        return {'supported': False, 'radios': [],
                'message': 'SSID editing for this vendor/firmware is not supported yet. Registered clients remain available.'}
    config = tower_api.configuration(db, device.tower_id)
    try:
        radios = device_management.run(device.ip_address, config)
    except device_management.ManagementError as exc:
        raise HTTPException(exc.status, str(exc)) from None
    return {'supported': True, 'radios': radios, 'message': None if radios else 'No supported wireless interfaces found.'}


@app.put('/api/devices/{device_id}/wireless-settings')
def set_device_wireless_settings(device_id: str, data: WirelessSSIDInput, user=Depends(current_user), db=Depends(get_db)):
    device, _, vendor = wireless_management_context(db, user, device_id)
    check_tower(db, user, device.tower_id, write=True)
    if vendor != 'mikrotik':
        raise HTTPException(422, 'SSID editing for this vendor/firmware is not supported yet')
    config = tower_api.configuration(db, device.tower_id)
    try:
        lock = cache.lock(f'wireless-settings:{device.id}', timeout=25, blocking_timeout=0)
        if not lock.acquire(blocking=False):
            raise HTTPException(409, 'Another wireless change is running')
    except RedisError:
        raise HTTPException(503, 'Device change coordination is unavailable') from None
    try:
        commit(db, user, 'device.ssid.change_requested', device.id)
        result = device_management.run(device.ip_address, config, data.model_dump())
        device.last_poll = None
        device.last_availability_check = None
        commit(db, user, 'device.ssid.' + result['status'], device.id)
        return result
    except device_management.ManagementError as exc:
        commit(db, user, 'device.ssid.change_failed_or_unknown', device.id)
        raise HTTPException(exc.status, str(exc)) from None
    finally:
        with suppress(Exception):
            lock.release()


@app.get('/api/devices/{device_id}/wireless-clients')
def wireless_clients(device_id: str, user=Depends(current_user), db=Depends(get_db)):
    device = check_device(db, user, device_id)
    metric = db.scalar(select(Metric).where(Metric.device_id == device_id)
                       .order_by(Metric.collected_at.desc(), Metric.id.desc()).limit(1))
    snapshot = db.get(DeviceTelemetrySnapshot, device_id)
    result = registration_state(device, metric, snapshot, now())
    clients = result['clients']
    lookup_status = enrich_registration_usernames(db, user, device, clients, now(),
                                                  registration_username_service.lookup)
    return {**result, 'username_lookup_status': lookup_status}


@app.get("/api/alerts")
def alerts(user=Depends(current_user), db=Depends(get_db)):
    ids = devices_query(db, user).with_only_columns(Device.id)
    return [public(x) for x in db.scalars(select(Alert).where(Alert.device_id.in_(ids)).order_by(Alert.opened_at.desc()).limit(500))]


@app.post("/api/alerts/{alert_id}/acknowledge")
def acknowledge(alert_id: str, user=Depends(current_user), db=Depends(get_db)):
    if user.role == "viewer" and section_access.role_policy(user, db) is None:
        raise HTTPException(403, "Read-only account")
    obj = get(db, Alert, alert_id)
    check_device(db, user, obj.device_id)
    obj.acknowledged_by = user.id
    commit(db, user, "alert.acknowledge", alert_id)
    return public(obj)


def summary(db, user):
    inventory = db.scalars(devices_query(db, user)).all()
    ids = [d.id for d in inventory]
    online = sum(effective_status(d) == "online" for d in inventory)
    offline = len(inventory) - online
    cached = analytics_cache.availability(cache, ids)
    analytics_as_of = None
    if cached is not None:
        observations, successes, analytics_as_of = cached
    else:
        # Authoritative fallback when analytics is unavailable or stale.
        icmp = Metric.values['icmp_up'].as_boolean()
        sample_count, observations, successes = db.execute(select(func.count(Metric.id), func.count(icmp),
            func.sum(case((icmp.is_(True), 1), else_=0))).where(Metric.device_id.in_(ids),
            Metric.collected_at >= now() - timedelta(hours=24))).one()
    return {"towers": db.scalar(select(func.count()).select_from(Tower).where(Tower.id.in_(tower_ids(db, user)))),
            "sectors": db.scalar(sectors_query(db, user).with_only_columns(func.count(), maintain_column_froms=True)),
            "devices": len(ids), "online": online, "offline": offline,
            "connected_clients": None,
            "active_alerts": db.scalar(select(func.count()).select_from(Alert).where(Alert.device_id.in_(ids), Alert.resolved_at.is_(None))),
            "availability_24h": round(100 * (successes or 0) / observations, 2) if observations else None,
            "sample_count": observations, "analytics_as_of": analytics_as_of,
            "observed_at": now(), "system": system_stats_service.read()}


@app.get("/api/dashboard")
def dashboard(user=Depends(current_user), db=Depends(get_db)):
    return summary(db, user)


@app.get("/api/analytics")
def analytics(device_id: Optional[str] = None, user=Depends(current_user), db=Depends(get_db)):
    section_access.require_any(user, ('monitoring', 'dashboard', 'noc', 'reports'), db)
    query = devices_query(db, user)
    if device_id:
        check_device(db, user, device_id)
        query = query.where(Device.id == device_id)
    ids = list(db.scalars(query.with_only_columns(Device.id)))
    snapshot = analytics_cache.read(cache, ids)
    if snapshot is None:
        raise HTTPException(503, "Analytics warming up or unavailable; raw metrics remain available")
    meta, devices = snapshot
    return {**meta, 'devices': devices}


@app.get("/api/system/acceleration")
def acceleration(user=Depends(settings_access)):
    return analytics_cache.status(cache)


@app.get("/api/links")
def links(user=Depends(current_user), db=Depends(get_db)):
    ids = tower_ids(db, user)
    return [public(x) for x in db.scalars(select(NetworkLink).where(NetworkLink.source_id.in_(ids), NetworkLink.target_id.in_(ids)))]


@app.post("/api/links", status_code=201)
def add_link(data: LinkInput, user=Depends(owner), db=Depends(get_db)):
    check_tower(db, user, data.source_id, write=True)
    check_tower(db, user, data.target_id, write=True)
    if data.source_id == data.target_id:
        raise HTTPException(422, "A link needs two distinct towers")
    obj = NetworkLink(**data.model_dump(), verified_by=user.id)
    db.add(obj)
    db.flush()
    commit(db, user, "link.verify", obj.id)
    return public(obj)


@app.get("/api/reports/availability.csv")
def report(user=Depends(current_user), db=Depends(get_db)):
    out = io.StringIO()
    writer = csv.writer(out)
    writer.writerow(["device_id", "device_name", "samples_24h", "availability_percent"])
    inventory = list(db.scalars(devices_query(db, user)))
    snapshot = analytics_cache.read(cache, [d.id for d in inventory])
    for device in inventory:
        if snapshot is not None:
            data = snapshot[1][device.id]
            observations, successes = data['observations'], data['successes']
        else:
            rows = db.scalars(select(Metric).where(Metric.device_id == device.id, Metric.collected_at >= now() - timedelta(hours=24)))
            values = [m.values["icmp_up"] for m in rows if isinstance(m.values.get("icmp_up"), bool)]
            observations, successes = len(values), sum(values)
        # Prevent formula execution in spreadsheets.
        name = "'" + device.name if device.name[:1] in "=+-@\t\r" else device.name
        writer.writerow([device.id, name, observations, round(100 * successes / observations, 2) if observations else ""])
    return Response(out.getvalue(), media_type="text/csv", headers={"Content-Disposition": "attachment; filename=airlink-availability.csv"})


@app.get("/api/audit")
def logs(user=Depends(settings_access), db=Depends(get_db)):
    return [public(x) for x in db.scalars(select(AuditLog).order_by(AuditLog.id.desc()).limit(500))]


def broker(action, payload=None):
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as sock:
            sock.settimeout(180)
            sock.connect(settings.broker_socket)
            sock.sendall(json.dumps({"action": action, "payload": payload or {}}).encode() + b"\n")
            data = sock.makefile("rb").readline(1024 * 1024)
        result = json.loads(data)
        if not result.get("ok"):
            raise HTTPException(409, result.get("error", "System action rejected"))
        return result["result"]
    except (OSError, ValueError):
        raise HTTPException(503, "Local system controller unavailable")


@app.get("/api/system")
def system(user=Depends(settings_access)):
    return broker("status")


@app.get("/api/diagnostics")
def diagnostics(user=Depends(settings_access)):
    return broker("diagnostics.status")


@app.get('/api/system/pc-updates')
def pc_updates(user=Depends(owner)):
    return broker('pc-updates.status')


@app.post('/api/system/pc-updates/{action}', status_code=202)
def pc_update_action(action: str, payload: dict, user=Depends(owner), db=Depends(get_db)):
    if action not in {'check', 'install'}:
        raise HTTPException(404, 'Unknown PC update action')
    if action == 'install' and (payload.get('confirm') is not True or
                               not isinstance(payload.get('plan_id'), str)):
        raise HTTPException(422, 'Review and confirm the PC update plan first')
    data = {} if action == 'check' else {'confirm': True, 'plan_id': payload['plan_id']}
    result = broker('pc-updates.' + action, data)
    commit(db, user, 'pc-updates.' + action)
    return result


@app.post("/api/system/restart", status_code=202)
def restart_system(payload: dict, user=Depends(updates_access), db=Depends(get_db)):
    if payload.get("confirm") is not True:
        raise HTTPException(422, "Confirm the system restart first")
    result = broker("system.restart", {"confirm": True})
    commit(db, user, "system.restart")
    return result


@app.get("/api/network")
def network(user=Depends(settings_access)):
    return broker("network.status")


@app.get('/api/vpn')
def vpn_status(user=Depends(owner)):
    return broker('vpn.status')


@app.post('/api/vpn/{action}')
def vpn_action(action: str, payload: dict, user=Depends(owner), db=Depends(get_db)):
    if action not in {'save', 'connect', 'disconnect', 'delete'}:
        raise HTTPException(404, 'Unknown VPN action')
    allowed = {'server', 'username', 'password', 'psk', 'routes'} if action == 'save' else set()
    if set(payload) - allowed or len(json.dumps(payload)) > 10000:
        raise HTTPException(422, 'Invalid VPN settings')
    result = broker('vpn.' + action, payload)
    # Never write credentials, server details or request bodies to the audit log.
    commit(db, user, 'vpn.' + action)
    return result


@app.post("/api/network/{action}")
def network_action(action: str, payload: dict, user=Depends(settings_access), db=Depends(get_db)):
    if action not in {"save", "apply", "confirm", "restore", "test", "dns"}:
        raise HTTPException(404, "Unknown network action")
    result = broker("network." + action, payload)
    commit(db, user, "network." + action)
    return result


@app.get("/api/updates")
def updates(user=Depends(updates_access), db=Depends(get_db)):
    return {"current_version": __version__, "state": broker("updates.status"),
            "history": [public(x) for x in db.scalars(select(UpdateHistory).order_by(UpdateHistory.created_at.desc()).limit(100))]}


@app.post("/api/updates/{action}")
def update_action(action: str, payload: dict, user=Depends(updates_access), db=Depends(get_db)):
    if action not in {"check", "download", "verify", "install", "schedule"}:
        raise HTTPException(409, "Unsupported update action; rollback is disabled until validated")
    result = broker("updates." + action, payload)
    db.add(UpdateHistory(version=result.get("version", __version__), status=action, detail=json.dumps(result)))
    commit(db, user, "updates." + action)
    return result


@app.post('/api/updates/local/{action}')
def local_update_action(action: str, payload: dict, user=Depends(updates_access), db=Depends(get_db)):
    if action not in {'start', 'chunk', 'finish', 'install', 'cancel'}:
        raise HTTPException(404, 'Unknown local update action')
    result = broker('updates.local.' + action, {**payload, 'user_id': user.id})
    if action in {'finish', 'install'}:
        version = result.get('version') or result.get('release', {}).get('version', __version__)
        db.add(UpdateHistory(version=version, status='local.' + action, detail=version))
        commit(db, user, 'updates.local.' + action)
    return result


@app.websocket("/api/ws")
async def live(websocket: WebSocket):
    await websocket.accept()
    try:
        message = await asyncio.wait_for(websocket.receive_json(), timeout=5)
        token = message.get("token", "")
        # Authentication is in the first frame, never in URL logs.
        while True:
            def read():
                with SessionLocal() as db:
                    user = resolve_user(token, db)
                    section_access.require_any(user, ("dashboard", "noc"), db)
                    return jsonable_encoder(summary(db, user))
            result = await asyncio.to_thread(read)
            await websocket.send_json(result)
            await asyncio.sleep(10)
    except (HTTPException, asyncio.TimeoutError, ValueError):
        await websocket.close(code=4401)
    except WebSocketDisconnect:
        pass


@app.websocket('/api/live')
async def live_changes(websocket: WebSocket):
    from . import live_updates
    await websocket.accept()
    try:
        message = await asyncio.wait_for(websocket.receive_json(), timeout=5)
        token = message.get('token', '')
        previous = None
        while True:
            # Reauthenticate and rescope every frame, including after grants change.
            current = await asyncio.to_thread(live_updates.snapshot, token)
            await websocket.send_json(live_updates.changes(previous, current))
            previous = current
            await asyncio.sleep(live_updates.INTERVAL)
    except (HTTPException, asyncio.TimeoutError, ValueError, TypeError, AttributeError):
        await websocket.close(code=4401)
    except WebSocketDisconnect:
        pass

from . import telegram
app.include_router(telegram.router)


@app.get('/', include_in_schema=False)
@app.get('/airlink', include_in_schema=False)
@app.get('/KSS', include_in_schema=False)  # KSS business app launcher.
@app.get('/kss', include_in_schema=False)
@app.get('/KSS/manage', include_in_schema=False)  # KSS-wide management, outside Transport.
@app.get('/kss/manage', include_in_schema=False)
@app.get('/KSS/office', include_in_schema=False)  # Transport office; KSS keeps its own sign-in.
@app.get('/kss/office', include_in_schema=False)
@app.get('/KSS/customer', include_in_schema=False)  # Customer app launcher.
@app.get('/kss/customer', include_in_schema=False)
@app.get('/KSS/customer/zos', include_in_schema=False)  # Transport customer experience.
@app.get('/kss/customer/zos', include_in_schema=False)
@app.get('/KSS/airlink-company', include_in_schema=False)
@app.get('/kss/airlink-company', include_in_schema=False)
@app.get('/KSS/customer/airlink-company', include_in_schema=False)
@app.get('/kss/customer/airlink-company', include_in_schema=False)
@app.get('/KSS/driver', include_in_schema=False)  # Driver phone page.
@app.get('/kss/driver', include_in_schema=False)
@app.get('/KSS/bus', include_in_schema=False)  # Bus GPS link page.
@app.get('/kss/bus', include_in_schema=False)
@app.get('/KSS/admin', include_in_schema=False)  # The KSS owner's admin panel.
@app.get('/kss/admin', include_in_schema=False)
@app.get('/admin', include_in_schema=False)
def web_page():
    from pathlib import Path
    from fastapi.responses import FileResponse
    path = Path(__file__).resolve().parents[2] / 'frontend/build/web/index.html'
    if not path.is_file():
        raise HTTPException(503, 'AirLink web build is unavailable')
    return FileResponse(path, media_type='text/html')


# KSS used to live at /ZOS. Saved links, bookmarks and bus GPS links still work.
KSS_PAGES = ('', '/manage', '/office', '/customer', '/customer/zos', '/airlink-company', '/customer/airlink-company',
             '/driver', '/bus', '/admin')


def old_zos_address(request: Request):
    from fastapi.responses import RedirectResponse
    target = '/KSS' + request.url.path[4:]
    if request.url.query:
        target += '?' + request.url.query
    return RedirectResponse(target, status_code=308)


for _page in KSS_PAGES:
    for _old in ('/ZOS', '/zos'):
        app.add_api_route(_old + _page, old_zos_address, methods=['GET'], include_in_schema=False)


@app.get('/client', include_in_schema=False)
@app.get('/client/', include_in_schema=False)
@app.get('/airlink/', include_in_schema=False)
def canonical_web_page(request: Request):
    from fastapi.responses import RedirectResponse
    target = '/airlink' if request.url.path == '/airlink/' else '/'
    if request.url.query:
        target += '?' + request.url.query
    return RedirectResponse(target, status_code=302)

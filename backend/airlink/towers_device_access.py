"""Saved API logins for inventory devices, scoped by tower and profile grants."""
import asyncio

from fastapi import APIRouter, Depends, HTTPException
from typing import Literal, Optional

from pydantic import BaseModel, ConfigDict, Field, model_validator
from sqlalchemy import select

from . import device_login_profiles as profiles, online_device, section_access, routeros_native, tower_routeros
from .db import get_db
from .models import DeviceLoginProfile, User, audit, now
from .security import current_user, owner

router = APIRouter(tags=['Towers API'], route_class=online_device.DeviceRoute)
PATH = '/api/towers-api-profiles'


def access(user=Depends(current_user)):
    if user.role not in ('owner', 'manager') and section_access.role_policy(user) is None:
        raise HTTPException(403, 'Tower device login access requires a manager account')
    section_access.require_any(user, ('towers',))
    return user


@router.get(PATH)
def list_profiles(user=Depends(owner), db=Depends(get_db)):
    return [profiles.public(db, row, user) for row in db.scalars(
        profiles.visible_query(user).order_by(DeviceLoginProfile.name))]


@router.get(PATH + '/managers')
def managers(user=Depends(owner), db=Depends(get_db)):
    return [{'id': row.id, 'username': row.username} for row in db.scalars(
        select(User).where(User.role == 'manager', User.active.is_(True)).order_by(User.username))]


@router.post(PATH, status_code=201)
def create_profile(data: profiles.ProfileInput, user=Depends(owner), db=Depends(get_db)):
    return profiles.save(db, user, data)


@router.put(PATH + '/{profile_id}')
def update_profile(profile_id: str, data: profiles.ProfileInput, user=Depends(owner), db=Depends(get_db)):
    return profiles.save(db, user, data, profiles.get_owned_profile(db, user, profile_id))


@router.delete(PATH + '/{profile_id}', status_code=204)
def delete_profile(profile_id: str, user=Depends(owner), db=Depends(get_db)):
    db.delete(profiles.get_owned_profile(db, user, profile_id))
    audit(db, user, 'device_login_profile.delete', profile_id)
    db.commit()


MIKROTIK = ('mikrotik', 'mikrotik_switch', 'mikrotik_ccr')
FINGERPRINT = r'^SHA256:[A-Za-z0-9+/]{43}$'


class LoginInput(BaseModel):
    """One login source, like Online users: a saved profile, the saved Device login, or a temporary login."""
    model_config = ConfigDict(extra='forbid')
    profile_id: Optional[str] = Field(default=None, min_length=1, max_length=36)
    login: Optional[online_device.TemporaryLogin] = None
    use_online_login: bool = False
    ssh_fingerprint: Optional[str] = Field(default=None, pattern=FINGERPRINT)

    @model_validator(mode='after')
    def single_source(self):
        if sum((self.login is not None, bool(self.profile_id), self.use_online_login)) != 1:
            raise ValueError('Choose one device login')
        return self


class SettingsChange(tower_routeros.Change):
    profile_id: Optional[str] = Field(default=None, min_length=1, max_length=36)
    login: Optional[online_device.TemporaryLogin] = None
    use_online_login: bool = False
    ssh_fingerprint: Optional[str] = Field(default=None, pattern=FINGERPRINT)
    connection: Optional[online_device.ResolvedConnection] = None

    @model_validator(mode='after')
    def single_source(self):
        LoginInput.single_source(self)
        return self


class TowerPing(LoginInput):
    host: str = Field(min_length=1, max_length=255)
    vendor: Literal['MikroTik', 'Ubiquiti']
    connection: online_device.ResolvedConnection


def login_configuration(db, user, data):
    if data.login is not None:
        return data.login.configuration(), 'Temporary login'
    if data.use_online_login:
        from .customer_probes import configuration
        section_access.require_any(user, ('customer_device_access',))
        config = configuration(db, user)
        if not config.get('enabled') or not config.get('api_username') or not config.get('api_password'):
            raise HTTPException(409, 'Save the device username and password in Device login in the sidebar.')
        return {**config, 'transport': 'auto', 'protocol': 'both' if config.get('allow_http') else 'https'}, 'Device login'
    return profiles.selected_configuration(db, user, data.profile_id)


def device_configuration(device, config, data):
    mikrotik = device.vendor in MIKROTIK
    config = {**config, 'transport': config.get('transport', 'web'), 'verify_tls': True,
              'tower_panel': mikrotik,
              'vendor_hint': 'mikrotik' if mikrotik else device.vendor or ''}
    if not mikrotik:
        # Same rules as Online users: airOS may pin its self-signed certificate, and
        # detection tries web, RouterOS and Ubiquiti SSH one by one.
        config['allow_self_signed_airos'] = True
        if config['transport'] not in ('routeros', 'routeros_tls'):
            config.update(transport='auto', ssh_fingerprint=data.ssh_fingerprint)
    return config


@router.get('/api/devices/{device_id}/login-profiles')
def login_profiles(device_id: str, user=Depends(access), db=Depends(get_db)):
    from .api import check_device
    check_device(db, user, device_id)
    return [profiles.public(db, row, user) for row in db.scalars(
        profiles.visible_query(user).order_by(DeviceLoginProfile.name))]


@router.post('/api/devices/{device_id}/login')
def login(device_id: str, data: LoginInput, user=Depends(access), db=Depends(get_db)):
    from .api import check_device
    from .device_management import ManagementError
    device = check_device(db, user, device_id)
    config, source = login_configuration(db, user, data)
    # Resolve the address from authorized inventory, never from the request body.
    config = device_configuration(device, config, data)
    try:
        result = asyncio.run(online_device.collect(device.ip_address, config))
    except PermissionError:
        raise HTTPException(502, 'Device login rejected. Check the saved username, password and device permissions.') from None
    except ManagementError as exc:
        raise HTTPException(exc.status, str(exc)) from None
    except (TimeoutError, asyncio.TimeoutError):
        raise HTTPException(504, 'Device API connection timed out. Check the service and port.') from None
    except (OSError, EOFError, ValueError, RuntimeError, routeros_native.APIError):
        raise HTTPException(502, 'Device API connection failed. Check the saved connection type, port and enabled device service (MikroTik API, API-SSL, REST, airOS web or SSH).') from None
    if not result.get('requires_trust'):
        audit(db, user, 'tower_device.login', device_id)
        db.commit()
    return {**result, 'username': device.name, 'ip_address': device.ip_address,
            'credential_source': source, 'fetched_at': now().isoformat()}


@router.post('/api/devices/{device_id}/ping')
def ping(device_id: str, data: TowerPing, user=Depends(access), db=Depends(get_db)):
    from contextlib import suppress
    import httpx
    from redis.exceptions import RedisError
    from . import api, device_ping
    from .device_management import ManagementError
    host = device_ping.valid_host(data.host)
    if not host:
        raise HTTPException(422, 'Enter a valid IP address or DNS name, for example 8.8.8.8 or google.com.')
    device = api.check_device(db, user, device_id)
    address = device.ip_address
    config, _ = login_configuration(db, user, data)
    config = {**config, **data.connection.model_dump(), 'verify_tls': True,
              'ssh_fingerprint': data.ssh_fingerprint or data.connection.ssh_fingerprint}
    transport = config['transport']
    if (transport == 'airos_ssh') != (data.vendor == 'Ubiquiti') and transport != 'web':
        raise HTTPException(409, 'Reconnect to the device and try again.')
    if data.vendor == 'Ubiquiti' and transport == 'web':
        config['port'] = None  # The web port is not the SSH port.
    try:
        lock = api.cache.lock('online-device-ping:' + address, timeout=40, blocking_timeout=0)
        if not lock.acquire(blocking=False):
            raise HTTPException(409, 'A ping is already running on this device.')
    except RedisError:
        raise HTTPException(503, 'Device ping coordination is unavailable') from None
    try:
        if data.vendor == 'Ubiquiti':
            result = device_ping.airos(address, config, host)
        else:
            run = device_ping.rest if transport == 'web' else device_ping.native
            result = asyncio.run(asyncio.wait_for(run(address, config, host), timeout=25))
    except PermissionError:
        raise HTTPException(502, 'Device login rejected. Check the username, password and device permissions.') from None
    except ManagementError as exc:
        raise HTTPException(exc.status, str(exc)) from None
    except (TimeoutError, asyncio.TimeoutError, httpx.TimeoutException):
        raise HTTPException(504, 'The ping took too long. Try again.') from None
    except (OSError, EOFError, routeros_native.APIError, httpx.HTTPError, ValueError):
        raise HTTPException(502, 'The device connection stopped during the ping. Try again.') from None
    finally:
        with suppress(Exception):
            lock.release()
    if not result.get('requires_trust'):
        audit(db, user, 'tower_device.ping', device_id)
        db.commit()
    return result


@router.put('/api/devices/{device_id}/settings')
def save_settings(device_id: str, data: SettingsChange, user=Depends(access), db=Depends(get_db)):
    from contextlib import suppress
    from redis.exceptions import RedisError
    from . import api
    from .device_management import ManagementError
    section_access.require_any(user, ('towers',), write=True)
    device = api.check_device(db, user, device_id)
    if device.vendor not in ('mikrotik', 'mikrotik_switch', 'mikrotik_ccr'):
        raise HTTPException(422, 'Select a MikroTik device to edit RouterOS settings.')
    config, _ = login_configuration(db, user, data)
    if data.connection is not None:
        # Save over the connection that logged in; RouterOS settings never go over SSH.
        if data.connection.transport == 'airos_ssh':
            raise HTTPException(409, 'Reconnect to the device and try again.')
        config = {**config, **data.connection.model_dump(exclude={'ssh_fingerprint'}), 'verify_tls': True}
    elif config.get('transport') not in ('web', 'routeros', 'routeros_tls'):
        raise HTTPException(409, 'Reconnect to the device and try again.')
    try:
        lock = api.cache.lock('online-device-change:' + device.ip_address, timeout=60, blocking_timeout=0)
        if not lock.acquire(blocking=False):
            raise HTTPException(409, 'Another change is running on this device')
    except RedisError:
        raise HTTPException(503, 'Device change coordination is unavailable') from None
    try:
        action = 'tower_device.' + data.resource + '.' + data.action
        audit(db, user, action + '.requested', device_id)
        db.commit()
        result = asyncio.run(tower_routeros.save(device.ip_address, config, data))
        audit(db, user, action + '.' + result['status'], device_id)
        db.commit()
        return result
    except (ManagementError, PermissionError, OSError, EOFError, ValueError, RuntimeError, routeros_native.APIError, asyncio.TimeoutError) as exc:
        audit(db, user, action + '.failed_or_unknown', device_id)
        db.commit()
        if isinstance(exc, ManagementError):
            raise HTTPException(exc.status, str(exc)) from None
        raise HTTPException(502, 'Device change failed or its result is unknown. Reconnect and verify before retrying.') from None
    finally:
        with suppress(Exception):
            lock.release()

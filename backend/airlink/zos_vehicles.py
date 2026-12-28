"""Owner vehicle catalog, private Firebase writes, and driver appearance selection."""
import re
from datetime import datetime
from pathlib import Path
from typing import Literal, Optional
from uuid import uuid4

from fastapi import APIRouter, Depends, File, HTTPException, Query, UploadFile
from fastapi.responses import FileResponse, StreamingResponse
from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator
from sqlalchemy import select

from .db import get_db
from .models import ZosDriver, ZosOrder
from .vehicle_assets import MAX_UPLOAD_BYTES, SLOTS, clean_filename, validate_assets
from .vehicle_catalog import driver_vehicle, stamp, vehicle_store
from .zos import ON_TRIP, allow, car_status, driver_view, gps_fresh, iso, zos_customer, zos_driver

class VehicleUploadLimitMiddleware:
    """Bound multipart bodies before the framework spools uploaded files."""
    def __init__(self, app):
        self.app = app

    async def __call__(self, scope, receive, send):
        path = scope.get('path', '')
        if scope['type'] != 'http' or scope.get('method') != 'POST' or not path.startswith('/api/zos/vehicle-models/') or '/assets/' not in path:
            return await self.app(scope, receive, send)
        from starlette.responses import JSONResponse
        limit = MAX_UPLOAD_BYTES + 65536  # Multipart boundaries and field names.
        headers = dict(scope.get('headers', []))
        try:
            size = int(headers.get(b'content-length', b'0'))
        except ValueError:
            size = limit + 1
        if size > limit:
            return await JSONResponse({'detail': 'Vehicle uploads must total no more than 30 MB.'}, status_code=413)(scope, receive, send)
        received = 0
        async def bounded_receive():
            nonlocal received
            message = await receive()
            received += len(message.get('body', b''))
            if received > limit:
                raise HTTPException(413, 'Vehicle uploads must total no more than 30 MB.')
            return message
        await self.app(scope, bounded_receive, send)


router = APIRouter(prefix='/api/zos', tags=['ZOS vehicles'])


class StrictInput(BaseModel):
    model_config = ConfigDict(extra='forbid', str_strip_whitespace=True, allow_inf_nan=False)


class VehicleColor(StrictInput):
    name: str = Field(min_length=1, max_length=32)
    hex: str = Field(pattern=r'^#[0-9a-fA-F]{6}$')

    @field_validator('hex')
    @classmethod
    def uppercase(cls, value):
        return value.upper()


class Placement(StrictInput):
    x: float = Field(default=0, ge=-12, le=12)
    y: float = Field(default=.48, ge=-2, le=8)
    z: float = Field(default=2.48, ge=-12, le=12)
    yaw: float = Field(default=0, ge=-360, le=360)
    width: float = Field(default=.52, ge=.05, le=3)
    height: float = Field(default=.14, ge=.05, le=2)


class RoofSign(Placement):
    enabled: bool = True
    text: str = Field(default='TAXI', max_length=24)
    y: float = Field(default=1.60, ge=-2, le=8)
    z: float = Field(default=0, ge=-12, le=12)
    width: float = Field(default=.65, ge=.05, le=3)
    height: float = Field(default=.22, ge=.05, le=2)


class VehicleInput(StrictInput):
    manufacturer: str = Field(min_length=1, max_length=50)
    model: str = Field(min_length=1, max_length=50)
    year: int = Field(ge=1950, le=datetime.now().year + 2)
    trim: str = Field(min_length=1, max_length=40)
    region: Literal['USA', 'Europe', 'GCC']
    fuel_type: Literal['Hybrid', 'Electric', 'Petrol', 'Diesel']
    category: Literal['Sedan', 'SUV', 'Van', 'Luxury']
    passenger_capacity: int = Field(ge=1, le=30)
    luggage_capacity: int = Field(ge=0, le=30)
    active: bool = True
    colors: list[VehicleColor] = Field(min_length=1, max_length=40)
    length_m: float = Field(default=4.88, ge=1, le=15)
    model_yaw: float = Field(default=0, ge=-360, le=360)
    paint_materials: list[str] = Field(default_factory=lambda: ['BodyPaint'], max_length=256)
    front_plate: Placement = Field(default_factory=Placement)
    rear_plate: Placement = Field(default_factory=lambda: Placement(z=-2.48, yaw=180))
    roof_sign: RoofSign = Field(default_factory=RoofSign)
    version: Optional[int] = Field(default=None, ge=1)

    @model_validator(mode='after')
    def unique_colors(self):
        if len({c.hex for c in self.colors}) != len(self.colors):
            raise ValueError('Each available color must have a different hex value.')
        if any(len(name) > 120 for name in self.paint_materials):
            raise ValueError('Material names must be at most 120 characters.')
        return self


class VehicleSelection(StrictInput):
    model_id: str = Field(min_length=1, max_length=120)
    color: str = Field(pattern=r'^#[0-9a-fA-F]{6}$')
    plate: str = Field(min_length=2, max_length=24)

    @field_validator('plate')
    @classmethod
    def actual_plate(cls, value):
        if not all(c.isalnum() or c in ' -' for c in value):
            raise ValueError('Use letters, digits, spaces or hyphens for the license plate.')
        return ' '.join(value.split()).upper()


def manage(ctx=Depends(allow('edit_vehicle_models'))):
    if ctx.staff.role not in ('owner', 'manager'):
        raise HTTPException(403, 'Only authorized owners and managers can manage vehicle models.')
    return ctx


def find_model(store, model_id):
    model = store.get_model(model_id)
    if not model:
        raise HTTPException(404, 'Vehicle model not found')
    return model


@router.get('/vehicle-models')
def catalog(ctx=Depends(allow('vehicle_models')), store=Depends(vehicle_store)):
    return {'models': sorted(store.list_models(), key=lambda m: (m['manufacturer'], m['model'], -m['year']))}


@router.post('/vehicle-models', status_code=201)
def create_vehicle(body: VehicleInput, ctx=Depends(manage), store=Depends(vehicle_store)):
    return store.create_model({**body.model_dump(exclude={'version'}), 'id': str(uuid4()), 'version': 1,
                               'assets': {}, 'color_icons': {}, 'created_at': stamp(), 'updated_at': stamp()})


@router.put('/vehicle-models/{model_id}')
def edit_vehicle(model_id: str, body: VehicleInput, ctx=Depends(manage), store=Depends(vehicle_store)):
    if body.version is None:
        raise HTTPException(422, 'Include the current vehicle version.')
    return store.save_model(model_id, body.model_dump(exclude={'version'}), body.version)


@router.delete('/vehicle-models/{model_id}', status_code=204)
def delete_vehicle(model_id: str, version: int = Query(ge=1), ctx=Depends(manage),
                   store=Depends(vehicle_store), db=Depends(get_db)):
    if db.scalar(select(ZosDriver.id).where(ZosDriver.vehicle_model_id == model_id).limit(1)):
        raise HTTPException(409, 'Drivers use this model. Deactivate it or reassign those drivers before deleting.')
    model = find_model(store, model_id)
    store.delete_model(model_id, version)
    for asset in [*model.get('assets', {}).values(), *model.get('color_icons', {}).values()]:
        store.delete_asset(asset['id'])


@router.post('/vehicle-models/{model_id}/assets/{slot}')
async def upload_asset(model_id: str, slot: str, version: int = Query(ge=1), color: Optional[str] = None,
                       files: list[UploadFile] = File(...), ctx=Depends(manage), store=Depends(vehicle_store)):
    # Read bounded chunks even when Content-Length is missing or false.
    model = find_model(store, model_id)
    if slot not in SLOTS or len(files) > 32:
        raise HTTPException(422, 'Unknown slot or too many files.')
    if color and (slot != 'map_icon' or color.upper() not in [c['hex'] for c in model['colors']]):
        raise HTTPException(422, 'Choose an available vehicle color for a color-specific map icon.')
    contents, total = [], 0
    try:
        for upload in files:
            chunks = []
            while True:
                chunk = await upload.read(1024 * 1024)
                if not chunk:
                    break
                total += len(chunk)
                if total > MAX_UPLOAD_BYTES:
                    raise HTTPException(413, 'Vehicle assets must total no more than 30 MB.')
                chunks.append(chunk)
            contents.append((upload.filename, b''.join(chunks)))
    finally:
        for upload in files:
            await upload.close()
    # Image processing and Firebase I/O must not block the event loop.
    from starlette.concurrency import run_in_threadpool
    return await run_in_threadpool(_save_upload, store, model, slot, color, version, contents)


def _save_upload(store, model, slot, color, version, contents):
    output, info = validate_assets(slot, contents)
    asset_id = str(uuid4())
    prefix = f'/api/zos/vehicle-assets/{asset_id}/'
    asset = {'id': asset_id, 'slot': slot, **info, 'url': prefix + info['entry'],
             'files': {name: {'mime': mime, 'size': len(data)} for name, data, mime in output},
             'created_at': stamp()}
    if info.get('webp'):
        asset['webp_url'] = prefix + info['webp']
    store.create_asset(asset, output)
    field, key = ('color_icons', color.upper()) if color else ('assets', slot)
    assets = {**model.get(field, {}), key: asset}
    try:
        return store.save_model(model['id'], {field: assets}, version)
    except Exception:
        store.delete_asset(asset_id)
        raise


@router.delete('/vehicle-models/{model_id}/assets/{slot}')
def remove_asset(model_id: str, slot: str, version: int = Query(ge=1), color: Optional[str] = None,
                 ctx=Depends(manage), store=Depends(vehicle_store)):
    model = find_model(store, model_id)
    field, key = ('color_icons', color.upper()) if color else ('assets', slot)
    assets = dict(model.get(field, {}))
    removed = assets.pop(key, None)
    updated = store.save_model(model_id, {field: assets}, version)
    if removed:
        store.delete_asset(removed['id'])
    return updated


@router.get('/vehicle-assets/{asset_id}/{name:path}')
def read_asset(asset_id: str, name: str, store=Depends(vehicle_store)):
    # Only immutable, validated, generic vehicle assets are publicly readable.
    if not re.fullmatch(r'[0-9a-f-]{36}', asset_id):
        raise HTTPException(404, 'Asset not found')
    name = clean_filename(name)
    asset = store.get_asset(asset_id)
    if not asset or name not in asset['files']:
        raise HTTPException(404, 'Asset not found')
    metadata = asset['files'][name]
    def content():
        # Stop at the immutable object length. Some Storage emulator versions
        # repeat a full response for an out-of-range request at EOF.
        remaining = metadata['size']
        with store.read_asset(asset_id, name) as stream:
            while remaining > 0:
                chunk = stream.read(min(65536, remaining))
                if not chunk:
                    break
                remaining -= len(chunk)
                yield chunk
    return StreamingResponse(content(), media_type=metadata['mime'], headers={
        'Cache-Control': 'public, max-age=31536000, immutable', 'X-Content-Type-Options': 'nosniff',
        'Content-Length': str(metadata['size'])})


@router.get('/driver/vehicle-models')
def driver_catalog(driver=Depends(zos_driver), store=Depends(vehicle_store)):
    return {'models': [m for m in store.list_models() if m['active'] or m['id'] == driver.vehicle_model_id]}


@router.put('/driver/vehicle')
def choose_vehicle(body: VehicleSelection, driver=Depends(zos_driver), store=Depends(vehicle_store), db=Depends(get_db)):
    model = find_model(store, body.model_id)
    if not model['active'] and driver.vehicle_model_id != model['id']:
        raise HTTPException(409, 'This vehicle model is inactive. Choose an active model.')
    color = next((c for c in model['colors'] if c['hex'] == body.color.upper()), None)
    if not color:
        raise HTTPException(422, 'Choose a color available for this model.')
    driver.vehicle_model_id = model['id']
    driver.vehicle_color, driver.vehicle_color_name = color['hex'], color['name']
    driver.vehicle_snapshot = model
    driver.car = f"{model['manufacturer']} {model['model']} {model['year']} {model['trim']}"[:80]
    driver.plate = body.plate
    db.commit()
    return driver_view(driver)


@router.get('/customer/cars')
def customer_cars(customer=Depends(zos_customer), db=Depends(get_db)):
    own = set(db.scalars(select(ZosOrder.driver_id).where(
        ZosOrder.customer_id == customer.id, ZosOrder.status.in_(ON_TRIP))))
    busy = set(db.scalars(select(ZosOrder.driver_id).where(ZosOrder.status.in_(ON_TRIP))))
    result = []
    for driver in db.scalars(select(ZosDriver).where(ZosDriver.status == 'active', ZosDriver.on_duty.is_(True))):
        status = car_status(driver, busy)
        if not gps_fresh(driver) or status == 'stopped' or (driver.id in busy and driver.id not in own):
            continue
        result.append({'id': driver.id, 'car': driver.car, 'plate': driver.plate,
                       'lat': driver.lat, 'lng': driver.lng, 'heading': driver.heading,
                       'status': status, 'updated_at': iso(driver.located_at), 'vehicle': driver_vehicle(driver)})
    return {'cars': result}


@router.get('/vehicle-renderer/{name:path}')
def renderer(name: str):
    root = Path(__file__).with_name('vehicle_web').resolve()
    name = name or 'index.html'
    file = (root / name).resolve()
    if root not in file.parents or not file.is_file():
        raise HTTPException(404, 'Renderer file not found')
    return FileResponse(file, headers={'Cache-Control': 'no-cache', 'X-Content-Type-Options': 'nosniff'})

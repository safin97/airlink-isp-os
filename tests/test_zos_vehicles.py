import copy
import io
import json
import struct
from uuid import uuid4

import pytest
from fastapi import HTTPException
from PIL import Image

from airlink import vehicle_catalog, zos_vehicles
from airlink.api import app
from airlink.db import SessionLocal
from airlink.models import ZosDriver, now
from airlink.vehicle_assets import clean_filename, validate_assets
from airlink.vehicle_catalog import DEFAULT_VEHICLE, DEFAULT_VEHICLE_ID
from test_zos import boss, customer, office_account, ready_driver


class Store:
    def __init__(self):
        self.models = {DEFAULT_VEHICLE_ID: {**copy.deepcopy(DEFAULT_VEHICLE), 'id': DEFAULT_VEHICLE_ID, 'version': 1}}
        self.assets = {}
        self.files = {}

    def list_models(self):
        return copy.deepcopy(list(self.models.values()))

    def get_model(self, id):
        return copy.deepcopy(self.models.get(id))

    def create_model(self, model):
        self.models[model['id']] = copy.deepcopy(model)
        return model

    def save_model(self, id, values, version):
        if id not in self.models:
            raise HTTPException(404, 'Missing')
        if self.models[id]['version'] != version:
            raise HTTPException(409, 'Changed')
        self.models[id] = {**self.models[id], **copy.deepcopy(values), 'version': version + 1}
        return self.get_model(id)

    def delete_model(self, id, version):
        self.save_model(id, {}, version)
        del self.models[id]

    def create_asset(self, asset, files):
        self.assets[asset['id']] = asset
        for name, data, mime in files:
            self.files[(asset['id'], name)] = data

    def get_asset(self, id):
        return self.assets.get(id)

    def read_asset(self, id, name):
        return io.BytesIO(self.files[(id, name)])

    def delete_asset(self, id):
        self.assets.pop(id, None)
        self.files = {k:v for k,v in self.files.items() if k[0] != id}


@pytest.fixture(params=['memory', 'database'])
def store(request, client, monkeypatch):
    # Every test runs on the in-memory store and on the AirLink database store.
    store = Store() if request.param == 'memory' else vehicle_catalog.DatabaseVehicleStore()
    if request.param == 'database':  # these tests start from a Camry without its built-in 3D model
        from airlink.models import ZosSetting
        with SessionLocal() as db:
            db.add(ZosSetting(key=store.BUILT_IN_3D, value='test'))
            db.commit()
    app.dependency_overrides[vehicle_catalog.vehicle_store] = lambda: store
    monkeypatch.setattr(vehicle_catalog, 'vehicle_store', lambda: store)
    yield store
    app.dependency_overrides.pop(zos_vehicles.vehicle_store, None)


def asset_count(store):
    if isinstance(store, Store):
        return len(store.assets)
    from airlink.models import ZosVehicleAsset
    with SessionLocal() as db:
        return db.query(ZosVehicleAsset).count()


def body(model):
    return {key: value for key, value in model.items() if key in zos_vehicles.VehicleInput.model_fields}


def image_bytes(transparent=True):
    image = Image.new('RGBA', (512, 512), (255, 255, 255, 0 if transparent else 255))
    stream = io.BytesIO()
    image.save(stream, 'PNG')
    return stream.getvalue()


def test_permissions_crud_and_versions(client, boss, store):
    path = '/api/zos/vehicle-models'
    assert client.get(path).status_code == 401
    manager_id, manager = office_account(client, boss, 'manager', 'fleet', ['vehicle_models', 'edit_vehicle_models'])
    _, viewer = office_account(client, boss, 'viewer', 'reader', ['vehicle_models', 'edit_vehicle_models'])
    assert client.get(path, headers=viewer).status_code == 200
    assert client.post(path, headers=viewer, json=body(store.get_model(DEFAULT_VEHICLE_ID))).status_code == 403
    data = body(store.get_model(DEFAULT_VEHICLE_ID))
    data.pop('version')
    created = client.post(path, headers=manager, json=data)
    assert created.status_code == 201, created.text
    model = created.json()
    model['active'] = False
    changed = client.put(path + '/' + model['id'], headers=manager, json=body(model))
    assert changed.status_code == 200 and not changed.json()['active']
    assert client.put(path + '/' + model['id'], headers=manager, json=body(model)).status_code == 409
    assert client.delete(path + '/' + model['id'] + '?version=2', headers=manager).status_code == 204
    invalid = {**data, 'year': 100, 'colors': [{'name':'Blue','hex':'red'}]}
    assert client.post(path, headers=boss, json=invalid).status_code == 422


def test_driver_selection_customer_sync_and_deactivation(client, boss, store):
    id, token = ready_driver(client, boss)
    customer_token = customer(client)
    selection = {'model_id': DEFAULT_VEHICLE_ID, 'color': '#f5f5f5', 'plate': '24 g 17950'}
    r = client.put('/api/zos/driver/vehicle', headers=token, json=selection)
    assert r.status_code == 200, r.text
    assert r.json()['plate'] == '24 G 17950'
    feed = client.get('/api/zos/customer/cars', headers=customer_token).json()['cars']
    assert len(feed) == 1 and feed[0]['vehicle']['model']['model'] == 'Camry'
    assert feed[0]['vehicle']['color'] == '#F5F5F5'
    assert 'phone' not in feed[0] and 'customer_phone' not in feed[0]
    model = store.get_model(DEFAULT_VEHICLE_ID)
    model['active'] = False
    model['roof_sign']['text'] = 'ZOS'
    assert client.put('/api/zos/vehicle-models/' + DEFAULT_VEHICLE_ID, headers=boss, json=body(model)).status_code == 200
    feed = client.get('/api/zos/customer/cars', headers=customer_token).json()['cars']
    assert feed[0]['vehicle']['model']['roof_sign']['text'] == 'ZOS'
    assert client.delete('/api/zos/vehicle-models/' + DEFAULT_VEHICLE_ID + '?version=2', headers=boss).status_code == 409
    assert client.put('/api/zos/driver/vehicle', headers=token, json={**selection,'color':'#abcdef'}).status_code == 422
    _, other = ready_driver(client, boss, phone='07501110002')
    assert client.put('/api/zos/driver/vehicle', headers=other, json=selection).status_code == 409
    with SessionLocal() as db:
        from datetime import timedelta
        db.get(ZosDriver, id).located_at = now() - timedelta(minutes=5)
        db.commit()
    assert all(c['id'] != id for c in client.get('/api/zos/customer/cars', headers=customer_token).json()['cars'])


def test_upload_transparent_icons_conflict_cleanup_and_delete(client, boss, store):
    path = '/api/zos/vehicle-models/' + DEFAULT_VEHICLE_ID + '/assets/map_icon'
    assert client.post(path + '?version=1', headers=boss, files={'files':('icon.png',image_bytes(False),'image/png')}).status_code == 422
    r = client.post(path + '?version=1&color=%23F5F5F5', headers=boss, files={'files':('icon.png',image_bytes(),'image/png')})
    assert r.status_code == 200, r.text
    asset = r.json()['color_icons']['#F5F5F5']
    assert asset['width'] == 256
    download = client.get(asset['url'])
    assert download.status_code == 200 and download.headers['content-type'] == 'image/png'
    assert len(download.content) == asset['files']['image.png']['size']
    assert client.post(path + '?version=1', headers=boss, files={'files':('icon.png',image_bytes(),'image/png')}).status_code == 409
    assert asset_count(store) == 1  # Failed optimistic save cleans its upload.
    assert client.delete(path + '?version=2&color=%23F5F5F5', headers=boss).status_code == 200
    assert client.get(asset['url']).status_code == 404


@pytest.mark.parametrize('name', ['../model.glb','/model.glb','https://a/model.glb','a/./b','%252e%252e/model.glb','a\\b','a//b'])
def test_asset_paths_cannot_escape_storage(name):
    with pytest.raises(HTTPException): clean_filename(name)


def test_gltf_requires_local_complete_resources_and_limits():
    doc = {'asset':{'version':'2.0'},'buffers':[{'uri':'mesh.bin','byteLength':4}]}
    files, info = validate_assets('model_3d',[('car.gltf',json.dumps(doc).encode()),('mesh.bin',b'1234')])
    assert info['entry'] == 'model.gltf' and len(files) == 2
    with pytest.raises(HTTPException): validate_assets('model_3d',[('car.gltf',json.dumps(doc).encode())])
    doc['buffers'][0]['uri'] = 'https://evil.example/mesh.bin'
    with pytest.raises(HTTPException): validate_assets('model_3d',[('car.gltf',json.dumps(doc).encode())])
    for bad in [{'asset':[]},{'asset':{'version':'2.0'},'meshes':[None]}, {'asset':{'version':'2.0'}, 'accessors':[{'count':900003}], 'meshes':[{'primitives':[{'indices':0}]}]}]:
        with pytest.raises(HTTPException): validate_assets('model_3d',[('car.gltf',json.dumps(bad).encode())])
    with pytest.raises(HTTPException): validate_assets('model_3d',[('car.glb',b'broken')])


def test_valid_glb_roundtrip():
    document = json.dumps({'asset':{'version':'2.0'}, 'materials':[{'name':'BodyPaint'}]}).encode()
    document += b' ' * (-len(document) % 4)
    data = struct.pack('<4sII', b'glTF',2,len(document)+20) + struct.pack('<II',len(document),0x4E4F534A)+document
    files, info = validate_assets('model_3d',[('vehicle.glb',data)])
    assert info['materials'] == ['BodyPaint']
    assert struct.unpack_from('<I',files[0][1],8)[0] == len(files[0][1])


def test_upload_body_is_limited_before_parsing(client):
    response = client.post('/api/zos/vehicle-models/any/assets/map_icon?version=1',
                           content=b'', headers={'Content-Length': str(40 * 1024 * 1024),
                                                'Content-Type': 'multipart/form-data; boundary=test'})
    assert response.status_code == 413


def test_without_firebase_the_catalog_uses_the_database(client, boss, monkeypatch):
    monkeypatch.delenv('ZOS_FIREBASE_PROJECT', raising=False)
    models = client.get('/api/zos/vehicle-models', headers=boss)
    assert models.status_code == 200, models.text
    assert [m['id'] for m in models.json()['models']] == [DEFAULT_VEHICLE_ID]
    camry = models.json()['models'][0]
    assert (camry['manufacturer'], camry['model'], camry['year'], camry['trim'], camry['region']) == \
        ('Toyota', 'Camry', 2023, 'LE', 'USA')
    data = body(camry)
    data.pop('version')
    data.update(manufacturer='Kia', model='Optima', year=2016, trim='LX', region='GCC')
    assert client.post('/api/zos/vehicle-models', headers=boss, json=data).status_code == 201
    assert len(client.get('/api/zos/vehicle-models', headers=boss).json()['models']) == 2


def test_the_built_in_camry_has_its_3d_model(client, boss, monkeypatch):
    monkeypatch.delenv('ZOS_FIREBASE_PROJECT', raising=False)
    camry = client.get('/api/zos/vehicle-models', headers=boss).json()['models'][0]
    model = camry['assets']['model_3d']
    assert model['triangles'] < 300_000 and camry['paint_materials'] == ['BodyPaint']
    download = client.get(model['url'])
    assert download.status_code == 200 and download.content[:4] == b'glTF'
    # Removed by the owner, it is not added again.
    assert client.delete(f"/api/zos/vehicle-models/{DEFAULT_VEHICLE_ID}/assets/model_3d?version={camry['version']}",
                         headers=boss).status_code == 200
    again = client.get('/api/zos/vehicle-models', headers=boss).json()['models'][0]
    assert 'model_3d' not in again['assets']

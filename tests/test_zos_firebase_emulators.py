"""Opt-in real Firebase emulator check; never writes to a cloud project."""
import os
import copy
import io
from uuid import uuid4
import pytest
from PIL import Image
from airlink.vehicle_catalog import DEFAULT_VEHICLE, FirebaseVehicleStore, vehicle_store
from airlink.zos_vehicles import _save_upload


@pytest.mark.skipif(os.environ.get('ZOS_TEST_FIREBASE_EMULATORS') != '1', reason='Local Firebase emulators required')
def test_firestore_and_storage_round_trip(client):
    assert os.environ.get('ZOS_FIREBASE_PROJECT', '').startswith('demo-')
    assert os.environ.get('FIRESTORE_EMULATOR_HOST') and os.environ.get('FIREBASE_STORAGE_EMULATOR_HOST')
    from airlink.api import app
    store = FirebaseVehicleStore()
    model = {**copy.deepcopy(DEFAULT_VEHICLE), 'id': str(uuid4()), 'version': 1}
    store.create_model(model)
    stream = io.BytesIO()
    Image.new('RGBA', (64, 64), (255,255,255,0)).save(stream, 'PNG')
    asset = None
    try:
        updated = _save_upload(store, model, 'map_icon', None, 1, [('icon.png', stream.getvalue())])
        asset = updated['assets']['map_icon']
        app.dependency_overrides[vehicle_store] = lambda: store
        response = client.get(asset['url'])
        assert response.status_code == 200
        assert len(response.content) == asset['files']['image.png']['size']
        assert Image.open(io.BytesIO(response.content)).mode == 'RGBA'
        assert store.get_model(model['id'])['version'] == 2
    finally:
        app.dependency_overrides.pop(vehicle_store, None)
        if asset:
            store.delete_asset(asset['id'])
        latest = store.get_model(model['id'])
        if latest:
            store.delete_model(model['id'], latest['version'])

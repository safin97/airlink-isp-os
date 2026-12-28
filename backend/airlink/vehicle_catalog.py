"""Vehicle catalog in Firestore and immutable assets in Firebase Storage.

ZOS sessions remain authoritative for authorization. Browsers never receive
Firebase administrative credentials; the vehicle API is the only writer.
"""
import copy
import os
import threading
import time
from datetime import datetime, timezone
from functools import lru_cache

from fastapi import HTTPException

DEFAULT_VEHICLE_ID = 'toyota-camry-2023-le-hybrid-usa'
DEFAULT_VEHICLE = {
    'manufacturer': 'Toyota', 'model': 'Camry', 'year': 2023, 'trim': 'LE',
    'region': 'USA', 'fuel_type': 'Hybrid', 'category': 'Sedan',
    'passenger_capacity': 4, 'luggage_capacity': 2, 'active': True,
    'colors': [{'name': 'White', 'hex': '#F5F5F5'}, {'name': 'Black', 'hex': '#202124'},
               {'name': 'Silver', 'hex': '#BFC3C7'}],
    'assets': {}, 'color_icons': {}, 'paint_materials': ['BodyPaint'],
    'length_m': 4.88, 'model_yaw': 0.0,
    'front_plate': {'x': 0.0, 'y': 0.48, 'z': 2.48, 'yaw': 0.0, 'width': 0.52, 'height': 0.14},
    'rear_plate': {'x': 0.0, 'y': 0.48, 'z': -2.48, 'yaw': 180.0, 'width': 0.52, 'height': 0.14},
    'roof_sign': {'enabled': True, 'text': 'TAXI', 'x': 0.0, 'y': 1.60, 'z': 0.0,
                  'yaw': 0.0, 'width': 0.65, 'height': 0.22},
}


def stamp():
    return datetime.now(timezone.utc).isoformat()


class FirebaseVehicleStore:
    """Namespaced Firestore documents and Storage objects, with short read caching."""
    def __init__(self):
        import firebase_admin
        from firebase_admin import credentials, firestore, storage
        project = os.environ.get('ZOS_FIREBASE_PROJECT', '').strip()
        bucket = os.environ.get('ZOS_FIREBASE_STORAGE_BUCKET', '').strip()
        if not project or not bucket:
            raise HTTPException(503, 'The vehicle catalog needs its Firebase connection configured.')
        if os.environ.get('FIRESTORE_EMULATOR_HOST'):
            if not project.startswith('demo-'):
                raise HTTPException(503, 'Vehicle emulators require a demo- project ID.')
            storage_host = os.environ.get('FIREBASE_STORAGE_EMULATOR_HOST', '').strip()
            if not storage_host:
                raise HTTPException(503, 'Both Firestore and Storage emulators must be configured.')
            os.environ['STORAGE_EMULATOR_HOST'] = 'http://' + storage_host.removeprefix('http://')
            from google.auth.credentials import AnonymousCredentials
            class EmulatorCredentials(credentials.Base):
                def get_credential(self):
                    return AnonymousCredentials()
            credential = EmulatorCredentials()
        else:
            credential = credentials.ApplicationDefault()
        try:
            app = firebase_admin.get_app('zos-vehicles')
        except ValueError:
            app = firebase_admin.initialize_app(credential, {'projectId': project, 'storageBucket': bucket},
                                                name='zos-vehicles')
        self.db, self.bucket = firestore.client(app), storage.bucket(app=app)
        self.models = self.db.collection('zos_vehicle_models')
        self.assets = self.db.collection('zos_vehicle_assets')
        self._lock = threading.RLock()
        self._snapshot = None
        self._expires = 0.0
        self._seed()

    def _seed(self):
        from google.cloud import firestore
        marker = self.db.collection('zos_vehicle_meta').document('initialized')
        default = self.models.document(DEFAULT_VEHICLE_ID)
        @firestore.transactional
        def seed(transaction):
            if marker.get(transaction=transaction).exists:
                return
            existing = default.get(transaction=transaction)
            if not existing.exists:
                transaction.create(default, {**copy.deepcopy(DEFAULT_VEHICLE), 'id': DEFAULT_VEHICLE_ID,
                                             'version': 1, 'created_at': stamp(), 'updated_at': stamp()})
            transaction.set(marker, {'initialized_at': stamp()})
        seed(self.db.transaction())

    def invalidate(self):
        with self._lock:
            self._snapshot = None
            self._expires = 0.0

    def list_models(self):
        with self._lock:
            if self._snapshot is None or time.monotonic() >= self._expires:
                self._snapshot = [doc.to_dict() for doc in self.models.stream(timeout=15)]
                self._expires = time.monotonic() + 10
            return copy.deepcopy(self._snapshot)

    def get_model(self, model_id):
        return next((model for model in self.list_models() if model['id'] == model_id), None)

    def create_model(self, model):
        self.models.document(model['id']).create(model, timeout=15)
        self.invalidate()
        return model

    def save_model(self, model_id, values, version):
        from google.cloud import firestore
        reference = self.models.document(model_id)
        @firestore.transactional
        def save(transaction):
            snapshot = reference.get(transaction=transaction)
            if not snapshot.exists:
                raise HTTPException(404, 'Vehicle model not found')
            previous = snapshot.to_dict()
            if previous['version'] != version:
                raise HTTPException(409, 'This vehicle changed. Reload it before saving again.')
            updated = {**previous, **values, 'id': model_id, 'version': version + 1, 'updated_at': stamp()}
            transaction.set(reference, updated)
            return updated
        updated = save(self.db.transaction())
        self.invalidate()
        return updated

    def delete_model(self, model_id, version):
        from google.cloud import firestore
        reference = self.models.document(model_id)
        @firestore.transactional
        def remove(transaction):
            snapshot = reference.get(transaction=transaction)
            if not snapshot.exists:
                raise HTTPException(404, 'Vehicle model not found')
            if snapshot.to_dict()['version'] != version:
                raise HTTPException(409, 'This vehicle changed. Reload it before deleting it.')
            transaction.delete(reference)
        remove(self.db.transaction())
        self.invalidate()

    def create_asset(self, metadata, files):
        uploaded = []
        try:
            for name, content, mime in files:
                blob = self.bucket.blob(f"zos/vehicle-assets/{metadata['id']}/{name}")
                blob.cache_control = 'public, max-age=31536000, immutable'
                blob.upload_from_string(content, content_type=mime, timeout=45)
                uploaded.append(blob)
            self.assets.document(metadata['id']).create(metadata, timeout=15)
        except Exception:
            for blob in uploaded:
                try:
                    blob.delete(timeout=10)
                except Exception:
                    pass
            raise

    def get_asset(self, asset_id):
        snapshot = self.assets.document(asset_id).get(timeout=15)
        return snapshot.to_dict() if snapshot.exists else None

    def delete_asset(self, asset_id):
        metadata = self.get_asset(asset_id)
        if metadata:
            for name in metadata['files']:
                self.bucket.blob(f'zos/vehicle-assets/{asset_id}/{name}').delete(timeout=15)
            self.assets.document(asset_id).delete(timeout=15)

    def read_asset(self, asset_id, name):
        return self.bucket.blob(f'zos/vehicle-assets/{asset_id}/{name}').open('rb')


@lru_cache(maxsize=1)
def _firebase_store():
    return FirebaseVehicleStore()


def vehicle_store():
    try:
        return _firebase_store()
    except HTTPException:
        raise
    except Exception as error:
        raise HTTPException(503, 'The vehicle catalog could not connect to Firebase. Try again.') from error


def driver_vehicle(driver):
    """Live catalog appearance, with the last selected snapshot for a brief cloud outage."""
    if not driver.vehicle_model_id:
        return None
    model = driver.vehicle_snapshot
    try:
        model = vehicle_store().get_model(driver.vehicle_model_id) or model
    except Exception:
        pass
    if not model:
        return None
    return {'model': model, 'color': driver.vehicle_color or '#F5F5F5',
            'color_name': driver.vehicle_color_name or '', 'plate': driver.plate}

# ZOS vehicle models and 3D icons

Open **Owner Dashboard → Vehicle Models & 3D Icons**. Managers need `vehicle_models` to view and `edit_vehicle_models` to change the catalog. Only owners/managers can write, even if another role is accidentally given the edit permission.

Save a vehicle before uploading assets. The editor has Details, Assets and Placement tabs, a rotatable/zoomable preview, preview colors/plate, and a tilted map preview. Model positions use meters, Y up and Z forward after orientation and length normalization. Set **Paint material names** to the body materials reported by the upload. A model can be deactivated without disrupting its current drivers. Models assigned to drivers cannot be deleted.

Drivers open **My vehicle** and select the manufacturer, model, year, trim, region, fuel and color, then enter their actual plate. Customer maps poll every three seconds, hide stale/off-duty vehicles, and interpolate position and heading. Only available taxis and the customer's own assigned taxi are shared; other customers' trips/contact details are not included. GPS runs in the foreground while the driver is on duty.

## Assets and rendering

- GLB/glTF 2.0, up to 30 MB and 32 files per upload, 300,000 triangles, 256 materials. Select a glTF together with all its `.bin` and bitmap texture files. External URLs and unsafe paths are rejected. Draco, Meshopt and KTX2 decoders are self-hosted.
- Map icons must be transparent PNG/WebP. Both formats are generated at up to 256 pixels. View/roof images are optimized to at most 2048 pixels. Optional per-color map icons take priority over the common icon.
- Front/rear plate text is rendered locally from each driver's plate. Actual plate textures are never uploaded as public assets.
- The renderer uses Three.js and MapLibre, caches assets, limits visible 3D vehicles to 20, and uses transparent icons for other vehicles. Devices without WebGL fall back to Flutter Map and PNG icons.
- The first record is **Toyota Camry 2023 LE Hybrid USA**. Passenger capacity 4 excludes the driver; luggage capacity 2 is an editable operating default. An exact, licensed Camry asset has not been supplied. Its preview is explicitly marked **generic**, and is not represented as an accurate Camry model.

Renderer source: `frontend/packages/zos/vehicle_web`. Build with:

```sh
npm ci --prefix frontend/packages/zos/vehicle_web
npm run build --prefix frontend/packages/zos/vehicle_web
```

Commit/deploy the generated `backend/airlink/vehicle_web` directory with the backend. The static renderer is served at `/api/zos/vehicle-renderer/`. It uses no administrative credentials or session tokens. OSM tiles retain attribution; production deployments can replace the raster source with their contracted tile service.

## Firebase configuration

This checkout originally used FastAPI/SQLAlchemy and did not contain Firebase configuration. Existing taxi/bus/authentication data remains in that database. New catalog documents and assets use Firebase Admin through the authenticated backend.

Set on the server:

```sh
export ZOS_FIREBASE_PROJECT='your-selected-project'
export ZOS_FIREBASE_STORAGE_BUCKET='your-existing-bucket-name'
export GOOGLE_APPLICATION_CREDENTIALS='/secure/path/service-account.json'
```

Use Application Default Credentials from the hosting environment instead of a JSON key when available. Grant the server access to Firestore and the selected bucket. Never place administrative credentials in Flutter, the renderer, or source control.

Collections are `zos_vehicle_models`, `zos_vehicle_assets`, and `zos_vehicle_meta`. Storage objects are under `zos/vehicle-assets/`. Catalog creation/version updates are Firestore transactions. Asset downloads are immutable generic vehicle assets proxied by the backend; management and driver profile APIs require existing ZOS sessions. Apply the additive SQL migration `d7f9b1c3e5a6` for driver selection/snapshot columns.

The files in `firebase-vehicles/` are **local emulator configuration**, with direct client access denied. Do not deploy these whole-project rules over an existing project's rules. In a shared production project, protect these namespaces within its existing rules; backend Admin access bypasses client rules.

### Local development without cloud credentials

```sh
firebase emulators:start --only firestore,storage --project demo-zos-vehicles \
  --config firebase-vehicles/firebase.json \
  --export-on-exit .local/zos-firebase-emulator

export ZOS_FIREBASE_PROJECT=demo-zos-vehicles
export ZOS_FIREBASE_STORAGE_BUCKET=demo-zos-vehicles.appspot.com
export FIRESTORE_EMULATOR_HOST=127.0.0.1:8188
export FIREBASE_STORAGE_EMULATOR_HOST=127.0.0.1:9198
.venv/bin/python tests/preview.py --no-automations
```

To restore a previous emulator export, add `--import .local/zos-firebase-emulator` to the emulator command. Never set emulator variables on a production server. The adapter requires a `demo-` project and both emulators together, to keep local development isolated.

## Platforms and checks

Web uses the existing `/zos`, `/zos/driver`, and `/zos/customer` routes. Dedicated native builds use `lib/zos_main.dart`:

```sh
cd frontend
flutter run -t lib/zos_main.dart --dart-define=ZOS_PART=driver \
  --dart-define=API_BASE=https://your-zos-server
```

`ZOS_PART` supports office/customer/driver/bus. Native sessions use platform secure storage. Location permission prompts describe foreground GPS use. Android debug builds permit local HTTP for emulator testing; release Android expects HTTPS. iOS permits local networking; use HTTPS for deployed servers. Physical-device signing and distribution remain deployment-specific.

Tests:

```sh
.venv/bin/python -m pytest tests/test_zos.py tests/test_zos_customer_routes.py tests/test_zos_vehicles.py -q
(cd frontend/packages/zos && flutter test)
npm test --prefix frontend/packages/zos/vehicle_web
cd frontend
flutter test integration_test/zos_vehicles_test.dart -d emulator-5554 \
  --dart-define=API_BASE=http://10.0.2.2:18080
flutter test integration_test/zos_vehicles_test.dart -d YOUR_IOS_SIMULATOR \
  --dart-define=API_BASE=http://127.0.0.1:18080
```

The native integration test opens the real 3D renderer/map in each platform WebView and submits a driver selection against an isolated mock API. It does not certify background GPS, physical-device graphics, or store distribution. Vehicle uploads and Firestore/Storage behavior are also exercised separately against local Firebase emulators.

## Verification in this checkout

- 71 Flutter package/entrypoint tests and a Web-specific iframe startup regression test passed, including phone-width layout and driver selection.
- Existing 46 ZOS backend tests and 13 vehicle API/asset tests passed.
- Firestore/Storage emulator round-trip test passed; a separate 10 MB resumable upload/download passed.
- Web release build and analyzer passed. Chromium rendered both the generic preview and an uploaded authored GLB, including the map layer, color and plate.
- Android API 37 emulator and iOS 26.5 simulator each passed the real WebView preview/map and driver-selection integration tests.
- The additive local database migration preserved existing staff, drivers, customers, buses, lines, orders and fares, verified against its backup.

The local preview uses isolated Firebase emulators. Connecting the production project still requires the selected Firebase project, bucket and server credentials. The exact licensed Camry asset is also pending.

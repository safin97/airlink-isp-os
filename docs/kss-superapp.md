# KSS Design 03 implementation

KSS now uses a configurable Flutter super-app shell on the existing FastAPI/SQLAlchemy backend. It retains the existing catalog, sections → apps → items hierarchy, customer/staff sessions, managers, AirLink promotions, Transport and flight/order services. No Firebase migration or replacement account database is introduced.

## Open and manage

- Customer home: `/KSS/customer`; staff workspace: `/KSS`.
- **Manage KSS** → `/KSS/manage` is independent of Transport. Owners see the new dashboard; managers retain only their assigned app/item management tools.
- **Applications & sectors** manages localized names, IDs, descriptions, parent sections, colors, uploaded icons/covers, order, active/hidden/featured status, maintenance, public/customer access and supported languages. Section and app rows support drag and drop. Existing app IDs remain stable. There is no fixed catalog-count limit.
- **Home layout** controls shortcuts, order, 3D artwork, popular services, actual usage ranking, default promotion visibility, default appearance, allowed languages and maintenance messaging.
- **Promotional banners** uses the existing asset uploads, schedules, active flags, slide timing and multilingual copy. Banners can target any registered app. AirLink offers remain separately managed.
- **Customers**, **Notifications**, **Wallet & payments**, **Analytics & reports** and **Audit log** use actual backend records. Disabling a customer revokes sessions and blocks future sign-in until reactivated.

Public catalog/config/banner requests refresh every 60 seconds. Published changes do not require a native release. Apps open lazily; root tab and opened-app state are retained. Withdrawn apps close, restricted apps require a customer session, and maintenance blocks new service orders. Existing order history and verification/refund operations remain available. Native code/plugin changes still require an app-store or managed distribution update.

## Customer functions

The Home, Apps, QR, Wallet and Account tabs include dynamic search/sections, recent usage, favorites, personalized shortcuts, notifications, profile photo/name editing, bookings/orders, password changes, customer support, sign-out, EN/Badini/Sorani/Arabic and RTL, and day/night/system appearance. Existing verified phone/email identity flows are preserved. App/sector/banner translations are owner-supplied; unspecified translations fall back to English. New shell text has all four languages; legacy service-specific translations remain their existing dictionaries.

The device caches the last successful public catalog and shell configuration and shows an offline notice with retry. Artwork uses Flutter's image cache and bounded decode sizes. The 3D launcher uses one raster atlas, not twelve real-time renderers. Skeleton loading respects reduced-motion preferences. App builders receive refreshed metadata without discarding their existing state.

## QR codes

The camera scanner uses [mobile_scanner](https://pub.dev/packages/mobile_scanner), with explicit permission, stopped capture when hidden, and manual entry fallback. Camera capture requires a secure web context; localhost is supported by browsers. Stable native camera support is Android/iOS/macOS; unsupported desktop platforms use manual entry.

Server-validated formats:

- `kss://app/<app-id>` or `kss://service/<app-id>`: available registered application, confirmed before opening.
- `kss://pay/<request-uuid>`: server-issued, one-use, 15-minute payment request; server amount/recipient, explicit confirmation.
- `kss://booking/<flight-order-uuid>` / `kss://ticket/<flight-order-uuid>`: current customer's flight booking; tickets require an issued reference.
- `kss://order/<order-uuid>` / `kss://taxi/<order-id>`: current customer's service/taxi record.

Arbitrary URLs, query/fragment payloads and other customers' bookings are rejected. The scanner does not turn an arbitrary URL into an authenticated request or execute data from a QR code.

## Wallet and payment boundaries

The wallet is **disabled by default**. An owner explicitly enables wallet, transfers, funding and permitted item-order applications in **Wallet & payments**. Funding requires the existing enabled **production FIB merchant gateway** under AirLink payment integrations. Merchant credentials stay encrypted on the server. The local environment reports a configured provider; this implementation did not enable live wallet transactions or send a real funding request.

Integer IQD ledger entries debit and credit two accounts in one database transaction. Unique request/order references, conditional account versions, receipt access checks, authoritative server order prices and one-use QR claims prevent duplicate payment and overspending. No customer or owner API sets an arbitrary balance. Service payment is available only for accepted, priced orders in explicitly enabled apps. Owners can refund actual posted service payments once, with a corresponding ledger credit and audit entry.

Wallet FIB top-ups have a server-owned three-minute payment deadline, persisted through the creation timestamp and capped by any earlier bank expiry. The customer dialog shows **Time left to pay**, polls saved status, and removes payment links/QR codes at zero. A separate background worker checks payments even when the browser is closed. At the deadline it calls FIB cancellation; only a confirmed cancellation or bank-confirmed unpaid terminal state becomes `cancelled`. An unavailable bank leaves confirmation pending for automatic retry. Payments confirmed within the window are credited exactly once; late or unverifiable payment timestamps remain `paid_review`. The bank request retains its supported expiry because [FIB documents a longer minimum duration](https://first-iraqi-bank.github.io/fib-nodejs-payment-sdk/guide/usage/payment.html); KSS enforces its shorter window through cancellation. Internet subscription checkout keeps its existing five-minute window.

Funding credits only after the existing FIB adapter verifies bank payment ID, amount and currency. Pending, unknown, failed, expired and review states are not success. A timed-out create is retained for investigation rather than automatically creating a second charge. Unknown creation results and review cases require reconciliation through the merchant's bank records. Normal pending payments can be checked from the wallet after returning from FIB. History and receipts remain available while new payments are disabled.

No real-money test was performed. Before enabling funding for customers, perform a controlled merchant acceptance test and verify operational reconciliation. This ledger does not add bank withdrawals or payouts to individual third-party merchants. Existing airline/manual ticketing, bus live-map and app item-order capabilities are reused; it does not invent airline inventory, hotel availability or bus ticket inventory APIs.

Provider documentation: [FIB web payments](https://fib.iq/integrations/web-payments/).

## Integrations and permissions

Owner-managed integration settings select registered server adapters: catalog item orders, Transport, flight orders, AirLink or the shared FIB wallet. Arbitrary new API providers need a server adapter, credentials and provider-specific validation. The dashboard does not accept secrets into public catalog metadata or act as an unrestricted proxy.

Embedded services require HTTPS and a public hostname. Web iframes are sandboxed without same-origin access or top-level navigation, and deny camera/microphone/location. Native webviews have no KSS JavaScript bridge and constrain navigation to the configured HTTPS origin. Websites that refuse embedding can be opened explicitly in the browser.

Global catalog/config/customer/wallet controls require the owner role. Existing assigned managers can maintain their own app details, artwork and items; they cannot grant themselves publishing, wallet or global configuration permissions. Sensitive catalog, settings, notification, customer-access, password and wallet operations write audit records. Concurrent settings saves return conflict errors instead of silently overwriting a newer version.

## Database and deployment

Additive Alembic migration: `database/versions/b6d8f0a2c4e6_kss_superapp.py`, following `a5c7e9f1b3d4`. It adds profiles/preferences, notifications, app usage, audit, wallet accounts/transactions/postings/funding and QR payment requests. It does not delete or rewrite existing accounts, catalog or order tables. Back up the production database and apply the normal Alembic upgrade process before deploying the new backend. Existing local preview uses `Base.metadata.create_all` on its preserved database.

Web builds use the existing `frontend/lib/main.dart` entry point. Native KSS uses `frontend/lib/zos_main.dart`, `ZOS_PART=customer` and the production HTTPS `API_BASE`. Only debug builds with the explicit `ALLOW_LOCAL_API=true` flag can use loopback/emulator HTTP endpoints; release builds still require the trusted HTTPS origin. Android needs camera permission, and iOS has the camera purpose string. Simulator builds must retain code signing/entitlements for secure Keychain access; do not run an unsigned simulator bundle and treat a Keychain exception as a successful startup.

Android and iOS builds are development previews, not signed store releases. Existing `ttlock_flutter` still uses CocoaPods; Xcode warns it has not adopted Swift Package Manager. No native macOS/Windows/Linux host was created, because those release targets are not present in this project.

## Verification and artifacts

Validation includes backend permissions, additive migration preservation, verified/uncertain payments, idempotency, QR replay/booking privacy, authoritative order prices, refunds, concurrent transfers, global maintenance and customer revocation; widget navigation/layout tests at 320/390/768/1280 pixels, RTL and 200% text; web browser and Android/iOS simulator checks. Detailed final counts and screenshot locations are recorded with the delivery.

New UI assets and their provenance: [kss-superapp-assets.md](kss-superapp-assets.md). Local test artifacts/logs stay under `.local/kss-superapp-*` and `/tmp/kss-superapp-*`. Source and database backups are referenced by `.local/kss-superapp-backup.txt`. No public gateway, tunnel or production release was replaced by this task.

### Final results — 31 December 2026

- **105 backend tests passed** across super-app, wallet, catalog, banners, orders, flights, Transport, landing/public routing. Provider calls use isolated test doubles and a separate test database.
- **99 frontend tests + 29 Transport package tests passed**. These cover retained tabs, scoped manager edits, direct-link sign-in, section/app/item navigation, wallet visibility, owner layouts, RTL and large text.
- Flutter analysis: **no issues found**. Web release, Android debug and signed iOS simulator builds succeeded.
- Chrome phone/desktop checks: 390/1280 pixels, all four shell languages, Arabic dark mode, actual public catalog, search, retained search state, account/wallet sign-in and QR page. Owner/manager browser tests used API fixtures to verify authorized UI and configuration publishing without changing live settings. QR payment confirmation/cancel sent no transfer.
- Android API 37 emulator: live catalog launch, system camera permission, active scanner preview, and returning Home to stop capture. iOS 26.5 simulator: signed build installed and loaded the live catalog successfully. Final screenshots are `.local/kss-superapp-android-home-final.png`, `.local/kss-superapp-ios-home-final.png`, `.local/kss-superapp-android-camera.png` and `.local/kss-superapp-home-*.png`.
- No physical-device, App Store/Play Store distribution, real-money bank acceptance, or native desktop release testing was performed. Camera optical recognition of a physical QR and iOS device permission behavior still need real-device acceptance testing.
- Local preview remains `http://127.0.0.1:18080/KSS/customer` with the same saved SQLite database and `--no-automations --live-sas4-users` flags. Wallet remains disabled. Development APK: `frontend/build/app/outputs/flutter-apk/app-debug.apk`; simulator bundle: `frontend/build/ios/iphonesimulator/Runner.app`.

Native testing exposed an unsigned-iOS Keychain startup failure and insufficient host disk space. The final signed simulator build resolves the Keychain issue. Only regenerable compiler/intermediate caches were removed to recover space; source, final builds, account data and backups were retained. The same Android AVD was restarted without wiping data, with a temporary 2 GB RAM launch override.

## QR cash withdrawals

KSS Wallet → **Withdraw cash** lets a signed-in customer choose a whole-IQD amount and show a five-minute, single-use `kss://withdraw/<id>` QR code. Amounts follow the existing wallet transaction limit and the 1,000 IQD minimum. Creation and scanning do not debit or reserve money. The server checks the available balance again at confirmation. Customers can reopen pending codes, cancel them, and see completed withdrawals and receipts in their history. Countdown, expiry and status use server timestamps; cancellation and expiry never debit funds.

Owners open **Manage KSS → Cash withdrawals**. To authorize a manager, the owner grants **Process cash withdrawals** in **Managers & permissions**; the manager then gets **Cash withdrawals** on their management page. Existing managers receive no new permission automatically. The owner can enable/disable withdrawals independently under **Wallet & payments → Allow cash withdrawals**. Customer, viewer and bus-driver sessions cannot redeem codes, including viewers accidentally assigned the permission.

Staff scan or paste the code, verify the customer name, phone ending and amount, then explicitly confirm. They hand over cash only after the server confirms a successful debit. Repeated/completed codes cannot debit again and display **Already completed. Do not pay again.** An uncertain response retains the same code for a safe status check/retry; staff must check the recorded receipt and actual cash handover before giving cash. This is an authorized KSS counter withdrawal, not a bank/ATM cash-out integration.

The request completion, customer debit, balancing credit to `__cash_withdrawals__`, receipt reference and staff audit record commit in one database transaction. Conditional request claims and account versions prevent cancel/complete races, duplicate payouts and overdrafts. Amounts and deadlines are server-owned. Disabled customers and revoked staff permissions are rechecked on every redemption. Ledger history remains intact; withdrawal entries cannot be refunded through the unrelated service-payment refund endpoint.

Additive migration: `a0c2e4f6b8d1_kss_wallet_withdrawals.py`, following `e9a1b3c5d7f0`. Existing wallet balances, transfers and FIB funding are preserved. Automated backend/widget checks use isolated accounts and mocked bank responses. No live cash withdrawal or bank payment is made for verification. Physical camera scanning and cash handover require operator/device acceptance.

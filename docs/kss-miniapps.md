# KSS independent mini-apps

This extends the existing Flutter/Python/SQL application. Design 03 remains the launcher, and “Explore sections” stays hidden on Home. The Apps screen retains the section → app → item structure.

## Navigation and identity

Every launched application has its own full-screen host, theme, header, Help Center, navigation destinations and nested Navigator. KSS global navigation is absent inside it. **Back to KSS Home** restores Home and its navigation. Open app subtrees retain forms, scroll positions and nested pages while switching. Completed and active orders/bookings are database records; leaving an app does not cancel them. Draft UI state is in memory, not guaranteed across process termination.

KSS customer identity, profile, notifications, wallet and QR services are reused. Logging out or switching KSS accounts clears retained private app state and baskets. Taxi uses the existing KSS customer session. Internet subscription access uses the existing phone-based AirLink verification flow. Multiple KSS accounts can independently connect to the same verified AirLink subscription; each KSS account retains one subscription link. Every account/recharge request rechecks provider access and the linked subscriber’s phone. Phone links remain until disconnected; legacy UCP links retain their expiration. Disconnecting Internet removes only the current KSS account’s link and leaves KSS signed in. Other linked accounts keep access to the shared subscription and its payment status.

## Connected functionality

| Application | Implemented behavior |
| --- | --- |
| Taxi | Existing road-routing/GPS/vehicle rendering; automatic location on dedicated Taxi entry; Standard/Comfort/Van; instant or scheduled requests; fresh-GPS, distance/category/availability-based matching; actual driver photo/vehicle/plate; road ETA when routing is available; customer/driver chat; call/WhatsApp using stored phone; expiring read-only trip sharing; existing ratings; history/receipts; explicit wallet confirmation for completed rides. |
| Bus | Existing route/live GPS map plus owner-published departures connected to actual buses, lines and stations; passenger names and numbered seats; atomic seat reservations; server fares; QR confirmations; history, cancellation and wallet refund; manager check-in/completion; assigned bus-driver QR camera/manual lookup, passenger/seat/payment review and explicit boarding confirmation. GPS-sharing links cannot read passenger tickets. Boarding defaults to 120 minutes before through 180 minutes after departure; the owner can change both windows. Cash receipts are staff-recorded facts, never bank confirmations or wallet credits. A recorded cash ticket cannot also be wallet-charged. |
| Market/Food | Existing section/store/app catalog and checkout; optional translated product names/descriptions, categories, finite stock, customization options, search, saved products, verified-purchase product and store/restaurant reviews with server-computed ratings; existing advertisements; actual assigned courier tracking and operator-provided ETA; QR menu links. |
| Delivery | Pickup/destination address and map/GPS selectors, package size/weight, standard/express, server-configured tariff and quote, private tracking number/QR, actual courier assignment/GPS, recorded recipient confirmation and cancellation/payment handling. |
| Pharmacy | Product catalog/stock; private prescription upload; owner-recorded licensing and designated pharmacist access; explicit medicine/maximum-quantity/expiry approval; single-use dispensing enforcement in the existing checkout API. |
| Internet | Existing official AirLink promotional landing page and configurable packages; separate Subscription destination tied to the verified shared KSS identity for SAS4 account/status/expiry/balance/history/PIN recharge; QR fills the PIN for explicit confirmation; shared support. |
| Hotels | Owner-managed providers and room types, city/category search, photos/facilities/map, published availability dates, guest/room/night capacity, atomic reservation checks, confirmations/QR/cancellation/history/wallet, completed-stay reviews. |
| Airport | Owner-entered sourced flight schedules/status, flight search, saved-flight status notifications, existing flight-request workflow, and scheduled Taxi transfers with vehicle categories. |
| Jobs | Owner/employer vacancy/provider records, category/search/saved jobs, private professional profile/CV, applications, authorized employer CV access and review/shortlist/hire/reject workflow with personal notifications. |
| Wallet | Existing server ledger, bank-verified funding adapter, transfers, QR/service payments, history/receipts and visibility controls. New service payments and cancellation refunds use the same balanced ledger and duplicate protection. |

Provider directories support stored map coordinates and user-requested nearest-distance sorting. Associated company/hotel profiles are available from inventory details. These directories and schedules contain operator-published records, never generated availability or invented companies.

Taxi starts at **950 IQD + 450 IQD/km when no owner fare has been saved**. Existing explicit owner fares remain authoritative. Comfort/Van percentages are settings (140%/170% defaults); actual categories come from registered vehicle data. Dispatch uses active, on-duty drivers with recent GPS within 20 km. Scheduled requests are not dispatched early. The existing Transport service boundary remains 60 km around Zakho. Automatic dispatch is a core application worker; preview bank/messaging/other automation switches remain unchanged.

Delivery currently uses an explicitly labelled **straight-line distance tariff**, rounded up per km/kg, plus configured fees/express surcharge. It does not present that distance as a road route or fabricate a travel ETA.

## Management and data

Owner Dashboard → **Mini-app management** opens per-app settings, providers/inventory, booking workflows and application activity totals. Transport has a Bus management entry. Assigned app managers receive matching controls; item-only managers cannot manage an entire service. Owner-only settings include publishing, app type/color, commissions, bus boarding windows, pharmacy licensing and authorized pharmacists. Existing catalog tools retain section/app/item creation, routes, artwork, manager assignment, sorting, promotions and notifications.

Colors can be configured with a hex value. Service inventory and app settings update through the existing API; customer screens refresh periodically. Inventory pages paginate; booking/activity history currently returns the latest 100 records. Analytics distinguish completed service value from actual bank/cash settlement; configuring commissions does not issue a payout.

Additional identity/boarding modules: `frontend/lib/kss_internet.dart`, `frontend/packages/zos/lib/src/bus_tickets.dart`, `backend/airlink/kss_internet.py`, `backend/airlink/kss_bus.py`. Internet links use additive migration `d8f0a2b4c6e8_kss_internet_identity.py` after `c7e9f1a3b5d7`. The public gateway preserves KSS authorization and same-origin request guards for these Internet endpoints without forwarding legacy ISP/staff cookies.

New modules: `frontend/lib/kss_mini_host.dart`, `kss_mini_apps.dart`, `kss_service_pages.dart`, `kss_service_admin.dart`, `kss_mini_words.dart`; `backend/airlink/kss_services.py`, `kss_taxi.py`. Existing catalog/order/wallet/Transport modules are extended without replacing their API routes.

Additive migration: `database/versions/c7e9f1a3b5d7_kss_miniapps.py`, after `b6d8f0a2c4e6`. Seven new tables store service inventory, bookings, private documents, service profiles, reviews, Taxi metadata/chat/share tokens and driver photos. No existing account/order/ledger tables are removed. CVs and prescriptions are encrypted using the existing application encryption service and served only through scoped authenticated endpoints, never public image URLs.

## Configuration and integration limits

- Publish actual inventory, provider addresses/photos, bus departures, hotel capacities and job vacancies before customers can book them. Empty states stay empty until records exist.
- Owner pharmacy license records are not verification against a government registry. A licensed operator must validate them and configure medicine restrictions/pharmacists. The app does not diagnose, prescribe or infer approval.
- No airline/airport live-feed credentials exist. Flight schedules are clearly labelled operator-entered. Status notifications follow saved flights when staff update a record; the user selected owner-managed schedules, so a live-feed provider is not required for this mode.
- Internet access requires the existing configured AirLink/SAS4 connection and separate verification from each KSS account. One AirLink subscription may be linked by several KSS customers. Subscription recharge uses FIB Bank. KSS Wallet is available separately in KSS, but is not a subscription payment option. The existing subscriber-level payment lock prevents simultaneous linked accounts from creating duplicate active checkouts. Migration `e9a1b3c5d7f0` removes subscriber uniqueness while preserving each customer’s primary key, encrypted proof and foreign keys; its downgrade refuses to discard shared links.
- Wallet/FIB payments remain disabled in the current preview. This work does not send a real payment or change customer balances. Activating an authorized merchant and validating real settlement requires separate operational testing.
- Existing AirLink Help Center and trip sharing are available. An official emergency dispatch/SOS integration and verified emergency-service contact are not configured.
- Bus-driver QR scanning requires a signed-in bus-driver staff account assigned to the actual bus. Camera access requires permission and a secure web context; manual QR-content entry is available. Boarding is reviewed and explicitly confirmed, never triggered by scanning alone.
- Service GPS uses actual device updates; continued background GPS after a phone suspends the app is not guaranteed. No live driver is displayed when no fresh GPS is available.
- New mini-app and customer Taxi/Bus strings include English, Badini, Sorani and Arabic with RTL. Owner content needs translations in each language. Some legacy staff/ISP strings retain their existing fallback behavior; native-speaker review of Kurdish terminology remains advisable.
- Multi-store discovery uses the existing apps/sections and provider directory. Baskets and checkout remain per app/store; a cross-store combined checkout is not implemented.

## Validation

Tests use isolated databases and intercepted browser fixtures. No real bookings, management edits, PIN recharges or financial transactions were submitted to the live preview.

- Backend regression: **133 passed**. After adding restaurant reviews, the service/order/boarding suites passed **22 cases**, including completed-purchase ownership, independent product/restaurant aggregates, replay rejection, explicit cash confirmation, prevention of a second wallet charge, authenticated review access and maintenance restrictions.
- Frontend checks: **25 passed**, then the final Internet, legacy portal, orders, restaurant reviews and mini-app navigation suites passed **16 cases**. Targeted Transport checks passed **11 cases**; the final bus review/boarding checks passed **2 cases**. The broader baseline suites passed 653 frontend and 99 Transport tests before this completion pass. Final Flutter analyzer: no issues.
- The additive Internet-link migration passed on a database copy with counts in all **115 existing tables** preserved. Deployment took another backup and verified unchanged customer/staff/driver/order/booking counts and the complete wallet account/transaction/posting contents.
- Release Web build passed. Chrome checks cover 390/1280-pixel layouts and all four languages, including Arabic dark mode, separate mini-app navigation and restored Home navigation. Final Internet linking/consent/disconnection and driver ticket review/cash boarding passed at both sizes. Test fixtures intercept all write requests.
- Final Android arm64 debug APK and signed iOS simulator builds passed. Android API 37 emulator passed Bus/Delivery/Wallet and Home-return checks; the iPhone 17 Pro / iOS 26.5 simulator installed, launched and displayed the live KSS Home screen. Artifact/public-URL verification is recorded in `.local/kss-completion-verification.json`. Native artifacts target the local preview for development; they are not production store distributions.
- Physical-device camera/GPS behavior, background tracking, real pharmacy dispensing, live merchant settlement and App Store distribution still need operational testing with the relevant devices and authorized providers.
- Existing build warnings: `ttlock_flutter` uses CocoaPods rather than Swift Package Manager; web font tree-shaking reports an unused Cupertino icon font; Android reports differing SDK XML schema versions. These did not block the verified builds.

Preview: `http://127.0.0.1:18080/KSS/customer`. The current temporary public URL is stored in `.local/public-zos/public-url.json`; quick-tunnel hostnames can expire. Public checks verified customer/manager pages and public configuration, and confirmed unauthenticated management is denied and unrelated AirLink admin APIs remain blocked. Use the existing production deployment process and a permanent HTTPS domain for a long-lived release.

Test artifacts: `.local/kss-mini-*.png`, browser scripts in `.local/kss-mini*-browser.cjs`, and logs under `/tmp/kss-mini-*.log`. Completion backup location: `.local/kss-miniapps-completion-backup.txt`; its SQLite snapshots are losslessly compressed as `.sqlite.gz`, with byte-for-byte verification and restore instructions in `RESTORE.txt`. The earlier source/database backup remains referenced by `.local/kss-miniapps-backup.txt`. The pre-change web build remains in `.local/kss-web-before-miniapps`.

## Completion pass — 31 December 2026

The confirmed Airport mode remains owner-managed schedules. Added verified KSS–ISP identity linking and assigned-driver QR boarding, with English/Badini/Sorani/Arabic labels and responsive manual-entry fallbacks. Internet and ticket workflows are connected to the actual existing backend APIs; automated tests use isolated fixtures.

Backend regression: **133 passed**, covering the new link/boarding cases plus existing portal, gateway, services, orders, wallet and shared-identity tests. Final focused frontend regression: **16 passed** after the earlier **25-case** run; targeted Transport regression: **11 passed**, with the final **2-case** boarding check also passing. The additive identity migration passed on a backup copy while preserving counts in all **115 existing tables**. Build/browser/native results are recorded in `.local/kss-completion-verification.json`.

### Removed subscription wallet checkout

The subscription page shows only FIB Bank recharge options. It does not expose wallet balances or wallet purchase actions. `POST /api/zos/kss/internet/wallet-recharge` rejects new purchases, including from older cached clients. A retry of an already-recorded wallet payment returns its existing status only, with the original payer and linked subscriber re-verified; it cannot debit or activate again. Existing wallet balances, receipts, reservations and pending/provider-review records remain intact. The separate KSS Wallet app continues to support its existing funding, transfers and other payments.

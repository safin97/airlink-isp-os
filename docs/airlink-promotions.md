# AirLink Company promotions

AirLink Company opens a public promotional page at `/KSS/customer/airlink-company`
(and `/KSS/airlink-company` in the owner launcher). It does not request account
credentials. The existing subscriber portal remains available through the
separate **Customer account** action at the bottom of the page.

Owners manage promotions from **Transport → Owner dashboard → Advertisement &
Offers**. This uses the existing KSS owner session and permission check. The
editor supports four language variants, package items, quantities, total IQD
price, product photography, optional start/end dates, preview, publication and
deletion. Local editor times are stored as timezone-aware UTC instants. An
optimistic version check prevents one browser from overwriting another's edits.

Enabled, verified offers within their scheduled window are public. Customer
pages refresh every 15 seconds while visible and on application resume. Drafts,
expired offers, verification notes and the updating owner's ID are not exposed
by the public offer list. Uploaded advertisement photography is public through
its individual asset URL; do not upload private documents as product images.

Images accept PNG, JPEG or WebP, up to 8 MB and 24 megapixels. The server decodes
and resizes them to at most 1600 × 1600 and stores optimized WebP in the existing
SQL backend. Product assets and offers are included in database backups. This
feature reuses the project's current KSS API and database, independently of the
Firebase vehicle-asset subsystem. No new external service is required.

Run the normal Alembic upgrade for production. The new revision is
`a6c8e0f2b4d6`, following `d7f9b1c3e5a6`. The loopback development server creates
missing tables without deleting existing data. The initial package is inserted
explicitly by `airlink.airlink_offer_seed.seed_default`; reads and server
restarts never recreate deleted offers or overwrite owner changes.

## Initial offer and sources

The project owner answered **“confirm”** on 28 December 2026 after being asked
to verify the 65,000 IQD package, included month and advertised service claims.
The seeded offer contains one LiteBeam M5, one Tenda F3 router, 20 meters of
Ethernet cable and one month of internet. No numeric subscription speed,
included installation fee, coverage guarantee or artificial expiry date is
asserted. Customers are asked to confirm availability and installation details
with AirLink when ordering.

Hardware identity and photographs were checked against manufacturer materials:

- [Ubiquiti LiteBeam M5 LBE-M5-23](https://store.ui.com/us/en/category/wireless-airmax-5ghz/products/lbe-m5-23).
  The transparent photo is the manufacturer's [product image](https://cdn.ecomm.ui.com/products/1f94b4f2-935d-402e-b4be-4b464f21fbbb/c7c8db54-3850-42b1-ad9e-57438c98a3af.png).
- [Tenda F3 official datasheet](https://static.tenda.com.cn/tdeweb/download/F3/F3%20v6%20Datasheet%20.pdf).
  The router photograph was extracted with its original transparency mask.
  The UI frames its transparent margins without changing the source photograph.

The official AirLink logo is reused from existing branding assets. Telephone
and WhatsApp destinations reuse the existing AirLink support numbers in
`client_support.dart`; the new page sends no messages automatically. Order Now
opens the existing WhatsApp contact with package details prepared for the user
to review and send. No advertisement reference attachment was available, so
the responsive composition follows the written design brief.

## Language and rendering

The promotional page and advertisement editor have English, Kurdish Badini,
Kurdish Sorani and Arabic copy. Kurdish and Arabic use RTL layouts; hardware
model identifiers remain unchanged. Sorani is new for these AirLink views;
other existing KSS/Transport pages retain their previous language coverage.
The mountain/city/tower illustration, network glow, cards and display platform
are native Flutter UI and vector painting. Reduced-motion preferences disable
the repeating glow animation. Product images have bounded decode sizes.

## Validation

Backend tests cover public visibility, owner authorization, version conflicts,
scheduling, publishing validation and decoded image uploads. Flutter tests cover
four language variants at 320, 390, 768 and 1280 logical pixels, public-only
initial requests, absence of login forms, existing contact links, automatic
price/withdrawal refresh, extra-offer details and owner edit/delete journeys.
The integration test reuses those journeys with the native Flutter engine.
Runtime and browser verification results are recorded in the task's local logs.

# AL Flight Ticket inside KSS

Customers search and request tickets inside the Flutter mini-app. No customer
button opens Google Flights or an external travel booking site. Purchases remain
an office process: the assigned manager confirms availability and sends the final
IQD quote; the customer pays through the existing FIB flow; the manager records
the booking reference only after payment is verified.

## Flight data and activation

The Google Flights source uses SerpApi's documented Google Flights API:
https://serpapi.com/google-flights-api. It is a third-party results service, not an
official public Google results API. The owner activates it under **Sections &
Apps → Flight tickets → Google Flights connection**, enters the key, selects a
daily request cap, enables search and saves. There is no key included in the
application, and no provider account or subscription was created by this change.
The connection was activated and live-tested on 2026-12-31 using the owner-provided
key, stored encrypted. New installations remain inactive until configured. An inactive connection or a
provider failure is displayed explicitly; neither is presented as zero flights.

The owner can alternatively select **Office schedules** using the existing
inventory editor and **Manage flight schedules** action. No schedules or fares
were fabricated or seeded.

A direct public-page read from the local server on 2026-12-31 returned a session
verification page, not flight results. No verification bypass or browser scraping
is deployed. The application uses the provider API only when enabled by the owner.

Google estimates are displayed in USD, with their retrieval time and source.
They are not converted to IQD or charged to the customer. Return options are
queried using the selected outbound itinerary, and the selected return estimate
is retained as the round-trip estimate rather than adding two estimates. The
manager confirms the total for all passengers, baggage and fare conditions.
Google times are labelled airport-local; office schedule times retain their
published UTC offsets. Stops, segments, aircraft and fare notes are shown when
returned by the provider. No live seat or booking guarantee is implied.

## Requests and permissions

`POST /api/zos/kss/flights/search` accepts existing trip fields plus `source`
(`google` or `office`). The API defaults to office for older clients; the updated
UI starts with Google. For Google return options it accepts the server-issued
`outbound_token`. Trip locations must use a three-letter airport code or a
suggestion containing one. Passenger identities and contact information are not
sent to the search provider.

Order creation accepts either the existing owner-schedule references or
`google_selection` with outbound and optional inbound offer tokens. Encrypted,
authenticated tokens use the existing application Fernet key and expire after
20 minutes. They bind the canonical flight snapshot to the app, complete search,
connection version and matching outbound selection. Changing the provider
configuration invalidates outstanding Google selections. Orders contain public
flight snapshots, source and indicative fare; provider and offer tokens are not
copied into customer/manager order responses.

Owners retain global connection, markup and fee controls. Managers assigned to a
flight app open **My apps → Flight orders** and can quote, refuse, record issuance
and update refund status using the existing guarded order transitions. Their
queue and order actions are scoped to assigned flight applications. Existing
customer-scoped history, cancellation and FIB verification remain unchanged.

## Storage and operations

Provider keys are encrypted in the existing settings table. API responses expose
only whether a key is saved. A blank key keeps it; removal is explicit. The server
has a persistent atomic daily provider-request cap (default 50), a bounded
five-minute local cache, concurrency limit and a 20-second upstream timeout.
Provider responses may also be cached by the provider. The daily cap counts
attempts conservatively and does not assert the provider's billing count.

The upstream URL is fixed, exceptions are sanitized, and request URLs containing
credentials are not logged by the adapter. Search results are read-only; the
adapter never purchases a ticket or accesses a provider payment endpoint.
All new storage uses existing JSON/settings fields; no schema migration is needed.

Tests use isolated databases and mocked provider/bank responses. They cover
connection confidentiality and permissions, search parameters, local times and
currency, caching/caps, expired or tampered selections, matching return flights,
manager scope and payment guards, plus the Flutter customer/owner/manager flows
and responsive layouts in English, Badini, Sorani and Arabic. Live SerpApi one-way and matching round-trip searches were verified on 2026-12-31
using the owner-provided key, including the public KSS endpoint. Three provider
requests were used; no bookings or payments were created. Physical Android/iOS
device tests remain pending.

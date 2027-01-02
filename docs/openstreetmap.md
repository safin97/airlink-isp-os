# KSS OpenStreetMap connection

All Transport maps use OpenStreetMap again: customer taxi, buses, drivers,
office live maps, route editing and the 3D vehicle map. Existing routes, fares,
vehicle overlays and GPS movement remain. Other KSS location maps and external
location links also use OpenStreetMap. Google Maps SDKs, map-key forms, map
sessions and map assets are removed. Google customer sign-in and flight search
are separate features and remain available.

## Public API

The frontend uses its current website origin, or the mobile app's configured
KSS server, for API requests. No localhost address is embedded in the build.
The existing public KSS gateway forwards these routes:

- `GET /api/zos/maps/config`: provider, HTTPS tile template, attribution and
  the relative address-search API route. No sign-in or API key is required.
- `GET /api/zos/maps/search?q=Zakho&lat=37.144&lng=42.682`: named places with
  `name`, `address`, `lat` and `lng`. Search requires an explicit submit.
- Existing authenticated customer quote/booking and bus road-routing APIs keep
  their authorization and OSRM routing. They are not anonymous routing APIs.

**Owner dashboard → Maps & location** shows copyable API links for the current
website. A forwarding URL serves the current local project while this computer,
backend, gateway and tunnel stay running. A temporary forwarding URL is not a
permanent deployment or an update to `kss.airlinkcom.online`.

## Providers and deployment

Standard tiles load directly from `https://tile.openstreetmap.org/{z}/{x}/{y}.png`.
The backend supplies configuration; it does not anonymously proxy OSM tiles.
Web pages and renderer HTML send their actual site origin through
`strict-origin-when-cross-origin`. Native Transport requests identify KSS.
Attribution is linked and visible. Normal HTTP tile caching is retained; there
are no offline downloads, region preloads or cache-busting tile URLs.

Address search uses the open-source Photon service and OSM data. The default
`https://photon.komoot.io/api/` is a shared demo suitable only for very occasional
searches, without an availability guarantee. Search is cached for 24 hours,
limited globally to one uncached request per 1.1 seconds, and capped at 1,000
uncached requests per UTC day. The cap is a ceiling, not a guaranteed service
allowance. No request is made for each keystroke. Failed searches leave manual
map selection available. Names and coordinates come from provider data; KSS
controls support English, Badini, Sorani and Arabic.

For a public service with regular traffic, configure a dedicated OSM-based tile
provider and a hosted/self-hosted Photon endpoint. Configure these on the backend
and restart it; Transport clients receive the new provider without rebuilding:

- `KSS_OSM_TILE_URL`: public HTTPS `{z}/{x}/{y}` template.
- `KSS_OSM_ATTRIBUTION`: required provider credit, including OSM contributors.
- `KSS_PHOTON_URL`: trusted Photon-compatible `/api/` endpoint.
- `KSS_MAP_SEARCH_DAILY_LIMIT`: maximum uncached requests per UTC day.
- `ZOS_ROAD_SERVICE`: the existing OSRM backend URL.

Only public browser-safe URLs belong in the tile configuration. Keep the
backend on the same HTTPS origin as the public app, or set the mobile server
address explicitly. A public domain must forward `/api/zos/` to the backend as
well as serving Flutter assets. Existing nginx templates and the KSS gateway
already do this.

Provider policies: [OpenStreetMap tiles](https://operations.osmfoundation.org/policies/tiles/)
and [Photon demo usage](https://github.com/komoot/photon#demo-server).

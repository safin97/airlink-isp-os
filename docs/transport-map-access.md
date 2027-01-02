# Transport map access

KSS uses [OpenStreetMap maps and the KSS search API](openstreetmap.md).

The former access-blocked tiles were associated with restrictive document
referrer policies. The HTML entry point, 3D renderer, public gateway pages and
nginx templates use `Referrer-Policy: strict-origin-when-cross-origin`. Web tile
requests identify their actual website origin. Native Transport requests identify
KSS with an application-specific User-Agent. All map views show OSM attribution.

Public tiles load directly from the standard HTTPS OSM endpoint with normal HTTP
caching. There is no anonymous tile relay, identity spoofing, region prefetching
or offline download. Search uses a separate cached KSS API endpoint.

If a provider still blocks access, inspect an actual outgoing tile request and
its referrer/User-Agent and attribution. Correct configuration does not guarantee
unlimited service: ask the provider to review a remaining block or configure an
authorized provider. Do not rotate identities or hosts to bypass a block.

See [OSM's policy](https://operations.osmfoundation.org/policies/tiles/) for the
requirements and [the KSS setup guide](openstreetmap.md) for public API routes.

# Opt-in public HTTP deployment example

These four nginx files record the working, operator-requested deployment on 9 December 2026. They are examples, not default installation settings. Application updates preserve the existing files under `/etc/nginx` and the existing environment under `/etc/airlink`.

| File | Live destination |
| --- | --- |
| `airlink.conf` | `/etc/nginx/sites-available/airlink` |
| `airlink-client-public.conf` | `/etc/nginx/conf.d/airlink-client-public.conf` |
| `airlink-public-dashboard-http.conf` | `/etc/nginx/conf.d/airlink-public-dashboard-http.conf` |
| `airlink-client-public-routes.conf` | `/etc/nginx/snippets/airlink-client-public-routes.conf` |

The example uses `client.airlinkcom.online` for the client portal and `185.206.82.100/airlink` for the public dashboard. The private appliance still serves the portal at `/` and dashboard at `/airlink`. The temporary dashboard redirect to `map.airlinkcom.online` was removed. The existing `/client` redirect to `airlinkcom.online/client` remains an operator setting; that separate website path was not configured by this deployment.

Public TCP port 80 in this installation is forwarded to the appliance's TLS listener. HTTP error 497 is handled through dedicated loopback adapters on ports 8089 and 8090. The client hostname only exposes customer APIs and static assets; the public-IP adapter exposes the requested dashboard and its staff APIs. Authentication, authorization, and same-origin checks remain enforced. Proxy client addresses are trusted only from loopback. HTTPS listeners remain available.

For another installation, replace the hostnames/IPs, review its NAT mapping and existing nginx configuration, and check that the loopback ports are unused. A normal port-80-to-port-80 mapping does not need the TLS-port adapter. Do not overwrite a customized nginx installation with these examples without merging its existing routes and certificates.

HTTP must also be explicitly enabled in the application: `AIRLINK_CLIENT_HTTP_ENABLED=true` and, for staff dashboard access, `AIRLINK_DASHBOARD_HTTP_ENABLED=true`. Use `deployment/enable_client_http.py --dashboard` on a stock configuration before adding custom routes. Keep `AIRLINK_SECURE_COOKIES=true`; the application uses separate HTTP session cookies. Plain HTTP transports credentials and sessions without encryption.

The optional phone-only customer configuration uses `AIRLINK_CLIENT_PHONE_ONLY=true` and an operator-selected `AIRLINK_CLIENT_PHONE_PASSWORD`; see `docs/CLIENT-PORTAL.md`. Existing values are preserved during updates. Environment files, customer records, login credentials, TLS private keys and signing keys are not included in these examples or release assets.

Before applying changes, back up the affected nginx files and environment privately. Run `nginx -t` before reloading nginx. Verify the landing page, JavaScript assets, login options, and authenticated API denial without a session. Restore the backed-up files and reload nginx if verification fails. Changing a domain's DNS alone does not configure its web routes.

From 0.1.61-dev, an update adds the KSS pages (`/KSS`, `/KSS/office`, `/KSS/customer`, `/KSS/driver`, `/KSS/bus` and the other KSS addresses, plus the old `/ZOS` ones) as exact locations to every loaded nginx server block that serves `location = /airlink` from `index.html`, such as the public-IP HTTP adapter. It uses the files `nginx -T` reports, keeps a backup in `/var/lib/airlink/nginx-backups/`, runs `nginx -t`, and puts the files back if the test fails. See `deployment/kss_http_routes.py`.

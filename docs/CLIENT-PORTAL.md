# Client recharge portal

Open `/` on the AirLink website for the client portal. The staff dashboard is at `/airlink`; old `/client` links redirect to `/`. The standalone page contains customer sign-in, current service details, recharge by card PIN, and FIB Bank checkout. It has no staff navigation or manager-balance option. The local URL is http://127.0.0.1:18080/.

After sign-in, customers see their username, first name, last name, phone number, service profile, recharge cost and expiry from AirLink. Missing values display as `—`. The initial cost is the customer service price; selecting FIB shows the selected AirLink card value in IQD, and an existing payment shows its recorded amount.

The owner enables the portal in **My account → Client portal**, using their saved AirLink connection and FIB merchant settings. Saving settings revokes existing customer sessions. Migration `b08de7149f25` adds separate settings and session tables; the local preview creates them automatically.

## Sign-in

On an ISP connection, AirLink can identify a customer by the source IP that reaches the server. Configure the actual subscriber ranges in **My account → Client portal → Automatic login IP ranges**. Enter a network in CIDR format, press **Add IP range**, and repeat for additional pools (up to 32). Remove a range using its remove button, then press **Save client portal** to apply the list. Existing saved ranges are preserved when adding another range. An empty list disables network auto-login. For example, `172.16.0.0/12` covers the private 172.16–172.31 space; `172.0.0.0/8` is accepted but includes public addresses and should only be used if it matches the actual subscriber allocation. Automatic login requires exactly one matching AirLink online session, whose accounting update is at most two minutes old, and an enabled AirLink customer. Ambiguous or stale sessions fall back to password login. Network sessions expire after 30 minutes and are checked against the IP and current accounting session on every request. Configure RADIUS interim accounting accordingly.

Before a new automatic sign-in, the page calls `/api/client/connection-check` to show the source IP observed by AirLink and whether it is eligible for a AirLink lookup. This read-only endpoint does not look up customers, return usernames/passwords, or issue a session. A public internet IP is shown only when available; it is not a substitute for the PPPoE source address. The temporary customer-only Cloudflare preview can show the Cloudflare-reported internet IP for diagnostics, but never forwards that header for authentication. The following `/auto-login` request still verifies one fresh, enabled AirLink subscriber before opening the account. **Check IP and sign in automatically** repeats the connection check and login attempt after changing networks. Failed diagnostics and older servers still allow the existing automatic/manual login paths, while an existing valid session opens without another identification attempt.

When automatic login cannot verify the connection, the sign-in page explains the reason and shows the source IP observed by AirLink when available. It distinguishes an IP outside the saved ranges, missing or ambiguous sessions, stale accounting and clock mismatches. Temporary automatic-login failures still allow the manual sign-in form to load. No customer identity, PIN or upstream error details are included in these diagnostics.

Automatic login uses RADIUS accounting and is independent of the subscriber router brand, including MikroTik and Ubiquiti. Browsers cannot extract stored PPPoE passwords from arbitrary routers. AirLink does not read or reveal device passwords.

From public internet/mobile connections, customers sign in through the AirLink native customer portal API using their saved phone number and existing password. **Use username instead** preserves the original username/password flow. Iraqi `07...`, `+9647...`, `009647...` and Arabic-digit input are normalized. Phone lookup searches the saved owner’s AirLink customer scope, requires one exact normalized phone match across complete bounded search results, and then authenticates that account with AirLink. Missing, duplicate, incomplete or changed phone records cannot create a session. CAPTCHA, login throttling, native UCP permissions and customer/staff separation remain enforced; phone and username aliases share the resolved account’s throttle. By default no shared password is enabled, and PPPoE passwords are unchanged. AirLink normally uses the subscriber PPPoE credentials; if a separate customer-portal password is enabled in AirLink, that password applies. CAPTCHA is relayed when required. A separate HttpOnly cookie remembers manual sign-in for up to seven days, subject to native AirLink token validity. No PPPoE password is saved; the native session token is encrypted. Manual sessions respect AirLink's `prm_ucp_activate` permission. Enabling IP auto-login authorizes card self-service for identified, enabled subscribers in those ranges.

## Optional shared phone-login password

An operator can explicitly set `AIRLINK_CLIENT_PHONE_PASSWORD` on the AirLink server to allow phone-number login using one shared portal password. This does **not** modify AirLink/PPPoE passwords. Username login continues to use native AirLink credentials. The setting defaults to disabled and is never returned by the API; login options expose only whether the mode is enabled. The local live preview can load the value from the ignored, private `.local/client-portal-phone-password` file. When the configured code is exactly `123`, the client form shows only the phone-number input and Sign in button; it submits the fixed code internally. Password, username-switch and connection-diagnostic controls are hidden in this mode. Native username authentication remains unchanged. Other configured codes are not disclosed or prefilled.

This mode grants access to anyone who knows a saved phone number and the shared password; it does not verify ownership of that phone or knowledge of the subscriber’s AirLink password. It includes customer account and recharge access, subject to the existing account, card and payment checks. It bypasses native UCP password/CAPTCHA and UCP activation-permission checks for phone login because the operator grants that access directly. Native username login retains those checks. Phone lookup still requires one exact, complete, unique match, enabled customer status, rate limits and a single-use sign-in challenge. Staff routes remain separate.

Shared-mode sessions store an encrypted local proof rather than a AirLink token. The account identity and phone are checked on every request. Changing or removing the server setting invalidates these sessions, as do customer disablement, phone changes, logout, expiry and portal-settings changes. No schema change or upstream password reset is required.

For the fixed-code, phone-only form, set `AIRLINK_CLIENT_PHONE_PASSWORD=123` and
`AIRLINK_CLIENT_PHONE_ONLY=true` in the appliance environment. The form submits
`123` automatically; customers enter only their phone number. Phone-only mode
rejects new username logins and IP-based automatic sign-ins. Existing valid
sessions remain usable. Staff authentication and AirLink/PPPoE passwords are unchanged.
The local live preview reads the same code from `.local/client-portal-phone-password`
and the `true` flag from `.local/client-portal-phone-only`; both are ignored private
operator configuration, not published application defaults.

## Network setup

### Optional HTTP client access

The default deployment redirects HTTP to HTTPS. An operator who explicitly wants unencrypted customer access can enable `http://SERVER/` while keeping staff APIs on HTTPS. Browsers will still label HTTP as **Not Secure**. Customer credentials, session cookies and account/recharge requests are unencrypted on this connection. This does not fix a PPPoE source-IP mismatch or change the automatic-login checks.

Deploy the updated backend and deployment files to the live Linux appliance first, then run on that appliance (not the MikroTik or Mac):

```sh
sudo python3 /opt/airlink/deployment/enable_client_http.py
```

The helper backs up the existing Nginx configuration and environment under `/var/backups/airlink-client-http`, replaces only the standard port-80 redirect block, sets `AIRLINK_CLIENT_HTTP_ENABLED=true`, validates Nginx, restarts the API and reloads Nginx. It refuses an unrecognized custom HTTP configuration and restores the original files on a command failure. HTTP serves the portal and static assets, proxies only `/api/client/`, and denies other `/api/` routes. The HTTPS server block and staff cookie setting are preserved. Ensure TCP port 80 reaches this appliance through the existing network/firewall.

HTTP sessions use a separate HttpOnly, SameSite=Strict cookie scoped to `/api/client`, so an existing Secure HTTPS cookie cannot prevent HTTP sign-in. HTTPS client sessions retain their Secure cookie in production. Do not set `AIRLINK_SECURE_COOKIES=false` for this feature; it also affects staff sessions. The build must use the normal same-origin API base (`API_BASE` empty).

Verify `http://SERVER/`, sign-in and account loading from a browser. Confirm an HTTP request to `/api/auth/login` returns 403 and the staff HTTPS dashboard still works. Existing cached redirects or a browser's HTTPS-only mode may require entering the complete HTTP URL in a fresh browser session. Revert with:

```sh
sudo python3 /opt/airlink/deployment/enable_client_http.py --disable
```

Disabling restores HTTPS redirects and stops accepting the HTTP session cookie. This helper is not automatically applied by application updates.

To explicitly enable both the staff dashboard at `http://SERVER/airlink` and the client
portal at `http://SERVER/`, deploy the updated backend and run:

```sh
sudo python3 /opt/airlink/deployment/enable_client_http.py --dashboard
```

This also proxies staff APIs and live WebSocket updates over HTTP and sets
`AIRLINK_DASHBOARD_HTTP_ENABLED=true`. Staff credentials and sessions are then
unencrypted on HTTP. HTTPS remains available with Secure cookies; HTTP staff
refresh sessions use the separate `airlink_refresh_http` cookie. Authentication,
permissions, HttpOnly and SameSite protections remain enforced. `--disable`
restores HTTPS redirects for both pages. Running without `--dashboard` selects
the client-only HTTP mode again.

The local Mac preview listens only on loopback; it is not publicly hosted. For customers to reach the page, run AirLink on a reachable server using the existing HTTPS Nginx deployment and route both ISP and public traffic to that server.

For auto-login, preserve each subscriber's actual PPPoE address all the way to the trusted web proxy. Shared NAT addresses cannot identify an individual account. Do not include NAT egress or proxy addresses in the subscriber ranges. Enable subscriber source-address validation on the ISP network.

The provided Nginx overwrites `X-Forwarded-For` with the connected peer, and Uvicorn trusts only the loopback Nginx proxy. The direct local preview disables proxy-header trust. An additional reverse proxy needs explicit trusted-source handling before auto-login will work; never trust arbitrary client-supplied IP headers.

## Recharge and payment

Customer APIs bind all operations to the authenticated subscriber; callers cannot select a different user, payment provider, or funding method. Staff and customer sessions are separate. PIN redemption uses the existing guarded AirLink recharge operation.

Every click on **FIB Bank** on Home refreshes the AirLink unused-PIN check. The page shows checking, available, or no-unused-PIN status, clears the previous quote before checking, and disables checkout when no eligible unused PIN is found or AirLink is unavailable. FIB checkout rechecks the selected AirLink Radius refill card for the customer's profile and charges its value in IQD. The PIN remains private and is submitted to AirLink only after a verified production payment. Existing reservation, five-minute payment expiry, idempotency and owner-review safeguards apply. An unavailable card or unconfigured merchant prevents checkout. The payment worker continues after the customer closes the page.

Automated tests mock native customer authentication and FIB. A real subscriber sign-in, ISP routing/accounting match and production payment still need end-to-end validation on the deployed network.

When the five-minute payment window ends, **Recharge again** checks the customer's existing FIB order directly, even if the background worker has not yet resolved it. At expiry, the background worker and open portal automatically request cancellation first. A successful FIB cancellation response (HTTP 204) immediately releases the PIN reservation without waiting for another status response. If cancellation fails or times out, AirLink checks payment status and retries unresolved cancellation later. Confirmed expired/declined payments and failed creation attempts can release their own reservation; the PIN inventory itself is not deleted. A later payment's reservation cannot be removed by retrying an older order. The page then refreshes account details, obtains a new transaction reference and checks unused PIN stock before the customer creates the next payment. The previous payment remains in history.

An unconfirmed cancellation with pending/uncertain payment status, payments requiring review and received funds do not release the PIN. If payment completed during the retry, AirLink shows that result instead of starting another charge. The background worker and customer retry reload the order under a database row lock before reconciliation. Refreshing account details also updates the current payment view from its latest saved status.

## Customer navigation

The signed-in portal has three tabs: **Home**, **Packages**, and **Support**. The Profile tab is removed; the sign-out icon is at the top right, including in landscape and right-to-left layouts. Usage and its connection/speed-test page have been removed from customer navigation. Opening the dashboard or moving between its tabs does not start connection monitoring. Home contains only **Your subscription** and **Recharge your service**, with first name, last name and phone in the subscription details. Switching tabs preserves the recharge form and pending payment.

## Mobile layout

The customer dashboard uses a compact header, larger touch controls, rounded subscription/recharge cards and a bottom navigation bar inside the device safe area. Subscription details include first name, last name, phone and username, with two columns when space and text size allow. Home keeps only subscription and recharge content. Wider landscape layouts place those cards side by side. The header contracts and bottom navigation hides while the keyboard is open, preserving the PIN draft.

Layout checks cover a 440 × 956 logical-pixel large-iPhone viewport, 956 × 440 landscape, smaller phones, enlarged text, light/dark appearance and right-to-left text, including simulated display cutout and home-indicator insets. These are Flutter layout checks, not a claim of physical iPhone or Safari certification. The web viewport adapts to device width and permits browser zoom.

## Home and packages

After login, the Home content is limited to **Your subscription** and **Recharge your service**. Subscription status and expiry remain inside the subscription card. The header and bottom navigation remain available. The **Packages** tab contains Our Cards, which syncs AirLink Basic, Plus, Pro, Ultra and Max from the saved AirLink profile list. Each plan appears as a branded business card with the AirLink logo and the owner-specified catalog price: Basic 20,000, Plus 25,000, Pro 32,000, Ultra 40,000, and Max 50,000 IQD. Profiles not present in AirLink are not invented. Refresh cards re-reads AirLink names and stock while preserving these catalog prices. The catalog never retrieves PINs or creates payments. Each card has Pay, which selects that package and checks recharge availability. A different package is applied only after verified FIB payment, as described below. Stock labels reflect series counts, with local reservations and actual PIN eligibility rechecked at checkout. AirLink sometimes returns a blank used-card count for new series; this means the individual PIN must be checked, not that the series is sold out. PIN usage fields still determine whether a card can be purchased. FIB continues to charge the actual refill-card value, which can differ from the catalog price; the explicit checkout amount and payment step remain unchanged.

Home has no SpeedTest, Recharge or Our Cards shortcut row. The Usage tab is removed.

## Package payments

Every card in **Packages** has **Pay**. Selecting a card opens FIB checkout for that package, checks fresh unused AirLink PIN stock, and shows the actual card value before payment. The existing service profile remains unchanged until a production FIB payment is verified. AirLink then changes the customer’s AirLink profile and redeems the reserved PIN once. Sandbox payments do not change service.

Only the five AirLink catalog plans are eligible. AirLink must permit changing that customer’s profile, including active-user profile changes when applicable. Unavailable stock or permissions block checkout. An existing unresolved payment must finish before buying another package. Uncertain profile changes or activation failures remain held for provider review; they are never automatically replayed.

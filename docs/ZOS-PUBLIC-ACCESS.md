# KSS public forwarding

KSS can be reached over HTTPS through a Cloudflare Quick Tunnel. The tunnel points to a dedicated gateway on `127.0.0.1:18082`, which forwards KSS APIs and an allowlist of customer AirLink APIs to the existing server on `127.0.0.1:18080` and serves the Flutter web build.

The public root opens `/KSS/customer`. Owners use `/KSS`, and drivers use `/KSS/driver`. Existing KSS accounts and permissions apply. AirLink dashboard, ISP APIs, API documentation, and first-owner creation are unavailable through the gateway. Staff cookies and caller-supplied forwarding headers are not passed upstream. The gateway forwards Cloudflare's connecting-IP header as X-Forwarded-For; the local preview intentionally does not trust forwarded addresses. Automatic subscriber-IP login is unavailable through this gateway.

AirLink Company opens at `/KSS/customer/airlink-company` (or `/KSS/airlink-company` from the owner launcher). Customers can browse published package prices before signing in, then see their own subscription and balance and recharge with FIB Bank only (no PIN entry in this app): Continue to FIB Bank renews the current package, or they slide another package card to choose it and then press Continue to FIB Bank. The old `/ZOS` addresses forward to `/KSS`. Missing balances show as unavailable. Native clients store their customer cookie separately from staff refresh tokens in secure storage.

Only the customer endpoints explicitly listed in `scripts/zos_public.py` are forwarded. Staff settings, automatic-IP login and unlisted methods remain blocked. Customer writes require `X-AirLink-Request: 1` and same-origin browser requests. Only customer session cookies pass through; outgoing cookies are scoped to `/api/client`, Secure, HttpOnly and SameSite=Strict. The proxy never merges its shared HTTP cookie jar into visitor requests. The existing portal configuration, subscriber authentication, payment permission and transaction checks still apply. The local preview keeps its existing `--no-automations` setting. Customer FIB checkout is disabled server-side when local payment processing is off; start the local server with `--fib-payments` to take real FIB payments with the FIB account saved in Payments. The AirLink app at `/client` still offers PIN recharge. Production FIB completion requires its normal payment worker setup.

The current address and process IDs are stored locally in `.local/public-zos/public-url.json` and `.local/public-zos/processes.json`. Logs stay in that ignored directory; gateway access logging is disabled. The gateway does not alter the database or create accounts.

Start the existing local server first, then run these commands in separate terminals from the project directory:

```sh
.venv/bin/python scripts/zos_public.py
```

```sh
.tools/cloudflared tunnel --url http://127.0.0.1:18082 --no-autoupdate --metrics 127.0.0.1:20247
```

Cloudflared prints the HTTPS address. A restarted Quick Tunnel receives a new hostname. The Mac must stay awake and connected, and the server, gateway, and tunnel must remain running. This is temporary forwarding; a permanent hostname requires a named tunnel and a domain. See [Cloudflare Quick Tunnels](https://developers.cloudflare.com/tunnel/get-started/quick-tunnels/).

To stop the detached forwarding processes started for this setup, verify their current commands before signaling them:

```sh
.venv/bin/python - <<'PY'
import json
import os
import signal
import subprocess
from pathlib import Path

state = json.loads(Path('.local/public-zos/processes.json').read_text())
for key, expected in [('tunnel_pid', 'cloudflared tunnel'), ('origin_pid', 'scripts/zos_public.py')]:
    pid = state.get(key)
    if not pid:
        continue
    result = subprocess.run(['ps', '-p', str(pid), '-o', 'command='], capture_output=True, text=True)
    if expected in result.stdout:
        os.kill(pid, signal.SIGTERM)
PY
```

This leaves the original local application running. Gateway verification:

```sh
.venv/bin/pytest -q tests/test_zos_public.py
```

<p align="center"><img src="os/branding/airlink-header.svg" alt="AirLink — Telecommunication company" width="420"></p>

# AirLink ISP OS

A Debian 13 based x86_64 monitoring appliance with a local Qt installer, FastAPI/PostgreSQL backend, independent monitoring and alert workers, and a Flutter web dashboard.

**Development release, not a certified production appliance.** See [PROGRESS.md](PROGRESS.md) for verified behavior and remaining requirements. Never use the erase installer on a disk containing data you need. No default owner password exists.

Download development releases from [GitHub Releases](https://github.com/safin97/airlink-isp-os/releases). Signed application updates are installed through the owner-only Update Center.

## Build

Prerequisites: Docker with Linux amd64 support, Flutter 3.47 or compatible Dart >=3.8, QEMU with OVMF, at least 40 GB free build space (80 GB recommended), and internet access while building. Installation from the resulting image is offline; monitoring does not require internet. Online map tiles and software downloads do.

```sh
cd frontend
flutter pub get
flutter analyze
flutter test
flutter build web --release --no-web-resources-cdn
cd ..
bash os/build/build.sh
```

The image output is `dist/AirLink-ISP-OS-amd64.iso` with `dist/SHA256SUMS` and a Debian package inventory. The base image digest and Python/Flutter dependency locks are checked in. The recipe is repeatable, but exact Debian repository snapshots and bit-for-bit ISO equivalence are not yet validated. Retain the package inventory and source archive for every release. Do not describe the recipe as a bit-reproducible build.

## Local preview login

For real AirLink data and background monitoring from your VS Code terminal, run `./scripts/live.sh` and open `http://127.0.0.1:18080`. To review the dashboard with sample AirLink data, use `./scripts/preview.sh`. See [local run instructions](docs/LOCAL-PREVIEW.md) for saved data, startup and limitations.

Owners can use **Settings → Backups** to [download encrypted backups or restore a file from their PC](docs/DOWNLOAD-BACKUPS.md), and set up [weekly MEGA cloud backups and restore them](docs/MEGA-BACKUPS.md), without a domain. Google Drive backup integration has been removed.

On installed Linux appliances, **Diagnostics → System terminal** opens an [owner-only browser root shell](docs/SYSTEM-TERMINAL.md) after password verification.

**Settings → AirLink services** lets owners [restart monitoring, the API/dashboard and alerts](docs/SERVICE-RESTARTS.md) individually or together, with confirmation and verified restart results.

**Settings → SSH remote access** configures [PuTTY / SSH access on port 2742](docs/SSH.md) with the owner's AirLink login password, a dedicated SSH username and allowed client IP addresses.

## Test

```sh
python3 -m venv .venv
.venv/bin/pip install -r backend/requirements.lock pytest 'fakeredis[lua]'
.venv/bin/pytest -q
```

The Python suite uses disposable SQLite by default; `tests/linux-integration.sh` runs the suite against PostgreSQL inside a disposable Linux container. The suite ignores an inherited application `DATABASE_URL`; only `AIRLINK_TEST_DATABASE_URL` explicitly opts into another disposable test database. Never point that variable at a production database: fixtures drop and recreate application tables.

See [installation](docs/INSTALLATION.md), [local PC settings](docs/LOCAL-PANEL.md), [architecture and security](docs/ARCHITECTURE.md), [updates](docs/UPDATES.md), [recovery](docs/RECOVERY.md), and [monitoring support](docs/MONITORING.md).

[Deye Solar](docs/DEYE-CLOUD.md) connects to Deye Cloud to display solar, battery, load and grid readings. It requires internet access, a Deye Cloud account and Deye developer application credentials.

[Twilio WhatsApp](docs/TWILIO-WHATSAPP.md) sends customer recharge receipts and expiry reminders. Configure it in **My account → Twilio WhatsApp messaging**, then enable each customer in **Customer WhatsApp**. It replaces the direct Meta WhatsApp integration.

The GPU-capable ISO includes automatic NVIDIA RTX detection and a prebuilt driver. See [GPU support](docs/GPU.md) for hardware scope, status reporting and the distinction between graphics acceleration and monitoring capacity.

To host signed application updates on your own public GitHub repository, see [GitHub Releases setup](docs/GITHUB-UPDATES.md).

## Repository

- `os/`: guarded installer, branding/boot configuration, NetworkManager checkpoints, local console, update verifier and image build.
- `frontend/`: Flutter dashboard, inventory forms, map, charts and administration.
- `backend/airlink/`: authenticated API, explicit RBAC, database models and encryption.
- `monitoring/`: autonomous SNMPv3/ICMP collection and alert evaluation.
- `database/`: versioned Alembic schema and role initialization.
- `deployment/`: systemd, Nginx, nftables and offline provisioning.
- `tests/`: application, security and destructive-operation guard tests plus isolated QEMU harness.

No live metrics are seeded. Device status is Online only with a recent online reading; new, disabled and stale devices display Offline. The 24-hour availability percentage represents observed ICMP samples, not a claim about unsampled time.

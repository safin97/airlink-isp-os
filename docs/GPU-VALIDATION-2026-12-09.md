# GPU analytics implementation and live validation — 9 December 2026

Deployed to `10.108.100.201` on its existing GTX 1660 Ti Max-Q (6 GiB,
compute capability 7.5), NVIDIA 550.163.01, Debian 13 and PostgreSQL 17.
No graphics driver replacement, reboot, database-record rewrite, account change
or network-configuration change was performed. Application backup:
`/var/backups/airlink-gpu/20261209T152306Z/`.

## Measured results

| Measurement | CPU / before | CUDA / after |
|---|---:|---:|
| Actual 24h history: 327,419 samples, 389 devices | 72.43 ms | 2.31 ms |
| Synthetic 1,000,000 samples, 1,000 devices, final async implementation | 221.11 ms | 8.30 ms |
| Server-side dashboard summary | about 3,175 ms | 24.08 ms median |
| Authenticated dashboard HTTP, five loopback requests | not measured previously | 27.78 ms median |

The native kernel matched CPU aggregates; live availability matched an exact
PostgreSQL calculation using identical timestamp boundaries. Synthetic resident
analytics improved 26.6×; the real dataset improved about 31×. The synthetic
initial upload took 24.9 ms. These kernel/analytics gains exclude database I/O.
Dashboard improvement combines shared cached analytics, compact cache reads and
the removal of repeated SQL history scans; it is not solely CUDA execution speed.

Initial production history ingestion took about 32 seconds. A subsequent full
incremental refresh took 344 ms; running-service refreshes were about 260–280 ms.
The dashboard continues to work through SQL during a cold start. Normal refresh
interval is 15 seconds, with a 90-second freshness ceiling.

The data occupied approximately 17.5 MiB of resident GPU arrays. Total NVIDIA
memory observed after deployment was about 147 MiB, including graphics and CUDA
context overhead. The configured pool ceiling is 1 GiB. No dummy allocations or
continuous GPU stress workload were added. Brief kernels can report 0% at the
coarse sampling interval despite executing successfully.

## Delivered behavior

- Native CUDA filtering and device/hour reductions for availability, RX/TX,
  CPU/RAM statistics and anomaly baselines; asynchronous pinned-memory ingestion.
- Resident bounded datasets, CPU/GPU calibration, actual CUDA event timing,
  NumPy fallback and independent systemd service with resource limits.
- Permission-scoped analytics API; cached dashboard and CSV availability;
  concurrent timestamp index; maintenance invalidation before database restore.
- CPU/GPU utilization, VRAM, temperature, power, CUDA processes, processing speed,
  backend/fallback status and browser graphics capability in PC performance.
- Local CanvasKit/WebGL assets, GPU rendering enabled, isolated historical chart
  repainting, and fewer draw operations for dense charts. Existing Qt/OpenGL
  graphics and fallback remain intact.
- Pinned isolated CUDA runtime, offline package integration, startup initialization
  and operational documentation in `GPU-ANALYTICS.md`.

## Validation evidence

Evidence files are in `test-results/gpu-architecture/`:

- Full local backend run: 1,775 passed, one failed, one Linux-only skip. The failed
  new test exposed SQLite's integer representation of JSON booleans. The projection
  was corrected to typed SQLAlchemy booleans; all 31 focused checks then passed.
- Disposable Linux/Python 3.13/PostgreSQL validation: 74 passed; Alembic upgrade
  and schema comparison passed. GPU-less isolated-runtime CPU fallback passed.
- Flutter full suite: 378 passed. The subsequently added CUDA/fallback widget test
  and both existing performance tests passed: 379 distinct Flutter tests verified.
- Flutter production web build passed. Native CUDA compilation and benchmarks
  passed on the real appliance, including the final asynchronous upload path.
- Final isolated Debian runtime image and offline candidate package built.
  This is an unsigned development candidate retaining `0.1.50-dev` metadata, not
  a newly published GitHub release or a replacement for the signed release assets.
- Live API, monitoring, alerts, console and analytics remained active. API and
  analytics reported zero automatic restarts after deployment.

The main application environment was left unchanged after automatic approval
review rejected installing NumPy into it because of possible production dependency
impact. Live CUDA and CPU fallback both use the existing isolated analytics
runtime. Newly built packages contain the declared dependencies for fresh installs.

## Limits and CPU-dependent work

GPU analytics covers the bounded resident 24h numeric window. Older raw history
queries, PostgreSQL transactions, kernel services, network I/O, polling protocols,
authentication, JSON processing and small scalar calculations remain on CPU.
These existing code paths do not execute as CUDA kernels; moving individual
network requests or transactions would not benefit from bulk GPU parallelism.
The system has no packet-capture/DPI pipeline to accelerate.

Remote dashboard graphics use the viewing computer's GPU. Browser first-frame
latency and sustained 60 FPS were not measured, so neither is claimed. WebGL
capability detection can identify a disclosed software renderer but cannot force
a browser or remote desktop to expose hardware acceleration.

Five-minute overlapping ingestion plus a full reconciliation every 15 minutes
handles normal commits and retention. Historical edits or commits older than
that overlap may remain absent from cached analytics until reconciliation. Raw
database queries remain available. Resource ceilings fail back to SQL rather than
silently truncating data. Accounts and device visibility continue to use existing
authorization checks.

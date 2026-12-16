# NVIDIA analytics architecture

AirLink accelerates **numeric monitoring analytics**, rather than generating
artificial GPU load. PostgreSQL remains authoritative. The Linux kernel,
network configuration, device protocols, authentication and transactions retain
their existing implementations. No account or telemetry migration is required;
the only database addition is a concurrently built timestamp index.

## Data path

`PostgreSQL → bounded numeric batches → resident CUDA arrays → hourly/device
reductions → atomic Redis snapshot → permission-scoped API → client WebGL`

`airlink-analytics.service` is a separate unprivileged process. It reads the last
24 hours of committed telemetry, projects only numeric fields into seven-column
float64 arrays, and transfers new batches into pinned staging buffers. Two
bounded staging buffers permit DMA to overlap CPU ingestion. A private CUDA
stream orders copies and kernels; CUDA events measure execution time. Historical
arrays remain on the GPU. Compaction uses device-to-device copies. Only small
aggregate results return to the CPU.

The native CUDA kernel filters timestamps and groups by device and UTC hour. It
calculates sample/availability counts and count, sum and sum of squares for RX,
TX, CPU and RAM. Those sufficient statistics yield means, standard deviations
and population z-score anomaly candidates. Latest readings above three standard
deviations require at least 30 baseline observations and a reading no older than
five minutes. These candidates do **not** automatically replace existing alarms.
Interface traffic is a sum of reported interface rates and can count forwarded
traffic more than once; it is not a deduplicated WAN or packet-inspection metric.

Initial GPU results must match a NumPy reference. Automatic scheduling compares
CPU and resident CUDA execution, including aggregate download, and chooses the
faster path. CUDA failures, missing drivers, unsupported compute capability or
VRAM exhaustion switch computation to NumPy. A worker/Redis failure or an expired
snapshot makes the dashboard use its original SQL calculation. Cold startup and
database ingestion are reported separately from kernel speed.

## Freshness, permissions and limits

- Refresh interval: 15 seconds; cache maximum age: 90 seconds. Dashboard output
  includes `analytics_as_of`; device up/down status still uses current inventory.
- A five-minute overlapping read deduplicates metric IDs. A full reconciliation
  every 15 minutes incorporates unusually late commits, edited historical data
  and restores. Until reconciliation, edits/commits older than the overlap may
  not appear in analytics; raw PostgreSQL metrics remain available immediately.
- Default resident allocation ceiling: 1 GiB, further restricted to one third of
  GPU memory and current free VRAM minus 512 MiB for graphics. The CUDA context
  and driver allocations are outside this pool. This is a ceiling, not a target.
- Four million retained rows and 50,000 device ordinals are hard safety bounds.
  Exceeding them invalidates the cache and preserves SQL fallback. Capacity must
  be sized against device count × polling frequency × retained window.
- systemd limits worker RAM to 2 GiB and CPU to two cores, with low CPU priority.
  It has no elevated capabilities and cannot alter hardware or network settings.
- API readers derive device IDs from existing account/tower/device permissions.
  `/api/analytics?device_id=…` returns scoped hourly statistics and anomaly
  candidates. `/api/system/acceleration` requires settings access. The dashboard
  and availability CSV consume the same cached counts. No arbitrary SQL, CUDA
  source, GPU memory pointers or credentials are accepted from API callers.

## Installation and operation

Images include an isolated `/opt/airlink-cuda/venv` runtime with pinned CuPy 13.6,
NumPy 2.2.6 and CUDA 12.4 NVRTC/runtime wheels. It reuses the application dependency
directory through a fixed `.pth` file. New builds and signed application package
assembly include this runtime. The tested appliance retains its working NVIDIA
550.163.01 driver; installing analytics does not replace the graphics driver.
Native double-precision atomic accumulation requires compute capability 6.0+.

For an existing installation after installing the application files/unit:

```sh
sudo bash /opt/airlink/deployment/install-cuda.sh
sudo systemctl status airlink-analytics
sudo journalctl -u airlink-analytics
```

Without the optional runtime, the service uses NumPy in the main application
environment. Startup initializes CUDA automatically when supported; no downloads
occur at boot. Configuration overrides belong in `/etc/airlink/analytics.env`:

```ini
AIRLINK_ANALYTICS_BACKEND=auto
AIRLINK_GPU_MEMORY_MIB=1024
AIRLINK_ANALYTICS_INTERVAL=15
AIRLINK_ANALYTICS_MAX_ROWS=4000000
```

Use `cpu` to disable compute acceleration. `cuda` requests CUDA even when its
measured compute cost is higher, but does not disable safety fallback. Increasing
row/memory ceilings requires sizing systemd RAM limits as well. Do not enable
CUDA MPS, reserve unused VRAM, or replace a healthy driver simply to increase
utilization. Short kernels can legitimately appear as 0% in one-second samples.

## Dashboard rendering and telemetry

The Flutter release explicitly selects CanvasKit/WebGL, serves engine assets
locally and does not force CPU rendering. Dense historical charts use one path
without thousands of circle draw calls and have a repaint boundary. Existing
Qt/OpenGL acceleration and its graphics fallback remain intact. A remote web
dashboard renders on the **viewer's** GPU, not the appliance's NVIDIA GPU.

PC performance displays CPU/GPU use, VRAM, temperature, power, compute processes,
CUDA capabilities/availability, selected backend, resident bytes, memory ceiling,
measured processing speed, kernel time and total refresh time. Browser status
reports WebGL capability and software drivers when identifiable. Browser security
settings may hide the renderer. This capability probe is not a 60-FPS guarantee;
actual frame rate depends on the client, browser, display and scene.

## Benchmarking and rollback

```sh
sudo -u airlink env PYTHONPATH=/opt/airlink/backend \
  CUPY_CACHE_DIR=/var/cache/airlink-cuda \
  /opt/airlink-cuda/venv/bin/python /opt/airlink/scripts/benchmark-analytics.py \
  --rows 1000000 --devices 1000
```

The benchmark uses deterministic synthetic data, checks every aggregate against
CPU output and reports upload, median CPU, median CUDA and kernel-only times.
Production verification additionally compares availability to an exact SQL query
with matching timestamp boundaries. GPU speedups do not include database reads,
JSON decoding, HTTP transfer or browser initialization.

To fall back immediately, set `AIRLINK_ANALYTICS_BACKEND=cpu` and restart the
analytics service. Stopping the service expires its cache within 90 seconds and
restores the original SQL path. The live deployment saves application files under
`/var/backups/airlink-gpu/`; reverting application files does not require deleting
the harmless timestamp index or changing any database records.

CPU-dependent operations include kernel services, TCP/IP and SNMP/ICMP/network
I/O, PostgreSQL transactions/row selection, authentication, JSON serialization,
small scalar calculations and browser layout. CUDA does not transparently execute
ordinary Python, Linux services or PostgreSQL SQL. There is no packet capture/DPI
pipeline to accelerate in the existing application. Older raw histories remain
available through the existing database endpoints outside the resident 24h window.

## Owner resource controls

**Settings → Performance** exposes the analytics resource limits to the owner:

| Control | Range and behavior |
| --- | --- |
| Analytics processor | Auto, CPU, or NVIDIA CUDA. CUDA selection requires detected NVIDIA telemetry and the installed AirLink CUDA runtime; the worker still falls back to CPU if CUDA initialization or execution fails. |
| GPU memory limit | 64–4096 MiB for the analytics allocation pool. The existing engine lowers this to at most one third of total VRAM and leaves 512 MiB of currently free VRAM in reserve. CUDA context, libraries and graphics allocations are outside this pool limit. |
| CPU limit | 25% through 100% × logical CPU count. 100% permits one CPU's worth of processing time; this is a ceiling, not a utilization target. |
| RAM limit | 512 MiB through 75% of host RAM, capped at 65536 MiB. This is a hard service memory ceiling; a workload exceeding it may be terminated and restarted by systemd. |
| Analytics refresh interval | 5–60 seconds of waiting between completed analytics cycles. Database ingestion and computation add to the total refresh time. Device polling has its own schedule. |

The controls apply only to `airlink-analytics.service`. The API, monitoring worker, database, OS and browser have separate resource use. Auto retains the existing measured CPU/CUDA choice. The page shows the current effective GPU limit when the worker has published CUDA status. Missing driver/runtime support disables GPU selection; the macOS preview displays the controls and host capacity but cannot enforce Linux service limits.

Saving writes only `/etc/airlink/performance.env` and the fixed drop-in `/etc/systemd/system/airlink-analytics.service.d/90-airlink-performance.conf`. The new environment file takes precedence over `analytics.env` for the three settings managed by this page; unrelated configuration remains intact. The controller uses the existing maintenance lock, rejects values outside hardware bounds, reloads systemd, restarts only analytics, and verifies the new process environment, CPU quota and RAM ceiling. Failed application restores the previous files and attempts service recovery. Recovery failures are reported without claiming success. Repeating an identical save on a verified running service does not restart it again.

GET and PUT `/api/system/performance` are owner-only, and successful changes are audited. Roll out the updated API, frontend and console controller together; restart the API and controller to load the new routes and action handler. Opening the page does not change limits or restart a service. Tests cover the controller through simulated systemd calls; enforcement on a physical Linux/CUDA host requires deployment and a hardware check.

Resource semantics: [systemd CPUQuota and MemoryMax](https://www.freedesktop.org/software/systemd/man/latest/systemd.resource-control), [systemd EnvironmentFile](https://www.freedesktop.org/software/systemd/man/latest/systemd.exec.html).

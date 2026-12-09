"""Bounded resident numeric analytics. CUDA is optional and never runs in the API.

Columns: device ordinal, UTC seconds, ICMP (NaN = missing), summed interface
RX/TX bit/s, CPU %, RAM %. Interface totals are traffic observations, not a
deduplicated WAN utilization estimate. Missing sensors never become zero.
"""
import math
import os
import time
from pathlib import Path

import numpy as np

FIELDS = ('rx_bps', 'tx_bps', 'cpu_percent', 'memory_percent')
WIDTH = 15  # rows, ICMP observations/successes, then count/sum/squares per field
HOURS = 25

CUDA_SOURCE = r'''
extern "C" __global__ void aggregate(const double* x, long long n,
    double cutoff, double until, int devices, double* out) {
    long long i = (long long)blockDim.x * blockIdx.x + threadIdx.x;
    if (i >= n) return;
    const double* r = x + i * 7;
    if (r[1] < cutoff || r[1] > until) return;
    int d = (int)r[0];
    if (d < 0 || d >= devices) return;
    int hour = ((long long)(r[1] / 3600)) % 25;
    double* a = out + ((long long)d * 25 + hour) * 15;
    atomicAdd(a, 1.0);
    if (isfinite(r[2])) {
        atomicAdd(a + 1, 1.0);
        atomicAdd(a + 2, r[2] == 1.0 ? 1.0 : 0.0);
    }
    for (int k = 0; k < 4; ++k) {
        double v = r[k + 3];
        if (isfinite(v) && v >= 0) {
            atomicAdd(a + 3 + 3*k, 1.0);
            atomicAdd(a + 4 + 3*k, v);
            atomicAdd(a + 5 + 3*k, v*v);
        }
    }
}
'''


def cpu_aggregate(chunks, devices, cutoff, until):
    result = np.zeros((devices * HOURS, WIDTH), dtype=np.float64)
    for rows in chunks:
        rows = rows[(rows[:, 1] >= cutoff) & (rows[:, 1] <= until)]
        if not len(rows):
            continue
        keys = rows[:, 0].astype(np.int64) * HOURS + (rows[:, 1] // 3600).astype(np.int64) % HOURS
        size = devices * HOURS
        result[:, 0] += np.bincount(keys, minlength=size)
        valid = np.isfinite(rows[:, 2])
        result[:, 1] += np.bincount(keys[valid], minlength=size)
        result[:, 2] += np.bincount(keys[rows[:, 2] == 1], minlength=size)
        for k in range(4):
            v = rows[:, k + 3]
            valid = np.isfinite(v) & (v >= 0)
            result[:, 3 + k * 3] += np.bincount(keys[valid], minlength=size)
            result[:, 4 + k * 3] += np.bincount(keys[valid], weights=v[valid], minlength=size)
            result[:, 5 + k * 3] += np.bincount(keys[valid], weights=v[valid] ** 2, minlength=size)
    return result.reshape(devices, HOURS, WIDTH)


def configure_cuda_wheels():
    """Resolve the pinned runtime/NVRTC wheels without altering system libraries."""
    import sysconfig
    root = Path(sysconfig.get_paths()['purelib']) / 'nvidia'
    if (root / 'cuda_runtime').is_dir():
        os.environ.setdefault('CUDA_PATH', str(root / 'cuda_runtime'))
        # Load wheel libraries before importing CuPy; no shell or global ldconfig.
        import ctypes
        for directory, name in [('cuda_runtime', 'libcudart.so.12'), ('cuda_nvrtc', 'libnvrtc.so.12')]:
            ctypes.CDLL(str(root / directory / 'lib' / name), mode=ctypes.RTLD_GLOBAL)


class Engine:
    def __init__(self, mode='auto', memory_mib=1024, max_rows=4_000_000):
        if mode not in ('auto', 'cpu', 'cuda'):
            raise ValueError('Unknown analytics backend')
        self.mode, self.max_rows = mode, max_rows
        self.chunks, self.device_chunks = [], []
        self.pending_staging = []
        self.rows = 0
        self.cp = None
        self.reason = 'CPU selected' if mode == 'cpu' else None
        self.capabilities = {}
        self.last = {}
        self.choice = None
        self.memory_limit = max(64, min(memory_mib, 4096)) * 1048576
        if mode != 'cpu':
            try:
                configure_cuda_wheels()
                import cupy as cp
                device = cp.cuda.Device(0)
                device.use()
                props = cp.cuda.runtime.getDeviceProperties(0)
                if props['major'] < 6:
                    raise RuntimeError('CUDA double atomic operations require compute capability 6+')
                free, total = cp.cuda.runtime.memGetInfo()
                self.memory_limit = min(self.memory_limit, max(0, free - 512 * 1048576), total // 3)
                if self.memory_limit < 64 * 1048576:
                    raise RuntimeError('Insufficient free VRAM with graphics reserve')
                cp.get_default_memory_pool().set_limit(size=self.memory_limit)
                self.stream = cp.cuda.Stream(non_blocking=True)
                self.kernel = cp.RawKernel(CUDA_SOURCE, 'aggregate', options=('--std=c++11',))
                self.kernel.compile()
                name = props['name']
                self.capabilities = {'name': name.decode() if isinstance(name, bytes) else name,
                    'compute_capability': f"{props['major']}.{props['minor']}",
                    'vram_bytes': total, 'runtime_version': cp.cuda.runtime.runtimeGetVersion(),
                    'driver_version': cp.cuda.runtime.driverGetVersion()}
                self.cp = cp
            except Exception as exc:
                self.reason = type(exc).__name__ + ': ' + str(exc)[:240]

    def disable_cuda(self, exc):
        self.reason = type(exc).__name__ + ': ' + str(exc)[:240]
        try:
            self.stream.synchronize()
        except Exception:
            pass
        self.pending_staging.clear()
        self.device_chunks.clear()
        self.cp = None
        self.choice = 'cpu'

    def append(self, rows):
        rows = np.ascontiguousarray(rows, dtype=np.float64).reshape(-1, 7)
        if not len(rows):
            return
        if self.rows + len(rows) > self.max_rows:
            raise MemoryError('Analytics row limit exceeded; use authoritative SQL fallback')
        if not np.isfinite(rows[:, :2]).all() or (rows[:, 0] < 0).any():
            raise ValueError('Invalid analytics identity or timestamp')
        self.chunks.append(rows)
        self.rows += len(rows)
        if self.cp is not None:
            try:
                # Pinned staging permits an asynchronous DMA copy on a private stream.
                cp = self.cp
                if len(self.pending_staging) >= 2:
                    event, _ = self.pending_staging.pop(0)
                    event.synchronize()
                pinned = cp.cuda.alloc_pinned_memory(rows.nbytes)
                staging = np.frombuffer(pinned, dtype=np.float64, count=rows.size).reshape(rows.shape)
                staging[:] = rows
                with self.stream:
                    gpu_rows = cp.asarray(staging, blocking=False)
                    ready = cp.cuda.Event()
                    ready.record()
                # Retain pinned buffers until DMA completes; CPU can decode the
                # next DB batch while the previous transfer runs on the GPU.
                self.pending_staging.append((ready, staging))
                self.device_chunks.append(gpu_rows)
            except Exception as exc:
                self.disable_cuda(exc)

    def expire(self, cutoff):
        keep = [i for i, rows in enumerate(self.chunks) if rows[:, 1].max() >= cutoff]
        self.chunks = [self.chunks[i] for i in keep]
        if self.cp is not None:
            self.device_chunks = [self.device_chunks[i] for i in keep]
        self.rows = sum(map(len, self.chunks))
        # Bound launch overhead after many small polling batches. GPU compaction
        # stays on the device; it does not retransmit the retained history.
        if len(self.chunks) > 128:
            self.chunks = [np.concatenate(self.chunks[i:i + 32]) for i in range(0, len(self.chunks), 32)]
            if self.cp is not None:
                try:
                    with self.stream:
                        self.device_chunks = [self.cp.concatenate(self.device_chunks[i:i + 32])
                            for i in range(0, len(self.device_chunks), 32)]
                    self.stream.synchronize()
                except Exception as exc:
                    self.disable_cuda(exc)

    def _gpu(self, devices, cutoff, until):
        cp = self.cp
        start, end = cp.cuda.Event(), cp.cuda.Event()
        with self.stream:
            start.record()
            out = cp.zeros((devices, HOURS, WIDTH), dtype=cp.float64)
            for rows in self.device_chunks:
                self.kernel(((len(rows) + 255) // 256,), (256,),
                    (rows, np.int64(len(rows)), np.float64(cutoff), np.float64(until), np.int32(devices), out))
            end.record()
            result = out.get(stream=self.stream)
        end.synchronize()
        self.pending_staging.clear()
        return result, float(cp.cuda.get_elapsed_time(start, end))

    def aggregate(self, devices, cutoff, until):
        started = time.perf_counter()
        if any((x[:, 0] >= devices).any() for x in self.chunks):
            raise ValueError('Device ordinal exceeds inventory')
        backend, kernel_ms = 'cpu', None
        result = None
        # Benchmark the actual resident data once, including reduction download.
        if self.cp is not None and devices and self.rows and self.choice is None:
            try:
                cpu_start = time.perf_counter()
                reference = cpu_aggregate(self.chunks, devices, cutoff, until)
                cpu_ms = (time.perf_counter() - cpu_start) * 1000
                gpu_start = time.perf_counter()
                result, kernel_ms = self._gpu(devices, cutoff, until)
                gpu_ms = (time.perf_counter() - gpu_start) * 1000
                if not np.allclose(reference, result, rtol=1e-8, atol=1e-5):
                    raise RuntimeError('CUDA result failed CPU equivalence check')
                self.choice = 'cuda' if self.mode == 'cuda' or gpu_ms < cpu_ms else 'cpu'
                self.last['calibration'] = {'cpu_ms': cpu_ms, 'cuda_ms': gpu_ms, 'verified': True}
                if self.choice == 'cpu':
                    result = reference
                    self.reason = 'CPU faster for this resident workload'
            except Exception as exc:
                self.disable_cuda(exc)
                result = None
        if self.cp is not None and self.choice == 'cuda':
            try:
                if result is None:
                    result, kernel_ms = self._gpu(devices, cutoff, until)
                backend = 'cuda'
            except Exception as exc:
                self.disable_cuda(exc)
                result = None
        if result is None:
            result = cpu_aggregate(self.chunks, devices, cutoff, until)
        elapsed = (time.perf_counter() - started) * 1000
        self.last.update(backend=backend, cuda_available=self.cp is not None,
            fallback_reason=self.reason, capabilities=self.capabilities, rows=self.rows,
            resident_bytes=sum(x.nbytes for x in self.device_chunks), memory_limit_bytes=self.memory_limit,
            kernel_ms=kernel_ms if backend == 'cuda' else None, compute_ms=elapsed,
            rows_per_second=self.rows / (elapsed / 1000) if elapsed else None)
        return result


def readings(aggregate):
    result = {'rows': int(aggregate[0]), 'observations': int(aggregate[1]), 'successes': int(aggregate[2])}
    for k, field in enumerate(FIELDS):
        count, total, squares = aggregate[3 + k * 3:6 + k * 3]
        mean = total / count if count else None
        result[field] = {'count': int(count), 'mean': mean,
            'stddev': math.sqrt(max(0., squares / count - mean * mean)) if count else None}
    return result

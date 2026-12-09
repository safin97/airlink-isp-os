#!/usr/bin/env python3
"""Reproducible native CUDA benchmark. Fails if CUDA/correctness is unavailable."""
import argparse
import json
import statistics
import time
import numpy as np
from airlink.analytics_engine import Engine, cpu_aggregate

parser = argparse.ArgumentParser()
parser.add_argument('--rows', type=int, default=1_000_000)
parser.add_argument('--devices', type=int, default=1000)
args = parser.parse_args()
rng = np.random.default_rng(91)
rows = np.column_stack((rng.integers(0, args.devices, args.rows),
    rng.uniform(100000, 186400, args.rows), rng.integers(0, 2, args.rows),
    rng.uniform(0, 1e9, (args.rows, 2)), rng.uniform(0, 100, (args.rows, 2))))
rows[::31, 2:] = np.nan
engine = Engine(mode='cuda')
assert engine.cp is not None, engine.reason
started = time.perf_counter()
for chunk in np.array_split(rows, max(1, args.rows // 8192)):
    engine.append(chunk)
upload_ms = (time.perf_counter() - started) * 1000
result = engine.aggregate(args.devices, 100100, 186300)
assert engine.last['backend'] == 'cuda', engine.reason
reference = cpu_aggregate(engine.chunks, args.devices, 100100, 186300)
np.testing.assert_allclose(reference, result, rtol=1e-8, atol=1e-5)
cpu, gpu, kernels = [], [], []
for _ in range(7):
    started = time.perf_counter()
    cpu_aggregate(engine.chunks, args.devices, 100100, 186300)
    cpu.append((time.perf_counter() - started) * 1000)
    engine.aggregate(args.devices, 100100, 186300)
    gpu.append(engine.last['compute_ms'])
    kernels.append(engine.last['kernel_ms'])
print(json.dumps({'dataset': 'synthetic deterministic seed=91', 'rows': args.rows,
    'devices': args.devices, 'correctness': 'passed', 'upload_ms': upload_ms,
    'cpu_median_ms': statistics.median(cpu), 'cuda_median_ms': statistics.median(gpu),
    'kernel_median_ms': statistics.median(kernels),
    'resident_speedup': statistics.median(cpu) / statistics.median(gpu),
    'hardware': engine.capabilities, 'resident_bytes': engine.last['resident_bytes']}, indent=2))

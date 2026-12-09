#!/bin/bash
# Build/install the isolated CUDA runtime; never changes kernel drivers or starts services.
set -euo pipefail
python3 -m venv /opt/airlink-cuda/venv
/opt/airlink-cuda/venv/bin/pip install --only-binary=:all: -r /opt/airlink/backend/requirements-cuda.lock
/opt/airlink-cuda/venv/bin/python - <<'PY'
import pathlib, subprocess, sysconfig
base = subprocess.check_output(['/opt/airlink/venv/bin/python', '-c',
    'import sysconfig; print(sysconfig.get_paths()["purelib"])'], text=True).strip()
pathlib.Path(sysconfig.get_paths()['purelib'], 'airlink-base.pth').write_text(base + '\n')
PY

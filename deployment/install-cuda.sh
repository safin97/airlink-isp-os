#!/bin/bash
# Optional, explicit installation. Does not replace a functioning graphics driver.
set -euo pipefail
command -v nvidia-smi >/dev/null
nvidia-smi --query-gpu=name,driver_version,memory.total --format=csv
bash /opt/airlink/deployment/prepare-cuda.sh
install -d -o airlink -g airlink -m 0750 /var/cache/airlink-cuda
PYTHONPATH=/opt/airlink/backend CUPY_CACHE_DIR=/var/cache/airlink-cuda \
    runuser -u airlink -- /opt/airlink-cuda/venv/bin/python -c \
    'from airlink.analytics_engine import Engine; e=Engine(); print(e.capabilities); assert e.cp is not None, e.reason'
systemctl daemon-reload
systemctl enable --now airlink-analytics.service

#!/bin/sh
set -eu
runtime=/opt/airlink/venv/bin/python
if [ -x /opt/airlink-cuda/venv/bin/python ]; then
    runtime=/opt/airlink-cuda/venv/bin/python
fi
exec "$runtime" -m airlink.analytics_worker

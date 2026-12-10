#!/bin/bash
set -euo pipefail
exec /usr/sbin/runuser -u airlink -- /opt/airlink/venv/bin/python /opt/airlink/deployment/runtime_environment.py invalidate-analytics

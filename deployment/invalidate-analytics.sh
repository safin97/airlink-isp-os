#!/bin/bash
set -euo pipefail
set -a
source /etc/airlink/airlink.env
set +a
runuser -u airlink --preserve-environment -- /opt/airlink/venv/bin/python -m airlink.analytics_cache

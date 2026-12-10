#!/bin/bash
set -euo pipefail
# Match service settings without evaluating them as shell commands.
exec /usr/sbin/runuser -u airlink -- /opt/airlink/venv/bin/python /opt/airlink/deployment/runtime_environment.py migrate

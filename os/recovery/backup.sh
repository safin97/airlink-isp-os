#!/bin/bash
set -euo pipefail
umask 077
if [ "$#" -gt 1 ] || { [ "$#" -eq 1 ] && [ "$1" != --owner-data ]; }; then
  echo 'Usage: backup.sh [--owner-data]' >&2; exit 2
fi
# Update/restore rollback keeps full database backups; owner downloads and MEGA
# explicitly request the smaller configuration/data scope.
dump_options=()
if [ "${1:-}" = --owner-data ]; then
  policy_args=$(python3 "$(dirname "$0")/backup_scope.py")
  mapfile -t dump_options <<< "$policy_args"
fi
install -d -m 0700 /var/backups/airlink
backup_dir=$(mktemp -d "/var/backups/airlink/$(date -u +%Y%m%dT%H%M%SZ)-XXXXXX")
# Keep every selected row and the same restore format, with less CPU time while
# application services are paused for an update or recovery backup.
runuser -u postgres -- pg_dump -Fc -Z1 "${dump_options[@]}" airlink > "$backup_dir/database.dump"
configuration=(etc/airlink etc/NetworkManager/system-connections etc/nginx)
# These are owner settings, not controller logs, job queues or update artifacts.
for item in var/lib/airlink-system/network.json var/lib/airlink-system/ssh/settings.json var/lib/airlink-system/mega-backup/settings.enc var/lib/airlink-system/mega-backup/settings.key; do
  if [ -f "/$item" ]; then configuration+=("$item"); fi
done
if [ "${1:-}" = --owner-data ]; then
  python3 "$(dirname "$0")/backup_scope.py" --manifest > "$backup_dir/backup-scope.json"
  tar -C / -czf "$backup_dir/configuration.tar.gz" "${configuration[@]}" -C "$backup_dir" backup-scope.json
else
  tar -C / -czf "$backup_dir/configuration.tar.gz" "${configuration[@]}"
fi
(cd "$backup_dir" && sha256sum database.dump configuration.tar.gz > SHA256SUMS)
printf '%s\n' "$backup_dir"

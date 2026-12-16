"""Prepare trusted updates in advance; never schedule or install them."""
import json
import shutil
import sys
from pathlib import Path

if __name__ == '__main__':
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from updates import update


def prepare():
    status = update.status()
    if not status.get('configured'):
        return {'status': 'skipped', 'reason': 'No trusted release source'}
    if (status.get('operation_active') or status.get('restart', {}).get('pending') or
            status.get('state', {}).get('status') in {'queued', 'installing', 'failed'}):
        return {'status': 'skipped', 'reason': 'Maintenance active or recovery required'}
    update.guard_pc_updates()
    release = update.action('check', {})
    if release.get('up_to_date'):
        return {'status': 'up_to_date', 'version': release['version']}
    # Reserve the same installation/backup headroom before using download space.
    if shutil.disk_usage(update.ROOT).free < release['size'] * 3 + 1024 ** 3:
        return {'status': 'skipped', 'reason': 'Insufficient update and backup space'}
    approved = {key: release[key] for key in ('version', 'sequence')}
    # The existing controller rechecks the signature, approval and maintenance
    # locks, and verifies the full package digest and Debian identity.
    update.action('download', approved)
    return {'status': 'prepared', **approved}


if __name__ == '__main__':
    try:
        print(json.dumps(prepare()), flush=True)
    except Exception as exc:
        # A concurrent owner operation wins; the timer retries later.
        print(json.dumps({'status': 'not_prepared', 'error': str(exc)}), flush=True)
        sys.exit(1)

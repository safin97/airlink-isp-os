"""One owner-data backup policy for PostgreSQL and local SQLite archives."""
import json
import base64
from pathlib import Path

# Keep schema, accounts, access rules, inventory, topology and integration settings.
# Payment/order holds remain together: discarding them could resell a used PIN or
# repeat an unconfirmed recharge after recovery. Full safety backups skip this filter.
EXCLUDED_DATA_TABLES = (
    'refresh_tokens', 'login_sessions', 'client_portal_sessions',
    'metrics', 'device_telemetry_snapshots', 'registration_username_snapshots',
    'interfaces', 'device_outages', 'alerts', 'audit_logs', 'update_history',
    'whatsapp_events', 'twilio_whatsapp_events', 'recharge_telegram_events',
    'telegram_notifications', 'customer_telegram_events',
    'deye_grid_periods', 'deye_grid_history',
    'ttlock_commands', 'ttlock_mobile_operations', 'ttlock_bridge_jobs',
)


def metadata():
    return {'scope': 'owner-data-v1',
            'excluded_table_data': list(EXCLUDED_DATA_TABLES),
            'payment_safety_state_retained': True,
            'os_files_included': False}


def clean_sqlite(connection):
    """Only call on a separate backup copy, never on the running database."""
    tables = {row[0] for row in connection.execute("SELECT name FROM sqlite_master WHERE type='table'")}
    connection.execute('PRAGMA foreign_keys=ON')
    connection.execute('PRAGMA secure_delete=ON')
    with connection:
        connection.execute('PRAGMA defer_foreign_keys=ON')
        for name in EXCLUDED_DATA_TABLES:
            if name in tables:
                connection.execute('DELETE FROM "'+name+'"')
        if connection.execute('PRAGMA foreign_key_check').fetchone():
            raise ValueError('Owner backup has invalid database relationships')
    # Purge deleted history/session bytes from unused pages and shrink the copy.
    connection.execute('VACUUM')


LOCAL_CONFIGURATION_FILES = (
    'client-portal-phone-password', 'client-portal-phone-only', 'fib-card-manager.json',
    'mega-backups/settings.enc', 'mega-backups/settings.key',
)


def local_configuration(root):
    result = {}
    for name in LOCAL_CONFIGURATION_FILES:
        path = Path(root)/name
        if path.is_symlink():
            raise ValueError('Local backup settings must not be symbolic links')
        value = path.read_bytes() if path.is_file() else None
        if value is not None and len(value) > 8192:
            raise ValueError('Local backup settings exceed the supported size')
        result[name] = base64.b64encode(value).decode() if value is not None else None
    return result


def decode_local_configuration(data):
    if not isinstance(data, dict) or set(data) != set(LOCAL_CONFIGURATION_FILES):
        raise ValueError('Unsupported local backup configuration')
    result = {}
    for name, value in data.items():
        if value is None:
            result[name] = None
        elif isinstance(value, str) and len(value) <= 11000:
            try:
                result[name] = base64.b64decode(value, validate=True)
            except ValueError:
                raise ValueError('Invalid local backup configuration') from None
            if len(result[name]) > 8192:
                raise ValueError('Local backup settings exceed the supported size')
        else:
            raise ValueError('Invalid local backup configuration')
    return result


if __name__ == '__main__':
    import argparse
    parser = argparse.ArgumentParser()
    parser.add_argument('--manifest', action='store_true')
    args = parser.parse_args()
    if args.manifest:
        print(json.dumps(metadata(), indent=2))
    else:
        for name in EXCLUDED_DATA_TABLES:
            print('--exclude-table-data=public.'+name)

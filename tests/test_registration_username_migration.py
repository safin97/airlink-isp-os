import importlib.util
from pathlib import Path
from alembic.migration import MigrationContext
from alembic.operations import Operations
from sqlalchemy import inspect, select
from airlink.db import engine
from airlink.models import RegistrationUsernameSnapshot, User


def test_username_history_migration_preserves_existing_accounts(client, owner):
    path = Path(__file__).resolve().parents[1] / 'database/versions/f98bc7149325_registration_username_history.py'
    spec = importlib.util.spec_from_file_location('username_history_migration', path)
    migration = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(migration)
    with engine.begin() as connection:
        owner_id = connection.execute(select(User.id)).scalar_one()
        migration.op = Operations(MigrationContext.configure(connection))
        migration.downgrade()
        migration.upgrade()
        assert connection.execute(select(User.id)).scalar_one() == owner_id
        table = RegistrationUsernameSnapshot.__tablename__
        assert {c['name'] for c in inspect(connection).get_columns(table)} == {
            c.name for c in RegistrationUsernameSnapshot.__table__.columns}
        fks = inspect(connection).get_foreign_keys(table)
        assert {(f['referred_table'], f['options'].get('ondelete')) for f in fks} == {
            ('devices', 'CASCADE'), ('sas4_user_connections', 'CASCADE')}

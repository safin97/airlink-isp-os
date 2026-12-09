"""The additive shared-stock migration preserves existing accounts and cards."""
import importlib.util
from pathlib import Path
from alembic.migration import MigrationContext
from alembic.operations import Operations
from sqlalchemy import inspect, select, func
from airlink.db import engine
from airlink.models import SharedPinReservation, User, SavedRechargeCard


def test_shared_pin_migration_preserves_existing_inventory(client, owner):
    response = client.post('/api/card-system', headers=owner, json={
        'pin': 'MIGRATION-TEST-PIN', 'profile_id': 3, 'price_iqd': '2500'})
    assert response.status_code == 201
    path = Path(__file__).resolve().parents[1] / 'database/versions/a21f536df812_shared_pin_reservations.py'
    spec = importlib.util.spec_from_file_location('shared_stock_migration', path)
    migration = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(migration)
    with engine.begin() as conn:
        before = [conn.scalar(select(func.count()).select_from(model)) for model in (User, SavedRechargeCard)]
        SharedPinReservation.__table__.drop(conn)
        migration.op = Operations(MigrationContext.configure(conn))
        migration.upgrade()
        schema = inspect(conn)
        assert schema.get_pk_constraint('shared_pin_reservations')['constrained_columns'] == ['pin_digest']
        assert any(row['column_names'] == ['payment_id'] for row in schema.get_unique_constraints('shared_pin_reservations'))
        assert schema.get_foreign_keys('shared_pin_reservations')[0]['referred_table'] == 'recharge_payments'
        migration.downgrade()
        assert 'shared_pin_reservations' not in inspect(conn).get_table_names()
        migration.upgrade()
        assert before == [conn.scalar(select(func.count()).select_from(model)) for model in (User, SavedRechargeCard)]

"""Retain account-scoped wireless client PPPoE username matches."""
from alembic import op
import sqlalchemy as sa

revision = 'f98bc7149325'
down_revision = 'e97ab6038214'
branch_labels = None
depends_on = None


def upgrade():
    op.create_table('registration_username_snapshots',
        sa.Column('device_id', sa.String(36), sa.ForeignKey('devices.id', ondelete='CASCADE'), primary_key=True),
        sa.Column('user_id', sa.String(36), sa.ForeignKey('sas4_user_connections.user_id', ondelete='CASCADE'), primary_key=True),
        sa.Column('connection_key', sa.String(64), nullable=False),
        sa.Column('address', sa.String(64), nullable=False),
        sa.Column('clients', sa.JSON(), nullable=False))


def downgrade():
    op.drop_table('registration_username_snapshots')

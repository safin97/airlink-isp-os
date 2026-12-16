"""Retain device readings for subscriber session history."""
from alembic import op
import sqlalchemy as sa

revision = 'c43f758fb034'
down_revision = 'b32e647ea923'
branch_labels = None
depends_on = None


def upgrade():
    if 'sas4_session_telemetry' not in sa.inspect(op.get_bind()).get_table_names():
        op.create_table('sas4_session_telemetry',
            sa.Column('user_id', sa.String(36), sa.ForeignKey('users.id', ondelete='CASCADE'), primary_key=True),
            sa.Column('connection_scope', sa.String(64), primary_key=True),
            sa.Column('session_key', sa.String(64), primary_key=True),
            sa.Column('readings', sa.JSON(), nullable=False),
            sa.Column('collected_at', sa.DateTime(timezone=True), nullable=False))


def downgrade():
    op.drop_table('sas4_session_telemetry')

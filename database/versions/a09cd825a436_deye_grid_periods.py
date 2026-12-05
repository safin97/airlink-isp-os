"""Record individual grid up/down and unknown periods without backfilling old totals."""
from alembic import op
import sqlalchemy as sa

revision = 'a09cd825a436'
down_revision = 'f98bc7149325'
branch_labels = None
depends_on = None


def upgrade():
    op.create_table('deye_grid_periods',
        sa.Column('id', sa.String(36), primary_key=True),
        sa.Column('user_id', sa.String(36), nullable=False),
        sa.Column('station_id', sa.String(20), nullable=False),
        sa.Column('state', sa.String(8), nullable=False),
        sa.Column('started_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('ended_at', sa.DateTime(timezone=True)),
        sa.Column('last_seen_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('confirmed_seconds', sa.Float(), nullable=False),
        sa.ForeignKeyConstraint(['user_id', 'station_id'],
                                ['deye_grid_history.user_id', 'deye_grid_history.station_id'], ondelete='CASCADE'),
        sa.CheckConstraint("state IN ('up', 'down', 'unknown')", name='ck_deye_grid_period_state'))
    op.create_index('ix_deye_grid_period_station_time', 'deye_grid_periods',
                    ['user_id', 'station_id', 'started_at', 'id'])


def downgrade():
    op.drop_table('deye_grid_periods')

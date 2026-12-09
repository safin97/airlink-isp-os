"""Bound incremental analytics reads without blocking live metric inserts."""
from alembic import op

revision = 'a10f425ce701'
down_revision = 'a09cd825a436'
branch_labels = None
depends_on = None


def upgrade():
    if op.get_bind().dialect.name == 'postgresql':
        with op.get_context().autocommit_block():
            # IF NOT EXISTS also permits pre-building this index on a live site.
            op.execute('CREATE INDEX CONCURRENTLY IF NOT EXISTS ix_metrics_collected_at ON metrics (collected_at)')
    else:
        op.execute('CREATE INDEX IF NOT EXISTS ix_metrics_collected_at ON metrics (collected_at)')


def downgrade():
    if op.get_bind().dialect.name == 'postgresql':
        with op.get_context().autocommit_block():
            op.execute('DROP INDEX CONCURRENTLY IF EXISTS ix_metrics_collected_at')
    else:
        op.drop_index('ix_metrics_collected_at', table_name='metrics')

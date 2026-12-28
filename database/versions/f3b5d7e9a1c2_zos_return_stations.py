"""Keep the bus return route separately from the going route."""
from alembic import op
import sqlalchemy as sa

revision = 'f3b5d7e9a1c2'
down_revision = 'e2a4c6b8d0f1'
branch_labels = None
depends_on = None


def upgrade():
    columns = {column['name'] for column in sa.inspect(op.get_bind()).get_columns('zos_bus_line')}
    if 'return_stations' not in columns:
        op.add_column('zos_bus_line', sa.Column('return_stations', sa.JSON(), nullable=True))


def downgrade():
    op.drop_column('zos_bus_line', 'return_stations')

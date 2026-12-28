"""A separate passenger fare for each bus line."""
from alembic import op
import sqlalchemy as sa

revision = 'c6e8a0b2d4f5'
down_revision = 'b5d7f9a1c3e4'
branch_labels = None
depends_on = None


def upgrade():
    columns = {column['name'] for column in sa.inspect(op.get_bind()).get_columns('zos_bus_line')}
    if 'fare' not in columns:
        op.add_column('zos_bus_line', sa.Column('fare', sa.Integer(), nullable=True))
    if 'fare_currency' not in columns:
        op.add_column('zos_bus_line', sa.Column('fare_currency', sa.String(8), nullable=False, server_default='IQD'))


def downgrade():
    op.drop_column('zos_bus_line', 'fare_currency')
    op.drop_column('zos_bus_line', 'fare')

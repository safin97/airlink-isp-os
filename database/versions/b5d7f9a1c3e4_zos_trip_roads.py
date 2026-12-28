"""Keep the customer's selected road route with the trip."""
from alembic import op
import sqlalchemy as sa

revision = 'b5d7f9a1c3e4'
down_revision = 'a4c6e8f0b2d3'
branch_labels = None
depends_on = None


def upgrade():
    columns = {column['name'] for column in sa.inspect(op.get_bind()).get_columns('zos_order')}
    if 'road_route' not in columns:
        op.add_column('zos_order', sa.Column('road_route', sa.JSON(), nullable=True))


def downgrade():
    op.drop_column('zos_order', 'road_route')

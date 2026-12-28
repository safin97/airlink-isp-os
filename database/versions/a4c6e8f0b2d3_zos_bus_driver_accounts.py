"""Assign bus driver logins to a bus."""
from alembic import op
import sqlalchemy as sa

revision = 'a4c6e8f0b2d3'
down_revision = 'f3b5d7e9a1c2'
branch_labels = None
depends_on = None


def upgrade():
    columns = {column['name'] for column in sa.inspect(op.get_bind()).get_columns('zos_staff')}
    if 'bus_id' not in columns:
        # Batch mode also creates the foreign key on existing SQLite databases.
        with op.batch_alter_table('zos_staff') as batch:
            batch.add_column(sa.Column('bus_id', sa.String(36), nullable=True))
            batch.create_foreign_key('fk_zos_staff_bus_id', 'zos_bus', ['bus_id'], ['id'], ondelete='SET NULL')


def downgrade():
    with op.batch_alter_table('zos_staff') as batch:
        batch.drop_constraint('fk_zos_staff_bus_id', type_='foreignkey')
        batch.drop_column('bus_id')

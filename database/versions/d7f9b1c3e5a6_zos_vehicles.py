"""Driver links to the Firebase vehicle catalog (existing car/plate retained)."""
from alembic import op
import sqlalchemy as sa

revision = 'd7f9b1c3e5a6'
down_revision = 'c6e8a0b2d4f5'
branch_labels = None
depends_on = None


def upgrade():
    columns = {c['name'] for c in sa.inspect(op.get_bind()).get_columns('zos_driver')}
    for name, kind in [('vehicle_model_id', sa.String(120)), ('vehicle_color', sa.String(7)),
                       ('vehicle_color_name', sa.String(32)), ('vehicle_snapshot', sa.JSON())]:
        if name not in columns:
            op.add_column('zos_driver', sa.Column(name, kind, nullable=True))
    indexes = {i['name'] for i in sa.inspect(op.get_bind()).get_indexes('zos_driver')}
    if 'ix_zos_driver_vehicle_model_id' not in indexes:
        op.create_index('ix_zos_driver_vehicle_model_id', 'zos_driver', ['vehicle_model_id'])


def downgrade():
    op.drop_index('ix_zos_driver_vehicle_model_id', table_name='zos_driver')
    for name in ['vehicle_snapshot', 'vehicle_color_name', 'vehicle_color', 'vehicle_model_id']:
        op.drop_column('zos_driver', name)

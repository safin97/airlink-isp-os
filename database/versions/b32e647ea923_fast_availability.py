"""Track fast availability independently of full device telemetry."""
from alembic import op
import sqlalchemy as sa

revision = 'b32e647ea923'
down_revision = 'a21f536df812'
branch_labels = None
depends_on = None


def upgrade():
    if 'last_availability_check' not in {column['name'] for column in sa.inspect(op.get_bind()).get_columns('devices')}:
        op.add_column('devices', sa.Column('last_availability_check', sa.DateTime(timezone=True), nullable=True))


def downgrade():
    op.drop_column('devices', 'last_availability_check')

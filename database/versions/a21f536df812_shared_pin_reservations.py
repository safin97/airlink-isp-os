"""Global PIN holds prevent sharing a card with two FIB payments."""
from alembic import op
import sqlalchemy as sa
revision = 'a21f536df812'
down_revision = 'a10f425ce701'
branch_labels = None
depends_on = None


def upgrade():
    op.create_table('shared_pin_reservations',
        sa.Column('pin_digest', sa.String(64), primary_key=True),
        sa.Column('payment_id', sa.String(32), sa.ForeignKey('recharge_payments.id', ondelete='RESTRICT'), nullable=False),
        sa.UniqueConstraint('payment_id'))


def downgrade():
    op.drop_table('shared_pin_reservations')

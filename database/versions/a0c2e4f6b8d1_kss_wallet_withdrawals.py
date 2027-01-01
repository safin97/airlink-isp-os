"""One-use cash withdrawal requests and auditable staff redemption."""
from alembic import op
import sqlalchemy as sa

revision = 'a0c2e4f6b8d1'
down_revision = 'e9a1b3c5d7f0'
branch_labels = None
depends_on = None


def upgrade():
    op.create_table('kss_wallet_withdrawal',
        sa.Column('id', sa.String(36), primary_key=True),
        sa.Column('customer_id', sa.String(36), sa.ForeignKey('zos_customer.id', ondelete='RESTRICT'), nullable=False),
        sa.Column('idempotency_key', sa.String(64), nullable=False),
        sa.Column('amount_iqd', sa.BigInteger(), nullable=False),
        sa.Column('status', sa.String(16), nullable=False),
        sa.Column('expires_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('transaction_id', sa.String(36), sa.ForeignKey('kss_wallet_transaction.id', ondelete='RESTRICT'), unique=True),
        sa.Column('staff_id', sa.String(36), sa.ForeignKey('zos_staff.id', ondelete='RESTRICT')),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('completed_at', sa.DateTime(timezone=True)),
        sa.UniqueConstraint('customer_id', 'idempotency_key', name='uq_kss_withdrawal_request'),
        sa.CheckConstraint('amount_iqd > 0', name='ck_kss_withdrawal_amount'))
    op.create_index('ix_kss_wallet_withdrawal_customer_id', 'kss_wallet_withdrawal', ['customer_id'])


def downgrade():
    op.drop_table('kss_wallet_withdrawal')

"""Verified individual ISP account links for KSS customers."""
from alembic import op
import sqlalchemy as sa
revision = 'd8f0a2b4c6e8'
down_revision = 'c7e9f1a3b5d7'
branch_labels = None
depends_on = None


def upgrade():
    op.create_table('kss_internet_link',
        sa.Column('customer_id', sa.String(36), primary_key=True),
        sa.Column('owner_id', sa.String(36), nullable=False),
        sa.Column('subscriber_id', sa.Integer(), nullable=False),
        sa.Column('username', sa.String(128), nullable=False),
        sa.Column('config_version', sa.String(36), nullable=False),
        sa.Column('encrypted_token', sa.Text(), nullable=False),
        sa.Column('verified_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('expires_at', sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(['customer_id'], ['zos_customer.id'], ondelete='CASCADE'),
        sa.ForeignKeyConstraint(['owner_id'], ['users.id'], ondelete='CASCADE'),
        sa.UniqueConstraint('owner_id', 'subscriber_id', name='uq_kss_internet_subscriber'))


def downgrade():
    op.drop_table('kss_internet_link')

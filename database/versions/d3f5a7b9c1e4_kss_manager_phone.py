"""Manager activation by SMS or WhatsApp; existing accounts stay usable."""
from alembic import op
import sqlalchemy as sa

revision = 'd3f5a7b9c1e4'
down_revision = 'c2e4f6a8b0d3'
branch_labels = None
depends_on = None


def upgrade():
    op.add_column('zos_staff', sa.Column('phone', sa.String(20), nullable=False, server_default=''))
    op.add_column('zos_staff', sa.Column('phone_verification_required', sa.Boolean(), nullable=False,
                                       server_default=sa.false()))
    op.add_column('zos_staff', sa.Column('phone_verified_at', sa.DateTime(timezone=True)))
    op.create_table('kss_manager_phone_challenge',
        sa.Column('staff_id', sa.String(36), sa.ForeignKey('zos_staff.id', ondelete='CASCADE'), primary_key=True),
        sa.Column('phone', sa.String(20), nullable=False),
        sa.Column('session_digest', sa.String(64), nullable=False),
        sa.Column('challenge_digest', sa.String(64), nullable=False, unique=True),
        sa.Column('verification_sid', sa.String(34)),
        sa.Column('channel', sa.String(16), nullable=False),
        sa.Column('config_version', sa.Integer(), nullable=False),
        sa.Column('state', sa.String(12), nullable=False),
        sa.Column('tries', sa.Integer(), nullable=False),
        sa.Column('expires_at', sa.DateTime(timezone=True), nullable=False))


def downgrade():
    op.drop_table('kss_manager_phone_challenge')
    op.drop_column('zos_staff', 'phone_verified_at')
    op.drop_column('zos_staff', 'phone_verification_required')
    op.drop_column('zos_staff', 'phone')

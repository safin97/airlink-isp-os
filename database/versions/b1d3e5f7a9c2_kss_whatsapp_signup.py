"""Pending WhatsApp signup challenges; existing accounts stay unchanged."""
from alembic import op
import sqlalchemy as sa

revision = 'b1d3e5f7a9c2'
down_revision = 'a0c2e4f6b8d1'
branch_labels = None
depends_on = None


def upgrade():
    op.create_table('kss_whatsapp_signup',
        sa.Column('phone', sa.String(20), primary_key=True),
        sa.Column('challenge_digest', sa.String(64), nullable=False, unique=True),
        sa.Column('name', sa.String(80), nullable=False),
        sa.Column('password_hash', sa.Text(), nullable=False),
        sa.Column('verification_sid', sa.String(34)),
        sa.Column('config_version', sa.Integer(), nullable=False),
        sa.Column('state', sa.String(12), nullable=False),
        sa.Column('tries', sa.Integer(), nullable=False),
        sa.Column('expires_at', sa.DateTime(timezone=True), nullable=False))


def downgrade():
    op.drop_table('kss_whatsapp_signup')

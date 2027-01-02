"""Bind phone signup challenges to their SMS or WhatsApp channel."""
from alembic import op
import sqlalchemy as sa

revision = 'c2e4f6a8b0d3'
down_revision = 'b1d3e5f7a9c2'
branch_labels = None
depends_on = None


def upgrade():
    op.add_column('kss_whatsapp_signup', sa.Column('channel', sa.String(16),
                  nullable=False, server_default='whatsapp'))


def downgrade():
    op.drop_column('kss_whatsapp_signup', 'channel')

"""Owner-only MT5 trading account and gold bot settings."""
from alembic import op
import sqlalchemy as sa

revision = 'd71f0a6b2c19'
down_revision = 'c43f758fb034'
branch_labels = None
depends_on = None


def upgrade():
    if 'trading_account' not in sa.inspect(op.get_bind()).get_table_names():
        op.create_table('trading_account',
            sa.Column('id', sa.Integer(), primary_key=True),
            sa.Column('bridge_url', sa.String(255), nullable=False),
            sa.Column('bridge_fingerprint', sa.String(64), nullable=False),
            sa.Column('encrypted_bridge_key', sa.Text(), nullable=False),
            sa.Column('mt5_login', sa.BigInteger(), nullable=False),
            sa.Column('mt5_server', sa.String(128), nullable=False),
            sa.Column('encrypted_mt5_password', sa.Text(), nullable=False),
            sa.Column('allow_real', sa.Boolean(), nullable=False, server_default=sa.false()),
            sa.Column('bot_enabled', sa.Boolean(), nullable=False, server_default=sa.false()),
            sa.Column('config', sa.JSON(), nullable=False),
            sa.Column('state', sa.JSON(), nullable=False),
            sa.Column('updated_at', sa.DateTime(timezone=True), nullable=False))


def downgrade():
    op.drop_table('trading_account')

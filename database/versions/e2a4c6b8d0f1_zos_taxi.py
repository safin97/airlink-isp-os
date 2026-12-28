"""ZOS taxi: office accounts, drivers, customers, sign-ins, settings, prices and orders."""
from alembic import op
import sqlalchemy as sa

revision = 'e2a4c6b8d0f1'
down_revision = 'd71f0a6b2c19'
branch_labels = None
depends_on = None


def upgrade():
    tables = sa.inspect(op.get_bind()).get_table_names()
    if 'zos_driver' not in tables:
        op.create_table('zos_driver',
            sa.Column('id', sa.String(36), primary_key=True),
            sa.Column('name', sa.String(80), nullable=False),
            sa.Column('phone', sa.String(24), nullable=False, unique=True),
            sa.Column('email', sa.String(254), nullable=True, unique=True),
            sa.Column('car', sa.String(80), nullable=False),
            sa.Column('plate', sa.String(24), nullable=False),
            sa.Column('status', sa.String(12), nullable=False),
            sa.Column('password_hash', sa.Text(), nullable=False),
            sa.Column('must_change_password', sa.Boolean(), nullable=False, server_default=sa.false()),
            sa.Column('on_duty', sa.Boolean(), nullable=False, server_default=sa.false()),
            sa.Column('lat', sa.Float(), nullable=True),
            sa.Column('lng', sa.Float(), nullable=True),
            sa.Column('heading', sa.Float(), nullable=True),
            sa.Column('speed', sa.Float(), nullable=True),
            sa.Column('located_at', sa.DateTime(timezone=True), nullable=True),
            sa.Column('permissions', sa.JSON(), nullable=False),
            sa.Column('created_at', sa.DateTime(timezone=True), nullable=False))
    if 'zos_customer' not in tables:
        op.create_table('zos_customer',
            sa.Column('id', sa.String(36), primary_key=True),
            sa.Column('name', sa.String(80), nullable=False),
            sa.Column('phone', sa.String(24), nullable=True, unique=True),
            sa.Column('password_hash', sa.Text(), nullable=True),
            sa.Column('email', sa.String(254), nullable=True, unique=True),
            sa.Column('google_sub', sa.String(255), nullable=True, unique=True),
            sa.Column('created_at', sa.DateTime(timezone=True), nullable=False))
    if 'zos_staff' not in tables:
        op.create_table('zos_staff',
            sa.Column('id', sa.String(36), primary_key=True),
            sa.Column('username', sa.String(32), nullable=False, unique=True),
            sa.Column('name', sa.String(80), nullable=False),
            sa.Column('password_hash', sa.Text(), nullable=False),
            sa.Column('role', sa.String(10), nullable=False),
            sa.Column('permissions', sa.JSON(), nullable=False),
            sa.Column('status', sa.String(10), nullable=False),
            sa.Column('must_change_password', sa.Boolean(), nullable=False, server_default=sa.false()),
            sa.Column('last_login_at', sa.DateTime(timezone=True), nullable=True),
            sa.Column('created_at', sa.DateTime(timezone=True), nullable=False))
    if 'zos_setting' not in tables:
        op.create_table('zos_setting',
            sa.Column('key', sa.String(40), primary_key=True),
            sa.Column('value', sa.Text(), nullable=True))
    if 'zos_email_code' not in tables:
        op.create_table('zos_email_code',
            sa.Column('kind', sa.String(10), primary_key=True),
            sa.Column('email', sa.String(254), primary_key=True),
            sa.Column('name', sa.String(80), nullable=False),
            sa.Column('password_hash', sa.Text(), nullable=False),
            sa.Column('extra', sa.JSON(), nullable=True),
            sa.Column('code_digest', sa.String(64), nullable=False),
            sa.Column('tries', sa.Integer(), nullable=False),
            sa.Column('sent_at', sa.DateTime(timezone=True), nullable=False),
            sa.Column('expires_at', sa.DateTime(timezone=True), nullable=False))
    if 'zos_session' not in tables:
        op.create_table('zos_session',
            sa.Column('digest', sa.String(64), primary_key=True),
            sa.Column('kind', sa.String(10), nullable=False),
            sa.Column('subject_id', sa.String(36), nullable=False, index=True),
            sa.Column('expires_at', sa.DateTime(timezone=True), nullable=False),
            sa.Column('created_at', sa.DateTime(timezone=True), nullable=False))
    if 'zos_price' not in tables:
        op.create_table('zos_price',
            sa.Column('id', sa.Integer(), primary_key=True),
            sa.Column('start_price', sa.Integer(), nullable=False),
            sa.Column('per_km', sa.Integer(), nullable=False),
            sa.Column('minimum', sa.Integer(), nullable=False),
            sa.Column('currency', sa.String(8), nullable=False),
            sa.Column('updated_at', sa.DateTime(timezone=True), nullable=False))
    if 'zos_bus_line' not in tables:
        op.create_table('zos_bus_line',
            sa.Column('id', sa.Integer(), primary_key=True),
            sa.Column('name', sa.String(80), nullable=False, unique=True),
            sa.Column('stations', sa.JSON(), nullable=False),
            sa.Column('road_going', sa.JSON(), nullable=True),
            sa.Column('road_back', sa.JSON(), nullable=True),
            sa.Column('status', sa.String(10), nullable=False),
            sa.Column('created_at', sa.DateTime(timezone=True), nullable=False),
            sa.Column('updated_at', sa.DateTime(timezone=True), nullable=False))
    if 'zos_bus' not in tables:
        op.create_table('zos_bus',
            sa.Column('id', sa.String(36), primary_key=True),
            sa.Column('number', sa.String(24), nullable=False, unique=True),
            sa.Column('plate', sa.String(24), nullable=False),
            sa.Column('driver_name', sa.String(80), nullable=True),
            sa.Column('driver_phone', sa.String(24), nullable=True),
            sa.Column('line_id', sa.Integer(), sa.ForeignKey('zos_bus_line.id', ondelete='SET NULL'), nullable=True, index=True),
            sa.Column('status', sa.String(10), nullable=False),
            sa.Column('created_at', sa.DateTime(timezone=True), nullable=False),
            sa.Column('gps_digest', sa.String(64), nullable=True, unique=True),
            sa.Column('gps_key', sa.Text(), nullable=True),
            sa.Column('lat', sa.Float(), nullable=True),
            sa.Column('lng', sa.Float(), nullable=True),
            sa.Column('heading', sa.Float(), nullable=True),
            sa.Column('direction', sa.String(8), nullable=False, server_default='going'),
            sa.Column('located_at', sa.DateTime(timezone=True), nullable=True))
    if 'zos_order' not in tables:
        op.create_table('zos_order',
            sa.Column('id', sa.Integer(), primary_key=True),
            sa.Column('customer_id', sa.String(36), sa.ForeignKey('zos_customer.id', ondelete='SET NULL'), nullable=True, index=True),
            sa.Column('customer_name', sa.String(80), nullable=False),
            sa.Column('customer_phone', sa.String(24), nullable=False),
            sa.Column('pickup_name', sa.String(120), nullable=False),
            sa.Column('pickup_lat', sa.Float(), nullable=False),
            sa.Column('pickup_lng', sa.Float(), nullable=False),
            sa.Column('destination_name', sa.String(120), nullable=False),
            sa.Column('destination_lat', sa.Float(), nullable=False),
            sa.Column('destination_lng', sa.Float(), nullable=False),
            sa.Column('km', sa.Float(), nullable=False),
            sa.Column('price', sa.Integer(), nullable=False),
            sa.Column('currency', sa.String(8), nullable=False),
            sa.Column('status', sa.String(12), nullable=False, index=True),
            sa.Column('driver_id', sa.String(36), sa.ForeignKey('zos_driver.id', ondelete='SET NULL'), nullable=True, index=True),
            sa.Column('refused_by', sa.JSON(), nullable=False),
            sa.Column('rating', sa.Integer(), nullable=True),
            sa.Column('rating_comment', sa.String(300), nullable=True),
            sa.Column('rated_at', sa.DateTime(timezone=True), nullable=True),
            sa.Column('created_at', sa.DateTime(timezone=True), nullable=False),
            sa.Column('updated_at', sa.DateTime(timezone=True), nullable=False))


def downgrade():
    for name in ('zos_bus', 'zos_bus_line', 'zos_order', 'zos_price', 'zos_session', 'zos_email_code', 'zos_setting', 'zos_staff', 'zos_customer', 'zos_driver'):
        op.drop_table(name)

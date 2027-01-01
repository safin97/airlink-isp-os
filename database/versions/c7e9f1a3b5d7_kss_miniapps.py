"""Independent KSS mini-app inventory, bookings and private documents."""
from alembic import op
import sqlalchemy as sa
revision = 'c7e9f1a3b5d7'
down_revision = 'b6d8f0a2c4e6'
branch_labels = None
depends_on = None

def upgrade():
    op.create_table('kss_service_resource',
        sa.Column('id', sa.String(length=36), nullable=False, primary_key=True),
        sa.Column('app_id', sa.String(length=31), nullable=False, primary_key=False),
        sa.Column('kind', sa.String(length=16), nullable=False, primary_key=False),
        sa.Column('data', sa.JSON(), nullable=False, primary_key=False),
        sa.Column('active', sa.Boolean(), nullable=False, primary_key=False),
        sa.Column('version', sa.Integer(), nullable=False, primary_key=False),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False, primary_key=False),
    )
    op.create_index('ix_kss_service_resource_app_id', 'kss_service_resource', ['app_id'], unique=False)
    op.create_table('kss_service_booking',
        sa.Column('id', sa.String(length=36), nullable=False, primary_key=True),
        sa.Column('app_id', sa.String(length=31), nullable=False, primary_key=False),
        sa.Column('customer_id', sa.String(length=36), nullable=False, primary_key=False),
        sa.Column('resource_id', sa.String(length=36), nullable=True, primary_key=False),
        sa.Column('kind', sa.String(length=16), nullable=False, primary_key=False),
        sa.Column('status', sa.String(length=24), nullable=False, primary_key=False),
        sa.Column('data', sa.JSON(), nullable=False, primary_key=False),
        sa.Column('total_iqd', sa.BigInteger(), nullable=False, primary_key=False),
        sa.Column('units', sa.Integer(), nullable=False, primary_key=False),
        sa.Column('start_date', sa.String(length=10), nullable=True, primary_key=False),
        sa.Column('end_date', sa.String(length=10), nullable=True, primary_key=False),
        sa.Column('idempotency_key', sa.String(length=64), nullable=False, primary_key=False),
        sa.Column('version', sa.Integer(), nullable=False, primary_key=False),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False, primary_key=False),
        sa.Column('updated_at', sa.DateTime(timezone=True), nullable=False, primary_key=False),
        sa.UniqueConstraint(*['customer_id', 'idempotency_key'], name='uq_kss_booking_request'),
        sa.ForeignKeyConstraint(['customer_id'], ['zos_customer.id'], ondelete='RESTRICT'),
        sa.ForeignKeyConstraint(['resource_id'], ['kss_service_resource.id'], ondelete='RESTRICT'),
        sa.CheckConstraint('total_iqd >= 0 AND units > 0', name='ck_kss_booking_amount'),
    )
    op.create_index('ix_kss_service_booking_app_id', 'kss_service_booking', ['app_id'], unique=False)
    op.create_index('ix_kss_service_booking_customer_id', 'kss_service_booking', ['customer_id'], unique=False)
    op.create_index('ix_kss_service_booking_resource_id', 'kss_service_booking', ['resource_id'], unique=False)
    op.create_table('kss_private_document',
        sa.Column('id', sa.String(length=36), nullable=False, primary_key=True),
        sa.Column('customer_id', sa.String(length=36), nullable=False, primary_key=False),
        sa.Column('app_id', sa.String(length=31), nullable=False, primary_key=False),
        sa.Column('purpose', sa.String(length=16), nullable=False, primary_key=False),
        sa.Column('mime', sa.String(length=40), nullable=False, primary_key=False),
        sa.Column('name', sa.String(length=100), nullable=False, primary_key=False),
        sa.Column('content', sa.LargeBinary(), nullable=False, primary_key=False),
        sa.Column('status', sa.String(length=12), nullable=False, primary_key=False),
        sa.Column('reviewer_id', sa.String(length=36), nullable=True, primary_key=False),
        sa.Column('expires_at', sa.DateTime(timezone=True), nullable=True, primary_key=False),
        sa.Column('item_ids', sa.JSON(), nullable=False, primary_key=False),
        sa.Column('quantities', sa.JSON(), nullable=False, primary_key=False),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False, primary_key=False),
        sa.ForeignKeyConstraint(['customer_id'], ['zos_customer.id'], ondelete='CASCADE'),
    )
    op.create_index('ix_kss_private_document_customer_id', 'kss_private_document', ['customer_id'], unique=False)
    op.create_table('kss_service_profile',
        sa.Column('customer_id', sa.String(length=36), nullable=False, primary_key=True),
        sa.Column('app_id', sa.String(length=31), nullable=False, primary_key=True),
        sa.Column('data', sa.JSON(), nullable=False, primary_key=False),
        sa.ForeignKeyConstraint(['customer_id'], ['zos_customer.id'], ondelete='CASCADE'),
    )
    op.create_table('kss_service_review',
        sa.Column('id', sa.String(length=36), nullable=False, primary_key=True),
        sa.Column('customer_id', sa.String(length=36), nullable=False, primary_key=False),
        sa.Column('app_id', sa.String(length=31), nullable=False, primary_key=False),
        sa.Column('reference', sa.String(length=80), nullable=False, primary_key=False),
        sa.Column('target', sa.String(length=36), nullable=False, primary_key=False),
        sa.Column('rating', sa.Integer(), nullable=False, primary_key=False),
        sa.Column('text', sa.String(length=1000), nullable=False, primary_key=False),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False, primary_key=False),
        sa.ForeignKeyConstraint(['customer_id'], ['zos_customer.id'], ondelete='RESTRICT'),
        sa.UniqueConstraint(*['reference'], name=None),
    )
    op.create_index('ix_kss_service_review_app_id', 'kss_service_review', ['app_id'], unique=False)
    op.create_table('kss_taxi_trip',
        sa.Column('order_id', sa.Integer(), nullable=False, primary_key=True),
        sa.Column('category', sa.String(length=12), nullable=False, primary_key=False),
        sa.Column('scheduled_at', sa.DateTime(timezone=True), nullable=True, primary_key=False),
        sa.Column('payment', sa.String(length=8), nullable=False, primary_key=False),
        sa.Column('automatic', sa.Boolean(), nullable=False, primary_key=False),
        sa.Column('messages', sa.JSON(), nullable=False, primary_key=False),
        sa.Column('version', sa.Integer(), nullable=False, primary_key=False),
        sa.Column('share_digest', sa.String(length=64), nullable=True, primary_key=False),
        sa.Column('share_expires', sa.DateTime(timezone=True), nullable=True, primary_key=False),
        sa.UniqueConstraint(*['share_digest'], name=None),
        sa.ForeignKeyConstraint(['order_id'], ['zos_order.id'], ondelete='CASCADE'),
    )
    op.create_table('kss_driver_photo',
        sa.Column('driver_id', sa.String(length=36), nullable=False, primary_key=True),
        sa.Column('avatar', sa.Text(), nullable=True, primary_key=False),
        sa.ForeignKeyConstraint(['driver_id'], ['zos_driver.id'], ondelete='CASCADE'),
    )

def downgrade():
    op.drop_table('kss_driver_photo')
    op.drop_table('kss_taxi_trip')
    op.drop_table('kss_service_review')
    op.drop_table('kss_service_profile')
    op.drop_table('kss_private_document')
    op.drop_table('kss_service_booking')
    op.drop_table('kss_service_resource')

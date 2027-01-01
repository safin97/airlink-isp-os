"""KSS flight tickets: orders for flights customers found on Google Flights.
The owner prices each order, the customer pays with FIB, the owner buys the ticket.

Revision ID: f4b6d8e0a2c3
Revises: e3a5c7e9f1b2
"""
from alembic import op
import sqlalchemy as sa

revision = 'f4b6d8e0a2c3'
down_revision = 'e3a5c7e9f1b2'
branch_labels = None
depends_on = None


def upgrade():
    op.create_table('kss_flight_order',
        sa.Column('id', sa.String(36), primary_key=True),
        sa.Column('customer_id', sa.String(36), sa.ForeignKey('zos_customer.id', ondelete='SET NULL'), nullable=True),
        sa.Column('status', sa.String(24), nullable=False),
        sa.Column('trip', sa.JSON(), nullable=False),
        sa.Column('flight', sa.JSON(), nullable=False),
        sa.Column('passengers', sa.Text(), nullable=False),
        sa.Column('contact', sa.JSON(), nullable=False),
        sa.Column('cost_iqd', sa.Integer(), nullable=True),
        sa.Column('markup_percent', sa.String(12), nullable=True),
        sa.Column('amount', sa.String(40), nullable=True),
        sa.Column('currency', sa.String(8), nullable=False),
        sa.Column('price_valid_until', sa.DateTime(timezone=True), nullable=True),
        sa.Column('office_note', sa.Text(), nullable=True),
        sa.Column('booking_reference', sa.String(20), nullable=True),
        sa.Column('provider', sa.String(16), nullable=False),
        sa.Column('environment', sa.String(16), nullable=True),
        sa.Column('encrypted_credentials', sa.Text(), nullable=True),
        sa.Column('provider_id', sa.String(128), nullable=True),
        sa.Column('checkout', sa.JSON(), nullable=True),
        sa.Column('detail', sa.Text(), nullable=True),
        sa.Column('payment_started_at', sa.DateTime(timezone=True), nullable=True),
        sa.Column('paid_at', sa.DateTime(timezone=True), nullable=True),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('updated_at', sa.DateTime(timezone=True), nullable=False))
    op.create_index('ix_kss_flight_order_status', 'kss_flight_order', ['status'])
    op.create_index('ix_kss_flight_order_customer', 'kss_flight_order', ['customer_id'])


def downgrade():
    op.drop_index('ix_kss_flight_order_customer', 'kss_flight_order')
    op.drop_index('ix_kss_flight_order_status', 'kss_flight_order')
    op.drop_table('kss_flight_order')

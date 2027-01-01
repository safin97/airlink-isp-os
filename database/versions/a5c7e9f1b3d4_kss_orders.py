"""KSS item orders: a customer's basket from one app, and the messages about it.

Revision ID: a5c7e9f1b3d4
Revises: f4b6d8e0a2c3
"""
from alembic import op
import sqlalchemy as sa

revision = 'a5c7e9f1b3d4'
down_revision = 'f4b6d8e0a2c3'
branch_labels = None
depends_on = None


def upgrade():
    op.create_table('kss_order',
        sa.Column('id', sa.String(36), primary_key=True),
        sa.Column('app_id', sa.String(40), nullable=False),
        sa.Column('customer_id', sa.String(36), sa.ForeignKey('zos_customer.id', ondelete='SET NULL'), nullable=True),
        sa.Column('status', sa.String(16), nullable=False),
        sa.Column('lines', sa.JSON(), nullable=False),
        sa.Column('total_iqd', sa.Integer(), nullable=True),
        sa.Column('managers', sa.JSON(), nullable=False),
        sa.Column('contact', sa.JSON(), nullable=False),
        sa.Column('note', sa.Text(), nullable=True),
        sa.Column('customer_seen', sa.Integer(), nullable=False, server_default='0'),
        sa.Column('office_seen', sa.Integer(), nullable=False, server_default='0'),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('updated_at', sa.DateTime(timezone=True), nullable=False))
    op.create_index('ix_kss_order_app', 'kss_order', ['app_id'])
    op.create_index('ix_kss_order_customer', 'kss_order', ['customer_id'])
    op.create_table('kss_order_message',
        sa.Column('id', sa.String(36), primary_key=True),
        sa.Column('order_id', sa.String(36), sa.ForeignKey('kss_order.id', ondelete='CASCADE'), nullable=False),
        sa.Column('sender', sa.String(10), nullable=False),
        sa.Column('staff_id', sa.String(36), sa.ForeignKey('zos_staff.id', ondelete='SET NULL'), nullable=True),
        sa.Column('text', sa.Text(), nullable=False),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False))
    op.create_index('ix_kss_order_message_order', 'kss_order_message', ['order_id'])


def downgrade():
    op.drop_index('ix_kss_order_message_order', 'kss_order_message')
    op.drop_table('kss_order_message')
    op.drop_index('ix_kss_order_customer', 'kss_order')
    op.drop_index('ix_kss_order_app', 'kss_order')
    op.drop_table('kss_order')

"""Vehicle models and their 3D files are kept in the AirLink database, so the
catalog works without a Firebase connection and is part of backups.

Revision ID: e3a5c7e9f1b2
Revises: d2f4a6b8c0e1
"""
from alembic import op
import sqlalchemy as sa

revision = 'e3a5c7e9f1b2'
down_revision = 'd2f4a6b8c0e1'
branch_labels = None
depends_on = None


def upgrade():
    op.create_table('zos_vehicle_model',
        sa.Column('id', sa.String(120), primary_key=True),
        sa.Column('content', sa.JSON(), nullable=False),
        sa.Column('version', sa.Integer(), nullable=False))
    op.create_table('zos_vehicle_asset',
        sa.Column('id', sa.String(36), primary_key=True),
        sa.Column('content', sa.JSON(), nullable=False))
    op.create_table('zos_vehicle_file',
        sa.Column('asset_id', sa.String(36), sa.ForeignKey('zos_vehicle_asset.id', ondelete='CASCADE'),
                  primary_key=True),
        sa.Column('name', sa.String(200), primary_key=True),
        sa.Column('mime', sa.String(80), nullable=False),
        sa.Column('data', sa.LargeBinary(), nullable=False))


def downgrade():
    op.drop_table('zos_vehicle_file')
    op.drop_table('zos_vehicle_asset')
    op.drop_table('zos_vehicle_model')

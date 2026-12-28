"""Owner-managed AirLink advertisements and product photography."""
from alembic import op
import sqlalchemy as sa
revision = 'a6c8e0f2b4d6'
down_revision = 'd7f9b1c3e5a6'
branch_labels = None
depends_on = None


def upgrade():
    op.create_table('zos_advertisement',
        sa.Column('id', sa.String(36), primary_key=True),
        sa.Column('content', sa.JSON(), nullable=False),
        sa.Column('enabled', sa.Boolean(), nullable=False),
        sa.Column('claims_verified', sa.Boolean(), nullable=False),
        sa.Column('verification_note', sa.Text(), nullable=False),
        sa.Column('starts_at', sa.DateTime(timezone=True)),
        sa.Column('expires_at', sa.DateTime(timezone=True)),
        sa.Column('version', sa.Integer(), nullable=False),
        sa.Column('updated_by', sa.String(36), sa.ForeignKey('zos_staff.id', ondelete='SET NULL')),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('updated_at', sa.DateTime(timezone=True), nullable=False))
    op.create_table('zos_advertisement_asset',
        sa.Column('id', sa.String(36), primary_key=True),
        sa.Column('data', sa.LargeBinary(), nullable=False),
        sa.Column('mime', sa.String(32), nullable=False),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False))


def downgrade():
    op.drop_table('zos_advertisement_asset')
    op.drop_table('zos_advertisement')

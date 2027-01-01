"""Allow independently verified KSS customers to share an AirLink subscription."""
from alembic import op
import sqlalchemy as sa

revision = 'e9a1b3c5d7f0'
down_revision = 'd8f0a2b4c6e8'
branch_labels = None
depends_on = None


def upgrade():
    with op.batch_alter_table('kss_internet_link') as batch:
        batch.drop_constraint('uq_kss_internet_subscriber', type_='unique')
        batch.create_index('ix_kss_internet_subscriber', ['owner_id', 'subscriber_id'], unique=False)


def downgrade():
    links = sa.table('kss_internet_link', sa.column('owner_id'), sa.column('subscriber_id'))
    duplicate = op.get_bind().execute(sa.select(sa.literal(1)).select_from(links)
        .group_by(links.c.owner_id, links.c.subscriber_id).having(sa.func.count() > 1).limit(1)).first()
    if duplicate:
        raise RuntimeError('Multiple KSS accounts share an AirLink subscription. Disconnect extra links before downgrading.')
    with op.batch_alter_table('kss_internet_link') as batch:
        batch.drop_index('ix_kss_internet_subscriber')
        batch.create_unique_constraint('uq_kss_internet_subscriber', ['owner_id', 'subscriber_id'])

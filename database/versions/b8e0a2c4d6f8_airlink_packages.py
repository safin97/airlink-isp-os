"""AirLink Company monthly packages: the five package cards, and the kit offer's new title."""
import json
from datetime import datetime, timezone

from alembic import op
import sqlalchemy as sa

revision = 'b8e0a2c4d6f8'
down_revision = 'a6c8e0f2b4d6'
branch_labels = None
depends_on = None

EMPTY = {'en': '', 'ku': '', 'ckb': '', 'ar': ''}
FEATURED = {'en': 'Featured', 'ku': 'تایبەت', 'ckb': 'تایبەت', 'ar': 'مميّزة'}
# The packages and prices the owner gave on 2026-12-28. No speeds, no benefits.
PACKAGES = [
    ('8c1d3f52-1b0a-4d6e-9a41-5f0c7e2b9a01', 'Basic', 20000, 'blue', False),
    ('8c1d3f52-1b0a-4d6e-9a41-5f0c7e2b9a02', 'Plus', 25000, 'green', False),
    ('8c1d3f52-1b0a-4d6e-9a41-5f0c7e2b9a03', 'Pro', 32000, 'orange', True),
    ('8c1d3f52-1b0a-4d6e-9a41-5f0c7e2b9a04', 'Ultra', 40000, 'purple', False),
    ('8c1d3f52-1b0a-4d6e-9a41-5f0c7e2b9a05', 'Max', 50000, 'navy', False),
]
KIT_ID = '927a2a3e-4461-4ad0-9c55-e149e0616500'
OLD_TITLE = {'en': 'Home Internet Starter Package', 'ku': 'پاکێجا دەستپێکا ئینتەرنێتا مالێ',
             'ckb': 'پاکێجی دەستپێکی ئینتەرنێتی ماڵ', 'ar': 'باقة الإنترنت المنزلية المتكاملة'}
NEW_TITLE = {'en': 'Complete Internet Kit', 'ku': 'کیتا ئینتەرنێتێ یا تەمام',
             'ckb': 'کیتی تەواوی ئینتەرنێت', 'ar': 'عُدّة الإنترنت المتكاملة'}


def upgrade():
    package = op.create_table('zos_airlink_package',
        sa.Column('id', sa.String(36), primary_key=True),
        sa.Column('content', sa.JSON(), nullable=False),
        sa.Column('price_iqd', sa.Integer(), nullable=False),
        sa.Column('enabled', sa.Boolean(), nullable=False),
        sa.Column('sort', sa.Integer(), nullable=False),
        sa.Column('version', sa.Integer(), nullable=False),
        sa.Column('updated_by', sa.String(36), sa.ForeignKey('zos_staff.id', ondelete='SET NULL')),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('updated_at', sa.DateTime(timezone=True), nullable=False))
    stamp = datetime.now(timezone.utc)
    op.bulk_insert(package, [
        {'id': pid, 'price_iqd': price, 'enabled': True, 'sort': sort, 'version': 1,
         'created_at': stamp, 'updated_at': stamp,
         'content': {'name': {'en': name, 'ku': name, 'ckb': name, 'ar': name}, 'description': dict(EMPTY),
                     'benefits': [], 'color': color, 'icon': 'wifi', 'featured': featured,
                     'badge': dict(FEATURED) if featured else dict(EMPTY)}}
        for sort, (pid, name, price, color, featured) in enumerate(PACKAGES)])
    bind = op.get_bind()
    setting = sa.table('zos_setting', sa.column('key', sa.String), sa.column('value', sa.Text))
    op.bulk_insert(setting, [{'key': 'airlink_packages_seeded', 'value': '1'}])
    ad = sa.table('zos_advertisement', sa.column('id', sa.String), sa.column('content', sa.JSON),
                  sa.column('version', sa.Integer), sa.column('updated_at', sa.DateTime(timezone=True)))
    row = bind.execute(sa.select(ad.c.content, ad.c.version).where(ad.c.id == KIT_ID)).first()
    content = row[0] if row else None
    if isinstance(content, str):
        content = json.loads(content)
    if content and content.get('title') == OLD_TITLE:  # only when the owner has not renamed it
        bind.execute(ad.update().where(ad.c.id == KIT_ID).values(
            content={**content, 'title': NEW_TITLE}, version=row[1] + 1, updated_at=stamp))


def downgrade():
    op.execute(sa.text("DELETE FROM zos_setting WHERE key = 'airlink_packages_seeded'"))
    op.drop_table('zos_airlink_package')

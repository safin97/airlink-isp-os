"""AirLink Company: the offer "Complete Internet Kit" is now "Complete Internet Package",
and its 20 m cable gets the built-in cable picture.

The title changes only when the owner has not changed it, and the picture is
added only when the cable item still has no picture.

Revision ID: d2f4a6b8c0e1
Revises: c9e1f3a5b7d9
"""
import json
from datetime import datetime, timezone

from alembic import op
import sqlalchemy as sa

revision = 'd2f4a6b8c0e1'
down_revision = 'c9e1f3a5b7d9'
branch_labels = None
depends_on = None

KIT_ID = '927a2a3e-4461-4ad0-9c55-e149e0616500'
KIT_TITLE = {'en': 'Complete Internet Kit', 'ku': 'کیتا ئینتەرنێتێ یا تەمام',
             'ckb': 'کیتی تەواوی ئینتەرنێت', 'ar': 'عُدّة الإنترنت المتكاملة'}
PACKAGE_TITLE = {'en': 'Complete Internet Package', 'ku': 'پاکێجا ئینتەرنێتێ یا تەمام',
                 'ckb': 'پاکێجی تەواوی ئینتەرنێت', 'ar': 'باقة الإنترنت المتكاملة'}


CABLE_PICTURE = 'asset:ethernet-cable.png'


def change(old_title, new_title, old_picture, new_picture):
    bind = op.get_bind()
    ad = sa.table('zos_advertisement', sa.column('id', sa.String), sa.column('content', sa.JSON),
                  sa.column('version', sa.Integer), sa.column('updated_at', sa.DateTime(timezone=True)))
    row = bind.execute(sa.select(ad.c.content, ad.c.version).where(ad.c.id == KIT_ID)).first()
    content = row[0] if row else None
    if isinstance(content, str):
        content = json.loads(content)
    if not content:
        return
    changed = dict(content)
    if content.get('title') == old_title:
        changed['title'] = new_title
    changed['items'] = [
        {**item, 'image': new_picture}
        if item.get('unit') == 'm' and item.get('image', '') == old_picture else item
        for item in content.get('items', [])]
    if changed != content:
        bind.execute(ad.update().where(ad.c.id == KIT_ID).values(
            content=changed, version=row[1] + 1, updated_at=datetime.now(timezone.utc)))


def upgrade():
    change(KIT_TITLE, PACKAGE_TITLE, '', CABLE_PICTURE)


def downgrade():
    change(PACKAGE_TITLE, KIT_TITLE, CABLE_PICTURE, '')

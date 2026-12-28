"""AirLink Company: add the Complete Internet Kit offer where it is missing.

The offer was only created by hand on the development copy, so servers showed the
packages but no offer. This adds it once, switched on, with the content the owner
confirmed on 2026-12-28. A setting records that it ran, so an offer the owner deletes
later does not come back, and an existing offer (edited or not) is never changed.
"""
from datetime import datetime, timezone

from alembic import op
import sqlalchemy as sa

revision = 'c9e1f3a5b7d9'
down_revision = 'b8e0a2c4d6f8'
branch_labels = None
depends_on = None

KIT_ID = '927a2a3e-4461-4ad0-9c55-e149e0616500'
SEEDED = 'airlink_offer_seeded'
NOTE = 'Business owner confirmed the requested 65,000 IQD package and service claims in the KSS project conversation on 2026-12-28. Hardware identity checked against Ubiquiti LBE-M5-23 and Tenda F3 official datasheets. No numeric internet speed, installation inclusion, coverage guarantee or invented end date is advertised.'
OFFER = {'title': {'en': 'Complete Internet Kit',
           'ku': 'کیتا ئینتەرنێتێ یا تەمام',
           'ckb': 'کیتی تەواوی ئینتەرنێت',
           'ar': 'عُدّة الإنترنت المتكاملة'},
 'description': {'en': 'Everything you need to get connected.',
                 'ku': 'هەمی تشتێن پێدڤی بۆ گرێدانێ.',
                 'ckb': 'هەموو ئەوەی بۆ پەیوەستبوون پێویستتە.',
                 'ar': 'كل ما تحتاجه للاتصال.'},
 'price_iqd': 65000,
 'items': [{'name': {'en': 'Ubiquiti LiteBeam M5',
                     'ku': 'Ubiquiti LiteBeam M5',
                     'ckb': 'Ubiquiti LiteBeam M5',
                     'ar': 'Ubiquiti LiteBeam M5'},
            'quantity': 1,
            'unit': 'item',
            'image': 'asset:litebeam-m5.png'},
           {'name': {'en': 'Tenda F3 Wi-Fi Router',
                     'ku': 'ڕاوتەرا وایفایێ Tenda F3',
                     'ckb': 'ڕاوتەری وایفای Tenda F3',
                     'ar': 'راوتر Wi-Fi \u200fTenda F3'},
            'quantity': 1,
            'unit': 'item',
            'image': 'asset:tenda-f3.png'},
           {'name': {'en': 'Ethernet cable',
                     'ku': 'کەیبلا ئێثەرنێتێ',
                     'ckb': 'کێبڵی ئیثرنێت',
                     'ar': 'كابل إيثرنت'},
            'quantity': 20,
            'unit': 'm',
            'image': ''},
           {'name': {'en': 'Internet subscription',
                     'ku': 'بەشداربوونا ئینتەرنێتێ',
                     'ckb': 'بەشداری ئینتەرنێت',
                     'ar': 'اشتراك إنترنت'},
            'quantity': 1,
            'unit': 'month',
            'image': ''}]}


def upgrade():
    bind = op.get_bind()
    setting = sa.table('zos_setting', sa.column('key', sa.String), sa.column('value', sa.Text))
    if bind.execute(sa.select(setting.c.key).where(setting.c.key == SEEDED)).first():
        return
    ad = sa.table('zos_advertisement', sa.column('id', sa.String), sa.column('content', sa.JSON),
                  sa.column('enabled', sa.Boolean), sa.column('claims_verified', sa.Boolean),
                  sa.column('verification_note', sa.Text), sa.column('version', sa.Integer),
                  sa.column('created_at', sa.DateTime(timezone=True)), sa.column('updated_at', sa.DateTime(timezone=True)))
    if not bind.execute(sa.select(ad.c.id).where(ad.c.id == KIT_ID)).first():
        stamp = datetime.now(timezone.utc)
        op.bulk_insert(ad, [{'id': KIT_ID, 'content': OFFER, 'enabled': True, 'claims_verified': True,
                             'verification_note': NOTE, 'version': 1, 'created_at': stamp, 'updated_at': stamp}])
    op.bulk_insert(setting, [{'key': SEEDED, 'value': '1'}])


def downgrade():
    # Keeps the offer: it may have been edited since. Only forgets that it was added.
    op.execute(sa.text("DELETE FROM zos_setting WHERE key = 'airlink_offer_seeded'"))

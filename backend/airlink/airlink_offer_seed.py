"""Initial promotion, seeded explicitly after the business owner confirms terms."""
from .models import ZosAdvertisement, ZosAirLinkPackage, ZosSetting, now
DEFAULT_OFFER_ID = '927a2a3e-4461-4ad0-9c55-e149e0616500'

def text(en, ku, ckb, ar):
    return dict(en=en, ku=ku, ckb=ckb, ar=ar)

OLD_KIT_TITLE = text('Home Internet Starter Package', 'پاکێجا دەستپێکا ئینتەرنێتا مالێ', 'پاکێجی دەستپێکی ئینتەرنێتی ماڵ', 'باقة الإنترنت المنزلية المتكاملة')
KIT_TITLE = text('Complete Internet Kit', 'کیتا ئینتەرنێتێ یا تەمام', 'کیتی تەواوی ئینتەرنێت', 'عُدّة الإنترنت المتكاملة')
# The owner's name for the offer since 2026-12-28 (0.1.62).
PACKAGE_TITLE = text('Complete Internet Package', 'پاکێجا ئینتەرنێتێ یا تەمام', 'پاکێجی تەواوی ئینتەرنێت', 'باقة الإنترنت المتكاملة')

DEFAULT_OFFER = {
    'title': PACKAGE_TITLE,
    'description': text('Everything you need to get connected.', 'هەمی تشتێن پێدڤی بۆ گرێدانێ.', 'هەموو ئەوەی بۆ پەیوەستبوون پێویستتە.', 'كل ما تحتاجه للاتصال.'),
    'price_iqd': 65000,
    'items': [
        {'name': text('Ubiquiti LiteBeam M5', 'Ubiquiti LiteBeam M5', 'Ubiquiti LiteBeam M5', 'Ubiquiti LiteBeam M5'), 'quantity': 1, 'unit': 'item', 'image': 'asset:litebeam-m5.png'},
        {'name': text('Tenda F3 Wi-Fi Router', 'ڕاوتەرا وایفایێ Tenda F3', 'ڕاوتەری وایفای Tenda F3', 'راوتر Wi-Fi ‏Tenda F3'), 'quantity': 1, 'unit': 'item', 'image': 'asset:tenda-f3.png'},
        {'name': text('Ethernet cable', 'کەیبلا ئێثەرنێتێ', 'کێبڵی ئیثرنێت', 'كابل إيثرنت'), 'quantity': 20, 'unit': 'm', 'image': 'asset:ethernet-cable.png'},
        {'name': text('Internet subscription', 'بەشداربوونا ئینتەرنێتێ', 'بەشداری ئینتەرنێت', 'اشتراك إنترنت'), 'quantity': 1, 'unit': 'month', 'image': ''},
    ],
}

def seed_default(db, *, confirmed=False):
    row = db.get(ZosAdvertisement, DEFAULT_OFFER_ID)
    if row:
        return row
    row = ZosAdvertisement(id=DEFAULT_OFFER_ID, content=DEFAULT_OFFER, enabled=confirmed,
        claims_verified=confirmed, verification_note=(
            'Business owner confirmed the requested 65,000 IQD package and service claims in the KSS project conversation on 2026-12-28. '
            'Hardware identity checked against Ubiquiti LBE-M5-23 and Tenda F3 official datasheets. '
            'No numeric internet speed, installation inclusion, coverage guarantee or invented end date is advertised.' if confirmed else ''),
        version=1, created_at=now(), updated_at=now())
    db.add(row)
    db.commit()
    return row


# The five monthly packages and prices the owner gave on 2026-12-28. No speeds and
# no benefits: the owner adds verified benefits in the dashboard.
EMPTY = text('', '', '', '')
FEATURED = text('Featured', 'تایبەت', 'تایبەت', 'مميّزة')
DEFAULT_PACKAGES = [
    ('8c1d3f52-1b0a-4d6e-9a41-5f0c7e2b9a01', 'Basic', 20000, 'blue', False),
    ('8c1d3f52-1b0a-4d6e-9a41-5f0c7e2b9a02', 'Plus', 25000, 'green', False),
    ('8c1d3f52-1b0a-4d6e-9a41-5f0c7e2b9a03', 'Pro', 32000, 'orange', True),
    ('8c1d3f52-1b0a-4d6e-9a41-5f0c7e2b9a04', 'Ultra', 40000, 'purple', False),
    ('8c1d3f52-1b0a-4d6e-9a41-5f0c7e2b9a05', 'Max', 50000, 'navy', False),
]
PACKAGES_SEEDED = 'airlink_packages_seeded'


def package_content(name, color, featured):
    return {'name': text(name, name, name, name), 'description': dict(EMPTY), 'benefits': [],
            'color': color, 'icon': 'wifi', 'featured': featured,
            'badge': dict(FEATURED) if featured else dict(EMPTY)}


def seed_packages(db):
    """Adds the five packages once. Packages the owner deletes later are not added again."""
    if db.get(ZosSetting, PACKAGES_SEEDED):
        return False
    for sort, (package_id, name, price, color, featured) in enumerate(DEFAULT_PACKAGES):
        if not db.get(ZosAirLinkPackage, package_id):
            db.add(ZosAirLinkPackage(id=package_id, content=package_content(name, color, featured), price_iqd=price,
                                     enabled=True, sort=sort, version=1, created_at=now(), updated_at=now()))
    db.add(ZosSetting(key=PACKAGES_SEEDED, value='1'))
    db.commit()
    return True


def rename_kit(db):
    """The seeded offer is now called Complete Internet Package, unless the owner renamed it."""
    row = db.get(ZosAdvertisement, DEFAULT_OFFER_ID)
    if row and (row.content or {}).get('title') in (OLD_KIT_TITLE, KIT_TITLE):
        row.content = {**row.content, 'title': dict(PACKAGE_TITLE)}
        row.version += 1
        row.updated_at = now()
        db.commit()

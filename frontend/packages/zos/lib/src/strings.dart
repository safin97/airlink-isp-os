import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';
import 'ui_words.dart';
import 'error_words.dart';
import 'sorani_words.dart';

enum ZosLanguage {
  english('en', 'English', TextDirection.ltr),
  badini('ku', 'کوردی (بادینی)', TextDirection.rtl),
  arabic('ar', 'العربية', TextDirection.rtl),
  sorani('ckb', 'کوردی (سۆرانی)', TextDirection.rtl);

  const ZosLanguage(this.code, this.label, this.direction);
  final String code;
  final String label;
  final TextDirection direction;

  static ZosLanguage fromCode(String? code) =>
      values.firstWhere((l) => l.code == code, orElse: () => english);
}

/// Every KSS text in English, Kurdish Badini and Arabic.
/// Words shared with the KSS design use the design's own translations.
const zosWords = <String, List<String>>{
  "taxiuWhereTo": ["Where to?", "بۆ کیڤە؟", "إلى أين؟"],
  "taxiuChoosePickup": [
    "Choose pickup",
    "جهێ وەرگرتنێ دیاری بکە",
    "اختر موقع الانطلاق",
  ],
  "taxiuChooseRide": [
    "Choose your ride",
    "جۆرێ گەشتا خۆ هەلبژێرە",
    "اختر رحلتك",
  ],
  "taxiuChooseOnMap": [
    "Choose on map",
    "ل سەر نەخشەیێ دیاری بکە",
    "اختر على الخريطة",
  ],
  "taxiuSearchRecent": [
    "Search recent places",
    "ل جهێن دوماهی بگەڕێ",
    "ابحث في الأماكن الأخيرة",
  ],
  "taxiuRecentPlaces": ["Recent places", "جهێن دوماهی", "الأماكن الأخيرة"],
  "taxiuNoRecent": [
    "Your recent trip locations will appear here. Choose a point on the map to get started.",
    "جهێن گەشتێن تە یێن دوماهی دێ ل ڤێرێ دیار بن. بۆ دەستپێکرنێ جهەکی ل سەر نەخشەیێ هەلبژێرە.",
    "ستظهر مواقع رحلاتك الأخيرة هنا. اختر نقطة على الخريطة للبدء.",
  ],
  "taxiuNoMatches": [
    "No matching recent places. Choose on the map instead.",
    "چ جهێن دوماهی نەهاتنە دیتن. ل سەر نەخشەیێ دیاری بکە.",
    "لا توجد أماكن أخيرة مطابقة. اختر على الخريطة.",
  ],
  "taxiuFindRide": ["Find a ride", "گەشتەکێ بدۆزەڤە", "ابحث عن رحلة"],
  "taxiuRequest": ["Request Taxiu", "داخوازا Taxiu بکە", "اطلب Taxiu"],
  "taxiuEstimatedFare": ["Estimated fare", "کرێیا تخمینی", "الأجرة التقديرية"],
  "taxiuFutureTime": [
    "Choose a future pickup time.",
    "دەمەکێ داهاتی بۆ وەرگرتنێ هەلبژێرە.",
    "اختر وقت انطلاق في المستقبل.",
  ],
  "taxiu-standard": ["Everyday rides", "گەشتێن ڕۆژانە", "رحلات يومية"],
  "taxiu-comfort": ["Extra comfort", "ڕەحەتییا زێدەتر", "راحة إضافية"],
  "taxiu-van": ["Room for your group", "جه بۆ گرووپا تە", "مساحة لمجموعتك"],

  "busError0": [
    "Sign in with an assigned bus driver account.",
    "ب هەژمارا شوفێرێ پاسێ یا دیاریکری بچۆ ژوور.",
    "سجل الدخول بحساب سائق الحافلة المخصص.",
  ],
  "busError1": [
    "Your assigned bus is unavailable.",
    "پاسا تە یا دیاریکری بەردەست نینە.",
    "حافلتك المخصصة غير متاحة.",
  ],
  "busError2": [
    "Scan a KSS bus reservation QR code.",
    "کۆدێ QR یێ ڤەگرتنا پاسا KSS بسکێنە.",
    "امسح رمز QR لحجز حافلة KSS.",
  ],
  "busError3": [
    "Ticket not found for your assigned bus.",
    "بلیت بۆ پاسا تە نەهاتە دیتن.",
    "لم يتم العثور على التذكرة لحافلتك المخصصة.",
  ],
  "busError4": [
    "Ticket changed or already used. Scan it again.",
    "بلیت هاتە گوهارتن یان بکارئینان. دووبارە بسکێنە.",
    "تغيرت التذكرة أو استُخدمت بالفعل. امسحها مجدداً.",
  ],
  "busError5": [
    "This ticket is outside the boarding window.",
    "ئەڤ بلیتە ل دەرڤەی دەمێ سواربوونێ یە.",
    "هذه التذكرة خارج وقت الصعود المسموح.",
  ],
  "busError6": [
    "Confirm cash received before boarding this unpaid ticket.",
    "وەرگرتنا نەقدی پشتڕاست بکە بەری سواربوونێ ب ڤێ بلیتا نەدراوی.",
    "أكد استلام النقد قبل الصعود بهذه التذكرة غير المدفوعة.",
  ],

  "busTickets": ["Bus tickets", "بلیتێن پاسێ", "تذاكر الحافلة"],
  "busTicketReviewNote": [
    "Review the journey, passengers and payment before confirming boarding.",
    "گەشت، گەشتیار و پارەدانێ پشکنە بەری پشتڕاستکرنا سواربوونێ.",
    "راجع الرحلة والركاب والدفع قبل تأكيد الصعود.",
  ],
  "scanBusTicket": ["Scan ticket QR", "کۆدێ بلیتێ بسکێنە", "مسح رمز التذكرة"],
  "checkBusTicket": ["Check ticket", "بلیتێ بپشکنە", "فحص التذكرة"],
  "confirmBoarding": [
    "Confirm boarding",
    "سواربوونێ پشتڕاست بکە",
    "تأكيد الصعود",
  ],
  "ticketQrText": [
    "Ticket QR contents",
    "ناڤەڕۆکا کۆدێ بلیتێ",
    "محتوى رمز التذكرة",
  ],
  "ticketSeat": ["Seat", "کورسی", "المقعد"],
  "ticketWalletPaid": [
    "Paid with KSS Wallet",
    "ب جزدانێ KSS هاتە دان",
    "مدفوعة بمحفظة KSS",
  ],
  "ticketCashRecorded": [
    "Cash receipt recorded",
    "وەرگرتنا نەقدی هاتە تۆمارکرن",
    "تم تسجيل استلام النقد",
  ],
  "ticketCashDue": [
    "Cash payment due",
    "پارەدانا نەقدی پێدڤییە",
    "الدفع النقدي مستحق",
  ],
  "ticketCashConfirm": [
    "I received the full amount in cash",
    "من بڕێ پارەی تەمام ب نەقدی وەرگرت",
    "استلمت المبلغ كاملاً نقداً",
  ],
  "ticketBoarded": [
    "Boarding confirmed",
    "سواربوون هاتە پشتڕاستکرن",
    "تم تأكيد الصعود",
  ],
  "ticketUnavailable": [
    "This ticket cannot be boarded now. Check its status and departure time.",
    "ئەڤ بلیتە نوکە بۆ سواربوونێ نابیت. ڕەوش و دەمێ ڕێکەفتنێ بپشکنە.",
    "لا يمكن استخدام هذه التذكرة للصعود الآن. تحقق من حالتها ووقت المغادرة.",
  ],
  "assignedDepartures": [
    "Your bus departures",
    "ڕێکەفتنێن پاسا تە",
    "مغادرات حافلتك",
  ],
  "noAssignedDepartures": [
    "No departures assigned for the next seven days.",
    "بۆ حەفت ڕۆژێن بهێن چ گەشت نەهاتینە دیاریکرن.",
    "لا توجد مغادرات مخصصة للأيام السبعة القادمة.",
  ],
  "enterTicketManually": [
    "Enter ticket manually",
    "بلیتێ ب دەستی بنڤیسە",
    "إدخال التذكرة يدوياً",
  ],

  'driverPhoto': ['Driver photo', 'وێنێ شوفێری', 'صورة السائق'],
  "ride-standard": ["Standard", "ئاسایی", "عادي"],
  "ride-comfort": ["Comfort", "ڕەحەت", "مريح"],
  "ride-van": ["Van", "ڤان", "فان"],
  "scheduleRide": ["Schedule ride", "دەمێ گەشتێ دیاری بکە", "جدولة الرحلة"],
  "scheduledRide": ["Scheduled ride", "گەشتا دیاریکری", "رحلة مجدولة"],
  "instantRide": ["Ride now", "نوکە گەشت بکە", "رحلة الآن"],
  "cash": ["Cash", "نەقد", "نقداً"],
  "walletPayment": ["KSS Wallet", "جزدانێ KSS", "محفظة KSS"],
  "tripChat": ["Trip chat", "گفتوگۆیا گەشتێ", "محادثة الرحلة"],
  "shareTrip": ["Share trip", "گەشتێ پشکدار بکە", "مشاركة الرحلة"],
  "tripLinkCopied": [
    "Trip link copied. Expires in 4 hours.",
    "لینکێ گەشتێ هاتە کۆپیکرن. پشتی ٤ دەمژمێران ب دوماهی دێت.",
    "تم نسخ رابط الرحلة. ينتهي بعد 4 ساعات.",
  ],
  "arrivalEstimate": [
    "Estimated arrival",
    "دەمێ گەهشتنێ یێ تخمینی",
    "الوصول المتوقع",
  ],
  "minutes": ["min", "خولەک", "دقيقة"],

  // key: [English, Badini, Arabic]
  'apps': ['Sections & Apps', 'بەش و ئەپ', 'الأقسام والتطبيقات'],
  'advertisements': [
    'Advertisement & Offers',
    'ڕیکلام و پێشکێش',
    'الإعلانات والعروض',
  ],
  'liveMap': ['Live map', 'نەخشێ ڕاستەوخۆ', 'الخريطة المباشرة'],
  'vehicleModels': [
    'Vehicle Models & 3D Icons',
    'مودێلێن ترۆمبێلان و ئایکۆنێن سێ ڕەهەندی',
    'موديلات المركبات وأيقونات ثلاثية الأبعاد',
  ],
  'permission_vehicle_models': [
    'View vehicle models',
    'دیتنا مودێلێن ترۆمبێلان',
    'عرض موديلات المركبات',
  ],
  'permission_wallet_withdrawals': [
    'Process cash withdrawals',
    'ئەنجامدانا ڤەکێشانا پارەی',
    'تنفيذ السحب النقدي',
  ],
  'permission_edit_vehicle_models': [
    'Manage vehicle models & assets',
    'رێڤەبرنا مودێلێن ترۆمبێلان',
    'إدارة موديلات المركبات وملفاتها',
  ],
  'busLiveMap': [
    'Bus live map',
    'نەخشێ ڕاستەوخۆ یا پاسان',
    'خريطة الحافلات المباشرة',
  ],
  'liveBusCount': [
    'Live buses: {count}',
    'پاسێن ڕاستەوخۆ: {count}',
    'حافلات مباشرة: {count}',
  ],
  'noLiveBuses': [
    'No bus is sending its GPS right now.',
    'نوکە چ پاس GPS یا خۆ نافرێکەت.',
    'لا توجد حافلة ترسل موقعها الآن.',
  ],
  'busMapOffline': [
    'Bus locations are unavailable. Reconnecting…',
    'جهێن پاسان بەردەست نینن. پەیوەندی دووبارە دهێتە کرن…',
    'مواقع الحافلات غير متاحة. جارٍ إعادة الاتصال…',
  ],
  'orders': ['Orders', 'داخوازی', 'الطلبات'],
  'drivers': ['Drivers', 'شوفێر', 'السائقون'],
  'prices': ['Prices', 'بها', 'الأسعار'],
  'dayMode': ['Day mode', 'شێوازێ ڕۆژێ', 'الوضع النهاري'],
  'nightMode': ['Night mode', 'شێوازێ شەڤێ', 'الوضع الليلي'],
  'language': ['Language', 'زمان', 'اللغة'],
  'free': ['Free', 'ڤالا', 'متاح'],
  'onTrip': ['On a trip', 'د گەشتێ دا', 'في رحلة'],
  'stopped': ['Stopped', 'ڕاوەستاندی', 'موقوف'],
  'freeLong': [
    'Free and waiting for an order',
    'ڤالایە و چاڤەڕێی داخوازییەکێ یە',
    'متاح وينتظر طلباً',
  ],
  'onTripLong': [
    'Driving a customer now',
    'نوکە کڕیارەکێ دگەهینیت',
    'يوصل زبوناً الآن',
  ],
  'stoppedLong': [
    'Stopped, gets no orders',
    'ڕاوەستاندییە، چ داخوازی بۆ ناهێن',
    'موقوف، لا تصله طلبات',
  ],
  'connecting': [
    'Connecting to the KSS server…',
    'پەیوەندی دگەل سێرڤەرێ KSS دهێتە کرن…',
    'جارٍ الاتصال بخادم KSS…',
  ],
  'offline': [
    'The KSS server is not connected yet. Taxis appear here when it runs.',
    'سێرڤەرێ KSS هێشتا نەهاتییە گرێدان. تاکسی دێ ل ڤێرێ دیار بن دەمێ ئەو کار دکەت.',
    'خادم KSS غير متصل بعد. ستظهر سيارات التاكسي هنا عند تشغيله.',
  ],
  'noCars': [
    'No taxi is sending its GPS right now.',
    'نوکە چ تاکسی GPS یا خۆ نافرێکەت.',
    'لا توجد سيارة ترسل موقعها الآن.',
  ],
  'phone': ['Phone', 'تەلەفۆن', 'الهاتف'],
  'close': ['Close', 'داخستن', 'إغلاق'],
  'lastGps': ['Last GPS', 'دوماهیک GPS', 'آخر موقع'],
  'taxiOrders': ['Taxi orders', 'داخوازیێن تاکسیێ', 'طلبات التاكسي'],
  'newOrders': ['New orders', 'داخوازیێن نوی', 'طلبات جديدة'],
  'finished': ['Finished', 'ب دوماهی هاتین', 'المنتهية'],
  'noNewOrders': [
    'No new orders right now.',
    'نوکە چ داخوازیێن نوی نینن.',
    'لا توجد طلبات جديدة الآن.',
  ],
  'nothingHere': ['Nothing here yet.', 'هێشتا چ تشت نینە.', 'لا شيء هنا بعد.'],
  'to': ['to', 'بۆ', 'إلى'],
  'km': ['km', 'کم', 'كم'],
  'sendCar': ['Send car', 'ترۆمبێلێ بهنێرە', 'أرسل سيارة'],
  'pickCar': ['Pick a car', 'ترۆمبێلەکێ هەلبژێرە', 'اختر سيارة'],
  'nearest': ['nearest', 'نێزیکترین', 'الأقرب'],
  'noFreeCar': [
    'No free car now',
    'نوکە چ ترۆمبێلێن ڤالا نینن',
    'لا توجد سيارة متاحة الآن',
  ],
  'waitingFor': [
    'Waiting for {name} to accept',
    'چاڤەڕێی {name} یە کو قەبویل بکەت',
    'بانتظار قبول {name}',
  ],
  'onTheWay': [
    '{name} is on the way',
    '{name} د ڕێکێ دایە',
    '{name} في الطريق',
  ],
  'driving': [
    '{name} is driving the customer',
    '{name} کڕیاری دگەهینیت',
    '{name} يوصل الزبون',
  ],
  'done': ['Done', 'ب دوماهی هات', 'انتهت'],
  'cancelled': ['Cancelled', 'هاتە بەتالکرن', 'أُلغي'],
  'cancel': ['Cancel order', 'داخوازیێ بەتال بکە', 'ألغِ الطلب'],
  'cancelAsk': [
    'Cancel order {n}?',
    'داخوازیا {n} بەتال بکەی؟',
    'إلغاء الطلب {n}؟',
  ],
  'keep': ['Keep order', 'داخوازیێ بهێلە', 'أبقِ الطلب'],
  'sendFailed': [
    'Could not send the car',
    'نەشیا ترۆمبێلێ بهنێریت',
    'تعذّر إرسال السيارة',
  ],
  'cancelFailed': [
    'Could not cancel the order',
    'نەشیا داخوازیێ بەتال بکەت',
    'تعذّر إلغاء الطلب',
  ],
  'ordersOffline': [
    'Could not read the orders. Trying again…',
    'نەشیا داخوازیان بخوینیت. دێ دووبارە هێتە تاقیکرن…',
    'تعذّرت قراءة الطلبات. جارٍ إعادة المحاولة…',
  ],
  'driverAccounts': ['Driver accounts', 'ئەکاونتێن شوفێران', 'حسابات السائقين'],
  'waitingYes': [
    'Waiting for your yes',
    'چاڤەڕێی ڕازیبوونا تە نە',
    'بانتظار موافقتك',
  ],
  'noWaiting': [
    'No new drivers are waiting.',
    'چ شوفێرێن نوی ل چاڤەڕێیێ نینن.',
    'لا يوجد سائقون جدد بالانتظار.',
  ],
  'yourDrivers': ['Your drivers', 'شوفێرێن تە', 'سائقوك'],
  'noDrivers': [
    'No drivers yet.',
    'هێشتا چ شوفێر نینن.',
    'لا يوجد سائقون بعد.',
  ],
  'refuse': ['Refuse', 'ڕەت بکە', 'رفض'],
  'acceptDriver': ['Accept driver', 'شوفێری پەسەند بکە', 'قبول السائق'],
  'canWork': ['Can work', 'دشێت کار بکەت', 'يمكنه العمل'],
  'accountStopped': ['Account stopped', 'ئەکاونت ڕاوەستاندییە', 'الحساب موقوف'],
  'refused': ['Refused', 'هاتە ڕەتکرن', 'مرفوض'],
  'turnOn': ['Turn on', 'چالاک بکە', 'تفعيل'],
  'stop': ['Stop', 'ڕاوەستینە', 'إيقاف'],
  'firstSignIn': [
    'Has not signed in yet',
    'هێشتا نەچوویە ژوور',
    'لم يسجّل الدخول بعد',
  ],
  'makeAccount': [
    'Make a driver account',
    'ئەکاونتێ شوفێری چێکە',
    'إنشاء حساب سائق',
  ],
  'driverName': ['Driver name', 'ناڤێ شوفێری', 'اسم السائق'],
  'phoneNumber': ['Phone number', 'ژمارا تەلەفۆنێ', 'رقم الهاتف'],
  'car': ['Car', 'ترۆمبێل', 'السيارة'],
  'plate': ['Plate number', 'ژمارا تابلۆیێ', 'رقم اللوحة'],
  'firstPassword': [
    'First password',
    'پەیڤا نهێنی یا ئێکێ',
    'كلمة المرور الأولى',
  ],
  'makeButton': ['Make account', 'ئەکاونتی چێکە', 'إنشاء الحساب'],
  'makeNote': [
    'The driver signs in with the phone number and changes the password the first time.',
    'شوفێر ب ژمارا تەلەفۆنێ دچیتە ژوور و جارا ئێکێ پەیڤا نهێنی دگوهۆڕیت.',
    'يدخل السائق برقم الهاتف ويغيّر كلمة المرور في أول مرة.',
  ],
  'required': ['Fill in this field', 'ڤێ خانێ پڕ بکە', 'املأ هذا الحقل'],
  'badPhone': [
    'Enter 7–20 digits',
    '7–20 ژمارەیان بنڤیسە',
    'أدخل من 7 إلى 20 رقماً',
  ],
  'shortPassword': [
    'Use at least 8 characters',
    'بلا کێمتر ژ 8 پیتان نەبیت',
    'استخدم 8 أحرف على الأقل',
  ],
  'made': [
    'Account made. {name} signs in with {phone}.',
    'ئەکاونت هاتە چێکرن. {name} ب {phone} دچیتە ژوور.',
    'تم إنشاء الحساب. يدخل {name} بالرقم {phone}.',
  ],
  'makeFailed': [
    'Could not make the account',
    'نەشیا ئەکاونتی چێکەت',
    'تعذّر إنشاء الحساب',
  ],
  'actionFailed': [
    'Could not change the account',
    'نەشیا ئەکاونتی بگوهۆڕیت',
    'تعذّر تغيير الحساب',
  ],
  'stopAsk': ['Stop {name}?', '{name} ڕاوەستینی؟', 'إيقاف {name}؟'],
  'stopNote': [
    'The driver is signed out and gets no orders until you turn the account on.',
    'شوفێر دێ ژ ئەکاونتی دەرکەڤیت و چ داخوازی بۆ ناهێن هەتا تو ئەکاونتی چالاک دکەی.',
    'يُسجَّل خروج السائق ولا تصله طلبات حتى تفعّل الحساب.',
  ],
  'refuseAsk': ['Refuse {name}?', '{name} ڕەت بکەی؟', 'رفض {name}؟'],
  'no': ['No', 'نەخێر', 'لا'],
  'driversOffline': [
    'Could not read the drivers. Trying again…',
    'نەشیا شوفێران بخوینیت. دێ دووبارە هێتە تاقیکرن…',
    'تعذّرت قراءة السائقين. جارٍ إعادة المحاولة…',
  ],
  'taxiPrices': ['Taxi prices', 'بهایێن تاکسیێ', 'أسعار التاكسي'],
  'taxiPricesTab': ['Taxi', 'تاکسی', 'تاكسي'],
  'busPricesTab': ['Bus', 'پاس', 'حافلة'],
  'busPrices': ['Bus prices', 'بهایێن پاسێ', 'أسعار الحافلات'],
  'busPricesNote': [
    'Set a fare per passenger for each bus line. The same fare applies going and coming back.',
    'بهایەکی بۆ هەر سەرنشینەکی بۆ هەر هێلەکا پاسێ دیار بکە. هەمان بها بۆ چوون و زڤڕینێیە.',
    'حدد أجرة لكل راكب لكل خط حافلة. تطبق الأجرة نفسها في الذهاب والعودة.',
  ],
  'busPricesNoLines': [
    'Add a bus line on the Bus lines page first.',
    'بەری هەر تشتەکی هێلەکا پاسێ ل پەڕا هێلێن پاسان زێدە بکە.',
    'أضف خطاً في صفحة خطوط الحافلات أولاً.',
  ],
  'busFareAmount': [
    'Fare per passenger',
    'بها بۆ هەر سەرنشینەکی',
    'أجرة الراكب',
  ],
  'busFareBlank': [
    'Leave blank if the fare is not set.',
    'ئەگەر بها نەهاتبیتە دان، ڤاڵا بهێلە.',
    'اتركه فارغاً إذا لم تُحدد الأجرة.',
  ],
  'busFareEach': [
    '{fare} per passenger',
    '{fare} بۆ هەر سەرنشینەکی',
    '{fare} لكل راكب',
  ],
  'busFareUnset': [
    'Fare not set yet',
    'هێشتا بها نەهاتییە دان',
    'لم تُحدد الأجرة بعد',
  ],
  'saveBusFare': ['Save fare', 'بها پاشەکەفت بکە', 'حفظ الأجرة'],
  'busFareSaved': [
    'Saved. Customers now see this fare.',
    'هاتە پاشەکەفتکرن. کڕیار نوکە ڤی بهایی دبینن.',
    'تم الحفظ. يرى الزبائن هذه الأجرة الآن.',
  ],
  'busFareNotSaved': [
    'Fare changes are not saved yet.',
    'گوهۆڕینێن بهایی هێشتا نەهاتینە پاشەکەفتکرن.',
    'لم تُحفظ تغييرات الأجرة بعد.',
  ],
  'startPrice': ['Start price', 'بهایێ دەستپێکێ', 'سعر البداية'],
  'startHint': [
    'Added to every trip',
    'ل سەر هەر گەشتەکێ زێدە دبیت',
    'يضاف إلى كل رحلة',
  ],
  'perKm': ['Price per km', 'بهایێ هەر کیلۆمەترەکێ', 'سعر الكيلومتر'],
  'perKmHint': [
    'Added for each kilometre',
    'بۆ هەر کیلۆمەترەکێ زێدە دبیت',
    'يضاف عن كل كيلومتر',
  ],
  'minimum': ['Minimum price', 'کێمترین بها', 'أقل سعر'],
  'minimumHint': [
    'No trip costs less than this',
    'چ گەشت ژ ڤی بهایی کێمتر نابیت',
    'لا توجد رحلة بأقل من هذا السعر',
  ],
  'currency': ['Currency', 'دراڤ', 'العملة'],
  'currencyHint': [
    'Shown next to every price',
    'ل تەنشت هەر بهایەکێ دیار دبیت',
    'تظهر بجانب كل سعر',
  ],
  'savePrices': ['Save prices', 'بهایان پاشەکەفت بکە', 'حفظ الأسعار'],
  'pricesSaved': [
    'Saved. New orders use these prices.',
    'هاتە پاشەکەفتکرن. داخوازیێن نوی ڤان بهایان بکاردئینن.',
    'تم الحفظ. الطلبات الجديدة تستخدم هذه الأسعار.',
  ],
  'notSaved': [
    'Not saved yet. Orders still use the old prices.',
    'هێشتا پاشەکەفت نەبوویە. داخوازی هێشتا بهایێن کەڤن بکاردئینن.',
    'لم يُحفظ بعد. الطلبات ما زالت تستخدم الأسعار القديمة.',
  ],
  'saveFailed': [
    'Could not save the prices',
    'نەشیا بهایان پاشەکەفت بکەت',
    'تعذّر حفظ الأسعار',
  ],
  'pricesOffline': [
    'Could not read the prices.',
    'نەشیا بهایان بخوینیت.',
    'تعذّرت قراءة الأسعار.',
  ],
  'tryAgain': ['Try again', 'دووبارە تاقی بکە', 'أعد المحاولة'],
  'wholeNumber': [
    'Enter a whole number from 0 to 10,000,000',
    'ژمارەیەکا تەمام ژ 0 هەتا 10,000,000 بنڤیسە',
    'أدخل رقماً صحيحاً من 0 إلى 10,000,000',
  ],
  'testTrip': ['Test a trip', 'گەشتەکێ تاقی بکە', 'جرّب رحلة'],
  'distance': ['Distance: {km} km', 'دووراتی: {km} کم', 'المسافة: {km} كم'],
  'sum': ['Sum', 'کۆم', 'المجموع'],
  'customerPays': ['Customer pays', 'کڕیار ددەت', 'يدفع الزبون'],
  'shortTrip': [
    'Short trip: the customer pays the minimum price.',
    'گەشتا کورت: کڕیار کێمترین بهای ددەت.',
    'رحلة قصيرة: يدفع الزبون أقل سعر.',
  ],
  'fullSum': [
    'The customer pays the full sum.',
    'کڕیار هەمی کۆمێ ددەت.',
    'يدفع الزبون المجموع كاملاً.',
  ],
  'otherTrips': ['Other trips', 'گەشتێن دی', 'رحلات أخرى'],
  'minimumPrice': ['minimum price', 'کێمترین بها', 'أقل سعر'],
  'zosName': [
    'Kurdistan Smart Services',
    'خزمەتگوزاریێن زیرەک یێن کوردستانێ',
    'خدمات كردستان الذكية',
  ],
  'save': ['Save', 'پاشەکەفت بکە', 'حفظ'],
  'failed': ['That did not work', 'سەرنەکەفت', 'لم ينجح ذلك'],
  'serverDown': [
    'Cannot reach the KSS server. Check the internet and try again.',
    'نەشێین بگەهینە سێرڤەرێ KSS. ئینتەرنێتێ بپشکنە و دووبارە تاقی بکە.',
    'تعذّر الوصول إلى خادم KSS. تحقّق من الإنترنت وأعد المحاولة.',
  ],
  'username': ['Username', 'ناڤێ بکارهێنەری', 'اسم المستخدم'],
  'usernameHint': [
    '3–32 letters or digits; dots, dashes and _ are allowed',
    '3–32 پیت یان ژمارە؛ خال، - و _ دبن',
    'من 3 إلى 32 حرفاً أو رقماً؛ يُسمح بالنقطة و - و _',
  ],
  'showPassword': [
    'Show password',
    'پەیڤا نهێنی نیشان بدە',
    'إظهار كلمة المرور',
  ],
  'hidePassword': ['Hide password', 'پەیڤا نهێنی ڤەشێرە', 'إخفاء كلمة المرور'],
  'password': ['Password', 'پەیڤا نهێنی', 'كلمة المرور'],
  'passwordHint': [
    'At least 8 characters',
    'بلا کێمتر ژ 8 پیتان نەبیت',
    '8 أحرف على الأقل',
  ],
  'currentPassword': [
    'Current password',
    'پەیڤا نهێنی یا نوکە',
    'كلمة المرور الحالية',
  ],
  'newPassword': ['New password', 'پەیڤا نهێنی یا نوی', 'كلمة المرور الجديدة'],
  'passwordAgain': [
    'New password again',
    'دووبارە پەیڤا نهێنی یا نوی',
    'كلمة المرور الجديدة مرة أخرى',
  ],
  'passwordsDiffer': [
    'The two passwords are not the same',
    'هەردوو پەیڤێن نهێنی نە وەک ئێکن',
    'كلمتا المرور غير متطابقتين',
  ],
  'savePassword': [
    'Save password',
    'پەیڤا نهێنی پاشەکەفت بکە',
    'حفظ كلمة المرور',
  ],
  'passwordSaved': [
    'Password saved',
    'پەیڤا نهێنی هاتە پاشەکەفتکرن',
    'تم حفظ كلمة المرور',
  ],
  'changePassword': [
    'Change password',
    'پەیڤا نهێنی بگوهۆڕە',
    'تغيير كلمة المرور',
  ],
  'signIn': ['Sign in', 'بچۆ ژوور', 'تسجيل الدخول'],
  'signingIn': ['Signing in…', 'دچیتە ژوور…', 'جارٍ الدخول…'],
  'signOut': ['Sign out', 'دەرکەفتن', 'تسجيل الخروج'],
  'myAccount': ['My account', 'ئەکاونتێ من', 'حسابي'],
  'yourName': ['Your name', 'ناڤێ تە', 'اسمك'],
  'fullName': ['Full name', 'ناڤێ تەمام', 'الاسم الكامل'],
  'officeTitle': ['KSS office', 'نڤیسینگەها KSS', 'مكتب KSS'],
  'adminTitle': ['KSS admin panel', 'پانێلا ئەدمینێ KSS', 'لوحة إدارة KSS'],
  'adminSubtitle': [
    'For the KSS owner only. Control accounts, access, drivers, prices, buses, apps and offers.',
    'تنێ بۆ خودانێ KSS. کۆنترۆلا ئەکاونت، دەستهەلاتێ، شوفێران، بهایان، پاسان، ئەپان و ئۆفەران بکە.',
    'لمالك KSS فقط. تحكّم بالحسابات والصلاحيات والسائقين والأسعار والحافلات والتطبيقات والعروض.',
  ],
  'overview': ['Overview', 'گشتی', 'نظرة عامة'],
  'adminOverviewNote': [
    'Everything you control in KSS. Press a card to open it.',
    'هەر تشتێ تو ل KSS کۆنترۆل دکەی. ل سەر کارتەکێ بدە دا ڤەبیت.',
    'كل ما تتحكم به في KSS. اضغط على بطاقة لفتحها.',
  ],
  'adminManagers': ['Managers', 'ڕێڤەبەر', 'المدراء'],
  'adminViewers': ['View only', 'تنێ دیتن', 'عرض فقط'],
  'adminBusDrivers': ['Bus drivers', 'شوفێرێن پاسان', 'سائقو الحافلات'],
  'adminTaxiDrivers': ['Taxi drivers', 'شوفێرێن تاکسیان', 'سائقو التاكسي'],
  'adminWaiting': ['{count} waiting', '{count} چاڤەڕێ', '{count} بانتظار'],
  'adminOpenOrders': ['Open orders', 'داخوازیێن ڤەکری', 'الطلبات المفتوحة'],
  'adminPrices': ['Taxi prices', 'بهایێن تاکسی', 'أسعار التاكسي'],
  'adminPriceLine': [
    'Start {start} · per km {km} · minimum {min}',
    'دەستپێک {start} · هەر کم {km} · کێمترین {min}',
    'البداية {start} · لكل كم {km} · الحد الأدنى {min}',
  ],
  'adminBusLines': ['Bus lines', 'هێلێن پاسان', 'خطوط الحافلات'],
  'adminApps': ['Apps & items', 'ئەپ و کاڵا', 'التطبيقات والمنتجات'],
  'adminOffers': [
    'AirLink offers & ads',
    'ئۆفەر و ڕێکلامێن AirLink',
    'عروض وإعلانات AirLink',
  ],
  'adminOpen': ['Open', 'ڤەکە', 'فتح'],
  'adminSettings': [
    'Gmail sign-in and email settings are in Accounts.',
    'ڕێکخستنێن چوونا ژوور ب Gmail و ئیمەیلێ د «ئەکاونت» دا نە.',
    'إعدادات الدخول بـ Gmail والبريد موجودة في «الحسابات».',
  ],
  'officeSubtitle': [
    'Sign in with your KSS account. AirLink OS accounts do not work here.',
    'ب ئەکاونتێ خۆ یێ KSS بچۆ ژوور. ئەکاونتێن AirLink OS ل ڤێرێ کار ناکەن.',
    'سجّل الدخول بحساب KSS. حسابات AirLink OS لا تعمل هنا.',
  ],
  'askOwner': [
    'No account? Ask the KSS owner to make one for you.',
    'ئەکاونت نینە؟ داخوازێ ژ خودانێ KSS بکە بۆ تە چێکەت.',
    'ليس لديك حساب؟ اطلب من مالك KSS إنشاء حساب لك.',
  ],
  'setupTitle': ['Make the KSS owner', 'خودانێ KSS چێکە', 'إنشاء مالك KSS'],
  'setupSubtitle': [
    'Only once. The owner has full access and makes every other account.',
    'تەنێ جارەکێ. خودان هەمی دەستهەلاتان هەیە و هەمی ئەکاونتێن دی چێدکەت.',
    'مرة واحدة فقط. للمالك كل الصلاحيات وهو ينشئ كل الحسابات الأخرى.',
  ],
  'setupAirLink': [
    '1. Prove you are the AirLink OS owner',
    '1. نیشان بدە کو تو خودانێ AirLink OS ی',
    '1. أثبت أنك مالك AirLink OS',
  ],
  'setupZos': [
    '2. Your new KSS owner account',
    '2. ئەکاونتێ تە یێ نوی یێ خودانێ KSS',
    '2. حساب مالك KSS الجديد',
  ],
  'airlinkUsername': [
    'AirLink OS owner username',
    'ناڤێ بکارهێنەری یێ خودانێ AirLink OS',
    'اسم مستخدم مالك AirLink OS',
  ],
  'airlinkPassword': [
    'AirLink OS owner password',
    'پەیڤا نهێنی یا خودانێ AirLink OS',
    'كلمة مرور مالك AirLink OS',
  ],
  'setupButton': [
    'Make the owner account',
    'ئەکاونتێ خودانی چێکە',
    'إنشاء حساب المالك',
  ],
  'newPasswordTitle': [
    'Choose your own password',
    'پەیڤا نهێنی یا خۆ هەلبژێرە',
    'اختر كلمة مرورك',
  ],
  'newPasswordSubtitle': [
    'Welcome, {name}. Change the first password before you start.',
    'بخێر بێی {name}. بەری دەستپێکرنێ پەیڤا نهێنی یا ئێکێ بگوهۆڕە.',
    'أهلاً {name}. غيّر كلمة المرور الأولى قبل البدء.',
  ],
  'noPages': [
    'The owner has not given this account any page yet.',
    'خودانی هێشتا چ پەڕ نەدایە ڤی ئەکاونتی.',
    'لم يمنح المالك هذا الحساب أي صفحة بعد.',
  ],
  'accounts': ['Accounts', 'ئەکاونت', 'الحسابات'],
  'officeAccounts': [
    'Office accounts',
    'ئەکاونتێن نڤیسینگەهێ',
    'حسابات المكتب',
  ],
  'officeAccountsNote': [
    'Choose office permissions and assign each bus driver to a bus.',
    'دەستهەلاتێن نڤیسینگەهێ هەلبژێرە و بۆ هەر شوفێرێ پاسێ پاسەکێ دیار بکە.',
    'اختر صلاحيات المكتب وخصص حافلة لكل سائق حافلة.',
  ],
  'role_owner': ['Owner', 'خودان', 'المالك'],
  'role_manager': ['Manager', 'ڕێڤەبەر', 'مدير'],
  'role_viewer': ['View only', 'تەنێ دیتن', 'عرض فقط'],
  'role_driver': ['Driver', 'شوفێر', 'سائق'],
  'role_bus_driver': ['Bus driver', 'شوفێرێ پاسێ', 'سائق حافلة'],
  'officeAndBusAccounts': [
    'Office and bus driver accounts',
    'ئەکاونتێن نڤیسینگەهێ و شوفێرێن پاسان',
    'حسابات المكتب وسائقي الحافلات',
  ],
  'roleNote_bus_driver': [
    'Signs in at /KSS and shares the assigned bus location',
    'ل /KSS دچیتە ژوور و جهێ پاسێ خۆ پارڤە دکەت',
    'يدخل من /KSS ويشارك موقع الحافلة المخصصة له',
  ],
  'busWord': ['Bus', 'پاس', 'حافلة'],
  'assignedBus': ['Assigned bus', 'پاسێ دیارکری', 'الحافلة المخصصة'],
  'chooseDriverBus': [
    'Choose a bus for this driver',
    'پاسەکێ بۆ ڤی شوفێری هەلبژێرە',
    'اختر حافلة لهذا السائق',
  ],
  'addBusFirst': [
    'Add a bus on the Bus lines page first.',
    'بەری هەر تشتەکی پاسەکێ ل پەڕا هێلێن پاسان زێدە بکە.',
    'أضف حافلة في صفحة خطوط الحافلات أولاً.',
  ],
  'makeBusDriverNote': [
    'The driver signs in at /KSS, chooses a new password the first time, and opens their assigned bus to share GPS.',
    'شوفێر ل /KSS دچیتە ژوور، جارا ئێکێ پەیڤا نهێنی یا نوو هەلدبژێریت و پاسێ خۆ بۆ پارڤەکرنا GPS ڤەدکەت.',
    'يدخل السائق من /KSS ويختار كلمة مرور جديدة أول مرة، ثم تفتح حافلته لمشاركة GPS.',
  ],
  'roleNote_driver': [
    'Signs in at /KSS/driver with the phone number or Gmail, and gets orders',
    'ل /KSS/driver ب ژمارا تەلەفۆنێ یان Gmail دچیتە ژوور و داخوازیان وەردگریت',
    'يدخل من /KSS/driver برقم الهاتف أو Gmail ويستلم الطلبات',
  ],
  'driverAccountsNote': [
    'Accept, stop and choose what drivers may do on the Drivers page.',
    'ل پەڕا شوفێران وەربگرە، ڕاوەستینە و هەلبژێرە شوفێر دشێن چ بکەن.',
    'من صفحة السائقين: اقبل، أوقف، واختر ما يستطيع السائقون فعله.',
  ],
  'noDriverAccounts': [
    'No driver accounts yet.',
    'هێشتا چ ئەکاونتێن شوفێران نینن.',
    'لا توجد حسابات سائقين بعد.',
  ],
  'makeDriverNote': [
    'The driver can work at once. They sign in at /KSS/driver and choose their own password the first time.',
    'شوفێر دەستبەجێ دشێت کار بکەت. ل /KSS/driver دچیتە ژوور و جارا ئێکێ پەیڤا نهێنی یا خۆ هەلدبژێریت.',
    'يستطيع السائق العمل فوراً. يدخل من /KSS/driver ويختار كلمة مروره أول مرة.',
  ],
  'roleNote_manager': [
    'Sends cars and adds drivers',
    'ترۆمبێلان دهنێریت و شوفێران زێدە دکەت',
    'يرسل السيارات ويضيف السائقين',
  ],
  'roleNote_viewer': [
    'Sees the pages, changes nothing',
    'پەڕان دبینیت، چ ناگوهۆڕیت',
    'يرى الصفحات ولا يغيّر شيئاً',
  ],
  'accountType': ['Account type', 'جۆرێ ئەکاونتی', 'نوع الحساب'],
  'fullAccess': ['Full access', 'هەمی دەستهەلات', 'كل الصلاحيات'],
  'noAccess': ['No pages given', 'چ پەڕ نەهاتینە دان', 'لم تُمنح أي صفحة'],
  'access': ['Access', 'دەستهەلات', 'الصلاحيات'],
  'accessTitle': [
    'What can {name} do?',
    '{name} دشێت چ بکەت؟',
    'ماذا يستطيع {name} أن يفعل؟',
  ],
  'accessSaved': [
    'Access saved',
    'دەستهەلات هاتە پاشەکەفتکرن',
    'تم حفظ الصلاحيات',
  ],
  'permission_map': [
    'See the live map',
    'نەخشێ ڕاستەوخۆ ببینیت',
    'رؤية الخريطة المباشرة',
  ],
  'permission_orders': ['See orders', 'داخوازیان ببینیت', 'رؤية الطلبات'],
  'permission_send': [
    'Send cars and cancel orders',
    'ترۆمبێلان بهنێریت و داخوازیان بەتال بکەت',
    'إرسال السيارات وإلغاء الطلبات',
  ],
  'permission_drivers': ['See drivers', 'شوفێران ببینیت', 'رؤية السائقين'],
  'permission_add_drivers': [
    'Add, accept and stop drivers',
    'شوفێران زێدە بکەت، پەسەند بکەت و ڕاوەستینیت',
    'إضافة السائقين وقبولهم وإيقافهم',
  ],
  'permission_driver_access': [
    'Choose what drivers may do',
    'هەلبژێریت شوفێر دشێن چ بکەن',
    'اختيار ما يستطيع السائقون فعله',
  ],
  'permission_prices': ['See prices', 'بهایان ببینیت', 'رؤية الأسعار'],
  'permission_edit_prices': [
    'Change prices',
    'بهایان بگوهۆڕیت',
    'تغيير الأسعار',
  ],
  'permission_buses': [
    'See bus lines',
    'هێلێن پاسان ببینیت',
    'رؤية خطوط الحافلات',
  ],
  'permission_edit_buses': [
    'Add and change bus lines and buses',
    'هێلێن پاسان و پاسان زێدە بکەت و بگوهۆڕیت',
    'إضافة وتغيير خطوط الحافلات والحافلات',
  ],
  'driverAccess': ['Access', 'دەستهەلات', 'الصلاحيات'],
  'driverAccessTitle': [
    'What can {name} do?',
    '{name} دشێت چ بکەت؟',
    'ماذا يستطيع {name} أن يفعل؟',
  ],
  'driverPermission_customer_phone': [
    'See the customer\'s phone number',
    'ژمارا تەلەفۆنا کڕیاری ببینیت',
    'رؤية رقم هاتف الزبون',
  ],
  'driverPermission_refuse': [
    'Refuse orders',
    'داخوازیان ڕەت بکەت',
    'رفض الطلبات',
  ],
  'stopStaffAsk': ['Stop {name}?', '{name} ڕاوەستینی؟', 'إيقاف {name}؟'],
  'stopStaffNote': [
    '{name} is signed out at once and cannot sign in until you turn the account on.',
    '{name} دێ یەکسەر دەرکەڤیت و ناشێت بچیتە ژوور هەتا تو ئەکاونتی چالاک دکەی.',
    'يُسجَّل خروج {name} فوراً ولا يستطيع الدخول حتى تفعّل الحساب.',
  ],
  'newPasswordButton': [
    'New password',
    'پەیڤا نهێنی یا نوی',
    'كلمة مرور جديدة',
  ],
  'resetTitle': [
    'New first password for {name}',
    'پەیڤا نهێنی یا ئێکێ یا نوی بۆ {name}',
    'كلمة مرور أولى جديدة لـ {name}',
  ],
  'resetNote': [
    'They are signed out and must choose their own password at the next sign-in.',
    'دێ دەرکەڤیت و دڤێت ل جارا بهێت پەیڤا نهێنی یا خۆ هەلبژێریت.',
    'يُسجَّل خروجه ويجب أن يختار كلمة مروره عند الدخول التالي.',
  ],
  'resetDone': [
    '{name} has a new first password',
    '{name} پەیڤەکا نهێنی یا ئێکێ یا نوی هەیە',
    'لدى {name} كلمة مرور أولى جديدة',
  ],
  'makeStaff': [
    'Make an office account',
    'ئەکاونتەکێ نڤیسینگەهێ چێکە',
    'إنشاء حساب مكتب',
  ],
  'makeStaffNote': [
    'They sign in at /KSS and choose their own password the first time. You can change their access later.',
    'ل /KSS دچنە ژوور و جارا ئێکێ پەیڤا نهێنی یا خۆ هەلدبژێرن. پاشی تو دشێی دەستهەلاتان بگوهۆڕی.',
    'يدخلون من /KSS ويختارون كلمة مرورهم أول مرة. يمكنك تغيير صلاحياتهم لاحقاً.',
  ],
  'staffMade': [
    'Account made. {name} signs in with {username}.',
    'ئەکاونت هاتە چێکرن. {name} ب {username} دچیتە ژوور.',
    'تم إنشاء الحساب. يدخل {name} باسم {username}.',
  ],
  'phonePages': ['Phone pages', 'پەڕێن مۆبایلێ', 'صفحات الهاتف'],
  'customerPage': ['Customers:', 'کڕیار:', 'الزبائن:'],
  'driverPage': ['Drivers:', 'شوفێر:', 'السائقون:'],
  'gmailTitle': [
    'Gmail sign-in for customers',
    'چوونا ژوور ب Gmail بۆ کڕیاران',
    'الدخول بـ Gmail للزبائن',
  ],
  'gmailHelp': [
    '1. Open console.cloud.google.com → APIs & Services → Credentials.\n2. Create credentials → OAuth client ID → Web application.\n3. Under Authorised JavaScript origins add {origin}\n4. Copy the client ID here and save. Leave it empty to hide the Gmail button.',
    '1. console.cloud.google.com ڤەکە ← ڕووکار و خزمەتگوزاری ← زانیاریێن چوونا ژوور.\n2. زانیاریێن چوونا ژوور چێکە ← ناسنامەیا کڕیارێ OAuth ← ئەپا وێبێ.\n3. ل ژێدەرێن ڕێپێدایی یێن JavaScript ڤێ زێدە بکە: {origin}\n4. ناسنامەیا کڕیاری ل ڤێرێ دانە و پاشەکەفت بکە. ئەگەر ڤالا بیت، دوگما Gmail ناهێتە دیتن.',
    '1. افتح console.cloud.google.com ← واجهات البرمجة والخدمات ← بيانات الاعتماد.\n2. إنشاء بيانات اعتماد ← معرّف عميل OAuth ← تطبيق ويب.\n3. في مصادر JavaScript المسموح بها أضف {origin}\n4. انسخ معرّف العميل هنا واحفظه. اتركه فارغاً لإخفاء زر Gmail.',
  ],
  'gmailClientId': [
    'Google client ID',
    'ناسنامەیا کڕیارێ Google',
    'معرّف عميل Google',
  ],
  'gmailSaved': [
    'Gmail sign-in saved',
    'چوونا ژوور ب Gmail هاتە پاشەکەفتکرن',
    'تم حفظ الدخول بـ Gmail',
  ],
  'gmailFailed': [
    'Gmail sign-in did not work. Try again or use your phone number.',
    'چوونا ژوور ب Gmail سەرنەکەفت. دووبارە تاقی بکە یان ژمارا تەلەفۆنێ بکاربینە.',
    'لم ينجح الدخول بـ Gmail. أعد المحاولة أو استخدم رقم هاتفك.',
  ],
  'orPhone': [
    'or with your phone number',
    'یان ب ژمارا تەلەفۆنێ',
    'أو برقم هاتفك',
  ],
  'customerTitle': ['Order a taxi', 'تاکسیەکێ داخواز بکە', 'اطلب تاكسي'],
  'customerNew': ['New account', 'ئەکاونتێ نوی', 'حساب جديد'],
  'customerSubtitle': [
    'Taxis in Zakho. You see the price before you order.',
    'تاکسی ل زاخۆ. بەری داخوازێ تو بهایی دبینی.',
    'تاكسي في زاخو. ترى السعر قبل الطلب.',
  ],
  'makeMyAccount': ['Make my account', 'ئەکاونتێ من چێکە', 'أنشئ حسابي'],
  'noAccount': [
    'New here? Make an account',
    'نوی یی؟ ئەکاونتەکێ چێکە',
    'جديد هنا؟ أنشئ حساباً',
  ],
  'haveAccount': [
    'I have an account: sign in',
    'من ئەکاونت هەیە: بچۆ ژوور',
    'لدي حساب: تسجيل الدخول',
  ],
  'addPhoneTitle': [
    'One more step, {name}',
    'هەنگاڤەکا دی، {name}',
    'خطوة أخرى يا {name}',
  ],
  'addPhoneNote': [
    'Add your phone number so the driver can call you.',
    'ژمارا تەلەفۆنا خۆ زێدە بکە دا شوفێر بشێت تە بگەهینیتێ.',
    'أضف رقم هاتفك ليتمكّن السائق من الاتصال بك.',
  ],
  'from': ['From', 'ژ', 'من'],
  'toPlace': ['To', 'بۆ', 'إلى'],
  'tapPickup': [
    'Tap the map where the taxi should pick you up',
    'ل سەر نەخشێ ل جهێ تاکسی تە هلگریت بدە',
    'اضغط على الخريطة حيث يأخذك التاكسي',
  ],
  'tapDestination': [
    'Now tap where you want to go',
    'نوکە ل جهێ تە دڤێت بچییێ بدە',
    'الآن اضغط حيث تريد الذهاب',
  ],
  'checkTrip': ['Check your trip', 'گەشتا خۆ بپشکنە', 'تحقّق من رحلتك'],
  'tripDetails': ['Trip details', 'وردەکاریێن گەشتێ', 'تفاصيل الرحلة'],
  'expandTripDetails': [
    'Expand trip details',
    'وردەکاریێن گەشتێ ڤەکە',
    'توسيع تفاصيل الرحلة',
  ],
  'collapseTripDetails': [
    'Collapse trip details',
    'وردەکاریێن گەشتێ کێم بکە',
    'طي تفاصيل الرحلة',
  ],
  'slideTripDetails': [
    'Slide up or down to resize',
    'بۆ سەری یان خوارێ بکێشە دا قەبارێ بگوهۆڕی',
    'اسحب للأعلى أو للأسفل لتغيير الحجم',
  ],
  'tripFastest': ['Fastest', 'خێراترین', 'الأسرع'],
  'tripShortest': [
    'Shortest available',
    'کورتترین ڕێکا بەردەست',
    'الأقصر المتاح',
  ],
  'tripMinutes': [
    'About {minutes} min',
    'نێزیکی {minutes} خولەک',
    'حوالي {minutes} دقيقة',
  ],
  'tripRoadPriceNote': [
    'Fare uses road distance. Travel time is estimated without live traffic.',
    'بها ل گۆر دووریا ڕێکێیە. دەمێ گەشتێ تەخمینییە، بێ زانیاریێن هاتوچوونا زیندی.',
    'الأجرة حسب مسافة الطريق. الوقت تقديري دون بيانات المرور المباشرة.',
  ],
  'tripRouteUnavailable': [
    'No road route is available. Choose points near a road or try again.',
    'چ ڕێکەکا جادێ بەردەست نینە. خالێن نێزیکی جادێ هەلبژێرە یان دووبارە هەوڵ بدە.',
    'لا يتوفر مسار على الطرق. اختر نقاطاً قرب طريق أو حاول مجدداً.',
  ],
  'tapPickupShort': ['tap the map', 'ل سەر نەخشێ بدە', 'اضغط على الخريطة'],
  'tapDestinationShort': [
    'tap the map next',
    'پاشی ل سەر نەخشێ بدە',
    'ثم اضغط على الخريطة',
  ],
  'pickupPoint': ['Pickup point', 'جهێ هلگرتنێ', 'نقطة الانطلاق'],
  'destinationPoint': ['Destination', 'جهێ گەهشتنێ', 'الوجهة'],
  'myLocation': ['My location', 'جهێ من', 'موقعي'],
  'useMyLocation': ['Use my location', 'جهێ من بکاربینە', 'استخدم موقعي'],
  'locating': ['Finding you…', 'ل تە دگەڕێت…', 'جارٍ تحديد موقعك…'],
  'gpsDenied': [
    'Location is blocked. Allow it in the browser, or tap the map.',
    'جه هاتیە گرتن. د وێبگەڕێ دا ڕێ بدە، یان ل سەر نەخشێ بدە.',
    'الموقع محجوب. اسمح به في المتصفح أو اضغط على الخريطة.',
  ],
  'gpsNone': [
    'No location from this phone. Tap the map instead.',
    'ڤی مۆبایلی جه نەدا. ل سەر نەخشێ بدە.',
    'لم يُعطِ هذا الهاتف موقعاً. اضغط على الخريطة.',
  ],
  'priceByServer': [
    'Price set by KSS',
    'بها ژ لایێ KSS ڤە هاتیە دانان',
    'السعر تحدده KSS',
  ],
  'orderTaxi': ['Order taxi', 'تاکسیێ داخواز بکە', 'اطلب التاكسي'],
  'lookingForCar': [
    'Finding a car for you…',
    'ترۆمبێلەکێ بۆ تە دبینین…',
    'نبحث عن سيارة لك…',
  ],
  'lookingNote': [
    'The KSS office sends the nearest free taxi.',
    'نڤیسینگەها KSS نێزیکترین تاکسیا ڤالا دهنێریت.',
    'يرسل مكتب KSS أقرب تاكسي متاح.',
  ],
  'driverComing': ['{name} is coming', '{name} دهێت', '{name} قادم'],
  'driverComingNote': [
    'Wait at your pickup point.',
    'ل جهێ هلگرتنێ چاڤەڕێ بە.',
    'انتظر في نقطة الانطلاق.',
  ],
  'onTheRoad': ['On the way', 'د ڕێکێ دا', 'في الطريق'],
  'onTheRoadNote': ['Have a good trip.', 'گەشتەکا خۆش.', 'رحلة سعيدة.'],
  'cancelTrip': ['Cancel trip', 'گەشتێ بەتال بکە', 'إلغاء الرحلة'],
  'cancelTripAsk': [
    'Cancel this trip?',
    'ڤێ گەشتێ بەتال بکەی؟',
    'إلغاء هذه الرحلة؟',
  ],
  'keepTrip': ['Keep trip', 'گەشتێ بهێلە', 'أبقِ الرحلة'],
  'rateTitle': [
    'How was your trip with {name}?',
    'گەشتا تە دگەل {name} چاوا بوو؟',
    'كيف كانت رحلتك مع {name}؟',
  ],
  'giveStars': ['{n} stars', '{n} ستێر', '{n} نجوم'],
  'starsLabel': ['{n} of 5 stars', '{n} ژ 5 ستێران', '{n} من 5 نجوم'],
  'starWord_1': ['Bad', 'خراب', 'سيئة'],
  'starWord_2': ['Not good', 'نە باش', 'ليست جيدة'],
  'starWord_3': ['OK', 'باشە', 'مقبولة'],
  'starWord_4': ['Good', 'باش', 'جيدة'],
  'starWord_5': ['Very good', 'گەلەک باش', 'ممتازة'],
  'rateComment': [
    'A few words (you can leave this empty)',
    'چەند پەیڤەک (دشێی ڤالا بهێلی)',
    'بضع كلمات (يمكنك تركها فارغة)',
  ],
  'sendStars': ['Send stars', 'ستێران بهنێرە', 'إرسال التقييم'],
  'notNow': ['Not now', 'نە نوکە', 'ليس الآن'],
  'thanksStars': ['Thank you!', 'سوپاس!', 'شكراً!'],
  'driverTitle': ['KSS driver', 'شوفێرێ KSS', 'سائق KSS'],
  'driverSubtitle': [
    'Sign in with the phone number the office has for you.',
    'ب وێ ژمارا تەلەفۆنێ بچۆ ژوور یا نڤیسینگەهێ بۆ تە هەی.',
    'سجّل الدخول برقم الهاتف المسجّل لدى المكتب.',
  ],
  'driverNoAccount': [
    'New driver? Ask for an account',
    'شوفێرێ نوی؟ داخوازا ئەکاونتەکی بکە',
    'سائق جديد؟ اطلب حساباً',
  ],
  'driverSignUp': [
    'Ask for a driver account',
    'داخوازا ئەکاونتێ شوفێری بکە',
    'طلب حساب سائق',
  ],
  'driverSignUpNote': [
    'The KSS office checks and accepts your account.',
    'نڤیسینگەها KSS ئەکاونتێ تە دپشکنیت و پەسەند دکەت.',
    'يتحقق مكتب KSS من حسابك ويقبله.',
  ],
  'driverAskButton': ['Send', 'بهنێرە', 'إرسال'],
  'driverAsked': [
    'Thank you. The office will check your account.',
    'سوپاس. نڤیسینگەه دێ ئەکاونتێ تە پشکنیت.',
    'شكراً. سيتحقق المكتب من حسابك.',
  ],
  'driverAskedNote': [
    'You can sign in when the manager accepts you.',
    'دەمێ ڕێڤەبەر تە پەسەند دکەت، تو دشێی بچییە ژوور.',
    'يمكنك الدخول عندما يقبلك المدير.',
  ],
  'onDuty': ['I am working', 'ئەز کار دکەم', 'أنا أعمل'],
  'offDuty': ['Not working', 'کار ناکەم', 'لا أعمل'],
  'onDutyNote': [
    'You get orders. Keep this page open.',
    'تو داخوازیان وەردگری. ڤێ پەڕێ ڤەکری بهێلە.',
    'تصلك الطلبات. أبقِ هذه الصفحة مفتوحة.',
  ],
  'offDutyNote': [
    'Turn on to get orders and share your location.',
    'چالاک بکە دا داخوازیان وەربگری و جهێ خۆ پارڤە بکەی.',
    'فعّل لتصلك الطلبات وتشارك موقعك.',
  ],
  'gps_off': ['Location is off', 'جه ڤەمرییە', 'الموقع متوقف'],
  'shareMyLocation': ['Share my location', 'جهێ من پارڤە بکە', 'شارك موقعي'],
  'gpsOffNote': [
    'Location is off. Your car is hidden from the map and gets no orders.',
    'جه ڤەمرییە. ترۆمبێلا تە ل سەر نەخشەی ناهێتە دیتن و چ داخواز بۆ ناهێن.',
    'الموقع متوقف. سيارتك مخفية من الخريطة ولا تصلها طلبات.',
  ],
  'gps_waiting': [
    'Waiting for your location…',
    'چاڤەڕێی جهێ تە یە…',
    'بانتظار موقعك…',
  ],
  'gps_sharing': [
    'Sharing your location with KSS',
    'جهێ تە دگەل KSS پارڤە دبیت',
    'تتم مشاركة موقعك مع KSS',
  ],
  'gps_denied': [
    'Location is blocked. Allow it in the browser settings.',
    'جه هاتیە گرتن. د ڕێکخستنێن وێبگەڕێ دا ڕێ بدە.',
    'الموقع محجوب. اسمح به في إعدادات المتصفح.',
  ],
  'gps_none': [
    'This phone gives no location',
    'ڤی مۆبایلی جه نادەت',
    'هذا الهاتف لا يعطي موقعاً',
  ],
  'gps_outside': [
    'You are outside the KSS area',
    'تو ل دەرڤەی دەڤەرا KSS ی',
    'أنت خارج منطقة KSS',
  ],
  'youAreHere': ['You are here', 'تو ل ڤێرێ ی', 'أنت هنا'],
  'newOrderForYou': [
    'New order for you',
    'داخوازیەکا نوی بۆ تە',
    'طلب جديد لك',
  ],
  'acceptOrder': ['Accept order', 'داخوازیێ پەسەند بکە', 'قبول الطلب'],
  'refuseOrder': ['Refuse', 'ڕەت بکە', 'رفض'],
  'goToPickup': ['Go to the customer', 'بچۆ بۆ کڕیاری', 'اذهب إلى الزبون'],
  'customerIn': [
    'Customer is in the car',
    'کڕیار د ترۆمبێلێ دایە',
    'الزبون في السيارة',
  ],
  'driveToDestination': [
    'Drive to the destination',
    'بچۆ بۆ جهێ گەهشتنێ',
    'توجّه إلى الوجهة',
  ],
  'tripDone': ['Trip done', 'گەشت ب دوماهی هات', 'انتهت الرحلة'],
  'kmToPickup': [
    '{km} km to the customer',
    '{km} کم هەتا کڕیاری',
    '{km} كم حتى الزبون',
  ],
  'viewOnlyPrices': [
    'Your account can see prices but not change them.',
    'ئەکاونتێ تە دشێت بهایان ببینیت بەلێ نەگوهۆڕیت.',
    'يستطيع حسابك رؤية الأسعار دون تغييرها.',
  ],
  'gmailOptional': [
    'Gmail (you can leave it empty)',
    'Gmail (دشێی ڤالا بهێلی)',
    'Gmail (يمكنك تركه فارغاً)',
  ],
  'phoneOrGmail': [
    'Phone number or Gmail',
    'ژمارا تەلەفۆنێ یان Gmail',
    'رقم الهاتف أو Gmail',
  ],
  'withGmail': ['With Gmail', 'ب Gmail', 'بـ Gmail'],
  'withPhone': ['With phone', 'ب تەلەفۆنێ', 'بالهاتف'],
  'gmailAddress': ['Gmail address', 'ناڤونیشانێ Gmail', 'عنوان Gmail'],
  'gmailCodeHint': [
    'We send a 6-digit code to this Gmail.',
    'ئەم کۆدەکێ ٦ ژمارەیی بۆ ڤی Gmail دهنێرین.',
    'نرسل رمزاً من 6 أرقام إلى هذا الـ Gmail.',
  ],
  'badGmail': [
    'Enter a Gmail address, for example name@gmail.com',
    'ناڤونیشانەکێ Gmail بنڤیسە، بۆ نموونە name@gmail.com',
    'أدخل عنوان Gmail، مثلاً name@gmail.com',
  ],
  'sendCode': ['Send me a code', 'کۆدەکێ بۆ من بهنێرە', 'أرسل لي رمزاً'],
  'checkGmail': ['Check your Gmail', 'Gmail ێ خۆ ببینە', 'تحقق من Gmail'],
  'codeSent': [
    'We sent a 6-digit code to {email}. It works for 10 minutes. Look in Spam too.',
    'مە کۆدەکێ ٦ ژمارەیی بۆ {email} هنارت. بۆ ١٠ خولەکان کار دکەت. ل پۆستا نەخوازراو ژی بگەڕە.',
    'أرسلنا رمزاً من 6 أرقام إلى {email}. يعمل لمدة 10 دقائق. تحقق من البريد غير المرغوب فيه أيضاً.',
  ],
  'activationCode': ['Activation code', 'کۆدێ چالاککرنێ', 'رمز التفعيل'],
  'badCode': ['The code has 6 digits', 'کۆد ٦ ژمارەیە', 'الرمز من 6 أرقام'],
  'activateAccount': [
    'Activate my account',
    'ئەکاونتێ من چالاک بکە',
    'فعّل حسابي',
  ],
  'sendAgain': [
    'Send the code again',
    'کۆدی دووبارە بهنێرە',
    'أعد إرسال الرمز',
  ],
  'sendAgainIn': [
    'Send again in {seconds} s',
    'دووبارە هنارتن پشتی {seconds} چرکە',
    'إعادة الإرسال بعد {seconds} ث',
  ],
  'changeGmail': [
    'Use another Gmail',
    'Gmail ەکێ دی بکاربینە',
    'استخدم Gmail آخر',
  ],
  'mailTitle': [
    'Gmail that sends activation codes',
    'Gmail ێ کۆدێن چالاککرنێ دهنێریت',
    'Gmail الذي يرسل رموز التفعيل',
  ],
  'mailHelp': [
    'New customers who register with Gmail get a 6-digit code from this Gmail.\n1. Use a Gmail for the office, with 2-Step Verification on.\n2. Open myaccount.google.com/apppasswords, make an app password named KSS.\n3. Type the Gmail and the 16-letter app password here, save, then press Send test email.',
    'کڕیارێن نوی یێن ب Gmail خۆ تۆمار دکەن، کۆدەکێ ٦ ژمارەیی ژ ڤی Gmail وەردگرن.\n1. Gmail ەکێ نڤیسینگەهێ بکاربینە، پشتڕاستکرنا دوو هەنگاڤی چالاک بیت.\n2. myaccount.google.com/apppasswords ڤەکە و پەیڤەکا نهێنی یا ئەپێ ب ناڤێ KSS چێکە.\n3. Gmail و پەیڤا نهێنی یا ئەپێ یا ١٦ پیتی ل ڤێرێ بنڤیسە، پاشەکەفت بکە، پاشان «ئیمەیلەکێ تاقیکرنێ بهنێرە» بکە.',
    'الزبائن الجدد الذين يسجلون بـ Gmail يصلهم رمز من 6 أرقام من هذا الـ Gmail.\n1. استخدم Gmail للمكتب مع تفعيل التحقق بخطوتين.\n2. افتح myaccount.google.com/apppasswords وأنشئ كلمة مرور تطبيق باسم KSS.\n3. اكتب الـ Gmail وكلمة مرور التطبيق المكونة من 16 حرفاً هنا، احفظ، ثم اضغط إرسال بريد تجريبي.',
  ],
  'mailFrom': ['Sending Gmail', 'Gmail ێ هنارتنێ', 'Gmail المرسل'],
  'mailAppPassword': [
    'Gmail app password (16 letters)',
    'پەیڤا نهێنی یا ئەپا Gmail (١٦ پیت)',
    'كلمة مرور تطبيق Gmail (16 حرفاً)',
  ],
  'mailPasswordKept': [
    'Saved. Leave empty to keep it.',
    'هاتە پاشەکەفتکرن. ڤالا بهێلە دا بمینیت.',
    'محفوظة. اتركها فارغة للإبقاء عليها.',
  ],
  'mailReady': [
    'Customers can register with Gmail.',
    'کڕیار دشێن ب Gmail خۆ تۆمار بکەن.',
    'يستطيع الزبائن التسجيل بـ Gmail.',
  ],
  'mailNotReady': [
    'Not set up: customers can register with their phone number only.',
    'ئامادە نینە: کڕیار تنێ ب ژمارا تەلەفۆنێ دشێن خۆ تۆمار بکەن.',
    'غير مُعدّ: يستطيع الزبائن التسجيل برقم الهاتف فقط.',
  ],
  'mailSaved': [
    'Gmail for codes saved',
    'Gmail بۆ کۆدان هاتە پاشەکەفتکرن',
    'تم حفظ Gmail للرموز',
  ],
  'mailSendTest': [
    'Send test email',
    'ئیمەیلەکێ تاقیکرنێ بهنێرە',
    'إرسال بريد تجريبي',
  ],
  'mailTestSent': [
    'Test email sent to {email}',
    'ئیمەیلێ تاقیکرنێ بۆ {email} هاتە هنارتن',
    'تم إرسال بريد تجريبي إلى {email}',
  ],
  'busLines': ['Bus lines', 'هێلێن پاسان', 'خطوط الحافلات'],
  'taxiTab': ['Taxi', 'تاکسی', 'تاكسي'],
  'chooseRide': [
    'How would you like to travel?',
    'تو دێ ب چ گەشتێ کەی؟',
    'كيف تريد التنقل؟',
  ],
  'chooseRideNote': [
    'Choose a taxi or bus ride.',
    'گەشتەکێ ب تاکسی یان پاسێ هەلبژێرە.',
    'اختر رحلة بالتاكسي أو الحافلة.',
  ],
  'taxiRide': ['Taxi ride', 'گەشت ب تاکسیێ', 'رحلة بالتاكسي'],
  'taxiRideNote': [
    'Choose your pickup and destination, then book a taxi.',
    'جهێ سواربوونێ و مەبەستا خۆ هەلبژێرە، پاشی تاکسیەکێ داخواز بکە.',
    'حدد مكان الانطلاق والوجهة، ثم اطلب تاكسي.',
  ],
  'busRide': ['Bus ride', 'گەشت ب پاسێ', 'رحلة بالحافلة'],
  'busRideNote': [
    'See routes, stops, fares and live bus locations.',
    'هێلان، وێستگەهان، بهایان و جهێن ڕاستەوخۆ یێن پاسان ببینە.',
    'شاهد الخطوط والمحطات والأسعار ومواقع الحافلات المباشرة.',
  ],
  'rideOptions': ['Taxi or bus', 'تاکسی یان پاس', 'تاكسي أو حافلة'],
  'busTab': ['Bus lines', 'هێلێن پاسان', 'خطوط الحافلات'],
  'customerBusNote': [
    'Tap a line to see its stations. Blue goes to the final destination, orange comes back.',
    'ل سەر هێلەکێ بکە دا وێستگەهێن وێ ببینی. شین دچیتە جهێ دووماهیێ، پرتەقالی دزڤڕیت.',
    'اضغط على خط لترى محطاته. الأزرق يذهب إلى الوجهة النهائية، والبرتقالي يعود.',
  ],
  'noLinesForCustomers': [
    'There are no bus lines yet.',
    'هێشتا چ هێلێن پاسان نینن.',
    'لا توجد خطوط حافلات بعد.',
  ],
  'busesWorking': [
    '{n} buses working now',
    '{n} پاس نوکە کار دکەن',
    '{n} حافلات تعمل الآن',
  ],
  'noBusWorking': [
    'No bus working now',
    'نوکە چ پاس کار ناکەن',
    'لا توجد حافلة تعمل الآن',
  ],
  'busLinesNote': [
    'Each line has stations from the first station to the final destination. Buses go there and come back.',
    'هەر هێلەک وێستگەهێن خۆ هەنە ژ وێستگەها ئێکێ هەتا جهێ دووماهیێ. پاس دچن و دزڤڕن.',
    'لكل خط محطات من المحطة الأولى إلى الوجهة النهائية. تذهب الحافلات وتعود.',
  ],
  'busLinesViewNote': [
    'You can see the lines. Only the owner adds and changes them.',
    'تو دشێی هێلان ببینی. تنێ خودان وان زێدە دکەت و دگوهۆڕیت.',
    'يمكنك رؤية الخطوط. المالك فقط يضيفها ويغيّرها.',
  ],
  'newLine': ['New bus line', 'هێلەکێ پاسێ یێ نوی', 'خط حافلات جديد'],
  'editLine': ['Change bus line', 'هێلا پاسێ بگوهۆڕە', 'تغيير خط الحافلات'],
  'noLines': [
    'No bus lines yet.',
    'هێشتا چ هێلێن پاسان نینن.',
    'لا توجد خطوط حافلات بعد.',
  ],
  'lineFacts': [
    '{stations} stations · {km} km · {buses} buses',
    '{stations} وێستگەه · {km} کم · {buses} پاس',
    '{stations} محطات · {km} كم · {buses} حافلات',
  ],
  'lineStopped': ['Line stopped', 'هێل ڕاوەستاندییە', 'الخط متوقف'],
  'drawGoingNote': [
    'First draw the going route. Tap stations in order from the first stop to the final destination.',
    'دەستپێکێ ڕێکا چوونێ بکێشە. وێستگەهان ب ڕێز زێدە بکە.',
    'ارسم مسار الذهاب أولاً. أضف المحطات بالترتيب من البداية إلى الوجهة النهائية.',
  ],
  'drawBackNote': [
    'Now draw the coming-back route. Add its stations in travel order; it can use different roads and stops.',
    'نوکە ڕێکا زڤڕینێ بکێشە. وێستگەهێن وێ ب ڕێز زێدە بکە.',
    'ارسم الآن مسار العودة. أضف محطاته بترتيب السير؛ يمكن أن يمر بطرق ومحطات مختلفة.',
  ],
  'lineStepGoing': ['1. Going', '1. چوون', '1. الذهاب'],
  'lineStepBack': ['2. Coming back', '2. زڤڕین', '2. العودة'],
  'nextComingBack': ['Next: coming back', 'پاشی: زڤڕین', 'التالي: العودة'],
  'editGoingRoute': [
    'Back to going route',
    'ڤەگەڕە بۆ ڕێکا چوونێ',
    'الرجوع إلى مسار الذهاب',
  ],
  'lineName': ['Line name', 'ناڤێ هێلێ', 'اسم الخط'],
  'lineNameHint': ['For example Line 1', 'بۆ نموونە هێلا 1', 'مثلاً الخط 1'],
  'stations': ['Stations', 'وێستگەه', 'المحطات'],
  'stationN': ['Station {n}', 'وێستگەها {n}', 'المحطة {n}'],
  'firstStation': ['First station', 'وێستگەها ئێکێ', 'المحطة الأولى'],
  'finalStation': ['Final destination', 'جهێ دووماهیێ', 'الوجهة النهائية'],
  'tapForStation': [
    'Tap the map to add a station',
    'ل سەر نەخشێ بکە دا وێستگەهەکێ زێدە بکەی',
    'اضغط على الخريطة لإضافة محطة',
  ],
  'moveUp': ['Move up', 'بلند بکە', 'إلى الأعلى'],
  'moveDown': ['Move down', 'نزم بکە', 'إلى الأسفل'],
  'lineWorks': ['This line works', 'ئەڤ هێلە کار دکەت', 'هذا الخط يعمل'],
  'saveLine': ['Save line', 'هێلێ پاشەکەفت بکە', 'حفظ الخط'],
  'saving': ['Saving…', 'پاشەکەفت دبیت…', 'جارٍ الحفظ…'],
  'lineSaved': ['{name} saved', '{name} هاتە پاشەکەفتکرن', 'تم حفظ {name}'],
  'lineNeedsName': [
    'Give the line a name',
    'ناڤەکی بدە هێلێ',
    'أعطِ الخط اسماً',
  ],
  'lineNeedsStations': [
    'A line needs at least 2 stations',
    'هێل پێدڤی ب 2 وێستگەهان یان پتر هەیە',
    'يحتاج الخط إلى محطتين على الأقل',
  ],
  'stationNeedsName': [
    'Every station needs a name',
    'هەر وێستگەهەک پێدڤی ب ناڤەکی هەیە',
    'كل محطة تحتاج إلى اسم',
  ],
  'deleteLineAsk': ['Delete {name}?', '{name} ژێببەی؟', 'حذف {name}؟'],
  'deleteLineNote': [
    'Its buses stay, without a line.',
    'پاسێن وێ دمینن، بێ هێل.',
    'تبقى حافلاته بدون خط.',
  ],
  'legendGoing': [
    'Going: first station → final destination',
    'چوون: وێستگەها ئێکێ ← جهێ دووماهیێ',
    'الذهاب: المحطة الأولى ← الوجهة النهائية',
  ],
  'legendBack': [
    'Coming back: final destination → first station',
    'زڤڕین: جهێ دووماهیێ ← وێستگەها ئێکێ',
    'العودة: الوجهة النهائية ← المحطة الأولى',
  ],
  'buses': ['Buses', 'پاس', 'الحافلات'],
  'busesNote': [
    'A bus works on one line only, going and coming back.',
    'پاس تنێ ل سەر ئێک هێلێ کار دکەت، دچیت و دزڤڕیت.',
    'تعمل الحافلة على خط واحد فقط، ذهاباً وإياباً.',
  ],
  'noBuses': ['No buses yet.', 'هێشتا چ پاس نینن.', 'لا توجد حافلات بعد.'],
  'addBus': ['Add bus', 'پاسەکێ زێدە بکە', 'إضافة حافلة'],
  'editBus': ['Change bus', 'پاسێ بگوهۆڕە', 'تغيير الحافلة'],
  'busNumber': ['Bus number', 'ژمارا پاسێ', 'رقم الحافلة'],
  'busLine': ['Bus line', 'هێلا پاسێ', 'خط الحافلة'],
  'oneLineOnly': ['One line only', 'تنێ ئێک هێل', 'خط واحد فقط'],
  'noLine': ['No line', 'بێ هێل', 'بدون خط'],
  'busDriverOptional': [
    'Driver name (you can leave it empty)',
    'ناڤێ شوفێری (دشێی ڤالا بهێلی)',
    'اسم السائق (يمكنك تركه فارغاً)',
  ],
  'busDriverPhoneOptional': [
    'Driver phone (you can leave it empty)',
    'تەلەفۆنا شوفێری (دشێی ڤالا بهێلی)',
    'هاتف السائق (يمكنك تركه فارغاً)',
  ],
  'busWorks': ['This bus works', 'ئەڤ پاسە کار دکەت', 'هذه الحافلة تعمل'],
  'busStopped': ['Bus stopped', 'پاس ڕاوەستاندییە', 'الحافلة متوقفة'],
  'busSaved': [
    'Bus {number} saved',
    'پاسا {number} هاتە پاشەکەفتکرن',
    'تم حفظ الحافلة {number}',
  ],
  'deleteBusAsk': [
    'Delete bus {number}?',
    'پاسا {number} ژێببەی؟',
    'حذف الحافلة {number}؟',
  ],
  'deleteBusNote': [
    'It is taken off its line.',
    'ژ هێلا خۆ دهێتە لادان.',
    'تُزال من خطها.',
  ],
  'edit': ['Change', 'بگوهۆڕە', 'تغيير'],
  'delete': ['Delete', 'ژێببە', 'حذف'],
  'busGpsTitle': ['Bus GPS', 'GPS یا پاسێ', 'GPS الحافلة'],
  'busGpsNote': [
    'Keep this page open while you drive. Customers see your bus on the map.',
    'ڤێ پەڕێ ڤەکری بهێلە دەمێ تو ئاژۆتنێ دکەی. کڕیار پاسێ تە ل سەر نەخشێ دبینن.',
    'أبقِ هذه الصفحة مفتوحة أثناء القيادة. يرى الزبائن حافلتك على الخريطة.',
  ],
  'startSharing': ['Start sharing', 'دەستپێکرنا پارڤەکرنێ', 'ابدأ المشاركة'],
  'stopSharing': ['Stop sharing', 'ڕاگرتنا پارڤەکرنێ', 'أوقف المشاركة'],
  'goingTo': ['Going to {name}', 'دچیتە {name}', 'متجه إلى {name}'],
  'comingBackTo': [
    'Coming back to {name}',
    'دزڤریتە {name}',
    'عائد إلى {name}',
  ],
  'busNoLine': [
    'This bus has no line yet. Ask the office.',
    'ڤی پاسی هێشتا هێل نینە. پسیارا نڤیسینگەهێ بکە.',
    'هذه الحافلة بلا خط بعد. اسأل المكتب.',
  ],
  'busLinkOld': [
    'This bus GPS link no longer works. Ask the office for a new one.',
    'ئەڤ لینکا GPS یا پاسێ ئێدی کار ناکەت. لینکەکا نوو ژ نڤیسینگەهێ بخوازە.',
    'رابط GPS هذا لم يعد يعمل. اطلب رابطاً جديداً من المكتب.',
  ],
  'busNoLink': [
    'Open the bus GPS link the office sent you.',
    'لینکا GPS یا پاسێ یا نڤیسینگەهێ بۆ تە هنارتی ڤەکە.',
    'افتح رابط GPS الحافلة الذي أرسله لك المكتب.',
  ],
  'busStoppedNote': [
    'The office stopped this bus, so it is not shown to customers.',
    'نڤیسینگەهێ ئەڤ پاسە ڕاوەستاندییە، لەوا بۆ کڕیاران ناهێتە نیشاندان.',
    'أوقف المكتب هذه الحافلة، لذلك لا تظهر للزبائن.',
  ],
  'gpsLink': ['GPS link', 'لینکا GPS', 'رابط GPS'],
  'gpsLinkNote': [
    'Send this link to the bus driver. They open it on their phone and press Start sharing. Anyone with the link can move this bus on the map, so keep it private.',
    'ڤێ لینکێ بۆ شوفێرێ پاسێ بهنێرە. ئەو ل سەر مۆبایلێ خۆ ڤەدکەت و «دەستپێکرنا پارڤەکرنێ» دکەت. هەر کەسێ ئەڤ لینکە هەبیت دشێت ڤی پاسی ل سەر نەخشێ بلڤینیت، لەوا ڤەشارتی بهێلە.',
    'أرسل هذا الرابط إلى سائق الحافلة. يفتحه على هاتفه ويضغط «ابدأ المشاركة». من يملك الرابط يستطيع تحريك هذه الحافلة على الخريطة، فأبقِه سرياً.',
  ],
  'makeGpsLink': ['Make GPS link', 'لینکا GPS دروست بکە', 'أنشئ رابط GPS'],
  'newGpsLink': [
    'Make a new link',
    'لینکەکا نوو دروست بکە',
    'أنشئ رابطاً جديداً',
  ],
  'newGpsLinkNote': [
    'The old link stops working.',
    'لینکا کەڤن ئێدی کار ناکەت.',
    'يتوقف الرابط القديم عن العمل.',
  ],
  'stopGpsLink': ['Stop the link', 'لینکێ ڕاگرە', 'أوقف الرابط'],
  'copyLink': ['Copy link', 'لینکێ کۆپی بکە', 'انسخ الرابط'],
  'linkCopied': ['Link copied', 'لینک هاتە کۆپیکرن', 'تم نسخ الرابط'],
  'busLiveNow': ['On the map now', 'نوکە ل سەر نەخشێیە', 'على الخريطة الآن'],
  'busGpsOff': ['GPS off', 'GPS ڤەمرییە', 'GPS متوقف'],
  'busNoGpsLink': [
    'No GPS link yet',
    'هێشتا لینکا GPS نینە',
    'لا يوجد رابط GPS بعد',
  ],
  'busesOnMap': [
    '{n} on the map now',
    '{n} نوکە ل سەر نەخشێ',
    '{n} على الخريطة الآن',
  ],
  'busHere': ['Bus {number}', 'پاس {number}', 'حافلة {number}'],
  'roadNotFound': [
    'Drawn straight: the road path was not found',
    'ڕاست هاتیە کێشان: ڕێکا جادێ نەهاتە دیتن',
    'مرسوم بخط مستقيم: لم يُعثر على مسار الطريق',
  ],
  'findRoads': ['Find roads', 'جادێ ببینە', 'ابحث عن الطرق'],
  'roadsFound': [
    '{name} now follows the roads',
    '{name} نوکە ل سەر جادێ دچیت',
    '{name} يتبع الطرق الآن',
  ],
  'automaticRoads': [
    'Tap your stops. KSS automatically follows the roads between them.',
    'وێستگەهێن خۆ هەلبژێرە. KSS بخۆ ڕێکا جادێ ل ناڤبەرا وان دبینیت.',
    'حدد المحطات. يتبع KSS الطرق بينها تلقائياً.',
  ],
  'findingRoadRoute': [
    'Finding the road route…',
    'ڕێکا جادێ دهێتە دیتن…',
    'جارٍ تحديد المسار على الطرق…',
  ],
  'roadPreviewFailed': [
    'Road route unavailable. The dashed line is only a guide. Try again.',
    'ڕێکا جادێ بەردەست نینە. هێلا خاڵخاڵ تنێ ڕێنیشاندەرە. دووبارە هەوڵ بدە.',
    'المسار على الطرق غير متاح. الخط المتقطع دليل مؤقت فقط. حاول مجدداً.',
  ],
  'roadOnSave': [
    'When you save, KSS draws the line along the roads.',
    'دەمێ تو پاشکەفت دکەی، KSS هێلێ ل سەر جادێ دکێشیت.',
    'عند الحفظ، ترسم KSS الخط على الطرق.',
  ],
  'legendBusNow': ['Bus now', 'پاس نوکە', 'الحافلة الآن'],
};

String zosText(ZosLanguage language, String key) =>
    language == ZosLanguage.sorani
    ? zosSoraniWords[key] ?? (zosWords[key] ?? const ['?', '?', '?'])[1]
    : (zosWords[key] ?? const ['?', '?', '?'])[language.index];

/// Copy indexed by its English wording. Catalog values remain unchanged.
final _englishWords = <String, List<String>>{
  for (final values in zosWords.values) values.first: values.skip(1).toList(),
  ...zosUiWords,
  ...zosErrorWords,
};

final _copyKeys = <String, String>{
  for (final entry in _englishWords.entries)
    for (final translated in entry.value) translated: entry.key,
};

final _copyPatterns = [
  for (final entry in _englishWords.entries)
    if (entry.key.contains(RegExp(r'\{\w+\}')))
      for (final source in [entry.key, ...entry.value])
        _CopyPattern(entry.key, source),
]..sort((a, b) => b.literalLength.compareTo(a.literalLength));

class _CopyPattern {
  _CopyPattern(this.key, String source)
    : literalLength = source.replaceAll(RegExp(r'\{\w+\}'), '').length {
    final parts = <String>[];
    var end = 0;
    for (final match in RegExp(r'\{\w+\}').allMatches(source)) {
      parts.add(RegExp.escape(source.substring(end, match.start)));
      parts.add('(.+?)');
      variables.add(match[0]!);
      end = match.end;
    }
    parts.add(RegExp.escape(source.substring(end)));
    pattern = RegExp('^${parts.join()}\$', dotAll: true);
  }
  final String key;
  // Match "Bus {number} saved" before the broader "{name} saved".
  final int literalLength;
  final variables = <String>[];
  late final RegExp pattern;
}

String zosUiText(ZosLanguage language, String text) {
  String translated(String key) => language == ZosLanguage.english
      ? key
      : language == ZosLanguage.sorani
      ? (zosWords.entries
                .where((entry) => entry.value.first == key)
                .map((entry) => zosSoraniWords[entry.key])
                .whereType<String>()
                .firstOrNull ??
            _englishWords[key]![0])
      : _englishWords[key]![language.index - 1];
  final key = _englishWords.containsKey(text) ? text : _copyKeys[text];
  if (key != null) return translated(key);
  for (final entry in _copyPatterns) {
    final match = entry.pattern.firstMatch(text);
    if (match == null) continue;
    var result = translated(entry.key);
    for (var i = 0; i < entry.variables.length; i++) {
      result = result.replaceAll(entry.variables[i], match[i + 1]!);
    }
    return result;
  }
  final separator = text.indexOf(': ');
  if (separator > 0) {
    final prefix = text.substring(0, separator);
    if (_englishWords.containsKey(prefix) || _copyKeys.containsKey(prefix)) {
      return '${zosUiText(language, prefix)}: ${zosUiText(language, text.substring(separator + 2))}';
    }
  }
  return text;
}

String zosErrorText(ZosLanguage language, String message, int status) {
  // Recognize messages from servers that still use the previous display name.
  final currentBrand = message.replaceAll(RegExp(r'\bZOS\b'), 'KSS');
  if (zosErrorWords.containsKey(currentBrand)) message = currentBrand;
  if (language == ZosLanguage.english) return message;
  final translated = zosUiText(language, message);
  if (translated != message || !RegExp('[A-Za-z]').hasMatch(message)) {
    return translated;
  }
  const filePrefix = 'Include the referenced file: ';
  if (message.startsWith(filePrefix)) {
    return zosUiText(
      language,
      'Include the referenced file: {file}',
    ).replaceAll('{file}', message.substring(filePrefix.length));
  }
  const validationPatterns = {
    r'^String should have at least (\d+) characters$':
        'Use at least {count} characters.',
    r'^String should have at most (\d+) characters$':
        'Use no more than {count} characters.',
    r'^Input should be greater than or equal to ([\d.\-]+)$':
        'Enter a value greater than or equal to {count}.',
    r'^Input should be less than or equal to ([\d.\-]+)$':
        'Enter a value less than or equal to {count}.',
  };
  for (final entry in validationPatterns.entries) {
    final match = RegExp(entry.key).firstMatch(message);
    if (match != null) {
      return zosUiText(language, entry.value).replaceAll('{count}', match[1]!);
    }
  }
  return zosUiText(language, switch (status) {
    401 => 'Session expired; sign in again',
    403 => 'Your KSS account is not allowed to do this',
    404 => 'This item was not found. Refresh and try again.',
    409 => 'This information changed. Refresh and try again.',
    413 => 'Uploads must total 30 MB or less.',
    422 => 'Please check the entered values and try again.',
    429 => 'Too many attempts. Please wait and try again.',
    _ => 'The request could not be completed. Try again.',
  });
}

class ZosText extends StatelessWidget {
  const ZosText(
    this.data, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow,
  });
  final String data;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) => Text(
    context.zosLabel(data),
    style: style,
    maxLines: maxLines,
    overflow: overflow,
  );
}

/// The current KSS language, for widgets below [ZosApp].
class ZosLanguageDelegate extends LocalizationsDelegate<ZosLanguage> {
  const ZosLanguageDelegate(this.language);
  final ZosLanguage language;

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<ZosLanguage> load(Locale locale) => SynchronousFuture(language);

  @override
  bool shouldReload(ZosLanguageDelegate old) => old.language != language;
}

class ZosLocale extends InheritedTheme {
  const ZosLocale({super.key, required this.language, required super.child});
  final ZosLanguage language;

  static ZosLanguage of(BuildContext context) =>
      Localizations.of<ZosLanguage>(context, ZosLanguage) ??
      context.dependOnInheritedWidgetOfExactType<ZosLocale>()?.language ??
      ZosLanguage.english;

  // Dialogs and popup routes must keep the language of the page that opens them.
  @override
  Widget wrap(BuildContext context, Widget child) => Builder(
    builder: (context) {
      final current =
          Localizations.of<ZosLanguage>(context, ZosLanguage) ?? language;
      return ZosLocale(
        language: current,
        child: Directionality(textDirection: current.direction, child: child),
      );
    },
  );

  @override
  bool updateShouldNotify(ZosLocale oldWidget) =>
      oldWidget.language != language;
}

extension ZosWords on BuildContext {
  String zos(String key) => zosText(ZosLocale.of(this), key);
  String zosLabel(String text) => zosUiText(ZosLocale.of(this), text);
}

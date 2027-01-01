// Known server refusals in Kurdish Badini and Arabic.
const zosErrorWords = <String, List<String>>{
  "Only the KSS owner can open the admin panel": [
    "تنێ خودانێ KSS دشێت پانێلا ئەدمینێ ڤەکەت",
    "مالك KSS وحده يمكنه فتح لوحة الإدارة",
  ],
  "Wrong phone number or password": [
    "ژمارا تەلەفۆنێ یان پەیڤا نهێنی خەلەتە",
    "رقم الهاتف أو كلمة المرور غير صحيحة",
  ],
  "Wrong username or password": [
    "ناڤێ بکارهێنەری یان پەیڤا نهێنی خەلەتە",
    "اسم المستخدم أو كلمة المرور غير صحيح",
  ],
  "A Gmail app password has 16 letters": [
    "پەیڤا نهێنی یا ئەپا Gmail 16 پیتە",
    "كلمة مرور تطبيق Gmail تتكون من 16 حرفاً",
  ],
  "A Google client ID ends with .apps.googleusercontent.com": [
    "ناسنامەیا کڕیارێ Google ب .apps.googleusercontent.com ب دوماهی دهێت",
    "يجب أن ينتهي معرّف عميل Google بـ .apps.googleusercontent.com",
  ],
  "A bus line with this name already exists": [
    "هێلەکا پاسێ ب ڤی ناڤی هەیە",
    "يوجد خط حافلة بهذا الاسم",
  ],
  "A bus with this number already exists": [
    "پاسەک ب ڤێ ژمارێ هەیە",
    "توجد حافلة بهذا الرقم",
  ],
  "A driver already took this order": [
    "شوفێرەکی ئەڤ داخوازی وەرگرتییە",
    "استلم سائق آخر هذا الطلب",
  ],
  "A driver with this Gmail already exists; sign in": [
    "شوفێرەک ب ڤی Gmail هەیە؛ بچۆ ژوور",
    "يوجد سائق بهذا الـ Gmail؛ سجّل الدخول",
  ],
  "A driver with this phone number already exists": [
    "شوفێرەک ب ڤێ ژمارا تەلەفۆنێ هەیە",
    "يوجد سائق برقم الهاتف هذا",
  ],
  "Account not found": ["ئەکاونت نەهاتە دیتن", "الحساب غير موجود"],
  "Add your phone number first, so the driver can call you": [
    "دەستپێکێ ژمارا تەلەفۆنا خۆ زێدە بکە دا شوفێر بشێت پەیوەندیێ ب تە بکەت",
    "أضف رقم هاتفك أولاً ليتمكن السائق من الاتصال بك",
  ],
  "Bus drivers can only access their assigned bus": [
    "شوفێرێن پاسان تنێ دشێن بگەنە پاسێ بۆ وان هاتییە دیارکرن",
    "يمكن لسائقي الحافلات الوصول إلى الحافلة المخصصة لهم فقط",
  ],
  "Bus line not found": ["هێلا پاسێ نەهاتە دیتن", "خط الحافلة غير موجود"],
  "Bus not found": ["پاس نەهاتە دیتن", "الحافلة غير موجودة"],
  "Change your password first": [
    "دەستپێکێ پەیڤا نهێنی یا خۆ بگوهۆڕە",
    "غيّر كلمة مرورك أولاً",
  ],
  "Choose a bus for this driver": [
    "پاسەکێ بۆ ڤی شوفێری هەلبژێرە",
    "اختر حافلة لهذا السائق",
  ],
  "Driver not found": ["شوفێر نەهاتە دیتن", "السائق غير موجود"],
  "Enter a Gmail address, for example name@gmail.com": [
    "ناڤونیشانەکێ Gmail بنڤیسە، بۆ نموونە name@gmail.com",
    "أدخل عنوان Gmail، مثلاً name@gmail.com",
  ],
  "Enter a phone number of 7–20 digits": [
    "ژمارا تەلەفۆنێ ژ 7 هەتا 20 ژمارەیان بنڤیسە",
    "أدخل رقم هاتف من 7 إلى 20 رقماً",
  ],
  "Enter your phone number or your Gmail address": [
    "ژمارا تەلەفۆنا خۆ یان ناڤونیشانێ Gmail بنڤیسە",
    "أدخل رقم هاتفك أو عنوان Gmail",
  ],
  "Finish the trip first": [
    "دەستپێکێ گەشتێ ب دوماهی بینە",
    "أنهِ الرحلة أولاً",
  ],
  "Gmail codes are not set up yet": [
    "کۆدێن Gmail هێشتا نەهاتینە ڕێکخستن",
    "لم تُعدّ رموز Gmail بعد",
  ],
  "Gmail refused the sign-in; check the Gmail address and its app password": [
    "Gmail چوونا ژوور ڕەت کر؛ ناڤونیشان و پەیڤا نهێنی یا ئەپێ بپشکنە",
    "رفض Gmail الدخول؛ تحقق من العنوان وكلمة مرور التطبيق",
  ],
  "Gmail sign-in is not set up yet": [
    "چوونا ژوور ب Gmail هێشتا نەهاتییە ڕێکخستن",
    "لم يُعدّ تسجيل الدخول بـ Gmail بعد",
  ],
  "Google sign-in cannot be checked now; try again": [
    "نوکە چوونا ژوور ب Google ناهێتە پشتڕاستکرن؛ دووبارە تاقی بکە",
    "يتعذر التحقق من تسجيل الدخول بـ Google الآن؛ أعد المحاولة",
  ],
  "Google sign-in failed; try again": [
    "چوونا ژوور ب Google سەرنەکەفت؛ دووبارە تاقی بکە",
    "فشل تسجيل الدخول بـ Google؛ أعد المحاولة",
  ],
  "No bus is assigned to your account; ask the office": [
    "چ پاس بۆ ئەکاونتێ تە نەهاتییە دیارکرن؛ ژ نڤیسینگەهێ بپرسە",
    "لم تُخصص حافلة لحسابك؛ راجع المكتب",
  ],
  "Only bus driver accounts can be assigned a bus": [
    "پاس تنێ بۆ ئەکاونتێن شوفێرێن پاسان دهێتە دیارکرن",
    "يمكن تخصيص حافلة لحسابات سائقي الحافلات فقط",
  ],
  "Only bus driver accounts can use this page": [
    "تنێ ئەکاونتێن شوفێرێن پاسان دشێن ڤێ پەڕێ بکاربینن",
    "هذه الصفحة مخصصة لحسابات سائقي الحافلات فقط",
  ],
  "Only the AirLink OS owner can make the KSS owner": [
    "تنێ خودانێ AirLink OS دشێت ئەکاونتێ خودانێ KSS چێکەت",
    "يمكن لمالك AirLink OS فقط إنشاء حساب مالك KSS",
  ],
  "Only the KSS owner can do this": [
    "تنێ خودانێ KSS دشێت ڤی کاری بکەت",
    "يمكن لمالك KSS فقط تنفيذ هذا الإجراء",
  ],
  "Open the bus GPS link from the office": [
    "لینکا جهێ پاسێ ژ نڤیسینگەهێ ڤەکە",
    "افتح رابط موقع الحافلة من المكتب",
  ],
  "Order not found": ["داخوازی نەهاتە دیتن", "الطلب غير موجود"],
  "Save the Gmail address and its app password first": [
    "دەستپێکێ ناڤونیشانێ Gmail و پەیڤا نهێنی یا ئەپێ پاشەکەفت بکە",
    "احفظ عنوان Gmail وكلمة مرور التطبيق أولاً",
  ],
  "Save the Gmail app password again": [
    "پەیڤا نهێنی یا ئەپا Gmail دووبارە پاشەکەفت بکە",
    "احفظ كلمة مرور تطبيق Gmail مجدداً",
  ],
  "Session expired; sign in again": [
    "دەمێ دانیشتنێ ب دوماهی هات؛ دووبارە بچۆ ژوور",
    "انتهت الجلسة؛ سجّل الدخول مجدداً",
  ],
  "Sign in required": ["دڤێت بچییە ژوور", "يجب تسجيل الدخول"],
  "The KSS owner is already made; sign in": [
    "ئەکاونتێ خودانێ KSS هاتییە چێکرن؛ بچۆ ژوور",
    "تم إنشاء حساب مالك KSS مسبقاً؛ سجّل الدخول",
  ],
  "The current password is wrong": [
    "پەیڤا نهێنی یا نوکە خەلەتە",
    "كلمة المرور الحالية غير صحيحة",
  ],
  "The email could not be sent now; try again": [
    "نوکە ئیمەیل نەهاتە هنارتن؛ دووبارە تاقی بکە",
    "تعذر إرسال البريد الآن؛ أعد المحاولة",
  ],
  "The manager does not let you refuse orders": [
    "ڕێڤەبەر ڕێکێ نادەت تو داخوازیان ڕەت بکەی",
    "لا يسمح لك المدير برفض الطلبات",
  ],
  "The manager has not accepted your account yet": [
    "ڕێڤەبەری هێشتا ئەکاونتێ تە پەسەند نەکرییە",
    "لم يوافق المدير على حسابك بعد",
  ],
  "The owner account always has full access": [
    "ئەکاونتێ خودانی هەردەم هەمی دەستهەلاتان هەیە",
    "حساب المالك يمتلك جميع الصلاحيات دائماً",
  ],
  "The road route is unavailable. Try again.": [
    "ڕێکا جادێ بەردەست نینە. دووبارە تاقی بکە.",
    "المسار على الطرق غير متاح. أعد المحاولة.",
  ],
  "The road service did not answer; the line stays straight. Try again later.": [
    "خزمەتگوزاریا ڕێکان بەرسڤ نەدا؛ هێل ڕاست دمینیت. پاشی دووبارە تاقی بکە.",
    "لم تستجب خدمة الطرق؛ سيبقى الخط مستقيماً. حاول لاحقاً.",
  ],
  "This Gmail already has an account; sign in": [
    "ڤی Gmail ئەکاونتەک هەیە؛ بچۆ ژوور",
    "يوجد حساب بهذا الـ Gmail؛ سجّل الدخول",
  ],
  "This KSS account is stopped; ask the owner": [
    "ئەڤ ئەکاونتێ KSS هاتییە ڕاوەستاندن؛ ژ خودانی بپرسە",
    "حساب KSS هذا موقوف؛ راجع المالك",
  ],
  "This bus is stopped by the office": [
    "ئەڤ پاس ژ لایێ نڤیسینگەهێ ڤە هاتییە ڕاوەستاندن",
    "أوقف المكتب هذه الحافلة",
  ],
  "This car is not free now": [
    "ئەڤ ترۆمبێل نوکە ڤالا نینە",
    "هذه السيارة غير متاحة الآن",
  ],
  "This code is too old; ask for a new code": [
    "دەمێ ڤی کۆدی ب دوماهی هاتییە؛ کۆدەکێ نوی داخواز بکە",
    "انتهت صلاحية الرمز؛ اطلب رمزاً جديداً",
  ],
  "This driver account cannot do that now": [
    "ئەڤ ئەکاونتێ شوفێری نوکە ناشێت ڤی کاری بکەت",
    "لا يمكن لحساب السائق تنفيذ هذا الإجراء الآن",
  ],
  "This driver account is not active": [
    "ئەڤ ئەکاونتێ شوفێری چالاک نینە",
    "حساب السائق غير نشط",
  ],
  "This driver account is stopped; call the manager": [
    "ئەڤ ئەکاونتێ شوفێری هاتییە ڕاوەستاندن؛ پەیوەندیێ ب ڕێڤەبەری بکە",
    "حساب السائق موقوف؛ اتصل بالمدير",
  ],
  "This driver is on a trip; stop the account after the trip": [
    "ئەڤ شوفێر د گەشتەکێ دایە؛ پشتی گەشتێ ئەکاونتی ڕاوەستینە",
    "السائق في رحلة؛ أوقف الحساب بعد انتهائها",
  ],
  "This field is required": ["ڤێ خانێ پڕ بکە", "هذا الحقل مطلوب"],
  "This order has changed; refresh it": [
    "ئەڤ داخوازی هاتییە گوهۆڕین؛ نوو بکەڤە",
    "تغير هذا الطلب؛ حدّثه",
  ],
  "This order is already closed": [
    "ئەڤ داخوازی هاتییە داخستن",
    "هذا الطلب مغلق بالفعل",
  ],
  "This phone number already has an account": [
    "ڤێ ژمارا تەلەفۆنێ ئەکاونتەک هەیە",
    "يوجد حساب برقم الهاتف هذا",
  ],
  "This phone number already has an account; sign in": [
    "ڤێ ژمارا تەلەفۆنێ ئەکاونتەک هەیە؛ بچۆ ژوور",
    "يوجد حساب برقم الهاتف هذا؛ سجّل الدخول",
  ],
  "This place is outside the KSS service area": [
    "ئەڤ جه ل دەرڤەی دەڤەرا خزمەتگوزاریا KSS یە",
    "هذا المكان خارج منطقة خدمة KSS",
  ],
  "This trip has started and cannot be cancelled": [
    "ئەڤ گەشت دەستپێکرییە و ناهێتە بەتالکرن",
    "بدأت الرحلة ولا يمكن إلغاؤها",
  ],
  "This username is already used": [
    "ئەڤ ناڤێ بکارهێنەری هاتییە بکارئینان",
    "اسم المستخدم مستخدم بالفعل",
  ],
  "Too many wrong codes; ask for a new code": [
    "کۆدێن خەلەت گەلەک بوون؛ کۆدەکێ نوی داخواز بکە",
    "أُدخلت رموز خاطئة كثيرة؛ اطلب رمزاً جديداً",
  ],
  "Use 3–32 letters, digits, dots, dashes or underscores": [
    "3–32 پیت، ژمارە، خال، - یان _ بکاربینە",
    "استخدم من 3 إلى 32 حرفاً أو رقماً أو نقطة أو شرطة أو شرطة سفلية",
  ],
  "Wait a minute before asking for a new code": [
    "بەری داخوازا کۆدەکێ نوی خولەکەکێ چاڤەڕێ بە",
    "انتظر دقيقة قبل طلب رمز جديد",
  ],
  "Wrong code; check the email and try again": [
    "کۆد خەلەتە؛ ئیمەیلێ بپشکنە و دووبارە تاقی بکە",
    "الرمز غير صحيح؛ تحقق من البريد وأعد المحاولة",
  ],
  "You already gave stars for this trip": [
    "تە ئەڤ گەشت هەلسەنگاندییە",
    "سبق أن قيّمت هذه الرحلة",
  ],
  "You already have an open order": [
    "داخوازیەکا ڤەکری یا تە هەیە",
    "لديك طلب مفتوح بالفعل",
  ],
  "You can give stars after the trip is done": [
    "پشتی گەشت ب دوماهی دهێت تو دشێی هەلسەنگاندنێ بکەی",
    "يمكنك التقييم بعد انتهاء الرحلة",
  ],
  "Your Gmail address is not confirmed by Google": [
    "ناڤونیشانێ Gmail یێ تە ژ لایێ Google ڤە نەهاتییە پشتڕاستکرن",
    "لم تؤكد Google عنوان Gmail الخاص بك",
  ],
  "Your KSS account is not allowed to do this": [
    "ئەکاونتێ تە یێ KSS دەستهەلاتا ڤی کاری نینە",
    "لا يملك حساب KSS الخاص بك صلاحية تنفيذ هذا الإجراء",
  ],
  "Asset not found": ["فایل نەهاتە دیتن", "الملف غير موجود"],
  "Choose a color available for this model.": [
    "ڕەنگەکێ بەردەست بۆ ڤی مودێلی هەلبژێرە.",
    "اختر لوناً متاحاً لهذا الموديل.",
  ],
  "Choose an available vehicle color for a color-specific map icon.": [
    "بۆ ئایکۆنا نەخشێ یا ڕەنگەکێ دیارکری، ڕەنگەکێ بەردەست هەلبژێرە.",
    "اختر لون مركبة متاحاً لأيقونة الخريطة الخاصة بلون محدد.",
  ],
  "Drivers use this model. Deactivate it or reassign those drivers before deleting.": [
    "شوفێر ڤی مودێلی بکار دئینن. نەچالاک بکە یان بەری ژێبرنێ مودێلەکێ دی بۆ وان دیار بکە.",
    "يستخدم سائقون هذا الموديل. عطّله أو عيّن لهم موديلاً آخر قبل حذفه.",
  ],
  "Each available color must have a different hex value.": [
    "دڤێت کۆدێ هەر ڕەنگەکێ ژ یێن دی جودا بیت.",
    "يجب أن تكون القيمة الست عشرية لكل لون مختلفة.",
  ],
  "Include the current vehicle version.": [
    "وەشانا نوکە یا ترۆمبێلێ دگەل داخوازێ بهنێرە.",
    "أرفق الإصدار الحالي للمركبة.",
  ],
  "Material names must be at most 120 characters.": [
    "ناڤێن مادەیان دڤێت ژ 120 پیتان درێژتر نەبن.",
    "يجب ألا تتجاوز أسماء المواد 120 حرفاً.",
  ],
  "Only authorized owners and managers can manage vehicle models.": [
    "تنێ خودان و ڕێڤەبەرێن خۆدان دەستهەلات دشێن مودێلێن ترۆمبێلان ڕێڤە ببەن.",
    "يمكن للمالكين والمديرين المخوّلين فقط إدارة موديلات المركبات.",
  ],
  "Renderer file not found": [
    "فایلێ پیشاندانێ نەهاتە دیتن",
    "ملف العارض غير موجود",
  ],
  "This vehicle model is inactive. Choose an active model.": [
    "ئەڤ مودێل نەچالاکە. مودێلەکێ چالاک هەلبژێرە.",
    "هذا الموديل غير نشط. اختر موديلاً نشطاً.",
  ],
  "Unknown slot or too many files.": [
    "جهێ فایلی نەناسراوە یان ژمارا فایلان گەلەکە.",
    "موضع الملف غير معروف أو عدد الملفات كبير جداً.",
  ],
  "Use letters, digits, spaces or hyphens for the license plate.": [
    "بۆ ژمارا تابلۆیێ پیت، ژمارە، بۆشایی یان - بکاربینە.",
    "استخدم الحروف والأرقام والمسافات والشرطات لرقم اللوحة.",
  ],
  "Vehicle assets must total no more than 30 MB.": [
    "قەبارەیێ گشتی یێ فایلێن ترۆمبێلێ دڤێت ژ 30 مێگابایتان پتر نەبیت.",
    "يجب ألا يتجاوز إجمالي ملفات المركبة 30 ميغابايت.",
  ],
  "Vehicle uploads must total no more than 30 MB.": [
    "قەبارەیێ گشتی یێ فایلێن ترۆمبێلێ دڤێت ژ 30 مێگابایتان پتر نەبیت.",
    "يجب ألا يتجاوز إجمالي ملفات المركبة 30 ميغابايت.",
  ],
  "Vehicle model not found": [
    "مودێلێ ترۆمبێلێ نەهاتە دیتن",
    "موديل المركبة غير موجود",
  ],
  "Both Firestore and Storage emulators must be configured.": [
    "دڤێت هەردوو هاوشێوەکەرێن Firestore و Storage بهێنە ڕێکخستن.",
    "يجب إعداد محاكيَي Firestore وStorage معاً.",
  ],
  "The vehicle catalog could not connect to Firebase. Try again.": [
    "لیستا ترۆمبێلان نەشیا ب Firebase ڤە بهێتە گرێدان. دووبارە تاقی بکە.",
    "تعذر اتصال كتالوج المركبات بـ Firebase. أعد المحاولة.",
  ],
  "The vehicle catalog needs its Firebase connection configured.": [
    "پەیوەندیا Firebase یا لیستا ترۆمبێلان پێدڤی ب ڕێکخستنێ هەیە.",
    "يحتاج اتصال كتالوج المركبات بـ Firebase إلى إعداد.",
  ],
  "This vehicle changed. Reload it before deleting it.": [
    "ئەڤ ترۆمبێل هاتییە گوهۆڕین. بەری ژێبرنێ نوو بکەڤە.",
    "تغيرت هذه المركبة. أعد تحميلها قبل حذفها.",
  ],
  "This vehicle changed. Reload it before saving again.": [
    "ئەڤ ترۆمبێل هاتییە گوهۆڕین. بەری پاشەکەفتکرنێ نوو بکەڤە.",
    "تغيرت هذه المركبة. أعد تحميلها قبل الحفظ مجدداً.",
  ],
  "Vehicle emulators require a demo- project ID.": [
    "هاوشێوەکەرێن ترۆمبێلان پێدڤی ب ناسنامەیا پرۆژەیەکی هەنە یا ب demo- دەستپێبکەت.",
    "تتطلب محاكيات المركبات معرّف مشروع يبدأ بـ demo-.",
  ],
  "This glTF model is malformed or missing a required resource.": [
    "ئەڤ مودێلێ glTF خەلەتە یان فایلەکێ پێدڤی کێمە.",
    "موديل glTF غير صالح أو ينقصه ملف مطلوب.",
  ],
  "This image could not be read.": [
    "ئەڤ وێنە نەهاتە خواندن.",
    "تعذرت قراءة الصورة.",
  ],
  "Use ordinary file names without URLs or special path characters.": [
    "ناڤێن ئاسایی یێن فایلان بکاربینە، بێ لینک و پیتێن تایبەت یێن ڕێڕەوێ.",
    "استخدم أسماء ملفات عادية دون روابط أو رموز مسار خاصة.",
  ],
  "Invalid asset file path.": ["ڕێڕەوێ فایلی خەلەتە.", "مسار ملف غير صالح."],
  "Unknown vehicle asset slot.": [
    "جهێ فایلێ ترۆمبێلێ نەناسراوە.",
    "موضع ملف المركبة غير معروف.",
  ],
  "Upload up to 32 files, totaling no more than 30 MB.": [
    "هەتا 32 فایلان بار بکە، ب قەبارەیێ گشتی 30 مێگابایت یان کێمتر.",
    "ارفع حتى 32 ملفاً بحجم إجمالي لا يتجاوز 30 ميغابايت.",
  ],
  "Choose one GLB or glTF model, with its referenced buffers and textures.": [
    "مودێلەکێ GLB یان glTF دگەل فایلێن داتایان و وێنەیێن پەیوەندیدار هەلبژێرە.",
    "اختر موديل GLB أو glTF واحداً مع ملفات البيانات والخامات المرتبطة به.",
  ],
  "Use PNG or WebP images.": [
    "وێنەیێن PNG یان WebP بکاربینە.",
    "استخدم صور PNG أو WebP.",
  ],
  "Images must be at least 8 pixels and no more than 16 megapixels.": [
    "وێنە دڤێت کێمتر ژ 8 پیکسەل و پتر ژ 16 مێگاپیکسەل نەبن.",
    "يجب ألا تقل أبعاد الصورة عن 8 بكسل وألا تتجاوز 16 ميغابكسل.",
  ],
  "Map icons need a transparent PNG or WebP background.": [
    "ئایکۆنێن نەخشێ پێدڤی ب پاشبنەمایەکێ شەفاف یێ PNG یان WebP هەنە.",
    "تحتاج أيقونات الخريطة إلى خلفية شفافة بصيغة PNG أو WebP.",
  ],
  "Invalid KTX2 texture.": [
    "وێنەیا ڕووپۆشێ یا KTX2 خەلەتە.",
    "خامة KTX2 غير صالحة.",
  ],
  "Use a 2D KTX2 texture no larger than 16 megapixels.": [
    "وێنەیا ڕووپۆشێ یا دوو ڕەهەندی KTX2 ب قەبارەیێ 16 مێگاپیکسەل یان کێمتر بکاربینە.",
    "استخدم خامة KTX2 ثنائية الأبعاد لا تتجاوز 16 ميغابكسل.",
  ],
  "Each file in a model bundle needs a different name.": [
    "دڤێت هەر فایلەک د پاکێجا مودێلی دا ناڤەکێ جودا هەبیت.",
    "يجب أن يكون لكل ملف في حزمة الموديل اسم مختلف.",
  ],
  "Choose one PNG or WebP image for this slot.": [
    "بۆ ڤی جهی وێنەیەکا PNG یان WebP هەلبژێرە.",
    "اختر صورة PNG أو WebP واحدة لهذا الموضع.",
  ],
  "Use a glTF 2.0 model.": [
    "مودێلەکێ glTF 2.0 بکاربینە.",
    "استخدم موديل glTF 2.0.",
  ],
  "This model is too complex for a live mobile map.": [
    "ئەڤ مودێل بۆ نەخشەیا ڕاستەوخۆ یا مۆبایلێ گەلەک ئالۆزە.",
    "هذا الموديل معقد جداً لخريطة مباشرة على الهاتف.",
  ],
  "Use an optimized model with no more than 300,000 triangles.": [
    "مودێلەکێ باشترکری بکاربینە کو ژ 300,000 سێگۆشەیان پتر نەبیت.",
    "استخدم موديلاً محسّناً لا يتجاوز 300,000 مثلث.",
  ],
  "Use a valid glTF 2.0 GLB file.": [
    "فایلەکێ دروست یێ glTF 2.0 GLB بکاربینە.",
    "استخدم ملف GLB صالحاً بإصدار glTF 2.0.",
  ],
  "The GLB file has no scene description.": [
    "فایلێ GLB پێناسەیا دیمەنی نینە.",
    "لا يحتوي ملف GLB على وصف للمشهد.",
  ],
  "An embedded image references an invalid buffer range.": [
    "وێنەیەکا ناڤخۆیی ئاماژە ب بەشەکێ خەلەت یێ داتایان دکەت.",
    "تشير صورة مضمّنة إلى نطاق بيانات غير صالح.",
  ],
  "The GLB file has a truncated or invalid chunk.": [
    "بەشەکێ فایلێ GLB کێم یان خەلەتە.",
    "يحتوي ملف GLB على جزء ناقص أو غير صالح.",
  ],
  "Include the referenced file: {file}": [
    "فایلێ ئاماژەپێکری زێدە بکە: {file}",
    "أرفق الملف المشار إليه: {file}",
  ],
  "glTF companions must be buffers or bitmap textures.": [
    "فایلێن پێکڤە یێن glTF دڤێت فایلێن داتایان یان وێنەیێن ڕووپۆشێ بن.",
    "يجب أن تكون ملفات glTF المرافقة ملفات بيانات أو خامات صورية.",
  ],
  "Embedded glTF resources must be binary buffers or bitmap textures.": [
    "فایلێن ناڤخۆیی یێن glTF دڤێت داتایێن باینەری یان وێنەیێن ڕووپۆشێ بن.",
    "يجب أن تكون موارد glTF المضمّنة ملفات بيانات ثنائية أو خامات صورية.",
  ],
  "An embedded resource is too large.": [
    "فایلەکێ ناڤخۆیی گەلەک مەزنە.",
    "أحد الملفات المضمّنة كبير جداً.",
  ],
  "Embedded textures must be PNG, JPEG or WebP images.": [
    "وێنەیێن ڕووپۆشێ یێن ناڤخۆیی دڤێت PNG، JPEG یان WebP بن.",
    "يجب أن تكون الخامات المضمّنة صور PNG أو JPEG أو WebP.",
  ],
  "Please check the entered values and try again.": [
    "نرخێن نڤیسی بپشکنە و دووبارە تاقی بکە.",
    "تحقق من القيم المدخلة وأعد المحاولة.",
  ],
  "This item was not found. Refresh and try again.": [
    "ئەڤ تشت نەهاتە دیتن. نوو بکەڤە و دووبارە تاقی بکە.",
    "هذا العنصر غير موجود. حدّث الصفحة وأعد المحاولة.",
  ],
  "This information changed. Refresh and try again.": [
    "ئەڤ زانیاری هاتینە گوهۆڕین. نوو بکەڤە و دووبارە تاقی بکە.",
    "تغيرت هذه المعلومات. حدّث الصفحة وأعد المحاولة.",
  ],
  "Too many attempts. Please wait and try again.": [
    "هەوڵدان گەلەک بوون. چاڤەڕێ بە و دووبارە تاقی بکە.",
    "محاولات كثيرة. انتظر قليلاً وأعد المحاولة.",
  ],
  "The request could not be completed. Try again.": [
    "داخوازی نەهاتە تەمامکرن. دووبارە تاقی بکە.",
    "تعذر إكمال الطلب. أعد المحاولة.",
  ],
  "Use at least {count} characters.": [
    "کێمتر ژ {count} پیتان بکار نەئینە.",
    "استخدم {count} أحرف على الأقل.",
  ],
  "Use no more than {count} characters.": [
    "پتر ژ {count} پیتان بکار نەئینە.",
    "استخدم {count} أحرف على الأكثر.",
  ],
  "Enter a value greater than or equal to {count}.": [
    "نرخەکێ مەزنتر یان یەکسان ب {count} بنڤیسە.",
    "أدخل قيمة أكبر من أو تساوي {count}.",
  ],
  "Enter a value less than or equal to {count}.": [
    "نرخەکێ بچووکتر یان یەکسان ب {count} بنڤیسە.",
    "أدخل قيمة أصغر من أو تساوي {count}.",
  ],
};

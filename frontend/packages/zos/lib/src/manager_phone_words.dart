import 'strings.dart';
import 'whatsapp_words.dart';

String managerPhoneText(ZosLanguage language, String value) {
  final words = managerPhoneWords[value];
  if (words == null || language == ZosLanguage.english) {
    return whatsappText(language, value);
  }
  return words[switch (language) {
    ZosLanguage.badini => 0,
    ZosLanguage.sorani => 1,
    _ => 2,
  }];
}

const managerPhoneWords = <String, List<String>>{
  'Activate your manager account': [
    'هەژمارا بەڕێڤەبەری یا خۆ چالاک بکە',
    'هەژماری بەڕێوەبەرەکەت چالاک بکە',
    'فعّل حساب المدير',
  ],
  'Verify the phone number added by the owner to open your manager panel.': [
    'ژمارا تەلەفۆنێ یا خاوەنی زێدەکری پشتڕاست بکە دا پەنێلا بەڕێڤەبەری بکەیەڤە.',
    'ژمارەی مۆبایلەکەی خاوەن زیادیکردووە پشتڕاست بکەرەوە بۆ کردنەوەی پانێڵی بەڕێوەبەر.',
    'تحقق من رقم الهاتف الذي أضافه المالك لفتح لوحة المدير.',
  ],
  'Wrong number? Ask the owner to update it.': [
    'ژمارە خەلەتە؟ ژ خاوەنی بخواز بگوهۆڕیت.',
    'ژمارەکە هەڵەیە؟ داوا لە خاوەن بکە بیگۆڕێت.',
    'الرقم غير صحيح؟ اطلب من المالك تحديثه.',
  ],
  'Verify and activate': [
    'پشتڕاست و چالاک بکە',
    'پشتڕاست بکەرەوە و چالاک بکە',
    'تحقق وفعّل الحساب',
  ],
  'Manager phone number': [
    'ژمارا تەلەفۆنا بەڕێڤەبەری',
    'ژمارەی مۆبایلی بەڕێوەبەر',
    'رقم هاتف المدير',
  ],
  'Require phone activation': [
    'چالاککرن ب تەلەفۆنێ پێدڤیە',
    'چالاککردن بە مۆبایل پێویست بێت',
    'اشتراط التفعيل بالهاتف',
  ],
  'The manager verifies this number by SMS or WhatsApp on first login.': [
    'بەڕێڤەبەر ل چوونا ژوور یا ئێکێ ڤێ ژمارێ ب SMS یان واتساپێ پشتڕاست دکەت.',
    'بەڕێوەبەر لە یەکەم چوونەژوورەوەدا ئەم ژمارەیە بە SMS یان واتساپ پشتڕاست دەکاتەوە.',
    'يتحقق المدير من هذا الرقم عبر SMS أو واتساب عند أول تسجيل دخول.',
  ],
  'Phone activation': [
    'چالاککرن ب تەلەفۆنێ',
    'چالاککردن بە مۆبایل',
    'التفعيل بالهاتف',
  ],
  'Phone verified': [
    'ژمارە هاتە پشتڕاستکرن',
    'ژمارە پشتڕاست کراوەتەوە',
    'تم التحقق من الهاتف',
  ],
  'Awaiting phone activation': [
    'ل هیڤیا چالاککرنا تەلەفۆنێ',
    'چاوەڕوانی چالاککردن بە مۆبایل',
    'بانتظار التفعيل بالهاتف',
  ],
  'Update phone': ['ژمارێ بگوهۆڕە', 'نوێکردنەوەی ژمارە', 'تحديث الهاتف'],
  'Changing this number signs the manager out and requires verification again.': [
    'گوهۆڕینا ڤێ ژمارێ بەڕێڤەبەری دەردئێخیت و دووبارە پشتڕاستکرن پێدڤیە.',
    'گۆڕینی ئەم ژمارەیە بەڕێوەبەر دەردەکات و پێویستی بە پشتڕاستکردنەوەی نوێ دەبێت.',
    'تغيير الرقم يسجل خروج المدير ويتطلب التحقق مجدداً.',
  ],
  'Enable SMS or WhatsApp verification in the owner settings first.': [
    'بەرێ ل ڕێکخستنێن خاوەنی پشتڕاستکرنا SMS یان واتساپێ چالاک بکە.',
    'سەرەتا پشتڕاستکردنەوەی SMS یان واتساپ لە ڕێکخستنەکانی خاوەن چالاک بکە.',
    'فعّل التحقق عبر SMS أو واتساب من إعدادات المالك أولاً.',
  ],
  'Phone verification is unavailable. Contact the owner.': [
    'پشتڕاستکرنا تەلەفۆنێ بەردەست نینە. پەیوەندیێ ب خاوەنی بکە.',
    'پشتڕاستکردنەوەی مۆبایل بەردەست نییە. پەیوەندی بە خاوەن بکە.',
    'التحقق بالهاتف غير متاح. تواصل مع المالك.',
  ],
  'Verify your phone number to activate your manager account.': [
    'ژمارا خۆ پشتڕاست بکە دا هەژمارا بەڕێڤەبەری چالاک بکەی.',
    'ژمارەکەت پشتڕاست بکەرەوە بۆ چالاککردنی هەژماری بەڕێوەبەر.',
    'تحقق من رقم هاتفك لتفعيل حساب المدير.',
  ],
  'This manager account cannot be activated. Contact the owner.': [
    'ئەڤ هەژمارە ناهێتە چالاککرن. پەیوەندیێ ب خاوەنی بکە.',
    'ئەم هەژمارە چالاک ناکرێت. پەیوەندی بە خاوەن بکە.',
    'لا يمكن تفعيل هذا الحساب. تواصل مع المالك.',
  ],
  'Enter the manager phone number.': [
    'ژمارا تەلەفۆنا بەڕێڤەبەری بنڤیسە.',
    'ژمارەی مۆبایلی بەڕێوەبەر بنووسە.',
    'أدخل رقم هاتف المدير.',
  ],
};

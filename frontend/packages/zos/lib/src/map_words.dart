import 'package:flutter/widgets.dart';
import 'strings.dart';

String mapText(BuildContext context, String key) {
  const words = <String, List<String>>{
    'Search map': ['ل نەخشێ بگەڕە', 'لە نەخشە بگەڕێ', 'البحث في الخريطة'],
    'Search': ['لێگەڕین', 'گەڕان', 'بحث'],
    'No places found. Try another name.': [
      'جه نەهاتنە دیتن. ناڤەکێ دی تاقی بکە.',
      'شوێن نەدۆزرایەوە. ناوێکی تر تاقی بکەوە.',
      'لم يتم العثور على أماكن. جرّب اسماً آخر.',
    ],
    'Enter at least three characters.': [
      'کێمترین سێ پیتان بنڤیسە.',
      'لانیکەم سێ پیت بنووسە.',
      'أدخل ثلاثة أحرف على الأقل.',
    ],
    'Address search is unavailable. Try again or choose a point on the map.': [
      'لێگەڕینا ناڤونیشانان بەردەست نینە. دووبارە هەوڵ بدە یان جهەکی ل نەخشێ هەلبژێرە.',
      'گەڕانی ناونیشان بەردەست نییە. هەوڵ بدەوە یان شوێنێک لە نەخشە هەڵبژێرە.',
      'البحث عن العناوين غير متاح. حاول مجدداً أو اختر نقطة على الخريطة.',
    ],
    'Please wait a moment before searching again.': [
      'کەمەکێ بهێنە بەری دووبارە لێگەڕینێ.',
      'کەمێک چاوەڕێ بکە پێش گەڕانەوە.',
      'انتظر قليلاً قبل البحث مجدداً.',
    ],
    'Map unavailable. Try again.': [
      'نەخشە بەردەست نینە. دووبارە هەوڵ بدە.',
      'نەخشە بەردەست نییە. هەوڵ بدەوە.',
      'الخريطة غير متاحة. حاول مجدداً.',
    ],
    'Selected location': [
      'جهێ هەلبژارتی',
      'شوێنی هەڵبژێردراو',
      'الموقع المحدد',
    ],
    'Try again': ['دووبارە هەوڵ بدە', 'دووبارە هەوڵ بدەوە', 'حاول مجدداً'],
  };
  final language = ZosLocale.of(context), values = words[key];
  if (values == null) return zosUiText(language, key);
  if (language == ZosLanguage.english) return key;
  return values[switch (language) {
    ZosLanguage.badini => 0,
    ZosLanguage.sorani => 1,
    _ => 2,
  }];
}

import 'app_language.dart';

String offerText(dynamic value) {
  if (value is! Map) return value?.toString() ?? '';
  final selected = value[appLanguage.value.code]?.toString().trim() ?? '';
  return selected.isNotEmpty ? selected : value['en']?.toString() ?? '';
}

String offerPrice(dynamic value) => (value?.toString() ?? '—').replaceAllMapped(
  RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
  (m) => '${m[1]},',
);

class AirLinkOffer {
  AirLinkOffer(Map<String, dynamic> value) : data = Map.of(value);
  final Map<String, dynamic> data;
  String get id => '${data['id'] ?? ''}';
  String get title => offerText(data['title']);
  String get description => offerText(data['description']);
  String get price => offerPrice(data['price_iqd']);
  List<Map<String, dynamic>> get items => (data['items'] as List? ?? [])
      .map((item) => Map<String, dynamic>.from(item))
      .toList();
  bool activeAt(DateTime instant) {
    final start = DateTime.tryParse('${data['starts_at'] ?? ''}');
    final end = DateTime.tryParse('${data['expires_at'] ?? ''}');
    return (start == null || !start.isAfter(instant)) &&
        (end == null || end.isAfter(instant));
  }

  String itemLabel(Map<String, dynamic> item) {
    final unit = switch (item['unit']) {
      'm' => '${tr('meters')} ',
      'month' => '${tr('month')} ',
      _ => '× ',
    };
    return '${item['quantity']} $unit${offerText(item['name'])}';
  }
}

/// A monthly package card. No speeds: only name, price, colour, icon and the
/// benefits the owner typed.
class AirLinkPackage {
  AirLinkPackage(Map<String, dynamic> value) : data = Map.of(value);
  final Map<String, dynamic> data;
  String get id => '${data['id'] ?? ''}';
  String get name => offerText(data['name']);
  String get description => offerText(data['description']);
  String get price => offerPrice(data['price_iqd']);
  String get color => '${data['color'] ?? 'blue'}';
  String get icon => '${data['icon'] ?? 'wifi'}';
  bool get featured => data['featured'] == true;
  String get badge => offerText(data['badge']);
  List<String> get benefits => [
    for (final benefit in data['benefits'] as List? ?? const [])
      if (offerText(benefit).isNotEmpty) offerText(benefit),
  ];
}

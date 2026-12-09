/// Display decimal prices without trailing zeros; keep API values unchanged.
String displayPaymentAmount(Object? value) {
  final text = value?.toString() ?? '—';
  if (!RegExp(r'^-?\d+\.\d+$').hasMatch(text)) return text;
  return text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
}

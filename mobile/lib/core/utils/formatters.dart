import 'package:intl/intl.dart';

final _tl0 = NumberFormat.currency(locale: 'tr_TR', symbol: '₺', decimalDigits: 0);
final _tl2 = NumberFormat.currency(locale: 'tr_TR', symbol: '₺', decimalDigits: 2);

String formatPrice(num value) => (value % 1 == 0 ? _tl0 : _tl2).format(value);

// Biçimlendiriciler bir kez oluşturulur (liste öğelerinde her çağrıda yeniden kurulmasın)
final _dLong = DateFormat('d MMMM y', 'tr_TR');
final _dShort = DateFormat('d MMM', 'tr_TR');
final _dTime = DateFormat('d MMM y HH:mm', 'tr_TR');
final _dDayMonth = DateFormat('d MMMM', 'tr_TR');
final _dWeekday = DateFormat('d MMMM EEEE', 'tr_TR');
final _int = NumberFormat.decimalPattern('tr_TR');
final _hm = DateFormat('HH:mm', 'tr_TR');
final _nonDigit = RegExp(r'\D');

String formatDate(DateTime d) => _dLong.format(d);

String formatShortDate(DateTime d) => _dShort.format(d);

String formatDateTime(DateTime d) => _dTime.format(d);

/// "14 Kasım"
String formatDayMonth(DateTime d) => _dDayMonth.format(d);

/// "14 Kasım Cuma"
String formatDayMonthWeekday(DateTime d) => _dWeekday.format(d);

/// "Saat 21:30"
String formatTime(DateTime d) => 'Saat ${_hm.format(d)}';

/// "12.345"
String formatInt(num v) => _int.format(v);

/// "Bugün son gün", "Son 3 gün", "Sona erdi"
String endsInLabel(DateTime end) {
  final diff = end.difference(DateTime.now());
  if (diff.isNegative) return 'Sona erdi';
  if (diff.inHours < 24) return 'Bugün son gün';
  return 'Son ${(diff.inHours / 24).ceil()} gün';
}

bool isEndingSoon(DateTime end) {
  final diff = end.difference(DateTime.now());
  return !diff.isNegative && diff.inHours < 48;
}

/// "0532 123 45 67" görünümü
String formatPhone(String phone) {
  var d = phone.replaceAll(_nonDigit, '');
  if (d.startsWith('90') && d.length == 12) d = '0${d.substring(2)}';
  if (d.length == 10) d = '0$d';
  if (d.length != 11) return phone;
  return '${d.substring(0, 4)} ${d.substring(4, 7)} ${d.substring(7, 9)} ${d.substring(9)}';
}

/// Fiyat alanı: "12,50" → 12.5
double? parsePriceInput(String text) {
  final t = text.trim().replaceAll(' ', '').replaceAll(',', '.');
  if (t.isEmpty) return null;
  return double.tryParse(t);
}

String priceToInput(double? v) {
  if (v == null) return '';
  return v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(2).replaceAll('.', ',');
}

/// Türkçe tamlayan eki (ünlü uyumu): Antakya'nın, İskenderun'un, Defne'nin, Altınözü'nün
String withGenitive(String word) {
  const vowels = {'a': 'ın', 'ı': 'ın', 'e': 'in', 'i': 'in', 'o': 'un', 'u': 'un', 'ö': 'ün', 'ü': 'ün'};
  final lower = word.replaceAll('İ', 'i').replaceAll('I', 'ı').toLowerCase();
  String? suffix;
  for (var i = lower.length - 1; i >= 0; i--) {
    suffix = vowels[lower[i]];
    if (suffix != null) break;
  }
  suffix ??= 'in';
  final endsWithVowel = lower.isNotEmpty && vowels.containsKey(lower[lower.length - 1]);
  return "$word'${endsWithVowel ? 'n' : ''}$suffix";
}

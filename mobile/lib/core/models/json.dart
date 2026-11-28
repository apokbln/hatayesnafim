// JSON ayrıştırma yardımcıları (kod üretimi kullanmadan güvenli dönüşüm)

DateTime? parseDate(Object? v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

double? parseDouble(Object? v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString());
}

int parseInt(Object? v, [int fallback = 0]) {
  if (v is num) return v.toInt();
  return int.tryParse('$v') ?? fallback;
}

String? str(Object? v) => v?.toString();

Map<String, dynamic> asMap(Object? v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

List<Map<String, dynamic>> asList(Object? v) => v is List ? v.map(asMap).toList() : <Map<String, dynamic>>[];

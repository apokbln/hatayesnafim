import 'package:flutter/foundation.dart';

/// API adresi:
///  - `--dart-define=API_BASE_URL=http://192.168.1.20:4000/api/v1` ile verilebilir (gerçek telefon için şart).
///  - Verilmezse: web'de sayfanın açıldığı sunucu (panel backend'den /admin altında sunulur),
///    Android emülatör → 10.0.2.2, iOS simülatör → localhost.
class Env {
  Env._();

  static const _fromDefine = String.fromEnvironment('API_BASE_URL');

  static String get apiBaseUrl {
    if (_fromDefine.isNotEmpty) return _fromDefine;
    // Yönetim paneli backend'den (ör. http://192.168.1.101:4000/admin) sunulduğunda API aynı adreste:
    // localhost, yerel ağ IP'si veya canlıdaki alan adı fark etmeden çalışır, CORS ayarı gerekmez.
    if (kIsWeb && Uri.base.hasAuthority && Uri.base.port != 5000) return '${Uri.base.origin}/api/v1';
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:4000/api/v1';
    }
    return 'http://localhost:4000/api/v1';
  }

  /// "http://host:4000" — göreli görsel yollarını ("/uploads/x.jpg") tamamlamak için.
  static String get serverOrigin {
    final uri = Uri.parse(apiBaseUrl);
    return '${uri.scheme}://${uri.authority}';
  }
}

/// Backend yerel depolama kullanıyorsa görsel url'leri göreli gelir; tam adrese çevirir.
String? resolveImageUrl(String? url) {
  if (url == null || url.isEmpty) return null;
  if (url.startsWith('http://') || url.startsWith('https://')) return url;
  return '${Env.serverOrigin}$url';
}

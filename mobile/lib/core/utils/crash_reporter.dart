import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Uygulama sürümü — pubspec.yaml'daki `version` ile aynı tutun (hata kayıtlarında görünür).
const kAppVersion = '1.0.1+3';

/// Basit çökme / hata takibi: yakalanmamış hatalar Supabase'e gönderilir
/// (log_client_error RPC), admin panelinde "Hatalar" sayfasında görünür.
/// Kişi bilgisi gönderilmez: sadece hata metni, yığın izi, platform ve sürüm.
/// Geliştirme modunda (flutter run) gönderilmez; hatalar zaten konsolda görünür.
class CrashReporter {
  CrashReporter._();

  static final _sentThisSession = <int>{};
  static const _maxPerSession = 20;

  static void init() {
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      previous?.call(details);
      report(details.exception, details.stack, context: details.context?.toDescription());
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      report(error, stack, fatal: true);
      return true;
    };
  }

  /// Ağ kesintisi, görsel indirilememesi gibi hata olmayan durumlar kaydedilmez.
  static bool _isNoise(Object e, String msg) =>
      e is AuthException ||
      e is PostgrestException ||
      e is FunctionException ||
      e is StorageException ||
      msg == 'Cancelled' || // harita kaydırılırken gereksiz kalan karo isteklerinin iptali
      msg.contains('ClientException') ||
      msg.contains('NetworkImageLoadException') ||
      msg.contains('HTTP request failed, statusCode') ||
      msg.contains('Connection closed') ||
      msg.contains('SocketException') ||
      msg.contains('Failed host lookup');

  static Future<void> report(Object error, StackTrace? stack, {bool fatal = false, String? context}) async {
    if (kDebugMode) return;
    final msg = error.toString();
    if (_isNoise(error, msg)) return;

    final key = Object.hash(msg, stack?.toString().split('\n').take(3).join());
    if (_sentThisSession.length >= _maxPerSession || !_sentThisSession.add(key)) return;

    try {
      await Supabase.instance.client
          .rpc<dynamic>(
            'log_client_error',
            params: {
              'p_message': _trim(msg, 1000),
              'p_stack': stack == null ? null : _trim(stack.toString(), 6000),
              'p_context': context == null || context.isEmpty ? null : _trim(context, 300),
              'p_fatal': fatal,
              'p_platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
              'p_app_version': kAppVersion,
            },
          )
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      // Supabase henüz başlatılmadıysa veya hata bildirimi de başarısız olursa yapılacak bir şey yok
    }
  }

  static String _trim(String s, int max) => s.length > max ? s.substring(0, max) : s;
}

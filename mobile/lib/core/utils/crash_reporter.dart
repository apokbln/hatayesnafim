import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../config/env.dart';

/// Uygulama sürümü — pubspec.yaml'daki `version` ile aynı tutun (hata kayıtlarında görünür).
const kAppVersion = '1.0.0+1';

/// Basit çökme / hata takibi: yakalanmamış hatalar kendi backend'imize gönderilir
/// (POST /client-errors), admin panelinde "Hatalar" sayfasında görünür.
/// Kişi bilgisi gönderilmez: sadece hata metni, yığın izi, platform ve sürüm.
/// Geliştirme modunda (flutter run) gönderilmez; hatalar zaten konsolda görünür.
class CrashReporter {
  CrashReporter._();

  static Dio? _dio;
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
      e is DioException ||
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

    _dio ??= Dio(BaseOptions(
      baseUrl: Env.apiBaseUrl,
      connectTimeout: const Duration(seconds: 5),
      sendTimeout: const Duration(seconds: 5),
      receiveTimeout: const Duration(seconds: 5),
    ));
    try {
      await _dio!.post('/client-errors', data: {
        'message': msg.length > 1000 ? msg.substring(0, 1000) : msg,
        if (stack != null) 'stack': _trim(stack.toString(), 6000),
        if (context != null && context.isNotEmpty) 'context': _trim(context, 300),
        'fatal': fatal,
        'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
        'appVersion': kAppVersion,
      });
    } catch (_) {
      // Hata bildirimi de başarısız olursa yapılacak bir şey yok
    }
  }

  static String _trim(String s, int max) => s.length > max ? s.substring(0, max) : s;
}

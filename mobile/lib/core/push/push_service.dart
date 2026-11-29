import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app.dart' show rootMessengerKey;
import '../../app/router/app_router.dart';
import '../../features/auth/auth_controller.dart';
import '../../features/campaigns/campaign_providers.dart';
import '../network/api_client.dart';
import '../storage/prefs.dart';
import 'firebase_options.dart';

/// Firebase Cloud Messaging entegrasyonu (yalnızca mobil uygulama; yönetim paneli kullanmaz).
///
/// Akış:
///  1. Firebase başlatılır. Bildirim izni açılışta İSTENMEZ: kullanıcı bir özelliği kullanırken
///     (işletme takibi, fırsat alarmı, esnaf paneli) kısa bir açıklamadan sonra [ensurePermission] ile istenir.
///  2. FCM token alınır ve `register_device` RPC'si ile Supabase'e kaydedilir.
///     Oturum açılıp kapandığında, seçili ilçe değiştiğinde veya token yenilendiğinde kayıt güncellenir;
///     veritabanı token'ı müşteri / esnaf kitlesine ve ilçeye göre gruplar.
///  3. Bildirime dokunulursa `data.route` içindeki sayfa açılır (ör. /shops, /merchant/subscription).
///  4. Uygulama açıkken gelen bildirim: iOS'ta sistem bannerı, Android'de uygulama içi SnackBar.
class PushService {
  PushService._(this._c);

  final ProviderContainer _c;
  final _messaging = FirebaseMessaging.instance;

  static PushService? _instance;

  /// Bildirim izni durumu: null → Firebase ayarlı değil / başlatılamadı
  static Future<AuthorizationStatus?> status() async {
    final i = _instance;
    if (i == null) return null;
    try {
      return (await i._messaging.getNotificationSettings()).authorizationStatus;
    } catch (_) {
      return null;
    }
  }

  /// İzin henüz sorulmadıysa sistem penceresini açar (açıklama ekranından SONRA çağrılmalı).
  /// Dönüş: bildirim gösterilebilir mi?
  static Future<bool> requestPermission() async {
    final i = _instance;
    if (i == null) return false;
    try {
      final s = await i._messaging.requestPermission(alert: true, badge: true, sound: true);
      final ok = s.authorizationStatus == AuthorizationStatus.authorized || s.authorizationStatus == AuthorizationStatus.provisional;
      if (ok) {
        i._token ??= await i._fetchToken();
        i._lastSyncedKey = null;
        await i._sync();
      }
      return ok;
    } catch (_) {
      return false;
    }
  }

  String? _token;
  String? _lastSyncedKey;

  /// main.dart → bootstrap(onStarted: PushService.start)
  static Future<void> start(ProviderContainer container) async {
    final options = DefaultFirebaseOptions.currentPlatform;
    if (options == null) return;
    try {
      await Firebase.initializeApp(options: options);
      await PushService._(container)._init();
    } catch (e, st) {
      // Bildirim altyapısındaki bir sorun uygulamanın açılmasını engellememeli
      debugPrint('[push] başlatılamadı: $e\n$st');
    }
  }

  Future<void> _init() async {
    _instance = this;

    // iOS: uygulama ön plandayken de sistem bildirimi gösterilsin
    await _messaging.setForegroundNotificationPresentationOptions(alert: true, badge: true, sound: true);

    FirebaseMessaging.onMessage.listen(_onForegroundMessage);
    FirebaseMessaging.onMessageOpenedApp.listen(_onOpened);
    final initial = await _messaging.getInitialMessage(); // uygulama kapalıyken bildirime dokunularak açıldıysa
    if (initial != null) unawaited(_onOpened(initial));

    _messaging.onTokenRefresh.listen((t) {
      _token = t;
      _sync();
    });

    _c.listen<AuthState>(authControllerProvider, (_, __) => _sync());
    _c.listen<CampaignFilter>(campaignFilterProvider, (prev, next) {
      if (prev?.district != next.district || prev?.category != next.category) _sync();
    });

    _token = await _fetchToken();
    debugPrint('[push] FCM token: $_token');
    await _sync();
  }

  Future<String?> _fetchToken() async {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      // iOS'ta FCM token'ı için önce APNs token'ı gelmeli (simülatörde/izin yoksa gelmeyebilir)
      String? apns;
      for (var i = 0; i < 10 && apns == null; i++) {
        apns = await _messaging.getAPNSToken();
        if (apns == null) await Future<void>.delayed(const Duration(seconds: 1));
      }
      if (apns == null) {
        debugPrint('[push] APNs token alınamadı (Push Notifications yeteneği ve APNs anahtarı ayarlı mı?)');
        return null;
      }
    }
    return _messaging.getToken();
  }

  /// Token'ı mevcut oturum (müşteri/esnaf/misafir) ve ilçe bilgisiyle kaydeder.
  Future<void> _sync() async {
    final auth = _c.read(authControllerProvider);
    final token = _token;
    if (token == null || auth.status == AuthStatus.unknown) return;

    // Esnafın ilçesi sunucuda işletmesinden alınır; müşteride uygulamada seçili ilçe
    final filter = _c.read(campaignFilterProvider);
    final district = auth.isMerchant ? null : filter.district;
    // Müşteride seçili kategori: yönetim panelinden kategoriye göre hedefli bildirim için
    final category = auth.isMerchant ? null : filter.category;
    final key = '$token|${auth.user?.id}|${auth.user?.role}|$district|$category';
    if (key == _lastSyncedKey) return;
    _lastSyncedKey = key;

    try {
      await _c.read(apiProvider).rpc('register_device', {
        'p_token': token,
        'p_platform': defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android',
        'p_district': district,
        'p_category': category,
        // Kalıcı cihaz anahtarı: işletme takibi ve fırsat alarmı bildirimleri bu cihaza eşleşir
        'p_client': _c.read(installIdProvider),
      });
    } catch (e) {
      _lastSyncedKey = null; // bir sonraki tetiklemede tekrar denensin
      debugPrint('[push] cihaz kaydı başarısız: $e');
    }
  }

  void _onForegroundMessage(RemoteMessage message) {
    if (defaultTargetPlatform == TargetPlatform.iOS) return; // iOS sistem bannerını zaten gösteriyor
    final n = message.notification;
    if (n == null) return;
    final route = message.data['route'] as String?;
    rootMessengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 6),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (n.title != null) Text(n.title!, style: const TextStyle(fontWeight: FontWeight.w700)),
              if (n.body != null) Text(n.body!),
            ],
          ),
          action: route == null ? null : SnackBarAction(label: 'Aç', onPressed: () => _navigate(route)),
        ),
      );
  }

  Future<void> _onOpened(RemoteMessage message) async {
    final route = message.data['route'];
    if (route is String && route.startsWith('/')) await _navigate(route);
  }

  Future<void> _navigate(String route) async {
    // Soğuk açılışta oturum durumu belli olana (açılış ekranı bitene) kadar bekle
    if (_c.read(authControllerProvider).status == AuthStatus.unknown) {
      final ready = Completer<void>();
      final sub = _c.listen<AuthState>(authControllerProvider, (_, next) {
        if (next.status != AuthStatus.unknown && !ready.isCompleted) ready.complete();
      });
      await ready.future;
      sub.close();
      await Future<void>.delayed(const Duration(milliseconds: 300)); // açılış yönlendirmesi tamamlansın
    }
    final router = _c.read(appRouterProvider);
    // Detay sayfaları üstüne açılır (geri tuşu akışa döner); sekmeler doğrudan seçilir
    if (route.startsWith('/campaign/') ||
        route.startsWith('/shop/') ||
        route.startsWith('/faq') ||
        route.startsWith('/legal/') ||
        route.startsWith('/alerts')) {
      unawaited(router.push(route));
    } else {
      router.go(route);
    }
  }
}

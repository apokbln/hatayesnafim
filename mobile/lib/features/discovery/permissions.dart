import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/app_theme.dart';
import '../../core/push/push_service.dart';
import '../../core/storage/prefs.dart';
import '../../core/widgets/common.dart';
import 'discovery_providers.dart';

/// İzinler özellik kullanılırken istenir; sistem penceresinden önce neden gerektiği sade bir dille anlatılır.
/// Kullanıcı "Şimdi değil" derse aynı oturumda tekrar ısrar edilmez.

Future<bool> _explain(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String body,
  required List<String> points,
  required String allow,
}) async {
  final ok = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder:
        (ctx) => Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, 20 + MediaQuery.paddingOf(ctx).bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(gradient: AppColors.brandGradient, borderRadius: BorderRadius.circular(20)),
                  child: Icon(icon, color: Colors.white, size: 30),
                ),
              ),
              const SizedBox(height: 16),
              Text(title, textAlign: TextAlign.center, style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 6),
              Text(body, textAlign: TextAlign.center, style: TextStyle(color: AppColors.inkSoft, height: 1.4)),
              const SizedBox(height: 18),
              for (final p in points)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(LucideIcons.circleCheck, size: 20, color: AppColors.success),
                      const SizedBox(width: 10),
                      Expanded(child: Text(p, style: const TextStyle(height: 1.35))),
                    ],
                  ),
                ),
              const SizedBox(height: 10),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(allow)),
              const SizedBox(height: 4),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: AppColors.inkSoft),
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Şimdi değil'),
              ),
            ],
          ),
        ),
  );
  return ok ?? false;
}

bool _notificationsDeclinedThisSession = false;

/// Bildirim izni (takip / alarm / esnaf paneli). İzin zaten verildiyse hiçbir şey göstermez.
Future<bool> ensureNotificationPermission(BuildContext context, {bool merchant = false}) async {
  final status = await PushService.status();
  if (status == null) return false; // push ayarlı değil
  if (status == AuthorizationStatus.authorized || status == AuthorizationStatus.provisional) return true;
  if (!context.mounted) return false;
  // Android'de "denied" bir kez reddedildi demektir: sistem penceresi yeniden açılabilir
  final canAsk =
      status == AuthorizationStatus.notDetermined ||
      (status == AuthorizationStatus.denied && defaultTargetPlatform == TargetPlatform.android);
  if (!canAsk) {
    // Kalıcı ret: sistem penceresi açılmaz, yalnızca bilgi verilir
    showSnack(context, 'Bildirimler kapalı. Telefon ayarlarından açabilirsin.');
    return false;
  }
  if (_notificationsDeclinedThisSession) return false;
  final ok = await _explain(
    context,
    icon: LucideIcons.bellRing,
    title: merchant ? 'Önemli gelişmeleri kaçırma' : 'Fırsatları kaçırma',
    body:
        merchant
            ? 'Başvuru onayı, kampanya incelemesi ve aylık raporun için bildirim gönderelim.'
            : 'Takip ettiğin esnaf yeni kampanya paylaşınca veya alarmına uyan bir fırsat çıkınca haber verelim.',
    points:
        merchant
            ? const ['Yalnızca işletmenle ilgili bildirimler', 'Reklam yok']
            : const ['Takip ve alarmlarına uyan yeni kampanyalar', 'Ara sıra genel duyurular', 'İstediğin zaman kapatabilirsin'],
    allow: 'Bildirimlere izin ver',
  );
  if (!ok) {
    _notificationsDeclinedThisSession = true;
    return false;
  }
  return PushService.requestPermission();
}

/// Müşteri uygulamayı ilk açtığında bir kez, kısa bir açıklamayla bildirim izni ister.
/// "Şimdi değil" denirse bir daha kendiliğinden sorulmaz (takip / alarm kurarken yine istenebilir).
Future<void> askNotificationsOnFirstOpen(BuildContext context, WidgetRef ref) async {
  final prefs = ref.read(sharedPrefsProvider);
  if (prefs.getBool(PrefKeys.notificationIntro) ?? false) return;
  // Ana sayfa görünsün, bildirim altyapısı başlasın
  AuthorizationStatus? status;
  for (var i = 0; i < 10 && status == null; i++) {
    await Future<void>.delayed(const Duration(seconds: 2));
    if (!context.mounted) return;
    status = await PushService.status();
  }
  if (status == null || !context.mounted) return;
  if (status == AuthorizationStatus.notDetermined) {
    // Kullanıcı bu arada başka bir sayfa / pencere açtıysa araya girilmez; sonraki açılışta sorulur
    if (ModalRoute.of(context)?.isCurrent == false) return;
    await prefs.setBool(PrefKeys.notificationIntro, true);
    if (!context.mounted) return;
    await ensureNotificationPermission(context);
  } else {
    await prefs.setBool(PrefKeys.notificationIntro, true); // izin zaten verilmiş veya reddedilmiş
  }
}

/// Konum izni (Yakınımdakiler / harita / esnaf konumu). İlk seferde kısa açıklama gösterilir.
/// [fresh]: telefonda kayıtlı konum yeterli değil, yeniden ölçülsün ("Konumum" düğmeleri).
Future<bool> requestLocation(BuildContext context, WidgetRef ref, {String? reason, bool fresh = false}) async {
  final loc = ref.read(userLocationProvider);
  if (!fresh && loc.inRegion) return true;
  final prefs = ref.read(sharedPrefsProvider);
  final firstTime = !(prefs.getBool(PrefKeys.locationHint) ?? false);
  if (firstTime && loc.status != LocationStatus.granted) {
    final ok = await _explain(
      context,
      icon: LucideIcons.navigation,
      title: 'Yakınındaki fırsatları göster',
      body: reason ?? 'Konumunu yalnızca sana en yakın esnafı sıralamak ve haritada göstermek için kullanırız.',
      points: const ['Konumun sunucuda saklanmaz', 'Yalnızca uygulama açıkken', 'İstersen ilçe seçerek de devam edebilirsin'],
      allow: 'Konumumu kullan',
    );
    if (!ok) return false;
    await prefs.setBool(PrefKeys.locationHint, true);
  }
  final controller = ref.read(userLocationProvider.notifier); // SnackBar düğmesi sayfa kapandıktan sonra da çalışsın
  final granted = await controller.request();
  if (!context.mounted) return granted;
  final now = ref.read(userLocationProvider);
  if (!granted) {
    showSnack(
      context,
      now.status == LocationStatus.deniedForever
          ? 'Konum izni kapalı. Ayarlardan açabilir veya ilçe seçerek devam edebilirsin.'
          : 'Konum alınamadı. İlçe seçerek devam edebilirsin.',
      error: true,
      action:
          now.status == LocationStatus.deniedForever
              ? SnackBarAction(label: 'Ayarlar', onPressed: controller.openSettings)
              : null,
    );
    return false;
  }
  if (!now.inRegion) {
    showSnack(context, 'Konumun Hatay dışında görünüyor; ilçe seçerek devam edebilirsin.');
    return false;
  }
  if (fresh && now.approximate) {
    showSnack(
      context,
      'Telefonun yalnızca yaklaşık konum veriyor. Doğru yer için ayarlardan kesin konumu aç.',
      action: SnackBarAction(label: 'Ayarlar', onPressed: controller.openSettings),
    );
  }
  return true;
}

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/network/api_client.dart';
import '../../core/storage/prefs.dart';
import '../auth/auth_controller.dart';
import 'discovery_providers.dart';

/// Üye giriş yapınca (ve giriş yapmış olarak her açılışta bir kez) kaydedilenleri ve takipleri hesabıyla eşitler.
///  - Bu telefonda ilk giriş: telefondaki ve hesaptaki listeler birleştirilir.
///  - Sonraki açılışlar: hesaptaki liste esas alınır.
/// Misafir kullanımda hiçbir istek atılmaz.
final favoritesSyncProvider = Provider<void>((ref) {
  ref.listen<String?>(authControllerProvider.select((a) => a.user?.id), (prev, next) {
    if (next != null) {
      unawaited(_sync(ref, next));
    } else if (prev != null) {
      // Çıkış yapıldı: tekrar girişte telefondaki liste yeniden birleştirilsin
      unawaited(ref.read(sharedPrefsProvider).remove(PrefKeys.favoritesUser));
    }
  }, fireImmediately: true);
});

Future<void> _sync(Ref ref, String userId) async {
  final prefs = ref.read(sharedPrefsProvider);
  final before = ref.read(savedCampaignsProvider);
  try {
    final m = asMap(
      await ref.read(apiProvider).rpc('sync_favorites', {
        'p_saved': before,
        'p_merge': prefs.getString(PrefKeys.favoritesUser) != userId,
        'p_client': ref.read(installIdProvider),
      }),
    );
    if (!ref.mounted || ref.read(authControllerProvider).user?.id != userId) return;
    // Eşitleme sürerken kullanıcı kaydet / kaldır yaptıysa onun seçimi ezilmez; sonraki açılışta birleştirilir
    if (identical(before, ref.read(savedCampaignsProvider))) {
      ref.read(savedCampaignsProvider.notifier).replace([for (final id in m['saved'] as List? ?? const []) '$id']);
      await prefs.setString(PrefKeys.favoritesUser, userId);
    }
    if (!ref.mounted) return;
    await ref.read(followsProvider.notifier).sync(force: true);
    if (!ref.mounted) return;
    ref.invalidate(savedCampaignsDataProvider);
    ref.invalidate(myFollowsProvider);
    ref.invalidate(dealAlertsProvider);
  } catch (e) {
    debugPrint('[favorites] eşitlenemedi: $e'); // telefondaki liste çalışmaya devam eder
  }
}

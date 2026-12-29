import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// main() içinde `overrideWithValue` ile verilir.
final sharedPrefsProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('sharedPrefsProvider main() içinde override edilmeli'),
);

class PrefKeys {
  static const district = 'filter_district';
  static const category = 'filter_category';
  static const viewMode = 'feed_view_mode';
  static const installId = 'install_id';
  static const themeMode = 'theme_mode';
  static const savedCampaigns = 'saved_campaigns';
  static const followedShops = 'followed_shops';
  static const interests = 'category_interests';
  static const locationHint = 'location_hint_seen';
  static const notificationIntro = 'notification_intro_seen';
  static const favoritesUser = 'favorites_synced_user';
  static const memberPromptAt = 'member_prompt_at';
  static const memberPromptCount = 'member_prompt_count';
  static const guestViews = 'guest_campaign_views';
}

/// Cihaza özel rastgele kimlik (kişisel veri değil). Misafir kullanıcıda aynı kampanyanın
/// görüntülenmesinin/aranmasının kısa sürede tekrar tekrar sayılmasını önlemek için kullanılır.
final installIdProvider = Provider<String>((ref) {
  final prefs = ref.watch(sharedPrefsProvider);
  final existing = prefs.getString(PrefKeys.installId);
  if (existing != null && existing.isNotEmpty) return existing;
  final r = Random.secure();
  final id = List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  prefs.setString(PrefKeys.installId, id);
  return id;
});

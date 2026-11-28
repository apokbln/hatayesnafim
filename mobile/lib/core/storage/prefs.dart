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
}

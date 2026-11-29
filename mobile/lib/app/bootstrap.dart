import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/config/env.dart';
import '../core/storage/prefs.dart';
import '../core/storage/token_storage.dart';
import '../core/utils/crash_reporter.dart';

/// Ortak başlatma: Türkçe tarih formatları + SharedPreferences + Supabase.
/// [onStarted]: uygulama ekrana geldikten sonra çalışır (ör. mobilde push bildirim kurulumu).
Future<void> bootstrap(Widget app, {Future<void> Function(ProviderContainer container)? onStarted}) async {
  WidgetsFlutterBinding.ensureInitialized();
  CrashReporter.init();

  final (prefs, _, _) =
      await (
        SharedPreferences.getInstance(),
        initializeDateFormatting('tr_TR'),
        Supabase.initialize(
          url: Env.supabaseUrl,
          publishableKey: Env.supabasePublishableKey,
          authOptions: FlutterAuthClientOptions(localStorage: SupabaseSecureStorage(secureStore)),
        ),
      ).wait;
  Intl.defaultLocale = 'tr_TR';

  final container = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
  runApp(UncontrolledProviderScope(container: container, child: app));
  if (onStarted != null) unawaited(onStarted(container));
}

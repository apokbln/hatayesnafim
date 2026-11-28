import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/storage/prefs.dart';
import '../core/utils/crash_reporter.dart';

/// Ortak başlatma: Türkçe tarih formatları + SharedPreferences
Future<void> bootstrap(Widget app) async {
  WidgetsFlutterBinding.ensureInitialized();
  CrashReporter.init();
  await initializeDateFormatting('tr_TR');
  Intl.defaultLocale = 'tr_TR';
  final prefs = await SharedPreferences.getInstance();

  runApp(ProviderScope(
    overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
    child: app,
  ));
}

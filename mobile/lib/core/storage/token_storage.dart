import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Güvenli anahtar-değer deposu (Keychain / Keystore).
/// Tarayıcıda güvenli depolama (WebCrypto) yalnızca https veya localhost'ta çalışır;
/// panel yerel ağ IP'si üzerinden (http://192.168.x.x) açıldığında tarayıcı deposuna geçilir.
class SecureStore {
  SecureStore([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  bool _fallback = false;
  static const _fbPrefix = 'auth_';

  Future<String?> read(String key) async {
    if (!_fallback) {
      try {
        return await _storage.read(key: key);
      } catch (e) {
        if (!kIsWeb) {
          // Android: uygulama silinip yeniden kurulunca şifreli kayıt yedekten geri gelir ama anahtarı
          // geri gelmez, okunamaz. Bozuk kayıt silinir, kullanıcı çıkış yapmış olarak devam eder;
          // hata yukarı taşınırsa uygulama açılış ekranında takılı kalır.
          await _reset();
          return null;
        }
        _fallback = true;
      }
    }
    return (await SharedPreferences.getInstance()).getString('$_fbPrefix$key');
  }

  Future<void> write(String key, String value) async {
    if (!_fallback) {
      try {
        return await _storage.write(key: key, value: value);
      } catch (e) {
        if (!kIsWeb) {
          await _reset();
          try {
            await _storage.write(key: key, value: value);
          } catch (e) {
            // Kaydedilemezse oturum bu açılışta bellekte sürer (düz metin olarak diske yazılmaz)
            debugPrint('[depo] yazılamadı: $e');
          }
          return;
        }
        _fallback = true;
      }
    }
    await (await SharedPreferences.getInstance()).setString('$_fbPrefix$key', value);
  }

  Future<void> delete(String key) async {
    if (!_fallback) {
      try {
        return await _storage.delete(key: key);
      } catch (e) {
        if (!kIsWeb) return _reset();
        _fallback = true;
      }
    }
    await (await SharedPreferences.getInstance()).remove('$_fbPrefix$key');
  }

  /// Okunamayan güvenli depoyu temizler; hiçbir durumda hata fırlatmaz.
  Future<void> _reset() async {
    try {
      await _storage.deleteAll();
    } catch (e) {
      debugPrint('[depo] temizlenemedi: $e');
    }
  }
}

final secureStore = SecureStore();

/// Supabase oturumunu (access + refresh token) düz SharedPreferences yerine güvenli depoda tutar.
class SupabaseSecureStorage extends LocalStorage {
  SupabaseSecureStorage(this._store);

  final SecureStore _store;
  static const _key = 'sb_session';
  String? _cached;
  bool _loaded = false;

  @override
  Future<void> initialize() async {
    _cached = await _store.read(_key);
    _loaded = true;
  }

  @override
  Future<bool> hasAccessToken() async => (await accessToken()) != null;

  @override
  Future<String?> accessToken() async {
    if (!_loaded) await initialize();
    return _cached;
  }

  @override
  Future<void> persistSession(String persistSessionString) async {
    _cached = persistSessionString;
    _loaded = true;
    await _store.write(_key, persistSessionString);
  }

  @override
  Future<void> removePersistedSession() async {
    _cached = null;
    _loaded = true;
    await _store.delete(_key);
  }
}

/// Son oturum bilgisi (kullanıcı + işletme özeti): çevrimdışı açılışta uygulama hemen açılsın diye.
class SessionCache {
  SessionCache(this._store);

  final SecureStore _store;
  static const _key = 'session';

  Future<void> save(Map<String, dynamic> session) => _store.write(_key, jsonEncode(session));

  Future<Map<String, dynamic>?> read() async {
    final raw = await _store.read(_key);
    if (raw == null) return null;
    try {
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return null;
    }
  }

  Future<void> clear() => _store.delete(_key);
}

final sessionCacheProvider = Provider<SessionCache>((ref) => SessionCache(secureStore));

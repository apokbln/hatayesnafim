import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Access/refresh token'ları ve son oturum bilgisini (çevrimdışı açılış için) güvenli depoda tutar.
class TokenStorage {
  TokenStorage([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();

  static const _kAccess = 'access_token';
  static const _kRefresh = 'refresh_token';
  static const _kSession = 'session';

  final FlutterSecureStorage _storage;
  final _expired = StreamController<void>.broadcast();

  String? _access;
  String? _refresh;
  bool _loaded = false;

  /// Tarayıcıda güvenli depolama (WebCrypto) yalnızca https veya localhost'ta çalışır.
  /// Panel yerel ağ IP'si üzerinden (http://192.168.x.x) açıldığında tarayıcı deposuna geçilir.
  bool _fallback = false;
  static const _fbPrefix = 'auth_';

  Future<String?> _read(String key) async {
    if (!_fallback) {
      try {
        return await _storage.read(key: key);
      } catch (e) {
        if (!kIsWeb) rethrow;
        _fallback = true;
      }
    }
    return (await SharedPreferences.getInstance()).getString('$_fbPrefix$key');
  }

  Future<void> _write(String key, String value) async {
    if (!_fallback) {
      try {
        return await _storage.write(key: key, value: value);
      } catch (e) {
        if (!kIsWeb) rethrow;
        _fallback = true;
      }
    }
    await (await SharedPreferences.getInstance()).setString('$_fbPrefix$key', value);
  }

  Future<void> _delete(String key) async {
    if (!_fallback) {
      try {
        return await _storage.delete(key: key);
      } catch (e) {
        if (!kIsWeb) rethrow;
        _fallback = true;
      }
    }
    await (await SharedPreferences.getInstance()).remove('$_fbPrefix$key');
  }

  /// Refresh token geçersiz olduğunda tetiklenir → AuthController misafir moda geçer.
  Stream<void> get onSessionExpired => _expired.stream;

  void notifySessionExpired() => _expired.add(null);

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    _access = await _read(_kAccess);
    _refresh = await _read(_kRefresh);
    _loaded = true;
  }

  Future<String?> get accessToken async {
    await _ensureLoaded();
    return _access;
  }

  Future<String?> get refreshToken async {
    await _ensureLoaded();
    return _refresh;
  }

  Future<void> saveTokens(String access, String refresh) async {
    _access = access;
    _refresh = refresh;
    _loaded = true;
    await _write(_kAccess, access);
    await _write(_kRefresh, refresh);
  }

  Future<void> saveSession(Map<String, dynamic> session) => _write(_kSession, jsonEncode(session));

  Future<Map<String, dynamic>?> readSession() async {
    final raw = await _read(_kSession);
    if (raw == null) return null;
    try {
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return null;
    }
  }

  Future<void> clear() async {
    _access = null;
    _refresh = null;
    _loaded = true;
    await _delete(_kAccess);
    await _delete(_kRefresh);
    await _delete(_kSession);
  }
}

final tokenStorageProvider = Provider<TokenStorage>((ref) => TokenStorage());

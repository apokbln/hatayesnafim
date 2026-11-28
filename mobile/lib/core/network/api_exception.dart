import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:supabase_flutter/supabase_flutter.dart';

/// Supabase hatalarını (RPC, Edge Function, Auth, Storage) ve ağ hatalarını tek tipte toplar.
/// `message` kullanıcıya gösterilebilir Türkçe metindir; `code` makine tarafından okunur.
///
/// Veritabanı fonksiyonları hataları şu biçimde fırlatır (bkz. supabase/migrations):
///   SQLSTATE 'PT' + http durum kodu → statusCode
///   DETAIL                     → code (ör. CAMPAIGN_LIMIT, VALIDATION_ERROR)
///   HINT                       → hatalı form alanı
class ApiException implements Exception {
  ApiException(this.message, {this.code, this.statusCode, this.fieldErrors = const {}});

  final String message;
  final String? code;
  final int? statusCode;
  final Map<String, String> fieldErrors;

  bool get isNetworkError => statusCode == null;

  static const _network = 'Sunucuya bağlanılamadı. İnternet bağlantınızı kontrol edin.';
  static const _unexpected = 'Beklenmeyen bir hata oluştu, lütfen tekrar deneyin';

  factory ApiException.from(Object error) {
    if (error is ApiException) return error;
    // Geliştirme modunda gerçek hatayı konsola yaz (kullanıcıya Türkçe özet gösterilir)
    if (kDebugMode) debugPrint('[api] ${error.runtimeType}: $error');
    if (error is PostgrestException) return _fromPostgrest(error);
    if (error is FunctionException) return _fromFunction(error);
    if (error is AuthException) return _fromAuth(error);
    if (error is StorageException) return _fromStorage(error);
    if (error is TimeoutException) return ApiException('Sunucu yanıt vermedi, lütfen tekrar deneyin.');
    if (_looksLikeNetwork(error)) return ApiException(_network);
    return ApiException(_unexpected);
  }

  static bool _looksLikeNetwork(Object e) {
    final s = e.toString();
    return s.contains('ClientException') ||
        s.contains('SocketException') ||
        s.contains('Failed host lookup') ||
        s.contains('Connection closed') ||
        s.contains('Failed to fetch') ||
        s.contains('XMLHttpRequest');
  }

  static ApiException _fromPostgrest(PostgrestException e) {
    final c = e.code ?? '';
    final details = e.details is String ? e.details as String : null;
    if (c.startsWith('PT')) {
      final status = int.tryParse(c.substring(2));
      final field = (e.hint ?? '').isEmpty ? null : e.hint!;
      return ApiException(
        e.message,
        code: details,
        statusCode: status,
        fieldErrors: field == null ? const {} : {field: e.message},
      );
    }
    // JWT süresi doldu / geçersiz oturum
    if (c == 'PGRST301' || c == 'PGRST302' || c == 'PGRST303') {
      return ApiException('Oturumunuz sona erdi, lütfen tekrar giriş yapın', code: 'INVALID_TOKEN', statusCode: 401);
    }
    if (c == '42501') return ApiException('Bu işlem için yetkiniz yok', code: 'FORBIDDEN', statusCode: 403);
    if (c == '23505') return ApiException('Bu kayıt zaten mevcut', code: 'DUPLICATE', statusCode: 409);
    if (_looksLikeNetwork(e.message)) return ApiException(_network);
    return ApiException(_unexpected, code: 'INTERNAL_ERROR', statusCode: 500);
  }

  static ApiException _fromFunction(FunctionException e) {
    final body = e.details;
    if (body is Map && body['error'] is Map) {
      final err = body['error'] as Map;
      final fields = <String, String>{};
      final raw = err['details'];
      if (raw is List) {
        for (final d in raw) {
          if (d is Map && d['field'] != null) fields['${d['field']}'] = '${d['message']}';
        }
      }
      final code = err['code']?.toString();
      var message = err['message']?.toString() ?? 'Bir hata oluştu';
      if (code == 'VALIDATION_ERROR' && fields.isNotEmpty) message = fields.values.first;
      return ApiException(message, code: code, statusCode: e.status, fieldErrors: fields);
    }
    if (e.status == 401) return ApiException('Oturumunuz sona erdi, lütfen tekrar giriş yapın', code: 'INVALID_TOKEN', statusCode: 401);
    return ApiException('Sunucu hatası (${e.status})', statusCode: e.status);
  }

  static ApiException _fromAuth(AuthException e) {
    if (e is AuthSessionMissingException) {
      return ApiException('Oturum bulunamadı. Lütfen şifre sıfırlama kodunu yeniden isteyin.', code: 'SESSION_MISSING', statusCode: 401);
    }
    final status = int.tryParse(e.statusCode ?? '');
    final code = e.code;
    final message = switch (code) {
      'invalid_credentials' => 'E-posta veya şifre hatalı',
      'user_banned' => 'Hesabınız devre dışı bırakılmış',
      'email_not_confirmed' => 'E-posta adresiniz henüz doğrulanmadı',
      'otp_expired' => 'Kod hatalı veya süresi dolmuş',
      'over_request_rate_limit' || 'over_email_send_rate_limit' => 'Çok fazla deneme yapıldı, lütfen biraz sonra tekrar deneyin',
      'same_password' => 'Yeni şifre mevcut şifreden farklı olmalı',
      'weak_password' => 'Şifre çok zayıf, daha güçlü bir şifre seçin',
      'session_not_found' || 'refresh_token_not_found' || 'refresh_token_already_used' =>
        'Oturumunuz sona erdi, lütfen tekrar giriş yapın',
      _ => null,
    };
    if (message != null) {
      const expired = {'session_not_found', 'refresh_token_not_found', 'refresh_token_already_used'};
      if (expired.contains(code)) return ApiException(message, code: 'INVALID_TOKEN', statusCode: 401);
      return ApiException(message, code: code == 'user_banned' ? 'ACCOUNT_DISABLED' : code, statusCode: code == 'user_banned' ? 403 : status);
    }
    if (status == null || e is AuthRetryableFetchException) return ApiException(_network);
    return ApiException(e.message.isEmpty ? _unexpected : e.message, code: code, statusCode: status);
  }

  static ApiException _fromStorage(StorageException e) {
    final status = int.tryParse(e.statusCode ?? '');
    if (status == 413 || e.message.contains('maximum allowed size')) {
      return ApiException('Dosya boyutu en fazla 5 MB olabilir', code: 'UPLOAD_ERROR', statusCode: 413);
    }
    if (e.message.contains('mime type')) {
      return ApiException('Sadece JPG, PNG veya WEBP görsel yükleyebilirsiniz', code: 'UPLOAD_ERROR', statusCode: 400);
    }
    if (status == 403 || e.message.contains('row-level security')) {
      return ApiException('Görsel yükleme yetkiniz yok', code: 'FORBIDDEN', statusCode: 403);
    }
    if (status == null) return ApiException(_network);
    return ApiException('Görsel yüklenemedi, lütfen tekrar deneyin', code: 'UPLOAD_ERROR', statusCode: status);
  }

  @override
  String toString() => message;
}

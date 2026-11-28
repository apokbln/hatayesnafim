import 'package:dio/dio.dart';

/// Backend'in { success:false, error:{ code, message, details } } formatını
/// ve ağ hatalarını tek tipte toplar. `message` kullanıcıya gösterilebilir.
class ApiException implements Exception {
  ApiException(this.message, {this.code, this.statusCode, this.fieldErrors = const {}});

  final String message;
  final String? code;
  final int? statusCode;
  final Map<String, String> fieldErrors;

  bool get isNetworkError => statusCode == null;

  factory ApiException.from(Object error) {
    if (error is ApiException) return error;

    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map && data['error'] is Map) {
        final e = data['error'] as Map;
        final details = <String, String>{};
        final rawDetails = e['details'];
        if (rawDetails is List) {
          for (final d in rawDetails) {
            if (d is Map && d['field'] != null) details['${d['field']}'] = '${d['message']}';
          }
        }
        final code = e['code']?.toString();
        var message = e['message']?.toString() ?? 'Bir hata oluştu';
        // Form hatalarında ilk alan mesajı daha açıklayıcıdır
        if (code == 'VALIDATION_ERROR' && details.isNotEmpty) message = details.values.first;
        return ApiException(message, code: code, statusCode: error.response?.statusCode, fieldErrors: details);
      }

      switch (error.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
          return ApiException('Sunucu yanıt vermedi, lütfen tekrar deneyin.');
        case DioExceptionType.connectionError:
          return ApiException('Sunucuya bağlanılamadı. İnternet bağlantınızı kontrol edin.');
        default:
          if (error.response?.statusCode != null) {
            return ApiException('Sunucu hatası (${error.response!.statusCode})', statusCode: error.response!.statusCode);
          }
          return ApiException('Bağlantı hatası, lütfen tekrar deneyin.');
      }
    }

    return ApiException('Beklenmeyen bir hata oluştu');
  }

  @override
  String toString() => message;
}

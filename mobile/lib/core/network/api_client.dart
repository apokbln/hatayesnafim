import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../config/env.dart';
import '../storage/token_storage.dart';
import 'api_exception.dart';

class ApiResponse {
  const ApiResponse(this.data, this.meta);

  final dynamic data;
  final Map<String, dynamic>? meta;
}

/// Dio üzerinde ince sarmalayıcı: { success, data, meta } zarfını açar, hataları ApiException'a çevirir.
class Api {
  Api(this._dio);

  final Dio _dio;

  Future<ApiResponse> get(String path, {Map<String, dynamic>? query}) =>
      _send(() => _dio.get(path, queryParameters: _clean(query)));

  Future<ApiResponse> post(String path, {Object? body}) => _send(() => _dio.post(path, data: body ?? {}));

  Future<ApiResponse> patch(String path, {Object? body}) => _send(() => _dio.patch(path, data: body ?? {}));

  Future<ApiResponse> delete(String path) => _send(() => _dio.delete(path));

  /// multipart görsel yükleme (alan adı: image). Token yenilemesi sonrası FormData
  /// tekrar gönderilemediği için bağlantı düzeyindeki hatada bir kez yeniden dener.
  Future<ApiResponse> upload(String path, XFile file, {String method = 'POST'}) async {
    Future<Response<dynamic>> send() async {
      final bytes = await file.readAsBytes();
      final name = _fileName(file);
      final form = FormData.fromMap({
        'image': MultipartFile.fromBytes(bytes, filename: name, contentType: _mediaType(name)),
      });
      return _dio.request(path, data: form, options: Options(method: method));
    }

    try {
      return _unwrap(await send());
    } on DioException catch (e) {
      if (e.response == null) {
        try {
          return _unwrap(await send());
        } catch (e2) {
          throw ApiException.from(e2);
        }
      }
      throw ApiException.from(e);
    }
  }

  Future<ApiResponse> _send(Future<Response<dynamic>> Function() request) async {
    try {
      return _unwrap(await request());
    } catch (e) {
      throw ApiException.from(e);
    }
  }

  ApiResponse _unwrap(Response<dynamic> res) {
    final body = res.data;
    if (body is Map) {
      final meta = body['meta'];
      return ApiResponse(body['data'], meta is Map ? Map<String, dynamic>.from(meta) : null);
    }
    return ApiResponse(body, null);
  }

  Map<String, dynamic>? _clean(Map<String, dynamic>? q) {
    if (q == null) return null;
    final out = <String, dynamic>{};
    q.forEach((k, v) {
      if (v == null) return;
      if (v is String && v.trim().isEmpty) return;
      out[k] = v;
    });
    return out;
  }

  String _fileName(XFile file) {
    final n = file.name;
    return RegExp(r'\.(jpe?g|png|webp)$', caseSensitive: false).hasMatch(n) ? n : 'image.jpg';
  }

  DioMediaType _mediaType(String name) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.png')) return DioMediaType('image', 'png');
    if (lower.endsWith('.webp')) return DioMediaType('image', 'webp');
    return DioMediaType('image', 'jpeg');
  }
}

/// Her isteğe access token ekler; TOKEN_EXPIRED gelirse refresh edip isteği tekrarlar.
/// QueuedInterceptor: aynı anda süresi dolan birden fazla istek tek bir refresh'i bekler.
class AuthInterceptor extends QueuedInterceptor {
  AuthInterceptor(this._dio, this._refreshDio, this._storage);

  final Dio _dio;
  final Dio _refreshDio;
  final TokenStorage _storage;

  @override
  Future<void> onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    if (options.headers['Authorization'] == null) {
      final token = await _storage.accessToken;
      if (token != null) options.headers['Authorization'] = 'Bearer $token';
    }
    handler.next(options);
  }

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final res = err.response;
    final data = res?.data;
    final code = (data is Map && data['error'] is Map) ? (data['error'] as Map)['code'] : null;
    final alreadyRetried = err.requestOptions.extra['retried'] == true;

    if (res?.statusCode != 401 || code != 'TOKEN_EXPIRED' || alreadyRetried) {
      return handler.next(err);
    }

    final sentHeader = err.requestOptions.headers['Authorization'];
    final sentToken = sentHeader is String ? sentHeader.replaceFirst('Bearer ', '') : null;
    var current = await _storage.accessToken;
    if (current == null) return handler.next(err);

    // Başka bir istek zaten yenilemediyse refresh et
    if (current == sentToken) {
      final refresh = await _storage.refreshToken;
      if (refresh == null) {
        await _expire();
        return handler.next(err);
      }
      try {
        final r = await _refreshDio.post('/auth/refresh', data: {'refreshToken': refresh});
        final body = r.data as Map;
        final tokens = body['data'] as Map;
        await _storage.saveTokens('${tokens['accessToken']}', '${tokens['refreshToken']}');
        current = '${tokens['accessToken']}';
      } on DioException catch (e) {
        if (e.response?.statusCode == 401) await _expire();
        return handler.next(err);
      }
    }

    try {
      final opts = err.requestOptions;
      opts.headers['Authorization'] = 'Bearer $current';
      opts.extra['retried'] = true;
      final response = await _dio.fetch<dynamic>(opts);
      return handler.resolve(response);
    } on DioException catch (e) {
      return handler.next(e);
    }
  }

  Future<void> _expire() async {
    await _storage.clear();
    _storage.notifySessionExpired();
  }
}

final dioProvider = Provider<Dio>((ref) {
  final storage = ref.watch(tokenStorageProvider);
  final options = BaseOptions(
    baseUrl: Env.apiBaseUrl,
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 25),
    headers: {'Accept': 'application/json'},
  );
  final dio = Dio(options);
  final refreshDio = Dio(options);
  dio.interceptors.add(AuthInterceptor(dio, refreshDio, storage));
  return dio;
});

final apiProvider = Provider<Api>((ref) => Api(ref.watch(dioProvider)));

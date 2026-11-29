import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/env.dart';
import '../models/models.dart';
import 'api_exception.dart';

/// Supabase üzerinde ince sarmalayıcı.
///  - [rpc]: veritabanı fonksiyonları (eski REST uç noktalarının karşılığı, aynı JSON şekilleri)
///  - [page]: { data, meta } döndüren sayfalı RPC'ler
///  - [fn]: Edge Function'lar (kayıt, hesap silme, admin kullanıcı işlemleri, push)
///  - [uploadImage] / [removeImages]: Storage "images" kovası
/// Tüm hatalar [ApiException]'a çevrilir.
class Api {
  Api(this.client);

  final SupabaseClient client;

  static const _timeout = Duration(seconds: 25);

  Future<dynamic> rpc(String fn, [Map<String, dynamic>? params]) async {
    try {
      return await client.rpc<dynamic>(fn, params: params).timeout(_timeout);
    } catch (e) {
      throw ApiException.from(e);
    }
  }

  Future<Paginated<T>> page<T>(String fn, Map<String, dynamic> params, T Function(Object? json) parse) async {
    final m = asMap(await rpc(fn, params));
    return Paginated.fromJson(m['data'], asMap(m['meta']), parse);
  }

  Future<dynamic> fn(String name, Map<String, dynamic> body) async {
    try {
      final res = await client.functions.invoke(name, body: body).timeout(const Duration(seconds: 60));
      return res.data;
    } catch (e) {
      throw ApiException.from(e);
    }
  }

  /// Görseli `shops/<shopId>/<kind>-<zaman>-<rastgele>.<uzantı>` yoluna yükler.
  /// Dosya adı benzersiz olduğu için CDN'de uzun süre önbelleğe alınabilir.
  Future<ImageRef> uploadImage({required String shopId, required String kind, required XFile file}) async {
    final name = file.name.toLowerCase();
    final (ext, mime) =
        name.endsWith('.png')
            ? ('png', 'image/png')
            : name.endsWith('.webp')
            ? ('webp', 'image/webp')
            : ('jpg', 'image/jpeg');
    final path = 'shops/$shopId/$kind-${DateTime.now().millisecondsSinceEpoch}-${_rand()}.$ext';
    final bucket = client.storage.from(Env.imageBucket);
    try {
      final bytes = await file.readAsBytes();
      if (bytes.length > 5 * 1024 * 1024) {
        throw ApiException('Dosya boyutu en fazla 5 MB olabilir', code: 'UPLOAD_ERROR', statusCode: 413);
      }
      await bucket
          .uploadBinary(path, bytes, fileOptions: FileOptions(contentType: mime, cacheControl: '31536000', upsert: false))
          .timeout(const Duration(seconds: 60));
      return ImageRef(url: bucket.getPublicUrl(path), publicId: path);
    } catch (e) {
      throw ApiException.from(e);
    }
  }

  /// Yönetim paneli içerik görseli (banner vb.): `content/<kind>/<zaman>-<rastgele>.<uzantı>`
  Future<ImageRef> uploadContentImage({required String kind, required XFile file}) async {
    final name = file.name.toLowerCase();
    final (ext, mime) =
        name.endsWith('.png')
            ? ('png', 'image/png')
            : name.endsWith('.webp')
            ? ('webp', 'image/webp')
            : ('jpg', 'image/jpeg');
    final path = 'content/$kind/${DateTime.now().millisecondsSinceEpoch}-${_rand()}.$ext';
    final bucket = client.storage.from(Env.imageBucket);
    try {
      final bytes = await file.readAsBytes();
      if (bytes.length > 5 * 1024 * 1024) {
        throw ApiException('Dosya boyutu en fazla 5 MB olabilir', code: 'UPLOAD_ERROR', statusCode: 413);
      }
      await bucket
          .uploadBinary(path, bytes, fileOptions: FileOptions(contentType: mime, cacheControl: '31536000', upsert: false))
          .timeout(const Duration(seconds: 60));
      return ImageRef(url: bucket.getPublicUrl(path), publicId: path);
    } catch (e) {
      throw ApiException.from(e);
    }
  }

  /// Artık kullanılmayan görselleri siler (en iyi çaba; hata kullanıcıya yansımaz)
  Future<void> removeImages(Iterable<String?> paths) async {
    final list = paths.whereType<String>().where((p) => p.startsWith('shops/') || p.startsWith('content/')).toList();
    if (list.isEmpty) return;
    try {
      await client.storage.from(Env.imageBucket).remove(list);
    } catch (_) {}
  }

  static final _random = Random.secure();
  static String _rand() => List.generate(6, (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

final supabaseClientProvider = Provider<SupabaseClient>((ref) => Supabase.instance.client);

final apiProvider = Provider<Api>((ref) => Api(ref.watch(supabaseClientProvider)));

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/env.dart';
import '../models/models.dart';
import 'api_exception.dart';
import 'image_upload.dart';

/// Supabase üzerinde ince sarmalayıcı.
///  - [rpc]: veritabanı fonksiyonları (eski REST uç noktalarının karşılığı, aynı JSON şekilleri)
///  - [page]: { data, meta } döndüren sayfalı RPC'ler
///  - [fn]: Edge Function'lar (kayıt, hesap silme, admin kullanıcı işlemleri, push)
///  - [uploadImage]: merkezi görsel hattı (Cloudflare R2), [removeImages]: eski Storage dosyaları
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

  /// Merkezi görsel hattı: telefonda küçültülür → "images" Edge Function'ı optimize eder → Cloudflare R2.
  /// Dönen [ImageRef.publicId] R2 anahtarıdır (ör. campaigns/<sha256>.webp); kayda bağlanınca kalıcı olur,
  /// bağlanmazsa günlük temizlik siler.
  Future<ImageRef> uploadImage({required ImageKind kind, required XFile file}) async {
    try {
      final bytes = await prepareImageForUpload(file, kind);
      final res = await client.functions
          .invoke('images', body: bytes, headers: {'x-image-kind': kind.key, 'Content-Type': 'application/octet-stream'})
          .timeout(const Duration(seconds: 60));
      final img = ImageRef.fromJson(asMap(res.data)['image']);
      if (img == null) throw ApiException('Görsel yüklenemedi, lütfen tekrar deneyin', code: 'UPLOAD_ERROR');
      return img;
    } catch (e) {
      throw ApiException.from(e);
    }
  }

  /// Eski Supabase Storage görsellerini siler (geçiş dönemi; en iyi çaba). R2 görsellerini sunucu temizler.
  Future<void> removeImages(Iterable<String?> paths) async {
    final list = paths.whereType<String>().where((p) => p.startsWith('shops/') || p.startsWith('content/')).toList();
    if (list.isEmpty) return;
    try {
      await client.storage.from(Env.imageBucket).remove(list);
    } catch (_) {}
  }
}

final supabaseClientProvider = Provider<SupabaseClient>((ref) => Supabase.instance.client);

final apiProvider = Provider<Api>((ref) => Api(ref.watch(supabaseClientProvider)));

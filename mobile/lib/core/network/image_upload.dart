import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';

import 'api_exception.dart';

/// Görsel türleri: sunucudaki ayarlarla aynı kutular (supabase/functions/images/pipeline.ts).
/// Sunucu son boyutlandırmayı, adaptif WebP sıkıştırmayı, metadata temizliğini ve tekrar kontrolünü yapar.
enum ImageKind {
  campaign('campaign', 1080, 1350),
  logo('logo', 400, 400),
  cover('cover', 1280, 720),
  avatar('avatar', 400, 400);

  const ImageKind(this.key, this.maxWidth, this.maxHeight);

  final String key;
  final int maxWidth;
  final int maxHeight;
}

/// Telefonda ön optimizasyon: Edge Function'ın CPU süresi sınırlı (2 sn) ve mobil veri değerli.
///  - Uzun kenar kutunun 1,5 katına küçültülür (sunucu son kesimi yapar, keskinlik korunur)
///  - EXIF yönü piksellere uygulanır, EXIF / GPS kopyalanmaz
///  - WebP'ye çevrilir (şeffaf logolar şeffaf kalır); WebP kodlanamazsa JPEG
/// Tipik sonuç: 12 MP fotoğraf (3–5 MB) → 150–400 KB.
Future<Uint8List> prepareImageForUpload(XFile file, ImageKind kind) async {
  final original = await file.readAsBytes();
  if (original.length > 30 * 1024 * 1024) {
    throw ApiException('Dosya çok büyük. Lütfen daha küçük bir görsel seçin.', code: 'UPLOAD_ERROR', statusCode: 413);
  }
  if (kIsWeb) return original;

  // Boyutu yalnızca başlıktan oku (tam çözme yok)
  var (w, h) = (0, 0);
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(original);
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    (w, h) = (descriptor.width, descriptor.height);
    descriptor.dispose();
    buffer.dispose();
  } catch (_) {
    // Çözülemeyen biçim (ör. bazı HEIC'ler): eklenti kendi ölçer
  }

  // Uzun kenarı kutunun uzun kenarının 1,5 katına indir (yön döndürmeden bağımsız)
  final box = (kind.maxWidth > kind.maxHeight ? kind.maxWidth : kind.maxHeight) * 1.5;
  final long = w > h ? w : h;
  final scale = long > 0 && long > box ? box / long : 1.0;
  final minWidth = w > 0 ? (w * scale).round() : kind.maxWidth;
  final minHeight = h > 0 ? (h * scale).round() : kind.maxHeight;

  Future<Uint8List?> encode(CompressFormat format) async {
    try {
      final out = await FlutterImageCompress.compressWithList(
        original,
        minWidth: minWidth,
        minHeight: minHeight,
        quality: 88,
        format: format,
        keepExif: false,
        autoCorrectionAngle: true,
      );
      return out.isEmpty ? null : out;
    } catch (_) {
      return null;
    }
  }

  final out = await encode(CompressFormat.webp) ?? (kind == ImageKind.logo ? null : await encode(CompressFormat.jpeg));
  // Hiçbiri olmadıysa veya sonuç büyüdüyse orijinal gönderilir (sunucu yine de işler)
  if (out == null || out.length >= original.length) {
    if (original.length > 8 * 1024 * 1024) {
      throw ApiException('Görsel işlenemedi. Lütfen farklı bir görsel seçin.', code: 'UPLOAD_ERROR', statusCode: 413);
    }
    return original;
  }
  return out;
}

import { ApiError, fn } from './api';
import type { ImageRef } from './types';

/**
 * Merkezi görsel hattı (istemci tarafı): görsel tarayıcıda küçültülüp WebP'ye çevrilir,
 * sonra "images" Edge Function'ına gönderilir. Sunucu son boyutlandırmayı, adaptif sıkıştırmayı,
 * metadata temizliğini ve tekrar kontrolünü yapar; dosya Cloudflare R2'ye hash adıyla yazılır.
 *
 * Tarayıcıda ön optimizasyon önemlidir: Edge Function'ın CPU süresi sınırlı (2 sn) ve yükleme küçülür.
 */
export type ImageKind = 'campaign' | 'logo' | 'cover' | 'banner' | 'avatar' | 'category';

/** Sunucudaki SPECS ile aynı kutular (supabase/functions/images/pipeline.ts) */
export const IMAGE_SPECS: Record<ImageKind, { maxWidth: number; maxHeight: number; label: string }> = {
  campaign: { maxWidth: 1080, maxHeight: 1350, label: '1080 × 1350' },
  logo: { maxWidth: 400, maxHeight: 400, label: '400 × 400' },
  avatar: { maxWidth: 400, maxHeight: 400, label: '400 × 400' },
  cover: { maxWidth: 1280, maxHeight: 720, label: '1280 × 720' },
  banner: { maxWidth: 1280, maxHeight: 720, label: '1280 × 720' },
  category: { maxWidth: 512, maxHeight: 512, label: '512 × 512' },
};

const ACCEPTED = ['image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif'];
export const IMAGE_ACCEPT = ACCEPTED.join(',');
const MAX_SOURCE = 20 * 1024 * 1024;

/** Kutuya sığdırıp (yalnızca küçültür) yüksek kaliteli WebP üretir; EXIF yönü tarayıcıda uygulanır, metadata kopyalanmaz. */
async function preOptimize(file: File, kind: ImageKind): Promise<Blob> {
  const spec = IMAGE_SPECS[kind];
  let bitmap: ImageBitmap;
  try {
    bitmap = await createImageBitmap(file, { imageOrientation: 'from-image' });
  } catch {
    return file; // tarayıcı çözemedi (ör. HEIC) → sunucu çözer
  }
  try {
    // Sunucu son küçültmeyi yapar; burada 1,5 kat pay bırakılır (keskinlik korunur, yükleme yine küçüktür)
    const scale = Math.min(1, (spec.maxWidth * 1.5) / bitmap.width, (spec.maxHeight * 1.5) / bitmap.height);
    const w = Math.max(1, Math.round(bitmap.width * scale));
    const h = Math.max(1, Math.round(bitmap.height * scale));
    const canvas = document.createElement('canvas');
    canvas.width = w;
    canvas.height = h;
    const ctx = canvas.getContext('2d', { alpha: true });
    if (!ctx) return file;
    ctx.imageSmoothingQuality = 'high';
    ctx.drawImage(bitmap, 0, 0, w, h);
    const blob = await new Promise<Blob | null>((res) => canvas.toBlob(res, 'image/webp', 0.9));
    // Eski Safari WebP kodlayamaz (PNG döner) → sunucuya orijinal gider; daha küçükse ön işlenmişi kullan
    if (!blob || blob.type !== 'image/webp') return file;
    return blob.size < file.size ? blob : file;
  } finally {
    bitmap.close();
  }
}

export type UploadedImage = ImageRef & { thumbUrl?: string | null; width?: number | null; height?: number | null; bytes?: number };

export async function uploadImage(file: File, kind: ImageKind, opts: { shopId?: string } = {}): Promise<UploadedImage> {
  const type = file.type || (/\.(heic|heif)$/i.test(file.name) ? 'image/heic' : '');
  if (!ACCEPTED.includes(type)) throw new ApiError('Sadece JPG, PNG, WEBP veya HEIC görsel yükleyebilirsiniz');
  if (file.size > MAX_SOURCE) throw new ApiError('Dosya boyutu en fazla 20 MB olabilir');
  const body = await preOptimize(file, kind);
  if (body.size > 8 * 1024 * 1024) throw new ApiError('Görsel çok büyük, lütfen daha küçük bir görsel seçin');
  const headers: Record<string, string> = { 'x-image-kind': kind, 'Content-Type': body.type || 'application/octet-stream' };
  if (opts.shopId) headers['x-shop-id'] = opts.shopId;
  const r = await fn<{ image: UploadedImage }>('images', body, headers);
  return r.image;
}

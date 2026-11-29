// Görsel işleme: EXIF yönü → sRGB → metadata temizliği → boyutlandırma → adaptif WebP sıkıştırma.
// magick-wasm (saf WebAssembly) kullanılır; barındırılan Edge Function ortamında native kütüphane (sharp) yoktur.
//
// CPU sınırı (2 sn) nedeniyle:
//  - Görsel tek kez çözülür; her boyut için bir kez küçültülür, aynı boyuttaki denemeler o kopyayı yeniden kodlar.
//  - Deneme sayısı merdivenle sınırlıdır ve süre bütçesi dolarsa durulur.
//  - Asıl ağır küçültme istemcide (mobil / panel) yapılır; sunucu çoğunlukla ilk denemede hedefe iner.
import {
  ColorSpace,
  Gravity,
  ImageMagick,
  type IMagickImage,
  initializeImageMagick,
  MagickFormat,
  MagickGeometry,
  MagickReadSettings,
} from 'npm:@imagemagick/magick-wasm@0.0.46';

export type ImageKind = 'campaign' | 'logo' | 'cover' | 'banner' | 'avatar' | 'category' | 'thumbnail';

type Step = { width: number; quality: number };

export type KindSpec = {
  folder: string;
  maxWidth: number;
  maxHeight: number;
  targetBytes: number; // bu değerin altına inince durulur
  maxBytes: number; // en iyi sonuç bunu aşıyorsa yükleme reddedilir
  ladder: Step[]; // genişlik = kutunun uzun kenarına göre ölçek
  crop?: boolean; // kare kırp (küçük resim)
  text?: boolean; // afiş / banner: renkli yazı kenarları için sharp-yuv
};

const KB = 1024;

/** Görsel türü başına ayarlar (bkz. README → Görsel hattı) */
export const SPECS: Record<ImageKind, KindSpec> = {
  campaign: {
    folder: 'campaigns', maxWidth: 1080, maxHeight: 1350, targetBytes: 100 * KB, maxBytes: 150 * KB, text: true,
    ladder: [{ width: 1080, quality: 82 }, { width: 1080, quality: 75 }, { width: 1080, quality: 68 }, { width: 900, quality: 72 }, { width: 720, quality: 70 }],
  },
  logo: {
    folder: 'logos', maxWidth: 400, maxHeight: 400, targetBytes: 30 * KB, maxBytes: 40 * KB,
    ladder: [{ width: 400, quality: 85 }, { width: 400, quality: 78 }, { width: 400, quality: 70 }, { width: 320, quality: 75 }],
  },
  avatar: {
    folder: 'avatars', maxWidth: 400, maxHeight: 400, targetBytes: 25 * KB, maxBytes: 30 * KB,
    ladder: [{ width: 400, quality: 80 }, { width: 400, quality: 72 }, { width: 320, quality: 72 }],
  },
  cover: {
    folder: 'businesses', maxWidth: 1280, maxHeight: 720, targetBytes: 100 * KB, maxBytes: 120 * KB,
    ladder: [{ width: 1280, quality: 80 }, { width: 1280, quality: 72 }, { width: 1080, quality: 72 }, { width: 960, quality: 70 }],
  },
  banner: {
    folder: 'banners', maxWidth: 1280, maxHeight: 720, targetBytes: 100 * KB, maxBytes: 120 * KB, text: true,
    ladder: [{ width: 1280, quality: 82 }, { width: 1280, quality: 75 }, { width: 1280, quality: 68 }, { width: 1080, quality: 72 }, { width: 960, quality: 70 }],
  },
  category: {
    folder: 'categories', maxWidth: 512, maxHeight: 512, targetBytes: 40 * KB, maxBytes: 50 * KB,
    ladder: [{ width: 512, quality: 80 }, { width: 512, quality: 72 }, { width: 448, quality: 72 }],
  },
  thumbnail: {
    folder: 'thumbnails', maxWidth: 320, maxHeight: 320, targetBytes: 15 * KB, maxBytes: 20 * KB, crop: true,
    ladder: [{ width: 320, quality: 75 }, { width: 320, quality: 68 }, { width: 256, quality: 70 }],
  },
};

/** Küçük resmi üretilen türler */
export const THUMBNAIL_FOR: ImageKind[] = ['campaign'];

export type Encoded = { bytes: Uint8Array<ArrayBuffer>; width: number; height: number; quality: number; attempts: number };

export class ImageRejected extends Error {
  constructor(public code: 'UNSUPPORTED' | 'TOO_LARGE' | 'TOO_SMALL', message: string) {
    super(message);
  }
}

let ready: Promise<void> | null = null;

/** WASM bir kez yüklenir (aynı izolede sonraki istekler beklemez) */
export function initMagick(): Promise<void> {
  ready ??= (async () => {
    const wasm = await Deno.readFile(new URL(import.meta.resolve('npm:@imagemagick/magick-wasm@0.0.46/magick.wasm')));
    await initializeImageMagick(wasm);
  })();
  return ready;
}

/** Desteklenen biçimler: dosya imzası (uzantıya / Content-Type'a güvenilmez) */
export function sniff(b: Uint8Array): 'jpeg' | 'png' | 'webp' | 'heic' | 'avif' | null {
  if (b.length < 12) return null;
  if (b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff) return 'jpeg';
  if (b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4e && b[3] === 0x47) return 'png';
  const ascii = (s: number, e: number) => String.fromCharCode(...b.subarray(s, e));
  if (ascii(0, 4) === 'RIFF' && ascii(8, 12) === 'WEBP') return 'webp';
  if (ascii(4, 8) === 'ftyp') {
    const brand = ascii(8, 12);
    if (/^(heic|heix|hevc|hevx|mif1|msf1)$/.test(brand)) return 'heic';
    if (/^(avif|avis)$/.test(brand)) return 'avif';
  }
  return null;
}

export async function sha256Hex(b: Uint8Array<ArrayBuffer>): Promise<string> {
  const d = new Uint8Array(await crypto.subtle.digest('SHA-256', b));
  return Array.from(d, (x) => x.toString(16).padStart(2, '0')).join('');
}

function boxFor(spec: KindSpec, stepWidth: number): [number, number] {
  const scale = stepWidth / spec.maxWidth;
  return [Math.round(spec.maxWidth * scale), Math.round(spec.maxHeight * scale)];
}

function encodeWebp(img: IMagickImage, quality: number, spec: KindSpec): Uint8Array<ArrayBuffer> {
  img.quality = quality;
  img.settings.setDefine(MagickFormat.WebP, 'method', '4'); // hız / boyut dengesi (6 çok yavaş)
  if (spec.text) img.settings.setDefine(MagickFormat.WebP, 'use-sharp-yuv', 'true'); // fiyat / yazı kenarları net kalsın
  if (img.hasAlpha) {
    img.settings.setDefine(MagickFormat.WebP, 'alpha-quality', '90'); // şeffaf logo kenarları
    img.settings.setDefine(MagickFormat.WebP, 'exact', 'false');
  }
  let out = new Uint8Array();
  img.write(MagickFormat.WebP, (d) => {
    out = new Uint8Array(d); // tampon geri çağrıdan sonra serbest bırakılır → kopyala
  });
  return out;
}

/** Yön, renk uzayı ve metadata: her çıktı için ortak hazırlık (yerinde) */
function normalize(img: IMagickImage) {
  img.autoOrient(); // EXIF yönü pikselleri döndürerek uygulanır, ardından etiket silinir
  if (img.colorSpace !== ColorSpace.sRGB && img.colorSpace !== ColorSpace.Gray) {
    img.colorSpace = ColorSpace.sRGB; // CMYK / Adobe RGB vb. → sRGB
  }
  img.strip(); // EXIF, GPS, XMP, IPTC, ICC, yorumlar
}

/**
 * Adaptif sıkıştırma: merdiven sırayla denenir, hedefin altına inen ilk sonuç döner.
 * Hiçbiri inmezse en küçük sonuç; o da üst sınırı aşıyorsa reddedilir.
 */
function encodeAdaptive(img: IMagickImage, spec: KindSpec, deadline: number): Encoded {
  let best: Encoded | null = null;
  let attempts = 0;
  const bySize = new Map<string, Step[]>();
  for (const s of spec.ladder) {
    const [w, h] = boxFor(spec, s.width);
    const k = `${w}x${h}`;
    bySize.set(k, [...(bySize.get(k) ?? []), s]);
  }

  for (const [size, steps] of bySize) {
    const [bw, bh] = size.split('x').map(Number);
    let done = false;
    img.clone((c) => {
      if (spec.crop) {
        const g = new MagickGeometry(bw, bh);
        g.fillArea = true; // kutuyu doldur, sonra ortadan kırp
        c.resize(g);
        c.crop(bw, bh, Gravity.Center);
        c.resetPage();
      } else if (c.width > bw || c.height > bh) {
        c.resize(new MagickGeometry(bw, bh)); // oran korunur, yalnızca küçültülür
      }
      for (const s of steps) {
        attempts++;
        const bytes = encodeWebp(c, s.quality, spec);
        const r = { bytes, width: c.width, height: c.height, quality: s.quality, attempts };
        if (!best || bytes.length < best.bytes.length) best = r;
        if (bytes.length <= spec.targetBytes || performance.now() > deadline) {
          done = true;
          return;
        }
      }
    });
    if (done) break;
  }

  const result = best as Encoded | null;
  if (!result) throw new ImageRejected('UNSUPPORTED', 'Görsel işlenemedi');
  result.attempts = attempts;
  if (result.bytes.length > spec.maxBytes) {
    throw new ImageRejected(
      'TOO_LARGE',
      `Görsel sıkıştırıldıktan sonra da çok büyük (${Math.round(result.bytes.length / KB)} KB). Daha sade veya daha küçük bir görsel deneyin.`,
    );
  }
  return result;
}

export type Processed = { main: Encoded; thumbnail: Encoded | null; sourceFormat: string; ms: number };

/**
 * Bir kez çöz → normalize et → ana çıktı (+ gerekiyorsa küçük resim).
 * @param budgetMs işleme için ayrılan süre; aşılırsa merdivende daha fazla denenmez
 */
export async function processImage(input: Uint8Array, kind: ImageKind, budgetMs = 1400): Promise<Processed> {
  const format = sniff(input);
  if (!format) throw new ImageRejected('UNSUPPORTED', 'Sadece JPG, PNG, WEBP veya HEIC görsel yükleyebilirsiniz');
  await initMagick();
  const t0 = performance.now();
  const spec = SPECS[kind];
  let main: Encoded | null = null;
  let thumbnail: Encoded | null = null;

  // JPEG: libjpeg çözerken 1/2, 1/4, 1/8 ölçekleyebilir → büyük fotoğraflarda çözme süresi katlanarak düşer
  const settings = new MagickReadSettings();
  if (format === 'jpeg') {
    const box = spec.maxWidth >= spec.maxHeight ? spec.maxWidth : spec.maxHeight;
    settings.setDefine(MagickFormat.Jpeg, 'size', `${box * 2}x${box * 2}`);
  }

  ImageMagick.read(input, settings, (img) => {
    if (img.width < 64 || img.height < 64) throw new ImageRejected('TOO_SMALL', 'Görsel çok küçük (en az 64 × 64 piksel olmalı)');
    if (img.width * img.height > 40_000_000) throw new ImageRejected('TOO_LARGE', 'Görsel çözünürlüğü çok yüksek');
    normalize(img);
    main = encodeAdaptive(img, spec, t0 + budgetMs);
    if (THUMBNAIL_FOR.includes(kind)) {
      // Küçük resim için kalan süre az olsa da tek deneme yapılır (küçük boyutta ucuzdur)
      thumbnail = encodeAdaptive(img, SPECS.thumbnail, t0 + budgetMs + 150);
    }
  });
  return { main: main!, thumbnail, sourceFormat: format, ms: Math.round(performance.now() - t0) };
}

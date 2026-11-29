/**
 * Merkezi görsel yükleme servisi (Image Optimization Pipeline) → Cloudflare R2
 *
 * Yükleme (mobil uygulama ve yönetim paneli):
 *   POST /images   gövde: görsel baytları (image/* veya application/octet-stream)
 *                  ya da multipart/form-data { file, kind, shopId? }
 *   Başlıklar: Authorization: Bearer <oturum>, x-image-kind: campaign|logo|cover|banner|avatar|category, x-shop-id? (yönetici)
 *   → { image: { url, publicId, thumbUrl, width, height, bytes }, deduped }
 *
 *   1. Yetki, hız sınırı ve depolama bütçesi (svc_image_prepare)
 *   2. Kaynak dosyanın SHA-256'sı: daha önce işlendiyse aynı kayıt döner (yeniden işleme yok)
 *   3. EXIF yönü uygulanır → sRGB → EXIF/GPS/XMP/ICC silinir → boyutlandırma → adaptif WebP (bkz. pipeline.ts)
 *   4. Çıktının SHA-256'sı dosya adı olur: campaigns/<hash>.webp (aynı içerik = tek kopya, CDN'de "immutable")
 *   5. R2'ye yüklenir, storage_assets'e "pending" olarak kaydedilir; bir kayda bağlanınca "attached" olur.
 *
 * Temizlik:
 *   { action: 'cleanup' }   pg_cron her gün çağırır (x-cron-secret) veya süper admin panelden çalıştırır.
 *   Bağlanmamış / artık kullanılmayan görseller (24 saat) ve arşiv süresi dolan kampanya görselleri R2'den silinir.
 *
 * Gizli değerler: bkz. r2.ts (R2_ACCOUNT_ID, R2_PUBLIC_URL, R2_ACCESS_KEY_ID + R2_SECRET_ACCESS_KEY veya R2_API_TOKEN)
 */
import { ApiError, json } from '../_shared/http.ts';
import { requireCaller, rpc } from '../_shared/supabase.ts';
import { type ImageKind, ImageRejected, processImage, sha256Hex, SPECS, sniff } from './pipeline.ts';
import { deleteObject, headObject, publicUrl, putObject, r2Configured } from './r2.ts';

const cors: Record<string, string> = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type, x-image-kind, x-shop-id',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

const UPLOAD_KINDS: ImageKind[] = ['campaign', 'logo', 'cover', 'banner', 'avatar', 'category'];

// İstemci zaten küçültüp gönderir; bu sınır yalnızca kötüye kullanıma karşı (ham telefon fotoğrafı da sığar)
const MAX_INPUT_BYTES = 8 * 1024 * 1024;

type Asset = { url: string; publicId: string; thumbUrl: string | null; width: number | null; height: number | null; bytes: number };
type Prepared = { shopId: string | null; existing: Asset | null; level?: string };

function respond(data: unknown, status = 200) {
  const r = json(data, status);
  for (const [k, v] of Object.entries(cors)) r.headers.set(k, v);
  return r;
}

async function readUpload(req: Request): Promise<{ bytes: Uint8Array<ArrayBuffer>; kind: string; shopId: string | null }> {
  const type = req.headers.get('content-type') ?? '';
  const len = Number(req.headers.get('content-length') ?? 0);
  if (len > MAX_INPUT_BYTES) throw new ApiError(413, 'IMAGE_TOO_LARGE', 'Dosya boyutu en fazla 8 MB olabilir');
  let kind = req.headers.get('x-image-kind') ?? '';
  let shopId = req.headers.get('x-shop-id') || null;
  let bytes: Uint8Array<ArrayBuffer>;
  if (type.startsWith('multipart/form-data')) {
    const form = await req.formData();
    const file = form.get('file');
    if (!(file instanceof File)) throw ApiError.badRequest('Görsel dosyası bulunamadı', 'BAD_REQUEST', 'file');
    kind = String(form.get('kind') ?? kind);
    shopId = (form.get('shopId') as string | null) || shopId;
    bytes = new Uint8Array(await file.arrayBuffer());
  } else {
    bytes = new Uint8Array(await req.arrayBuffer());
  }
  if (!bytes.length) throw ApiError.badRequest('Görsel dosyası boş', 'BAD_REQUEST', 'file');
  if (bytes.length > MAX_INPUT_BYTES) throw new ApiError(413, 'IMAGE_TOO_LARGE', 'Dosya boyutu en fazla 8 MB olabilir');
  if (!UPLOAD_KINDS.includes(kind as ImageKind)) throw ApiError.badRequest('Geçersiz görsel türü', 'VALIDATION_ERROR', 'kind');
  if (shopId && !/^[0-9a-f-]{36}$/i.test(shopId)) throw ApiError.badRequest('Geçersiz işletme', 'VALIDATION_ERROR', 'shopId');
  return { bytes, kind, shopId };
}

async function upload(req: Request): Promise<Response> {
  if (!r2Configured) throw new ApiError(503, 'STORAGE_NOT_CONFIGURED', 'Görsel depolama henüz ayarlanmadı');
  const caller = await requireCaller(req);
  const { bytes, kind, shopId } = await readUpload(req);
  if (!sniff(bytes)) throw ApiError.badRequest('Sadece JPG, PNG, WEBP veya HEIC görsel yükleyebilirsiniz', 'UNSUPPORTED_IMAGE', 'file');

  const sourceHash = await sha256Hex(bytes);
  const prep = await rpc<Prepared>('svc_image_prepare', { p_user: caller.user.id, p_kind: kind, p_shop: shopId, p_source_hash: sourceHash });
  if (prep.existing) return respond({ image: prep.existing, deduped: true });

  let processed;
  try {
    processed = await processImage(bytes, kind as ImageKind);
  } catch (e) {
    if (e instanceof ImageRejected) {
      throw new ApiError(e.code === 'TOO_LARGE' ? 413 : 400, `IMAGE_${e.code}`, e.message, [{ field: 'file', message: e.message }]);
    }
    console.error('[images] işleme hatası', e);
    throw ApiError.badRequest('Görsel okunamadı. Farklı bir görsel deneyin.', 'UNSUPPORTED_IMAGE', 'file');
  }

  const { main, thumbnail } = processed;
  const hash = await sha256Hex(main.bytes);
  const key = `${SPECS[kind as ImageKind].folder}/${hash}.webp`;
  const thumbKey = thumbnail ? `${SPECS.thumbnail.folder}/${hash}.webp` : null;

  // Aynı çıktı daha önce yüklendiyse (başka kaynak dosyadan) R2'ye tekrar yazılmaz
  const writes: Promise<void>[] = [];
  if (!(await headObject(key))) writes.push(putObject(key, main.bytes));
  if (thumbKey && thumbnail && !(await headObject(thumbKey))) writes.push(putObject(thumbKey, thumbnail.bytes));
  await Promise.all(writes);

  const base = { p_user: caller.user.id, p_shop: prep.shopId, p_source_hash: null as string | null };
  let image = await rpc<Asset>('svc_image_register', {
    ...base, p_kind: kind, p_key: key, p_url: publicUrl(key), p_hash: hash, p_source_hash: sourceHash,
    p_bytes: main.bytes.length, p_width: main.width, p_height: main.height,
  });
  if (thumbKey && thumbnail) {
    await rpc('svc_image_register', {
      ...base, p_kind: 'thumbnail', p_key: thumbKey, p_url: publicUrl(thumbKey), p_hash: await sha256Hex(thumbnail.bytes),
      p_bytes: thumbnail.bytes.length, p_width: thumbnail.width, p_height: thumbnail.height, p_parent: key,
    });
    image = { ...image, thumbUrl: publicUrl(thumbKey) };
  }
  console.log(`[images] ${kind} ${processed.sourceFormat} ${bytes.length}B → ${main.bytes.length}B ${main.width}x${main.height} q${main.quality} ×${main.attempts} ${processed.ms}ms`);
  return respond({ image, deduped: false });
}

// ---------------------------------------------------------------------------
// Günlük temizlik
// ---------------------------------------------------------------------------
type Claim = { keys: string[]; archivedCampaigns: number; level: string; usageBytes: number; archiveDays: number };

async function cleanup(req: Request): Promise<Response> {
  const secret = req.headers.get('x-cron-secret');
  if (secret) {
    if (secret !== (await rpc<string>('svc_cron_secret', {}))) throw ApiError.forbidden();
  } else {
    const caller = await requireCaller(req);
    if (caller.role !== 'admin' || (caller.adminRole ?? 'super') !== 'super') throw ApiError.forbidden();
  }
  if (!r2Configured) throw new ApiError(503, 'STORAGE_NOT_CONFIGURED', 'Görsel depolama henüz ayarlanmadı');

  const started = Date.now();
  let deleted = 0;
  let failed = 0;
  let archived = 0;
  let level = 'normal';
  // Her turda en fazla 500 anahtar; 50 saniyede durulur (kalanı ertesi gün)
  for (let round = 0; round < 10 && Date.now() - started < 50_000; round++) {
    const claim = await rpc<Claim>('svc_storage_cleanup_claim', { p_limit: 500 });
    archived += claim.archivedCampaigns;
    level = claim.level;
    const ok: string[] = [];
    const bad: string[] = [];
    for (let i = 0; i < claim.keys.length; i += 10) {
      const chunk = claim.keys.slice(i, i + 10);
      const res = await Promise.all(chunk.map((k) => deleteObject(k).catch(() => false)));
      chunk.forEach((k, j) => (res[j] ? ok : bad).push(k));
    }
    deleted += ok.length;
    failed += bad.length;
    await rpc('svc_storage_cleanup_finish', {
      p_deleted: ok, p_failed: bad,
      p_summary: { archivedCampaigns: archived, level, archiveDays: claim.archiveDays, ms: Date.now() - started },
    });
    if (claim.keys.length < 500 || bad.length) break;
  }
  return respond({ deleted, failed, archivedCampaigns: archived, level });
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return respond({ error: { code: 'METHOD_NOT_ALLOWED', message: 'Yalnızca POST' } }, 405);
  try {
    if ((req.headers.get('content-type') ?? '').startsWith('application/json')) {
      const body = await req.json().catch(() => ({})) as { action?: string };
      if (body.action === 'cleanup') return await cleanup(req);
      if (body.action === 'status') return respond({ configured: r2Configured });
      throw ApiError.badRequest('Bilinmeyen işlem', 'UNKNOWN_ACTION');
    }
    return await upload(req);
  } catch (err) {
    if (err instanceof ApiError) {
      return respond({ error: { code: err.code, message: err.message, ...(err.details ? { details: err.details } : {}) } }, err.status);
    }
    console.error('[images]', err);
    return respond({ error: { code: 'INTERNAL_ERROR', message: 'Görsel yüklenemedi, lütfen tekrar deneyin' } }, 500);
  }
});

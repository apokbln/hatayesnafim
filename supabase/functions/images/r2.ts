// Cloudflare R2 (S3 uyumlu API) — imzalama aws4fetch ile (küçük, bağımlılıksız SigV4)
//
// Ortam değişkenleri (supabase secrets set ...):
//   R2_ACCOUNT_ID          Cloudflare hesap kimliği (zorunlu)
//   R2_BUCKET              kova adı (varsayılan: hatayesnafim)
//   R2_PUBLIC_URL          herkese açık CDN adresi, ör. https://cdn.hatayesnafim.com (zorunlu)
//   R2_S3_ENDPOINT         S3 API adresi (varsayılan: https://<hesap>.r2.cloudflarestorage.com)
//   R2_ACCESS_KEY_ID       S3 erişim anahtarı  ┐ ikisi verilirse doğrudan kullanılır
//   R2_SECRET_ACCESS_KEY   S3 gizli anahtarı   ┘
//   R2_API_TOKEN           yalnızca API token verildiyse anahtarlar ondan türetilir:
//                          Access Key ID = token kimliği (Cloudflare doğrulama ucundan), Secret = SHA-256(token)
import { AwsClient } from 'npm:aws4fetch@1.0.20';

const env = (k: string) => Deno.env.get(k)?.trim() || undefined;

const ACCOUNT = env('R2_ACCOUNT_ID');
const BUCKET = env('R2_BUCKET') ?? 'hatayesnafim';
const PUBLIC_URL = (env('R2_PUBLIC_URL') ?? '').replace(/\/+$/, '');
const ENDPOINT = (env('R2_S3_ENDPOINT') ?? (ACCOUNT ? `https://${ACCOUNT}.r2.cloudflarestorage.com` : '')).replace(/\/+$/, '');

export const r2Configured = !!(ENDPOINT && PUBLIC_URL && (env('R2_ACCESS_KEY_ID') && env('R2_SECRET_ACCESS_KEY') || env('R2_API_TOKEN')));

export const IMMUTABLE = 'public, max-age=31536000, immutable';

let client: Promise<AwsClient> | null = null;

async function sha256Hex(s: string): Promise<string> {
  const d = new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(s)));
  return Array.from(d, (x) => x.toString(16).padStart(2, '0')).join('');
}

/** Yalnızca API token verildiğinde: token kimliğini Cloudflare'den öğren */
async function tokenId(token: string): Promise<string> {
  const urls = [
    ...(ACCOUNT ? [`https://api.cloudflare.com/client/v4/accounts/${ACCOUNT}/tokens/verify`] : []),
    'https://api.cloudflare.com/client/v4/user/tokens/verify',
  ];
  for (const url of urls) {
    const r = await fetch(url, { headers: { Authorization: `Bearer ${token}` } });
    if (!r.ok) continue;
    const j = await r.json().catch(() => null) as { result?: { id?: string } } | null;
    if (j?.result?.id) return j.result.id;
  }
  throw new Error('R2_API_TOKEN doğrulanamadı');
}

function getClient(): Promise<AwsClient> {
  client ??= (async () => {
    let accessKeyId = env('R2_ACCESS_KEY_ID');
    let secretAccessKey = env('R2_SECRET_ACCESS_KEY');
    if (!accessKeyId || !secretAccessKey) {
      const token = env('R2_API_TOKEN')!;
      accessKeyId = await tokenId(token);
      secretAccessKey = await sha256Hex(token);
    }
    return new AwsClient({ accessKeyId, secretAccessKey, service: 's3', region: 'auto' });
  })().catch((e) => {
    client = null; // bir sonraki istekte yeniden dene
    throw e;
  });
  return client;
}

const objectUrl = (key: string) => `${ENDPOINT}/${BUCKET}/${key.split('/').map(encodeURIComponent).join('/')}`;

export const publicUrl = (key: string) => `${PUBLIC_URL}/${key}`;

/** Hash adlı dosya: içerik değişmez → CDN ve tarayıcıda 1 yıl "immutable" */
export async function putObject(key: string, body: Uint8Array<ArrayBuffer>, contentType = 'image/webp'): Promise<void> {
  const c = await getClient();
  const r = await c.fetch(objectUrl(key), {
    method: 'PUT',
    body,
    headers: { 'Content-Type': contentType, 'Cache-Control': IMMUTABLE, 'Content-Length': String(body.length) },
  });
  if (!r.ok) throw new Error(`R2 PUT ${r.status}: ${(await r.text()).slice(0, 200)}`);
}

/** Zaten var mı? (aynı içerik başka bir istekle yüklenmiş olabilir — tekrar yüklemeye gerek yok) */
export async function headObject(key: string): Promise<boolean> {
  const c = await getClient();
  const r = await c.fetch(objectUrl(key), { method: 'HEAD' });
  return r.ok;
}

export async function deleteObject(key: string): Promise<boolean> {
  const c = await getClient();
  const r = await c.fetch(objectUrl(key), { method: 'DELETE' });
  return r.ok || r.status === 404;
}

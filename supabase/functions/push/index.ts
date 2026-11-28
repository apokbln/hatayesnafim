/**
 * Admin → push bildirimleri (Firebase Cloud Messaging HTTP v1).
 *   { action: 'audience', district? } → { configured, customers, merchants, all }
 *   { action: 'send', title, body, audience: 'customers'|'merchants'|'all', district?, route? }
 *       → { id, targetCount, successCount, failureCount }
 *
 * Kimlik bilgisi: Firebase Console → Proje ayarları → Hizmet hesapları → "Yeni özel anahtar oluştur"
 *   supabase secrets set FIREBASE_SERVICE_ACCOUNT="$(cat firebase-service-account.json)"
 *   (veya base64 hâli). Boşsa gönderim kapalıdır; uygulamanın geri kalanı normal çalışır.
 */
import { z } from 'npm:zod@3.25.76';
import { importPKCS8, SignJWT } from 'npm:jose@5.10.0';
import { ApiError, json, parse, serve } from '../_shared/http.ts';
import { admin, requireAdmin, rpc, userClient } from '../_shared/supabase.ts';

type ServiceAccount = { project_id: string; client_email: string; private_key: string };

let configProblem: string | null = null;

function loadServiceAccount(): ServiceAccount | null {
  const raw = Deno.env.get('FIREBASE_SERVICE_ACCOUNT')?.trim();
  if (!raw) {
    configProblem = 'FIREBASE_SERVICE_ACCOUNT secret tanımlı değil';
    return null;
  }
  let text = raw;
  // Tırnak içinde kaydedilmişse soy
  if ((text.startsWith("'") && text.endsWith("'")) || (text.startsWith('"') && text.endsWith('"') && !text.startsWith('"{'))) {
    text = text.slice(1, -1);
  }
  if (!text.startsWith('{')) {
    try {
      text = new TextDecoder().decode(Uint8Array.from(atob(text), (c) => c.charCodeAt(0)));
    } catch {
      configProblem = text.endsWith('.json')
        ? 'Secret dosya yolu içeriyor; dosyanın İÇERİĞİ eklenmeli: supabase secrets set FIREBASE_SERVICE_ACCOUNT="$(cat dosya.json)"'
        : 'Secret JSON veya base64 değil';
      return null;
    }
  }
  try {
    const sa = JSON.parse(text);
    if (sa.type && sa.type !== 'service_account') {
      configProblem = `Yanlış dosya türü ("${sa.type}"). Firebase → Proje ayarları → Hizmet hesapları → "Yeni özel anahtar oluştur" dosyası gerekli`;
      return null;
    }
    if (!sa.project_id || !sa.client_email || !sa.private_key) {
      configProblem = 'JSON içinde project_id / client_email / private_key alanları eksik (google-services.json değil, hizmet hesabı anahtarı gerekli)';
      return null;
    }
    // Bazı kabuklarda \n kaçışları bozulabilir
    if (!sa.private_key.includes('\n') && sa.private_key.includes('\\n')) sa.private_key = sa.private_key.replace(/\\n/g, '\n');
    return sa;
  } catch {
    configProblem = 'Secret geçerli bir JSON değil';
    return null;
  }
}

const serviceAccount = loadServiceAccount();
let cachedToken: { value: string; expiresAt: number } | null = null;

async function accessToken(sa: ServiceAccount): Promise<string> {
  if (cachedToken && cachedToken.expiresAt > Date.now() + 60_000) return cachedToken.value;
  const now = Math.floor(Date.now() / 1000);
  const key = await importPKCS8(sa.private_key, 'RS256');
  const assertion = await new SignJWT({ scope: 'https://www.googleapis.com/auth/firebase.messaging' })
    .setProtectedHeader({ alg: 'RS256', typ: 'JWT' })
    .setIssuer(sa.client_email)
    .setAudience('https://oauth2.googleapis.com/token')
    .setIssuedAt(now)
    .setExpirationTime(now + 3600)
    .sign(key);
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion }),
  });
  if (!res.ok) throw new Error(`OAuth ${res.status}: ${await res.text()}`);
  const data = await res.json();
  cachedToken = { value: data.access_token, expiresAt: Date.now() + data.expires_in * 1000 };
  return cachedToken.value;
}

type Outcome = 'ok' | 'stale' | 'fail';

async function sendOne(sa: ServiceAccount, token: string, bearer: string, msg: { title: string; body: string; route: string | null }): Promise<Outcome> {
  const res = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${bearer}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      message: {
        token,
        notification: { title: msg.title, body: msg.body },
        data: msg.route ? { route: msg.route } : {},
        // "kampanyalar": uygulamanın oluşturduğu yüksek öncelikli kanal (MainActivity.kt) → ekranın üstünde açılır
        android: { priority: 'HIGH', notification: { sound: 'default', channel_id: 'kampanyalar', default_vibrate_timings: true } },
        apns: { payload: { aps: { sound: 'default' } } },
      },
    }),
  });
  if (res.ok) return 'ok';
  const err = await res.json().catch(() => ({}));
  const status: string = err?.error?.status ?? '';
  const fcmCode: string = (err?.error?.details ?? []).find((d: { errorCode?: string }) => d.errorCode)?.errorCode ?? '';
  // Uygulama silinmiş / token yenilenmiş → kayıt silinir
  if (res.status === 404 || fcmCode === 'UNREGISTERED' || (status === 'INVALID_ARGUMENT' && /registration token/i.test(err?.error?.message ?? ''))) {
    return 'stale';
  }
  return 'fail';
}

/** Sınırlı eşzamanlılıkla gönderim */
async function sendAll(sa: ServiceAccount, tokens: string[], msg: { title: string; body: string; route: string | null }) {
  const bearer = await accessToken(sa);
  let successCount = 0;
  let failureCount = 0;
  const stale: string[] = [];
  let next = 0;
  const worker = async () => {
    while (next < tokens.length) {
      const token = tokens[next++];
      let r: Outcome = 'fail';
      try {
        r = await sendOne(sa, token, bearer, msg);
      } catch {
        r = 'fail';
      }
      if (r === 'ok') successCount++;
      else {
        failureCount++;
        if (r === 'stale') stale.push(token);
      }
    }
  };
  await Promise.all(Array.from({ length: Math.min(50, tokens.length) }, worker));
  if (stale.length) await rpc('svc_delete_tokens', { p_tokens: stale });
  return { successCount, failureCount };
}

// Bildirime dokunulunca açılabilecek uygulama sayfaları (mobil router ile aynı yollar)
const UUID = '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
const ROUTE_REGEX = new RegExp(`^/(shops|account|campaign/${UUID}|shop/[\\w-]{1,80}|merchant/(campaigns|stats|shop|subscription))?$`, 'i');

const sendBody = z.object({
  title: z.string().trim().min(2, 'Başlık en az 2 karakter olmalı').max(65, 'Başlık en fazla 65 karakter olabilir'),
  body: z.string().trim().min(2, 'Mesaj en az 2 karakter olmalı').max(240, 'Mesaj en fazla 240 karakter olabilir'),
  audience: z.enum(['customers', 'merchants', 'all']),
  district: z.string().trim().min(1).max(40).nullable().optional(),
  route: z.string().trim().regex(ROUTE_REGEX, 'Geçersiz sayfa').nullable().optional(),
});

serve(async (req, body) => {
  const caller = await requireAdmin(req);

  if (body.action === 'audience') {
    const district = typeof body.district === 'string' && body.district ? body.district : null;
    const { data, error } = await userClient(req).rpc('admin_push_audience', { p_district: district });
    if (error) throw new ApiError(400, error.details ?? 'BAD_REQUEST', error.message);
    return json({ configured: serviceAccount != null, configProblem, ...(data as object) });
  }

  if (body.action !== 'send') throw ApiError.badRequest('Geçersiz işlem', 'INVALID_ACTION');

  const b = parse(sendBody, body);
  if (!serviceAccount) {
    throw new ApiError(503, 'PUSH_NOT_CONFIGURED',
      'Bildirim gönderimi ayarlı değil. Supabase secrets içine FIREBASE_SERVICE_ACCOUNT ekleyin.');
  }
  if (b.district) {
    const { data } = await admin.from('districts').select('key').eq('key', b.district).maybeSingle();
    if (!data) throw ApiError.badRequest('Geçerli bir ilçe seçin', 'VALIDATION_ERROR', 'district');
  }

  const tokens = await rpc<string[]>('svc_push_tokens', { p_audience: b.audience, p_district: b.district ?? null });
  if (!tokens?.length) throw ApiError.badRequest('Bu hedef kitlede bildirim alabilecek kayıtlı cihaz yok', 'NO_RECIPIENTS');

  let result: { successCount: number; failureCount: number };
  try {
    result = await sendAll(serviceAccount, tokens, { title: b.title, body: b.body, route: b.route || null });
  } catch (err) {
    console.error('[push] gönderim hatası:', err);
    throw new ApiError(502, 'PUSH_FAILED', 'Bildirim gönderilemedi. Firebase ayarlarını kontrol edip tekrar deneyin.');
  }

  const { data: log, error } = await admin
    .from('push_notifications')
    .insert({
      title: b.title,
      body: b.body,
      audience: b.audience,
      district: b.district ?? null,
      route: b.route || null,
      target_count: tokens.length,
      success_count: result.successCount,
      failure_count: result.failureCount,
      sent_by: caller.user.id,
    })
    .select('id')
    .single();
  if (error) console.error('[push] geçmiş kaydı yazılamadı:', error);

  return json({ id: log?.id ?? null, targetCount: tokens.length, ...result }, 201);
});

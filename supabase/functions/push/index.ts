/**
 * Admin → bildirim ve iletişim: push (FCM), e-posta (Resend), SMS (Netgsm). Anlık veya zamanlanmış.
 *
 *   { action: 'audience', district?, category? }
 *       → { channels: { push, email, sms }, problems: {...}, counts: { <segment>: { push, email, sms } } }
 *   { action: 'send', channel: 'push'|'email'|'sms', title, body, audience, district?, category?, route?, scheduledAt? }
 *       → anlık: { id, targetCount, successCount, failureCount }   zamanlanmış: { id, scheduled: true, scheduledAt }
 *   { action: 'notify_shop', shopId, title, body, route? }   (moderatör de kullanabilir: kampanya onay/red bildirimi)
 *       → { targetCount, successCount }   (push ayarlı değilse sessizce 0 döner)
 *   { action: 'run_scheduled' }   pg_cron her dakika çağırır (x-cron-secret başlığı ile)
 *   { action: 'run_monthly_reports' }  pg_cron her ayın 1'i: esnafa geçen ayın özet bildirimi
 *   { action: 'run_alerts' }      pg_cron her dakika çağırır: yeni yayına giren kampanyaları ilgilenen cihazlara bildirir
 *       (işletmeyi takip edenler > anlık fırsat alarmı > kategori alarmı; cihaz ve işletme başına günlük sınırlı)
 *
 * Segmentler: customers, merchants, all, merchants_active, merchants_expiring (7 gün içinde bitecek), merchants_expired
 *
 * Gizli değerler (supabase secrets set ...):
 *   FIREBASE_SERVICE_ACCOUNT  Firebase → Proje ayarları → Hizmet hesapları → "Yeni özel anahtar oluştur" (JSON veya base64)
 *   RESEND_API_KEY, MAIL_FROM  ör. MAIL_FROM="Hatay Mobil Esnafım <destek@hatayesnafim.com>" (alan adı Resend'de doğrulanmış olmalı)
 *   NETGSM_USERCODE, NETGSM_PASSWORD, NETGSM_HEADER  (Netgsm API kullanıcısı ve onaylı SMS başlığı)
 * Ayarlı olmayan kanal panelde "ayarlı değil" olarak görünür; uygulamanın geri kalanı etkilenmez.
 */
import { z } from 'npm:zod@3.25.76';
import { importPKCS8, SignJWT } from 'npm:jose@5.10.0';
import { ApiError, json, parse, serve } from '../_shared/http.ts';
import { admin, audit, requireAdmin, rpc, userClient } from '../_shared/supabase.ts';

// ---------------------------------------------------------------------------
// Kanal ayarları
// ---------------------------------------------------------------------------

type ServiceAccount = { project_id: string; client_email: string; private_key: string };
type Channel = 'push' | 'email' | 'sms';

let pushProblem: string | null = null;

function loadServiceAccount(): ServiceAccount | null {
  const raw = Deno.env.get('FIREBASE_SERVICE_ACCOUNT')?.trim();
  if (!raw) {
    pushProblem = 'FIREBASE_SERVICE_ACCOUNT secret tanımlı değil';
    return null;
  }
  let text = raw;
  if ((text.startsWith("'") && text.endsWith("'")) || (text.startsWith('"') && text.endsWith('"') && !text.startsWith('"{'))) {
    text = text.slice(1, -1);
  }
  if (!text.startsWith('{')) {
    try {
      text = new TextDecoder().decode(Uint8Array.from(atob(text), (c) => c.charCodeAt(0)));
    } catch {
      pushProblem = text.endsWith('.json')
        ? 'Secret dosya yolu içeriyor; dosyanın İÇERİĞİ eklenmeli: supabase secrets set FIREBASE_SERVICE_ACCOUNT="$(cat dosya.json)"'
        : 'Secret JSON veya base64 değil';
      return null;
    }
  }
  try {
    const sa = JSON.parse(text);
    if (sa.type && sa.type !== 'service_account') {
      pushProblem = `Yanlış dosya türü ("${sa.type}"). Firebase → Proje ayarları → Hizmet hesapları → "Yeni özel anahtar oluştur" dosyası gerekli`;
      return null;
    }
    if (!sa.project_id || !sa.client_email || !sa.private_key) {
      pushProblem = 'JSON içinde project_id / client_email / private_key alanları eksik (google-services.json değil, hizmet hesabı anahtarı gerekli)';
      return null;
    }
    if (!sa.private_key.includes('\n') && sa.private_key.includes('\\n')) sa.private_key = sa.private_key.replace(/\\n/g, '\n');
    return sa;
  } catch {
    pushProblem = 'Secret geçerli bir JSON değil';
    return null;
  }
}

const serviceAccount = loadServiceAccount();
const RESEND_API_KEY = Deno.env.get('RESEND_API_KEY')?.trim() || null;
const MAIL_FROM = Deno.env.get('MAIL_FROM')?.trim() || null;
const NETGSM = {
  user: Deno.env.get('NETGSM_USERCODE')?.trim() || null,
  pass: Deno.env.get('NETGSM_PASSWORD')?.trim() || null,
  header: Deno.env.get('NETGSM_HEADER')?.trim() || null,
};

const configured: Record<Channel, boolean> = {
  push: serviceAccount != null,
  email: RESEND_API_KEY != null && MAIL_FROM != null,
  sms: NETGSM.user != null && NETGSM.pass != null && NETGSM.header != null,
};
const problems: Record<Channel, string | null> = {
  push: pushProblem,
  email: configured.email ? null : 'RESEND_API_KEY ve MAIL_FROM secret değerleri tanımlı değil',
  sms: configured.sms ? null : 'NETGSM_USERCODE, NETGSM_PASSWORD ve NETGSM_HEADER secret değerleri tanımlı değil',
};

const CHANNEL_LABEL: Record<Channel, string> = { push: 'Bildirim', email: 'E-posta', sms: 'SMS' };

// ---------------------------------------------------------------------------
// Push (FCM HTTP v1)
// ---------------------------------------------------------------------------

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
type Content = { title: string; body: string; route: string | null };
type Result = { targetCount: number; successCount: number; failureCount: number };

async function sendOne(sa: ServiceAccount, token: string, bearer: string, msg: Content): Promise<Outcome> {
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
  if (res.status === 404 || fcmCode === 'UNREGISTERED' || (status === 'INVALID_ARGUMENT' && /registration token/i.test(err?.error?.message ?? ''))) {
    return 'stale';
  }
  return 'fail';
}

async function sendPush(tokens: string[], msg: Content): Promise<Result> {
  if (!serviceAccount) throw new Error(problems.push ?? 'Push ayarlı değil');
  const sa = serviceAccount;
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
  return { targetCount: tokens.length, successCount, failureCount };
}

// ---------------------------------------------------------------------------
// E-posta (Resend toplu gönderim: istekte en fazla 100 e-posta, her alıcıya ayrı e-posta)
// ---------------------------------------------------------------------------

const escapeHtml = (s: string) => s.replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]!);

function emailHtml(title: string, body: string, name: string): string {
  return `<!doctype html><html lang="tr"><body style="margin:0;background:#f6f7f9;font-family:Arial,Helvetica,sans-serif;color:#1c2024">
<div style="max-width:560px;margin:0 auto;padding:24px">
<div style="background:#ffffff;border:1px solid #e6e8eb;border-radius:16px;padding:28px">
<div style="font-size:13px;color:#c9481c;font-weight:bold;letter-spacing:.3px">HATAY MOBİL ESNAFIM</div>
<h1 style="font-size:22px;margin:10px 0 16px">${escapeHtml(title)}</h1>
<p style="margin:0 0 12px">Merhaba ${escapeHtml(name)},</p>
<div style="font-size:15px;line-height:1.6">${escapeHtml(body).replace(/\n/g, '<br>')}</div>
</div>
<p style="font-size:12px;color:#6b7280;text-align:center;margin-top:16px">Bu e-posta Hatay Mobil Esnafım hesabınızla ilgili bilgilendirme amacıyla gönderilmiştir.</p>
</div></body></html>`;
}

async function sendEmail(contacts: { name: string; to: string }[], msg: Content): Promise<Result> {
  if (!configured.email) throw new Error(problems.email!);
  let successCount = 0;
  let failureCount = 0;
  for (let i = 0; i < contacts.length; i += 100) {
    const chunk = contacts.slice(i, i + 100);
    const res = await fetch('https://api.resend.com/emails/batch', {
      method: 'POST',
      headers: { Authorization: `Bearer ${RESEND_API_KEY}`, 'Content-Type': 'application/json' },
      body: JSON.stringify(chunk.map((c) => ({
        from: MAIL_FROM,
        to: [c.to],
        subject: msg.title,
        text: `Merhaba ${c.name},\n\n${msg.body}`,
        html: emailHtml(msg.title, msg.body, c.name),
      }))),
    });
    if (res.ok) successCount += chunk.length;
    else {
      failureCount += chunk.length;
      console.error('[email]', res.status, await res.text().catch(() => ''));
    }
  }
  return { targetCount: contacts.length, successCount, failureCount };
}

// ---------------------------------------------------------------------------
// SMS (Netgsm REST v2: istekte en fazla 100 alıcı)
// ---------------------------------------------------------------------------

const toGsm = (s: string) => s.replace(/\D/g, '').replace(/^(90|0)/, '');

async function sendSms(contacts: { name: string; to: string }[], msg: Content): Promise<Result> {
  if (!configured.sms) throw new Error(problems.sms!);
  const auth = 'Basic ' + btoa(`${NETGSM.user}:${NETGSM.pass}`);
  const numbers = [...new Set(contacts.map((c) => toGsm(c.to)).filter((n) => /^5\d{9}$/.test(n)))];
  let successCount = 0;
  let failureCount = 0;
  for (let i = 0; i < numbers.length; i += 100) {
    const chunk = numbers.slice(i, i + 100);
    try {
      const res = await fetch('https://api.netgsm.com.tr/sms/rest/v2/send', {
        method: 'POST',
        headers: { Authorization: auth, 'Content-Type': 'application/json' },
        body: JSON.stringify({ msgheader: NETGSM.header, encoding: 'TR', messages: chunk.map((no) => ({ msg: msg.body, no })) }),
      });
      const data = await res.json().catch(() => ({}));
      if (res.ok && String(data?.code ?? '') === '00') successCount += chunk.length;
      else {
        failureCount += chunk.length;
        console.error('[sms]', res.status, JSON.stringify(data));
      }
    } catch (e) {
      failureCount += chunk.length;
      console.error('[sms]', e);
    }
  }
  return { targetCount: numbers.length, successCount, failureCount };
}

// ---------------------------------------------------------------------------
// Ortak gönderim
// ---------------------------------------------------------------------------

type Target = { channel: Channel; audience: string; district: string | null; category: string | null };

/** Alıcıları hesaplar; gönderim fonksiyonunu döndürür */
async function recipients(t: Target): Promise<{ count: number; send: (m: Content) => Promise<Result> }> {
  if (t.channel === 'push') {
    const tokens = await rpc<string[]>('svc_push_targets', { p_audience: t.audience, p_district: t.district, p_category: t.category });
    return { count: tokens?.length ?? 0, send: (m) => sendPush(tokens ?? [], m) };
  }
  const contacts = await rpc<{ name: string; to: string }[]>('svc_contacts', {
    p_channel: t.channel,
    p_audience: t.audience,
    p_district: t.district,
    p_category: t.category,
  });
  return {
    count: contacts?.length ?? 0,
    send: (m) => (t.channel === 'email' ? sendEmail(contacts ?? [], m) : sendSms(contacts ?? [], m)),
  };
}

// Bildirime dokunulunca açılabilecek uygulama sayfaları (mobil router ile aynı yollar)
const UUID = '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
const ROUTE_REGEX = new RegExp(`^/(shops|account|faq|map|favorites|alerts|campaign/${UUID}|shop/[\\w-]{1,80}|merchant/(campaigns|stats|shop|subscription))?$`, 'i');
const SEGMENTS = ['customers', 'merchants', 'all', 'merchants_active', 'merchants_expiring', 'merchants_expired'] as const;

const sendBody = z
  .object({
    channel: z.enum(['push', 'email', 'sms']).default('push'),
    title: z.string().trim().min(2, 'Başlık en az 2 karakter olmalı').max(120, 'Başlık çok uzun'),
    body: z.string().trim().min(2, 'Mesaj en az 2 karakter olmalı').max(4000, 'Mesaj çok uzun'),
    audience: z.enum(SEGMENTS),
    district: z.string().trim().min(1).max(40).nullable().optional(),
    category: z.string().trim().min(1).max(40).nullable().optional(),
    route: z.string().trim().regex(ROUTE_REGEX, 'Geçersiz sayfa').nullable().optional(),
    scheduledAt: z.string().datetime({ offset: true, message: 'Geçersiz tarih' }).nullable().optional(),
  })
  .superRefine((b, ctx) => {
    if (b.channel === 'push' && b.title.length > 65) ctx.addIssue({ code: 'custom', path: ['title'], message: 'Bildirim başlığı en fazla 65 karakter olabilir' });
    if (b.channel === 'push' && b.body.length > 240) ctx.addIssue({ code: 'custom', path: ['body'], message: 'Bildirim metni en fazla 240 karakter olabilir' });
    if (b.channel === 'sms' && b.body.length > 600) ctx.addIssue({ code: 'custom', path: ['body'], message: 'SMS en fazla 600 karakter olabilir' });
  });

async function validateLookups(district?: string | null, category?: string | null) {
  if (district) {
    const { data } = await admin.from('districts').select('key').eq('key', district).maybeSingle();
    if (!data) throw ApiError.badRequest('Geçerli bir ilçe seçin', 'VALIDATION_ERROR', 'district');
  }
  if (category) {
    const { data } = await admin.from('categories').select('key').eq('key', category).maybeSingle();
    if (!data) throw ApiError.badRequest('Geçerli bir kategori seçin', 'VALIDATION_ERROR', 'category');
  }
}

async function finish(id: string, r: Result | null, error?: string) {
  const status = r && r.successCount > 0 ? 'sent' : 'failed';
  await rpc('svc_finish_message', {
    p_id: id,
    p_status: status,
    p_target: r?.targetCount ?? 0,
    p_success: r?.successCount ?? 0,
    p_failure: r?.failureCount ?? 0,
    p_error: error ?? (status === 'failed' ? 'Hiçbir alıcıya ulaşılamadı' : null),
  });
}

// ---------------------------------------------------------------------------
// İşlemler
// ---------------------------------------------------------------------------

async function audienceAction(req: Request, body: Record<string, unknown>) {
  await requireAdmin(req, 'super');
  const district = typeof body.district === 'string' && body.district ? body.district : null;
  const category = typeof body.category === 'string' && body.category ? body.category : null;
  const { data, error } = await userClient(req).rpc('admin_push_audience', { p_district: district, p_category: category });
  if (error) throw new ApiError(400, error.details ?? 'BAD_REQUEST', error.message);
  // Eski panel sürümleriyle uyum: configured / customers / merchants / all (push sayıları)
  const counts = data as Record<string, Record<Channel, number>>;
  return json({
    channels: configured,
    problems,
    counts,
    configured: configured.push,
    configProblem: problems.push,
    customers: counts.customers?.push ?? 0,
    merchants: counts.merchants?.push ?? 0,
    all: counts.all?.push ?? 0,
  });
}

async function sendAction(req: Request, body: Record<string, unknown>) {
  const caller = await requireAdmin(req, 'super');
  const b = parse(sendBody, body);
  if (!configured[b.channel]) {
    throw new ApiError(503, 'CHANNEL_NOT_CONFIGURED', `${CHANNEL_LABEL[b.channel]} gönderimi ayarlı değil: ${problems[b.channel]}`);
  }
  await validateLookups(b.district, b.category);
  const target: Target = { channel: b.channel, audience: b.audience, district: b.district ?? null, category: b.category ?? null };
  const content: Content = { title: b.title, body: b.body, route: b.channel === 'push' ? b.route || null : null };
  const row = {
    channel: b.channel,
    title: b.title,
    body: b.body,
    audience: b.audience,
    district: target.district,
    category: target.category,
    route: content.route,
    sent_by: caller.user.id,
  };

  // Zamanlanmış gönderim (en az 2 dakika sonrası; en fazla 90 gün)
  if (b.scheduledAt) {
    const at = new Date(b.scheduledAt);
    if (at.getTime() < Date.now() + 60_000) throw ApiError.badRequest('Gönderim zamanı en az 2 dakika sonrası olmalı', 'VALIDATION_ERROR', 'scheduledAt');
    if (at.getTime() > Date.now() + 90 * 86400_000) throw ApiError.badRequest('En fazla 90 gün sonrasına zamanlanabilir', 'VALIDATION_ERROR', 'scheduledAt');
    const { data, error } = await admin
      .from('push_notifications')
      .insert({ ...row, status: 'scheduled', scheduled_at: at.toISOString() })
      .select('id')
      .single();
    if (error) {
      console.error('[message] schedule', error);
      throw new ApiError(500, 'INTERNAL_ERROR', 'Mesaj zamanlanamadı');
    }
    await audit(caller.user.id, 'message.schedule', 'message', data.id, b.title, { channel: b.channel, audience: b.audience, scheduledAt: b.scheduledAt });
    return json({ id: data.id, scheduled: true, scheduledAt: at.toISOString() }, 201);
  }

  const r = await recipients(target);
  if (!r.count) throw ApiError.badRequest('Bu hedef kitlede bu kanaldan ulaşılabilecek alıcı yok', 'NO_RECIPIENTS');

  const { data: log, error } = await admin.from('push_notifications').insert({ ...row, status: 'sending', target_count: r.count }).select('id').single();
  if (error) console.error('[message] log', error);

  let result: Result;
  try {
    result = await r.send(content);
  } catch (err) {
    console.error('[message] gönderim hatası:', err);
    if (log?.id) await finish(log.id, null, String((err as Error)?.message ?? err).slice(0, 300));
    throw new ApiError(502, 'SEND_FAILED', `${CHANNEL_LABEL[b.channel]} gönderilemedi. Ayarları kontrol edip tekrar deneyin.`);
  }
  if (log?.id) await finish(log.id, result);
  await audit(caller.user.id, 'message.send', 'message', log?.id ?? null, b.title, {
    channel: b.channel,
    audience: b.audience,
    targetCount: result.targetCount,
    successCount: result.successCount,
  });
  return json({ id: log?.id ?? null, ...result }, 201);
}

const notifyBody = z.object({
  shopId: z.string().uuid('Geçersiz işletme'),
  title: z.string().trim().min(2).max(65),
  body: z.string().trim().min(2).max(240),
  route: z.string().trim().regex(ROUTE_REGEX, 'Geçersiz sayfa').nullable().optional(),
});

async function notifyShopAction(req: Request, body: Record<string, unknown>) {
  await requireAdmin(req, 'moderation');
  const b = parse(notifyBody, body);
  if (!configured.push) return json({ targetCount: 0, successCount: 0, configured: false });
  const tokens = await rpc<string[]>('svc_shop_tokens', { p_shop: b.shopId });
  if (!tokens?.length) return json({ targetCount: 0, successCount: 0, configured: true });
  const r = await sendPush(tokens, { title: b.title, body: b.body, route: b.route ?? null });
  return json({ ...r, configured: true });
}

async function requireCron(req: Request) {
  const secret = req.headers.get('x-cron-secret') ?? '';
  const expected = await rpc<string>('svc_cron_secret', {});
  if (!secret || secret !== expected) throw ApiError.forbidden();
}

async function runScheduled(req: Request) {
  await requireCron(req);

  const due = await rpc<{ id: string; channel: Channel; title: string; body: string; audience: string; district: string | null; category: string | null; route: string | null }[]>(
    'svc_claim_due_messages',
    { p_limit: 20 },
  );
  let processed = 0;
  for (const m of due ?? []) {
    processed++;
    try {
      if (!configured[m.channel]) {
        await finish(m.id, null, `${CHANNEL_LABEL[m.channel]} gönderimi ayarlı değil`);
        continue;
      }
      const r = await recipients({ channel: m.channel, audience: m.audience, district: m.district, category: m.category });
      if (!r.count) {
        await finish(m.id, null, 'Hedef kitlede alıcı yok');
        continue;
      }
      await finish(m.id, await r.send({ title: m.title, body: m.body, route: m.route }));
    } catch (err) {
      console.error('[scheduled]', m.id, err);
      await finish(m.id, null, String((err as Error)?.message ?? err).slice(0, 300));
    }
  }
  return json({ processed });
}

// ---------------------------------------------------------------------------
// Kampanya alarmları (takip / anlık fırsat / kategori)
// ---------------------------------------------------------------------------

type AlertCampaign = {
  id: string;
  title: string;
  shopId: string;
  shopName: string;
  discountPercent: number | null;
  newPrice: number | null;
  isFlash: boolean;
  endsAt: string;
  stockLeft: number | null;
  skip: boolean;
};
type AlertReason = 'follow' | 'flash' | 'category';

const tl = (v: number) => new Intl.NumberFormat('tr-TR', { style: 'currency', currency: 'TRY', maximumFractionDigits: v % 1 === 0 ? 0 : 2 }).format(v);
const clip = (s: string, n: number) => (s.length > n ? s.slice(0, n - 1) + '…' : s);

/** Bildirim metni: süre ve stok gönderim anındaki gerçek değerdir (sahte aciliyet yok) */
function alertContent(c: AlertCampaign, reason: AlertReason): Content {
  const deal = c.discountPercent ? ` · %${c.discountPercent} indirim` : c.newPrice != null ? ` · ${tl(Number(c.newPrice))}` : '';
  const route = `/campaign/${c.id}`;
  if (c.isFlash) {
    const mins = Math.max(1, Math.round((new Date(c.endsAt).getTime() - Date.now()) / 60_000));
    const left = mins >= 60 ? `${Math.floor(mins / 60)} sa ${mins % 60 ? `${mins % 60} dk ` : ''}kaldı` : `${mins} dk kaldı`;
    const stock = c.stockLeft != null ? ` · son ${c.stockLeft} adet` : '';
    return { title: clip(`⚡ Anlık fırsat · ${c.shopName}`, 65), body: clip(`${c.title}${deal} · ${left}${stock}`, 240), route };
  }
  if (reason === 'follow') {
    return { title: clip(`${c.shopName} yeni kampanya paylaştı`, 65), body: clip(`${c.title}${deal}`, 240), route };
  }
  return { title: clip(`Yeni fırsat: ${c.title}`, 65), body: clip(`${c.shopName}${deal}`, 240), route };
}

async function runAlerts(req: Request) {
  await requireCron(req);
  const campaigns = await rpc<AlertCampaign[]>('svc_claim_alert_campaigns', { p_limit: 10 });
  let processed = 0;
  let sent = 0;
  for (const c of campaigns ?? []) {
    processed++;
    if (c.skip || !configured.push) continue; // işletmenin günlük bildirim hakkı dolmuş / push ayarlı değil
    try {
      const targets = await rpc<{ token: string; reason: AlertReason }[]>('svc_alert_targets', { p_campaign: c.id });
      if (!targets?.length) continue;
      const groups = new Map<AlertReason, string[]>();
      for (const t of targets) groups.set(t.reason, [...(groups.get(t.reason) ?? []), t.token]);
      let target = 0;
      let success = 0;
      for (const [reason, tokens] of groups) {
        const r = await sendPush(tokens, alertContent(c, reason));
        target += r.targetCount;
        success += r.successCount;
      }
      sent += success;
      await rpc('svc_finish_alert', { p_campaign: c.id, p_shop: c.shopId, p_target: target, p_success: success });
    } catch (err) {
      console.error('[alerts]', c.id, err);
    }
  }
  return json({ processed, sent });
}

// ---------------------------------------------------------------------------
// Aylık esnaf raporu
// ---------------------------------------------------------------------------

type MonthSummary = { views: number; impressions: number; calls: number; whatsapps: number; directions: number; newFollowers: number };
const MONTHS = ['Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'];
const nf = new Intl.NumberFormat('tr-TR');

async function runMonthlyReports(req: Request) {
  await requireCron(req);
  const r = await rpc<{ month: string; items: { tokens: string[]; summary: MonthSummary; shopName: string }[] }>('svc_monthly_reports', {});
  if (!configured.push || !r?.items?.length) return json({ sent: 0 });
  const monthName = MONTHS[Number(r.month.slice(5, 7)) - 1] ?? '';
  let sent = 0;
  for (const it of r.items) {
    const s = it.summary;
    const parts = [`${nf.format(s.views)} görüntülenme`];
    if (s.directions) parts.push(`${nf.format(s.directions)} yol tarifi`);
    if (s.calls + s.whatsapps) parts.push(`${nf.format(s.calls + s.whatsapps)} iletişim`);
    if (s.newFollowers) parts.push(`${nf.format(s.newFollowers)} yeni takipçi`);
    try {
      const res = await sendPush(it.tokens, {
        title: clip(`${monthName} raporun hazır 📊`, 65),
        body: clip(`${it.shopName}: ${parts.join(', ')}. Ayrıntılar için dokun.`, 240),
        route: '/merchant/stats',
      });
      sent += res.successCount;
    } catch (err) {
      console.error('[monthly]', err);
    }
  }
  return json({ sent });
}

serve(async (req, body) => {
  switch (body.action) {
    case 'audience':
      return audienceAction(req, body);
    case 'send':
      return sendAction(req, body);
    case 'notify_shop':
      return notifyShopAction(req, body);
    case 'run_scheduled':
      return runScheduled(req);
    case 'run_alerts':
      return runAlerts(req);
    case 'run_monthly_reports':
      return runMonthlyReports(req);
    default:
      throw ApiError.badRequest('Geçersiz işlem', 'INVALID_ACTION');
  }
});

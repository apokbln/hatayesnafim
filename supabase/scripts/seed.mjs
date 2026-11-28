#!/usr/bin/env node
/**
 * Supabase seed betiği (eski backend/scripts/seed.js karşılığı)
 *
 *   node supabase/scripts/seed.mjs          → admin hesabı oluşturur (varsa dokunmaz)
 *   node supabase/scripts/seed.mjs --demo   → + 4 onaylı demo esnaf, 1 onay bekleyen esnaf ve örnek kampanyalar
 *                                             (demo-*@hatayesnafim.com hesapları her çalıştırmada yenilenir)
 *   node supabase/scripts/seed.mjs --reset-admin-password   → admin şifresini ADMIN_PASSWORD ile değiştirir
 *
 * Gerekli ortam değişkenleri (supabase/.env dosyasından da okunur; bu dosya git'e EKLENMEZ):
 *   SUPABASE_URL, SUPABASE_SECRET_KEY (veya SUPABASE_SERVICE_ROLE_KEY), ADMIN_EMAIL, ADMIN_PASSWORD, ADMIN_NAME?
 *
 * Bağımlılık yok: Supabase REST/Auth API'leri doğrudan fetch ile çağrılır (Node 20+).
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const envFile = path.join(here, '..', '.env');
if (fs.existsSync(envFile)) {
  for (const line of fs.readFileSync(envFile, 'utf8').split('\n')) {
    const m = line.match(/^\s*([A-Z0-9_]+)\s*=\s*(.*)\s*$/);
    if (m && !process.env[m[1]]) process.env[m[1]] = m[2].replace(/^["']|["']$/g, '');
  }
}

const URL = process.env.SUPABASE_URL;
const KEY = process.env.SUPABASE_SECRET_KEY || process.env.SUPABASE_SERVICE_ROLE_KEY;
if (!URL || !KEY) {
  console.error('[seed] SUPABASE_URL ve SUPABASE_SECRET_KEY tanımlı olmalı (supabase/.env)');
  process.exit(1);
}

const headers = { apikey: KEY, 'Content-Type': 'application/json' };
// Yeni "sb_secret_" anahtarları JWT değildir; Authorization yalnızca eski service_role JWT'si ile gönderilir
if (KEY.startsWith('eyJ')) headers.Authorization = `Bearer ${KEY}`;

async function call(method, p, body) {
  const res = await fetch(`${URL}${p}`, { method, headers, body: body ? JSON.stringify(body) : undefined });
  const text = await res.text();
  const data = text ? JSON.parse(text) : null;
  if (!res.ok) {
    const err = new Error(`${method} ${p} → ${res.status}: ${text}`);
    err.status = res.status;
    err.data = data;
    throw err;
  }
  return data;
}

const rpc = (fn, params) => call('POST', `/rest/v1/rpc/${fn}`, params);

async function findUserByEmail(email) {
  for (let page = 1; page < 50; page++) {
    const r = await call('GET', `/auth/v1/admin/users?page=${page}&per_page=200`);
    const users = r.users ?? [];
    const hit = users.find((u) => u.email?.toLowerCase() === email.toLowerCase());
    if (hit) return hit;
    if (users.length < 200) return null;
  }
  return null;
}

async function createUser({ email, password, name, phone, role, mustChange = false }) {
  const u = await call('POST', '/auth/v1/admin/users', {
    email,
    password,
    email_confirm: true,
    user_metadata: { name, phone: phone ?? null },
    app_metadata: { role, ...(mustChange ? { must_change_password: true } : {}) },
  });
  return u.id ?? u.user?.id;
}

async function seedAdmin() {
  const { ADMIN_EMAIL, ADMIN_PASSWORD, ADMIN_NAME } = process.env;
  if (!ADMIN_EMAIL || !ADMIN_PASSWORD) throw new Error('ADMIN_EMAIL ve ADMIN_PASSWORD tanımlı olmalı');

  const existing = await findUserByEmail(ADMIN_EMAIL);
  if (existing) {
    if (process.argv.includes('--reset-admin-password')) {
      await call('PUT', `/auth/v1/admin/users/${existing.id}`, { password: ADMIN_PASSWORD, ban_duration: 'none' });
      console.log(`[seed] Admin şifresi güncellendi: ${existing.email}`);
    } else {
      console.log(`[seed] Admin zaten var: ${existing.email}`);
    }
    return existing.id;
  }
  const id = await createUser({ email: ADMIN_EMAIL, password: ADMIN_PASSWORD, name: ADMIN_NAME || 'Sistem Yöneticisi', role: 'admin' });
  console.log(`[seed] Admin oluşturuldu: ${ADMIN_EMAIL}`);
  return id;
}

const DAY = 86_400_000;
const days = (n) => new Date(Date.now() + n * DAY).toISOString();

const DEMO_SHOPS = [
  {
    key: 'kunefe',
    shop: { name: 'Usta Künefe Salonu', category: 'kafe-restoran', district: 'antakya', address: 'Kurtuluş Cad. No:45, Antakya / Hatay', phone: '03262123456' },
    campaigns: [
      { title: 'Künefe + Çay sadece 120 TL', description: 'Hafta boyunca geçerli, masaya servis.', old_price: 160, new_price: 120, unit: 'porsiyon', endsIn: 6 },
      { title: 'Paket siparişte %15 indirim', description: 'Telefonla verilen paket siparişlerde geçerlidir.', endsIn: 3 },
    ],
  },
  {
    key: 'market',
    shop: { name: 'Defne Halk Market', category: 'gida-market', district: 'defne', address: 'Harbiye Mah. Ana Cad. No:12, Defne / Hatay', phone: '05321234567' },
    campaigns: [
      { title: 'Ayçiçek yağı 5 L', old_price: 420, new_price: 365, unit: 'adet', endsIn: 5 },
      { title: 'Nar ekşisi 2 al 1 öde', description: 'Yerel üretim, stoklarla sınırlı.', endsIn: 2 },
    ],
  },
  {
    key: 'kasap',
    shop: { name: 'İskenderun Kasabı', category: 'kasap-manav', district: 'iskenderun', address: 'Çay Mah. 5. Sok. No:8, İskenderun / Hatay', phone: '05339876543' },
    campaigns: [{ title: 'Dana kıyma kg fiyatı düştü', old_price: 780, new_price: 690, unit: 'kg', endsIn: 7 }],
  },
  {
    key: 'giyim',
    shop: { name: 'Samandağ Moda', category: 'giyim', district: 'samandag', address: 'Atatürk Bulvarı No:101, Samandağ / Hatay', phone: '05051112233' },
    campaigns: [{ title: 'Sezon sonu tüm montlarda %30', endsIn: 10 }],
  },
];

async function seedDemo(adminId) {
  // Önceki demo hesaplarını sil (işletme/kampanyalar cascade ile silinir)
  for (let page = 1; page < 50; page++) {
    const r = await call('GET', `/auth/v1/admin/users?page=${page}&per_page=200`);
    const users = r.users ?? [];
    for (const u of users.filter((x) => x.email?.startsWith('demo-'))) {
      await call('DELETE', `/auth/v1/admin/users/${u.id}`);
    }
    if (users.length < 200) break;
  }

  for (const item of DEMO_SHOPS) {
    const ownerId = await createUser({
      email: `demo-${item.key}@hatayesnafim.com`,
      password: 'Demo12345',
      name: `${item.shop.name} Sahibi`,
      phone: '05320000000',
      role: 'merchant',
    });
    await rpc('svc_finish_registration', { p_user: ownerId, p_shop: null });
    const shop = await rpc('svc_create_approved_shop', { p_owner: ownerId, p_shop: item.shop, p_admin: adminId, p_trial_days: 14 });
    const rows = item.campaigns.map(({ endsIn, ...c }) => ({ shop_id: shop.id, ends_at: days(endsIn), ...c }));
    await call('POST', '/rest/v1/campaigns', rows);
  }

  // Onay bekleyen örnek esnaf (admin paneli testi için)
  const pendingId = await createUser({
    email: 'demo-bekleyen@hatayesnafim.com',
    password: 'Demo12345',
    name: 'Bekleyen Esnaf',
    phone: '05320000001',
    role: 'merchant',
  });
  await rpc('svc_finish_registration', {
    p_user: pendingId,
    p_shop: { name: 'Kırıkhan Fırını', category: 'firin-tatli', district: 'kirikhan', address: 'Cumhuriyet Mah. Fırın Sok. No:3, Kırıkhan / Hatay', phone: '05320000001' },
  });

  console.log(`[seed] Demo verisi oluşturuldu: ${DEMO_SHOPS.length} onaylı + 1 bekleyen esnaf. Şifre: Demo12345`);
}

try {
  const adminId = await seedAdmin();
  if (process.argv.includes('--demo')) await seedDemo(adminId);
} catch (err) {
  console.error('[seed] Hata:', err.message);
  process.exit(1);
}

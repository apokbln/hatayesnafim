#!/usr/bin/env node
/**
 * Yasal metinleri (KVKK, gizlilik, kullanım koşulları, hesap silme) statik HTML olarak üretir.
 * Eskiden Express /legal/* altında sunuluyordu; artık herhangi bir statik barındırmada yayınlanır.
 *
 *   node supabase/scripts/render-legal.mjs [çıktı klasörü]
 *   (varsayılan: admin-panel/site/legal → site derlemesiyle birlikte /legal/*.html olarak yayınlanır)
 *
 * Şirket bilgileri ortam değişkenlerinden (veya supabase/.env) okunur:
 *   LEGAL_VERSION, LEGAL_UPDATED, LEGAL_CONTROLLER_NAME, LEGAL_CONTROLLER_ADDRESS, LEGAL_TAX_ID, LEGAL_KEP, LEGAL_EMAIL,
 *   LEGAL_JURISDICTION, LEGAL_PROCESSORS, SUPPORT_PHONE
 * Yayın adresini Supabase'de ayarlayın:  update app_config set legal_base_url = 'https://alanadiniz.com';
 * LEGAL_VERSION değişirse app_config.legal_version da güncellenmeli (kullanıcılardan yeniden onay istenir).
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.join(here, '..');
const envFile = path.join(root, '.env');
if (fs.existsSync(envFile)) {
  for (const line of fs.readFileSync(envFile, 'utf8').split('\n')) {
    const m = line.match(/^\s*([A-Z0-9_]+)\s*=\s*(.*)\s*$/);
    if (m && !process.env[m[1]]) process.env[m[1]] = m[2].replace(/^["']|["']$/g, '');
  }
}
const E = process.env;
const DIR = path.join(root, 'legal');
const OUT = path.resolve(process.argv[2] ?? path.join(root, '..', 'admin-panel', 'site', 'legal'));

const PAGES = {
  kvkk: 'KVKK Aydınlatma Metni',
  gizlilik: 'Gizlilik Politikası',
  kosullar: 'Kullanım Koşulları',
  'hesap-silme': 'Hesap ve Veri Silme',
};

const escapeHtml = (s) => String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
const todo = (label) => `<mark class="todo">[${label}]</mark>`;
const val = (v, label) => (v ? escapeHtml(v) : todo(label));

function formatPhone(p) {
  if (!p) return null;
  let d = String(p).replace(/\D/g, '');
  if (d.startsWith('90') && d.length === 12) d = `0${d.slice(2)}`;
  if (d.length === 10) d = `0${d}`;
  return d.length === 11 ? `${d.slice(0, 4)} ${d.slice(4, 7)} ${d.slice(7, 9)} ${d.slice(9)}` : p;
}

const version = E.LEGAL_VERSION || '2026-11-22';
// Yeniden onay gerektirmeyen metin düzeltmelerinde yalnızca bu tarih değişir (LEGAL_VERSION aynı kalır)
const updatedOn = E.LEGAL_UPDATED || (version > '2026-12-29' ? version : '2026-12-29');
const updated = (() => {
  const d = new Date(`${updatedOn}T00:00:00`);
  return Number.isNaN(d.getTime()) ? updatedOn : d.toLocaleDateString('tr-TR', { day: 'numeric', month: 'long', year: 'numeric' });
})();

const vars = {
  APP_NAME: 'Hatay Esnafım',
  DEVELOPER_NAME: 'KablanTech',
  CONTROLLER_NAME: val(E.LEGAL_CONTROLLER_NAME || 'Abdullah KABLAN (KablanTech)', 'VERİ SORUMLUSU: AD SOYAD / ŞİRKET UNVANI'),
  CONTROLLER_ADDRESS: val(E.LEGAL_CONTROLLER_ADDRESS || 'Çiğdede Mah. Cuma Halbutoğulları Sok. No: 16, Samandağ / Hatay', 'AÇIK ADRES'),
  CONTROLLER_TAX: val(E.LEGAL_TAX_ID, 'VERGİ NO / MERSİS NO'),
  CONTROLLER_KEP: E.LEGAL_KEP ? escapeHtml(E.LEGAL_KEP) : 'Bulunmamaktadır',
  CONTACT_EMAIL: val(E.LEGAL_EMAIL || E.SUPPORT_EMAIL || 'info.hatayesnafim@gmail.com', 'İLETİŞİM E-POSTASI'),
  CONTACT_PHONE: val(formatPhone(E.SUPPORT_PHONE || '05358577789'), 'İLETİŞİM TELEFONU'),
  PROCESSORS: escapeHtml(
    E.LEGAL_PROCESSORS ||
      'Supabase (veritabanı ve kimlik doğrulama), Cloudflare (görsel depolama ve dağıtımı), Google Firebase (bildirim gönderimi), Resend (e-posta gönderimi), Netgsm (SMS gönderimi), Vercel (web sitesi barındırma)',
  ),
  JURISDICTION: escapeHtml(E.LEGAL_JURISDICTION || 'Hatay (Antakya)'),
  LEGAL_VERSION: escapeHtml(version),
  LEGAL_UPDATED: escapeHtml(updated),
  YEAR: String(new Date().getFullYear()),
};

const fill = (tpl, v) => tpl.replace(/\{\{(\w+)\}\}/g, (m, k) => (k in v ? v[k] : m));
const layout = fs.readFileSync(path.join(DIR, 'layout.html'), 'utf8');

fs.mkdirSync(OUT, { recursive: true });
for (const [slug, title] of Object.entries(PAGES)) {
  const body = fill(fs.readFileSync(path.join(DIR, `${slug}.html`), 'utf8'), vars);
  const html = fill(layout, { ...vars, TITLE: escapeHtml(title), BODY: body });
  fs.writeFileSync(path.join(OUT, `${slug}.html`), html);
}
fs.writeFileSync(path.join(OUT, 'index.html'), '<!doctype html><meta http-equiv="refresh" content="0; url=kvkk.html">');
const missing = Object.entries(vars).filter(([, v]) => String(v).includes('class="todo"')).map(([k]) => k);
console.log(`[legal] ${Object.keys(PAGES).length} sayfa üretildi → ${OUT}`);
if (missing.length) console.log(`[legal] Doldurulmamış alanlar (sayfada sarı işaretli): ${missing.join(', ')}`);

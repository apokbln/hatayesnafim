/**
 * Yasal metinler (herkese açık web sayfaları):
 *   /legal/kvkk         KVKK Aydınlatma Metni
 *   /legal/gizlilik     Gizlilik Politikası   (Google Play "Privacy policy" bağlantısı)
 *   /legal/kosullar     Kullanım Koşulları
 *   /legal/hesap-silme  Hesap ve Veri Silme   (Google Play "Delete account" web bağlantısı)
 *
 * Metinler backend/legal/*.html şablonlarından üretilir; şirket bilgileri .env'deki LEGAL_* değişkenlerinden gelir.
 * Doldurulmamış zorunlu alanlar sarı "[...]" işaretiyle gösterilir.
 */
const fs = require('node:fs');
const path = require('node:path');
const { Router } = require('express');
const env = require('../../config/env');

const DIR = path.join(__dirname, '../../../legal');
const APP_NAME = 'Hatay Mobil Esnafım';

const PAGES = {
  kvkk: { file: 'kvkk.html', title: 'KVKK Aydınlatma Metni' },
  gizlilik: { file: 'gizlilik.html', title: 'Gizlilik Politikası' },
  kosullar: { file: 'kosullar.html', title: 'Kullanım Koşulları' },
  'hesap-silme': { file: 'hesap-silme.html', title: 'Hesap ve Veri Silme' },
};

const escapeHtml = (s) =>
  String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);

const todo = (label) => `<mark class="todo">[${label}]</mark>`;

function formatPhone(p) {
  if (!p) return null;
  let d = String(p).replace(/\D/g, '');
  if (d.startsWith('90') && d.length === 12) d = `0${d.slice(2)}`;
  if (d.length === 10) d = `0${d}`;
  return d.length === 11 ? `${d.slice(0, 4)} ${d.slice(4, 7)} ${d.slice(7, 9)} ${d.slice(9)}` : p;
}

function formatVersionDate(v) {
  const d = new Date(`${v}T00:00:00`);
  if (Number.isNaN(d.getTime())) return v;
  return d.toLocaleDateString('tr-TR', { day: 'numeric', month: 'long', year: 'numeric' });
}

function values() {
  const L = env.legal;
  const val = (v, label) => (v ? escapeHtml(v) : todo(label));
  return {
    APP_NAME: escapeHtml(APP_NAME),
    DEVELOPER_NAME: 'KablanTech',
    CONTROLLER_NAME: val(L.controllerName, 'VERİ SORUMLUSU: AD SOYAD / ŞİRKET UNVANI'),
    CONTROLLER_ADDRESS: val(L.controllerAddress, 'AÇIK ADRES'),
    CONTROLLER_TAX: val(L.taxId, 'VERGİ NO / MERSİS NO'),
    CONTROLLER_KEP: L.kep ? escapeHtml(L.kep) : 'Bulunmamaktadır',
    CONTACT_EMAIL: val(L.email, 'İLETİŞİM E-POSTASI'),
    CONTACT_PHONE: val(formatPhone(env.support.phone), 'İLETİŞİM TELEFONU'),
    PROCESSORS: escapeHtml(L.processors),
    JURISDICTION: escapeHtml(L.jurisdiction),
    LEGAL_VERSION: escapeHtml(L.version),
    LEGAL_UPDATED: escapeHtml(formatVersionDate(L.version)),
    YEAR: String(new Date().getFullYear()),
  };
}

const fill = (tpl, vars) => tpl.replace(/\{\{(\w+)\}\}/g, (m, k) => (k in vars ? vars[k] : m));

// Geliştirmede şablonu her istekte okur (metin düzenlemesi anında görünür); canlıda bellekte tutar
const cache = new Map();
function read(file) {
  if (env.isProd && cache.has(file)) return cache.get(file);
  const content = fs.readFileSync(path.join(DIR, file), 'utf8');
  if (env.isProd) cache.set(file, content);
  return content;
}

function render(slug) {
  const page = PAGES[slug];
  const vars = values();
  const body = fill(read(page.file), vars);
  return fill(read('layout.html'), { ...vars, TITLE: escapeHtml(page.title), BODY: body });
}

const router = Router();

router.get('/', (_req, res) => res.redirect(302, '/legal/kvkk'));

router.get('/:slug', (req, res, next) => {
  if (!PAGES[req.params.slug]) return next();
  res.set('Cache-Control', env.isProd ? 'public, max-age=600' : 'no-store');
  res.type('html').send(render(req.params.slug));
});

module.exports = router;
module.exports.render = render;
module.exports.PAGES = PAGES;

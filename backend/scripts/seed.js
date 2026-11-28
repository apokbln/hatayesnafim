/**
 * Kullanım:
 *   npm run seed        → .env'deki bilgilerle admin hesabı oluşturur (varsa dokunmaz)
 *   npm run seed:demo   → + 4 onaylı demo esnaf, 1 onay bekleyen esnaf ve örnek kampanyalar
 *                         (demo verisi "demo-" ile başlayan e-postalarla oluşturulur, tekrar çalıştırınca yenilenir)
 */
require('dotenv').config();
const mongoose = require('mongoose');
const { connectDB, disconnectDB } = require('../src/config/db');
const User = require('../src/models/User');
const Shop = require('../src/models/Shop');
const Campaign = require('../src/models/Campaign');
const { ROLES, SHOP_STATUS } = require('../src/config/constants');

const DAY = 86_400_000;
const days = (n) => new Date(Date.now() + n * DAY);

async function seedAdmin() {
  const { ADMIN_EMAIL, ADMIN_PASSWORD, ADMIN_NAME } = process.env;
  if (!ADMIN_EMAIL || !ADMIN_PASSWORD) throw new Error('ADMIN_EMAIL ve ADMIN_PASSWORD .env içinde tanımlı olmalı');

  const existing = await User.findOne({ email: ADMIN_EMAIL.toLowerCase() });
  if (existing) {
    console.log(`[seed] Admin zaten var: ${existing.email}`);
    return existing;
  }
  const admin = await User.create({
    name: ADMIN_NAME || 'Sistem Yöneticisi',
    email: ADMIN_EMAIL,
    password: ADMIN_PASSWORD,
    role: ROLES.ADMIN,
  });
  console.log(`[seed] Admin oluşturuldu: ${admin.email}`);
  return admin;
}

const DEMO_SHOPS = [
  {
    key: 'kunefe',
    shop: { name: 'Usta Künefe Salonu', category: 'kafe-restoran', district: 'antakya', address: 'Kurtuluş Cad. No:45, Antakya / Hatay', phone: '03262123456' },
    campaigns: [
      { title: 'Künefe + Çay sadece 120 TL', description: 'Hafta boyunca geçerli, masaya servis.', oldPrice: 160, newPrice: 120, unit: 'porsiyon', endsIn: 6 },
      { title: 'Paket siparişte %15 indirim', description: 'Telefonla verilen paket siparişlerde geçerlidir.', endsIn: 3 },
    ],
  },
  {
    key: 'market',
    shop: { name: 'Defne Halk Market', category: 'gida-market', district: 'defne', address: 'Harbiye Mah. Ana Cad. No:12, Defne / Hatay', phone: '05321234567' },
    campaigns: [
      { title: 'Ayçiçek yağı 5 L', oldPrice: 420, newPrice: 365, unit: 'adet', endsIn: 5 },
      { title: 'Nar ekşisi 2 al 1 öde', description: 'Yerel üretim, stoklarla sınırlı.', endsIn: 2 },
    ],
  },
  {
    key: 'kasap',
    shop: { name: 'İskenderun Kasabı', category: 'kasap-manav', district: 'iskenderun', address: 'Çay Mah. 5. Sok. No:8, İskenderun / Hatay', phone: '05339876543' },
    campaigns: [{ title: 'Dana kıyma kg fiyatı düştü', oldPrice: 780, newPrice: 690, unit: 'kg', endsIn: 7 }],
  },
  {
    key: 'giyim',
    shop: { name: 'Samandağ Moda', category: 'giyim', district: 'samandag', address: 'Atatürk Bulvarı No:101, Samandağ / Hatay', phone: '05051112233' },
    campaigns: [{ title: 'Sezon sonu tüm montlarda %30', endsIn: 10 }],
  },
];

async function seedDemo(admin) {
  const demoUsers = await User.find({ email: /^demo-/ }).select('_id');
  const demoShops = await Shop.find({ owner: { $in: demoUsers.map((u) => u._id) } }).select('_id');
  await Campaign.deleteMany({ shop: { $in: demoShops.map((s) => s._id) } });
  await Shop.deleteMany({ _id: { $in: demoShops.map((s) => s._id) } });
  await User.deleteMany({ _id: { $in: demoUsers.map((u) => u._id) } });

  for (const item of DEMO_SHOPS) {
    const owner = await User.create({
      name: `${item.shop.name} Sahibi`,
      email: `demo-${item.key}@hatayesnafim.com`,
      password: 'Demo12345',
      phone: '05320000000',
      role: ROLES.MERCHANT,
    });
    const shop = await Shop.create({
      ...item.shop,
      owner: owner._id,
      status: SHOP_STATUS.APPROVED,
      reviewedAt: new Date(),
      reviewedBy: admin._id,
      subscription: { endsAt: days(14), lastExtendedAt: new Date(), lastExtendedBy: admin._id },
    });
    for (const c of item.campaigns) {
      const { endsIn, ...rest } = c;
      await Campaign.create({ ...rest, shop: shop._id, endsAt: days(endsIn), shopInfo: Campaign.buildShopInfo(shop) });
    }
  }

  // Onay bekleyen örnek esnaf (admin paneli testi için)
  const pendingOwner = await User.create({
    name: 'Bekleyen Esnaf',
    email: 'demo-bekleyen@hatayesnafim.com',
    password: 'Demo12345',
    phone: '05320000001',
    role: ROLES.MERCHANT,
  });
  await Shop.create({
    owner: pendingOwner._id,
    name: 'Kırıkhan Fırını',
    category: 'firin-tatli',
    district: 'kirikhan',
    address: 'Cumhuriyet Mah. Fırın Sok. No:3, Kırıkhan / Hatay',
    phone: '05320000001',
  });

  console.log(`[seed] Demo verisi oluşturuldu: ${DEMO_SHOPS.length} onaylı + 1 bekleyen esnaf. Şifre: Demo12345`);
}

(async () => {
  await connectDB();
  await Promise.all([User.syncIndexes(), Shop.syncIndexes(), Campaign.syncIndexes()]);
  const admin = await seedAdmin();
  if (process.argv.includes('--demo')) await seedDemo(admin);
  await disconnectDB();
})().catch(async (err) => {
  console.error('[seed] Hata:', err);
  await mongoose.disconnect();
  process.exit(1);
});

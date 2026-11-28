/**
 * Admin şifresini sıfırlar (şifre unutulduğunda).
 *   npm run admin:reset-password
 *
 * .env'deki ADMIN_EMAIL hesabının şifresini ADMIN_PASSWORD yapar.
 * O e-postada admin yoksa ve veritabanında tek bir admin varsa onu sıfırlar.
 * Hiç admin yoksa .env bilgileriyle yeni admin oluşturur.
 * Açık oturumlar kapanır; sonra panele yeni şifreyle giriş yapın.
 */
require('dotenv').config();
const mongoose = require('mongoose');
const { connectDB, disconnectDB } = require('../src/config/db');
const User = require('../src/models/User');
const { ROLES } = require('../src/config/constants');

(async () => {
  const { ADMIN_EMAIL, ADMIN_PASSWORD, ADMIN_NAME } = process.env;
  if (!ADMIN_EMAIL || !ADMIN_PASSWORD) throw new Error('.env içinde ADMIN_EMAIL ve ADMIN_PASSWORD tanımlı olmalı');
  if (ADMIN_PASSWORD.length < 8) throw new Error('ADMIN_PASSWORD en az 8 karakter olmalı');

  await connectDB();
  const email = ADMIN_EMAIL.trim().toLowerCase();

  let admin = await User.findOne({ email }).select('+password +tokenVersion');
  if (admin && admin.role !== ROLES.ADMIN) {
    throw new Error(`${email} bir admin hesabı değil (rolü: ${admin.role}). .env'de farklı bir ADMIN_EMAIL kullanın.`);
  }

  if (!admin) {
    const admins = await User.find({ role: ROLES.ADMIN }).select('+password +tokenVersion');
    if (admins.length === 1) {
      [admin] = admins;
      console.log(`[admin] ${email} bulunamadı; veritabanındaki tek admin hesabı sıfırlanıyor: ${admin.email}`);
    } else if (admins.length > 1) {
      throw new Error(
        `${email} bulunamadı ve birden fazla admin var: ${admins.map((a) => a.email).join(', ')}. ` +
          ".env'deki ADMIN_EMAIL'i bunlardan biri yapıp tekrar çalıştırın."
      );
    }
  }

  if (!admin) {
    admin = await User.create({ name: ADMIN_NAME || 'Sistem Yöneticisi', email, password: ADMIN_PASSWORD, role: ROLES.ADMIN });
    console.log(`[admin] Admin yoktu, yeni admin oluşturuldu: ${admin.email}`);
  } else {
    admin.password = ADMIN_PASSWORD; // kaydederken şifrelenir
    admin.isActive = true;
    admin.mustChangePassword = false;
    admin.passwordReset = undefined;
    admin.tokenVersion = (admin.tokenVersion ?? 0) + 1; // eski oturumlar kapanır
    await admin.save();
    console.log(`[admin] Şifre sıfırlandı: ${admin.email}`);
  }
  console.log('[admin] Panele .env dosyasındaki ADMIN_PASSWORD ile giriş yapabilirsiniz.');
  await disconnectDB();
})().catch(async (err) => {
  console.error('[admin] Hata:', err.message);
  await mongoose.disconnect();
  process.exit(1);
});

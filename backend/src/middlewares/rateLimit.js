const { rateLimit } = require('express-rate-limit');

const limitHandler = (message) => (_req, res) =>
  res.status(429).json({ success: false, error: { code: 'RATE_LIMITED', message } });

/** Genel API limiti (IP başına) */
const apiLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  limit: 600,
  standardHeaders: 'draft-7',
  legacyHeaders: false,
  handler: limitHandler('Çok fazla istek gönderildi, lütfen biraz bekleyin'),
});

/** Giriş/kayıt için sıkı limit (kaba kuvvet denemelerine karşı) */
const authLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  limit: 20,
  standardHeaders: 'draft-7',
  legacyHeaders: false,
  handler: limitHandler('Çok fazla deneme yapıldı, 15 dakika sonra tekrar deneyin'),
});

/** Şikayet gönderimi (kötüye kullanım / spam'e karşı) */
const reportLimiter = rateLimit({
  windowMs: 60 * 60 * 1000,
  limit: 10,
  standardHeaders: 'draft-7',
  legacyHeaders: false,
  handler: limitHandler('Çok fazla bildirim gönderdiniz, lütfen daha sonra tekrar deneyin'),
});

/** Ara / WhatsApp tıklama sayacı (istatistikleri şişirmeye karşı) */
const eventLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  limit: 60,
  standardHeaders: 'draft-7',
  legacyHeaders: false,
  handler: limitHandler('Çok fazla istek gönderildi'),
});

/** Şifre sıfırlama kodu isteme (e-posta bombardımanına karşı) */
const passwordResetLimiter = rateLimit({
  windowMs: 60 * 60 * 1000,
  limit: 5,
  standardHeaders: 'draft-7',
  legacyHeaders: false,
  handler: limitHandler('Çok fazla şifre sıfırlama isteği gönderildi, 1 saat sonra tekrar deneyin'),
});

module.exports = { apiLimiter, authLimiter, reportLimiter, eventLimiter, passwordResetLimiter };

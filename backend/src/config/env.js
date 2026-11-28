require('dotenv').config();

const required = (key) => {
  const value = process.env[key];
  if (!value) throw new Error(`Eksik ortam değişkeni: ${key} (.env dosyasını kontrol edin)`);
  return value;
};

const nodeEnv = process.env.NODE_ENV || 'development';

module.exports = Object.freeze({
  nodeEnv,
  isProd: nodeEnv === 'production',
  port: Number(process.env.PORT) || 4000,
  mongoUri: required('MONGODB_URI'),

  jwt: {
    accessSecret: required('JWT_ACCESS_SECRET'),
    refreshSecret: required('JWT_REFRESH_SECRET'),
    accessExpiresIn: process.env.JWT_ACCESS_EXPIRES_IN || '15m',
    refreshExpiresIn: process.env.JWT_REFRESH_EXPIRES_IN || '30d',
  },

  corsOrigins: (process.env.CORS_ORIGINS || '')
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean),

  cloudinary: {
    cloudName: process.env.CLOUDINARY_CLOUD_NAME,
    apiKey: process.env.CLOUDINARY_API_KEY,
    apiSecret: process.env.CLOUDINARY_API_SECRET,
    folder: process.env.CLOUDINARY_FOLDER || 'hatay-esnafim',
  },

  subscriptionPriceTry: Number(process.env.SUBSCRIPTION_PRICE_TRY) || 0,

  legal: {
    version: process.env.LEGAL_VERSION || '2026-11-22',
    controllerName: process.env.LEGAL_CONTROLLER_NAME || 'Abdullah KABLAN (KablanTech)',
    controllerAddress: process.env.LEGAL_CONTROLLER_ADDRESS || 'Çiğdede Mah. Cuma Halbutoğulları Sok. No: 16, Samandağ / Hatay',
    taxId: process.env.LEGAL_TAX_ID || '',
    kep: process.env.LEGAL_KEP || '',
    email: process.env.LEGAL_EMAIL || process.env.SUPPORT_EMAIL || '',
    jurisdiction: process.env.LEGAL_JURISDICTION || 'Hatay (Antakya)',
    processors:
      process.env.LEGAL_PROCESSORS ||
      'sunucu barındırma hizmeti sağlayıcısı, MongoDB Atlas (veritabanı), Cloudinary (görsel depolama), e-posta gönderim hizmeti sağlayıcısı',
  },
  // Şifre sıfırlama e-postaları. SMTP_HOST boşsa geliştirme ortamında kod sunucu konsoluna yazılır.
  smtp: {
    host: process.env.SMTP_HOST || null,
    port: Number(process.env.SMTP_PORT) || 587,
    secure: process.env.SMTP_SECURE === 'true', // 465 portu için true
    user: process.env.SMTP_USER || null,
    pass: process.env.SMTP_PASS || null,
    from: process.env.SMTP_FROM || process.env.SMTP_USER || null,
  },
  support: {
    phone: process.env.SUPPORT_PHONE || null,
    whatsapp: process.env.SUPPORT_WHATSAPP || null,
    email: process.env.SUPPORT_EMAIL || null,
  },
});

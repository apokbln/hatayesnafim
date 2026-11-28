const mongoose = require('mongoose');

/**
 * Uygulama (mobil / web panel) hata kayıtları — kendi sunucumuzda tutulan basit çökme takibi.
 * Kişisel veri tutulmaz: kim olduğu, IP, cihaz kimliği kaydedilmez; sadece hata metni, platform ve sürüm.
 * Aynı hata (fingerprint) tekrar gelirse yeni kayıt açılmaz, sayaç artar.
 */
const clientErrorSchema = new mongoose.Schema(
  {
    fingerprint: { type: String, required: true, unique: true },
    message: { type: String, required: true, maxlength: 1000 },
    stack: { type: String, maxlength: 6000 },
    context: { type: String, maxlength: 300 },
    fatal: { type: Boolean, default: false },
    platform: { type: String, maxlength: 20 },
    appVersion: { type: String, maxlength: 30 },
    count: { type: Number, default: 1 },
    firstSeenAt: { type: Date, default: Date.now },
    lastSeenAt: { type: Date, default: Date.now, index: true },
    resolved: { type: Boolean, default: false, index: true },
  },
  { versionKey: false }
);

module.exports = mongoose.model('ClientError', clientErrorSchema);

const mongoose = require('mongoose');

const { Schema } = mongoose;

/**
 * İşletme başına günlük sayaçlar (esnaf paneli istatistikleri).
 * Kişisel veri içermez: sadece sayılar tutulur, kimin baktığı/aradığı kaydedilmez.
 * day: Türkiye saatine göre 'YYYY-MM-DD'.
 */
const dailyStatSchema = new Schema(
  {
    shop: { type: Schema.Types.ObjectId, ref: 'Shop', required: true },
    day: { type: String, required: true },
    campaignViews: { type: Number, default: 0 },
    shopViews: { type: Number, default: 0 },
    calls: { type: Number, default: 0 },
    whatsapps: { type: Number, default: 0 },
  },
  { versionKey: false }
);

dailyStatSchema.index({ shop: 1, day: -1 }, { unique: true });

const TR_OFFSET_MS = 3 * 60 * 60 * 1000; // Türkiye 2016'dan beri sabit UTC+3

/** Türkiye saatine göre gün anahtarı */
dailyStatSchema.statics.dayKey = (date = new Date()) => new Date(date.getTime() + TR_OFFSET_MS).toISOString().slice(0, 10);

/** Sayaç artırır; hata olursa isteği bozmaz (istatistik kritik değildir) */
dailyStatSchema.statics.bump = function bump(shopId, field) {
  return this.updateOne({ shop: shopId, day: this.dayKey() }, { $inc: { [field]: 1 } }, { upsert: true }).catch(() => {});
};

module.exports = mongoose.model('DailyStat', dailyStatSchema);

const mongoose = require('mongoose');
const { REPORT_REASON_KEYS, REPORT_STATUS } = require('../config/constants');

const { Schema } = mongoose;

/**
 * Kullanıcı şikayeti: bir kampanya veya işletme hakkında.
 * snapshot: kampanya/işletme sonradan silinse de admin neyin şikayet edildiğini görebilsin.
 * reporterKey: aynı kişinin aynı içeriği art arda şikayet etmesini engellemek için.
 *   Giriş yapmış kullanıcıda "u:<id>", misafirde IP adresinin tek yönlü özeti (IP'nin kendisi saklanmaz).
 */
const reportSchema = new Schema(
  {
    targetType: { type: String, enum: ['campaign', 'shop'], required: true },
    campaign: { type: Schema.Types.ObjectId, ref: 'Campaign' },
    shop: { type: Schema.Types.ObjectId, ref: 'Shop', required: true, index: true },
    snapshot: {
      campaignTitle: String,
      shopName: String,
    },
    reason: { type: String, enum: REPORT_REASON_KEYS, required: true },
    note: { type: String, trim: true, maxlength: 500 },

    reporter: { type: Schema.Types.ObjectId, ref: 'User' },
    reporterKey: { type: String, select: false },

    status: { type: String, enum: Object.values(REPORT_STATUS), default: REPORT_STATUS.OPEN, index: true },
    adminNote: { type: String, trim: true, maxlength: 300 },
    resolvedBy: { type: Schema.Types.ObjectId, ref: 'User' },
    resolvedAt: { type: Date },
  },
  { timestamps: true }
);

reportSchema.index({ status: 1, createdAt: -1 });
reportSchema.index({ reporterKey: 1, shop: 1, campaign: 1, createdAt: -1 });

module.exports = mongoose.model('Report', reportSchema);

// Opsiyonel 4. koleksiyon: Abonelik ödemelerinin kaydı (web ödeme sayfası + admin manuel uzatma).
// Abonelik bitiş tarihinin TEK doğruluk kaynağı Shop.subscription.endsAt'tir;
// bu koleksiyon geçmiş/muhasebe ve ödeme sağlayıcısı (iyzico/PayTR) eşleşmesi içindir.
const mongoose = require('mongoose');
const { PAYMENT_STATUS } = require('../config/constants');

const { Schema } = mongoose;

const paymentSchema = new Schema(
  {
    shop: { type: Schema.Types.ObjectId, ref: 'Shop', required: true, index: true },
    amount: { type: Number, required: true, min: 0 }, // TL
    currency: { type: String, default: 'TRY' },
    periodDays: { type: Number, default: 30 },

    // MVP: yalnızca 'manual' (admin elle girer). iyzico/paytr sonraki faz için ayrıldı.
    provider: { type: String, enum: ['manual', 'iyzico', 'paytr'], default: 'manual' },
    providerRef: { type: String, index: true, sparse: true }, // ödeme sağlayıcısının token/conversationId'si
    status: { type: String, enum: Object.values(PAYMENT_STATUS), default: PAYMENT_STATUS.PENDING, index: true },

    // Ödeme onaylandığında aboneliğin hangi aralığı kapsadığı
    coveredFrom: Date,
    coveredTo: Date,
    paidAt: Date,

    createdBy: { type: Schema.Types.ObjectId, ref: 'User' }, // manual ise admin
    note: { type: String, maxlength: 300 },
  },
  { timestamps: true }
);

module.exports = mongoose.model('Payment', paymentSchema);

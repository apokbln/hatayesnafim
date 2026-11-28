const mongoose = require('mongoose');
const { DISTRICT_KEYS, CATEGORY_KEYS, SHOP_STATUS } = require('../config/constants');

const { Schema } = mongoose;
const TR_PHONE_REGEX = /^(\+90|0)?[2-5]\d{9}$/; // sabit hat + cep

// Cloudinary / S3 ortak görsel alt-şeması
const imageSchema = new Schema(
  { url: { type: String, required: true }, publicId: { type: String } },
  { _id: false }
);

const trSlug = (text) =>
  text
    .toLocaleLowerCase('tr-TR')
    .replace(/ç/g, 'c').replace(/ğ/g, 'g').replace(/ı/g, 'i')
    .replace(/ö/g, 'o').replace(/ş/g, 's').replace(/ü/g, 'u')
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/(^-|-$)/g, '');

const shopSchema = new Schema(
  {
    owner: { type: Schema.Types.ObjectId, ref: 'User', required: true, unique: true }, // 1 esnaf = 1 işletme (MVP)
    name: { type: String, required: [true, 'İşletme adı zorunludur'], trim: true, maxlength: 80 },
    slug: { type: String, unique: true, index: true },
    description: { type: String, trim: true, maxlength: 500 },

    category: { type: String, enum: CATEGORY_KEYS, required: true },
    district: { type: String, enum: DISTRICT_KEYS, required: true },
    neighborhood: { type: String, trim: true, maxlength: 60 }, // Mahalle (opsiyonel, filtre için ileride)
    address: { type: String, required: [true, 'Açık adres zorunludur'], trim: true, maxlength: 300 },

    phone: { type: String, required: true, trim: true, match: [TR_PHONE_REGEX, 'Geçerli bir telefon girin'] },
    whatsapp: { type: String, trim: true, match: [TR_PHONE_REGEX, 'Geçerli bir numara girin'] },

    logo: imageSchema,
    cover: imageSchema,

    // --- Onay süreci ---
    status: {
      type: String,
      enum: Object.values(SHOP_STATUS),
      default: SHOP_STATUS.PENDING,
      index: true,
    },
    statusReason: { type: String, trim: true, maxlength: 300 }, // Red / askı sebebi (esnafa gösterilir)
    reviewedAt: Date,
    reviewedBy: { type: Schema.Types.ObjectId, ref: 'User' },

    // Admin esnafın hesabını devre dışı bırakırsa false: işletme ve kampanyaları yayından kalkar
    ownerActive: { type: Boolean, default: true, index: true },

    // --- Abonelik ---
    subscription: {
      endsAt: { type: Date, default: null, index: true }, // null = hiç abonelik başlamamış
      lastExtendedAt: Date,
      lastExtendedBy: { type: Schema.Types.ObjectId, ref: 'User' }, // admin veya null (ödeme ile)
    },
  },
  { timestamps: true, toJSON: { virtuals: true }, toObject: { virtuals: true } }
);

shopSchema.index({ status: 1, district: 1, category: 1 });
shopSchema.index({ name: 'text' }, { default_language: 'turkish' });

shopSchema.virtual('isSubscriptionActive').get(function isSubscriptionActive() {
  return !!this.subscription?.endsAt && this.subscription.endsAt > new Date();
});

shopSchema.virtual('subscriptionDaysLeft').get(function daysLeft() {
  if (!this.subscription?.endsAt) return 0;
  const ms = this.subscription.endsAt.getTime() - Date.now();
  return ms > 0 ? Math.ceil(ms / 86_400_000) : 0;
});

// Müşteriye görünür mü? (onaylı + aboneliği aktif)
shopSchema.virtual('isPublic').get(function isPublic() {
  return this.status === SHOP_STATUS.APPROVED && this.isSubscriptionActive && this.ownerActive !== false;
});

shopSchema.statics.publicFilter = (now = new Date()) => ({
  status: SHOP_STATUS.APPROVED,
  'subscription.endsAt': { $gt: now },
  ownerActive: { $ne: false }, // eski kayıtlarda alan yoksa da görünür
});

// Benzersiz slug üretimi (ör. "kunefeci-ali-usta-4f2a")
shopSchema.pre('validate', function makeSlug() {
  if (this.isNew || this.isModified('name')) {
    const suffix = this._id.toString().slice(-4);
    this.slug = `${trSlug(this.name)}-${suffix}`;
  }
});

// Kampanyalardaki "shopInfo" kopyasını güncel tutmak için hangi alanların değiştiğini işaretle.
// ÖNEMLİ: Shop güncellemeleri servis katmanında her zaman doc.save() ile yapılmalı
// (findOneAndUpdate bu hook'ları tetiklemez).
const SNAPSHOT_FIELDS = ['name', 'district', 'category', 'logo', 'status', 'subscription.endsAt', 'ownerActive'];

shopSchema.pre('save', function markSnapshotDirty() {
  this.$locals.syncCampaigns = !this.isNew && SNAPSHOT_FIELDS.some((f) => this.isModified(f));
});

shopSchema.post('save', async function syncCampaigns(doc) {
  if (doc.$locals.syncCampaigns) {
    await mongoose.model('Campaign').syncFromShop(doc);
  }
});

module.exports = mongoose.model('Shop', shopSchema);

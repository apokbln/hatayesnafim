const mongoose = require('mongoose');
const { DISTRICT_KEYS, CATEGORY_KEYS, SHOP_STATUS, CAMPAIGN_LIMITS } = require('../config/constants');
const { multiFieldMatch } = require('../utils/search');

const { Schema } = mongoose;
const DAY_MS = 86_400_000;

const imageSchema = new Schema(
  { url: { type: String, required: true }, publicId: { type: String } },
  { _id: false }
);

/**
 * shopInfo: İşletmenin müşteri listesi için gereken alanlarının kopyası (denormalizasyon).
 * Amaç: Ana sayfa akışı TEK bir indeksli sorgu ile, $lookup olmadan çalışsın.
 *   - Kart üzerinde işletme adı/logo/ilçe göstermek için ek sorgu gerekmez.
 *   - Abonelik bitince kampanya, cron job'a gerek kalmadan sorgu filtresiyle
 *     (shopInfo.subscriptionEndsAt > now) OTOMATİK olarak gizlenir.
 * Shop kaydedildiğinde Shop modelindeki post('save') hook'u syncFromShop'u çağırır.
 */
const shopInfoSchema = new Schema(
  {
    name: { type: String, required: true },
    slug: String,
    logoUrl: String,
    district: { type: String, enum: DISTRICT_KEYS, required: true },
    category: { type: String, enum: CATEGORY_KEYS, required: true },
    isApproved: { type: Boolean, required: true },
    subscriptionEndsAt: { type: Date, default: null },
  },
  { _id: false }
);

const campaignSchema = new Schema(
  {
    shop: { type: Schema.Types.ObjectId, ref: 'Shop', required: true, index: true },

    title: { type: String, required: [true, 'Kampanya başlığı zorunludur'], trim: true, maxlength: 100 },
    description: { type: String, trim: true, maxlength: 1000 },

    // Fiyatlar TL cinsinden; ikisi de opsiyonel ("Tüm ürünlerde %20" gibi fiyatsız kampanyalar için)
    oldPrice: { type: Number, min: 0 },
    newPrice: { type: Number, min: 0 },
    discountPercent: { type: Number, min: 0, max: 100 }, // otomatik hesaplanır (fiyat varsa)
    unit: { type: String, trim: true, maxlength: 20 }, // "kg", "adet", "porsiyon" (opsiyonel)

    image: imageSchema,

    startsAt: { type: Date, default: Date.now },
    endsAt: { type: Date, required: [true, 'Bitiş tarihi zorunludur'] },

    // Esnafın kampanyayı silmeden yayından kaldırabilmesi için
    isPublished: { type: Boolean, default: true },
    // Admin moderasyonu (uygunsuz içerik)
    isHiddenByAdmin: { type: Boolean, default: false },

    shopInfo: { type: shopInfoSchema, required: true },

    // İstatistik sayaçları (kişisel veri içermez)
    viewCount: { type: Number, default: 0 },
    callCount: { type: Number, default: 0 },
    whatsappCount: { type: Number, default: 0 },
  },
  { timestamps: true, toJSON: { virtuals: true }, toObject: { virtuals: true } }
);

// --- İndeksler (ESR kuralı: Eşitlik → Sıralama → Aralık) ---
// Ana akış: ilçe + kategori filtresi, en yeni önce
campaignSchema.index({
  isPublished: 1,
  isHiddenByAdmin: 1,
  'shopInfo.isApproved': 1,
  'shopInfo.district': 1,
  'shopInfo.category': 1,
  createdAt: -1,
  endsAt: 1,
  'shopInfo.subscriptionEndsAt': 1,
});
// "Yakında bitiyor" sıralaması için
campaignSchema.index({ isPublished: 1, 'shopInfo.isApproved': 1, endsAt: 1 });
// Esnafın kendi panelindeki liste
campaignSchema.index({ shop: 1, createdAt: -1 });
// Basit arama (q parametresi)
campaignSchema.index(
  { title: 'text', description: 'text', 'shopInfo.name': 'text' },
  { default_language: 'turkish', weights: { title: 5, 'shopInfo.name': 3, description: 1 } }
);

// --- Doğrulamalar & hesaplanan alanlar ---
campaignSchema.pre('validate', function validateAndCompute() {
  if (this.endsAt && this.startsAt && this.endsAt <= this.startsAt) {
    this.invalidate('endsAt', 'Bitiş tarihi başlangıçtan sonra olmalıdır');
  }
  if (this.endsAt && this.startsAt) {
    const maxEnd = new Date(this.startsAt.getTime() + CAMPAIGN_LIMITS.MAX_DURATION_DAYS * DAY_MS);
    if (this.endsAt > maxEnd) {
      this.invalidate('endsAt', `Kampanya süresi en fazla ${CAMPAIGN_LIMITS.MAX_DURATION_DAYS} gün olabilir`);
    }
  }
  const hasOld = typeof this.oldPrice === 'number';
  const hasNew = typeof this.newPrice === 'number';
  if (hasOld && hasNew) {
    if (this.newPrice >= this.oldPrice) {
      this.invalidate('newPrice', 'İndirimli fiyat eski fiyattan düşük olmalıdır');
    } else {
      this.discountPercent = Math.round(((this.oldPrice - this.newPrice) / this.oldPrice) * 100);
    }
  } else if (hasNew !== hasOld) {
    this.invalidate(hasOld ? 'newPrice' : 'oldPrice', 'Eski ve yeni fiyat birlikte girilmelidir');
  } else {
    this.discountPercent = undefined;
  }
});

campaignSchema.virtual('isExpired').get(function isExpired() {
  return this.endsAt <= new Date();
});

// --- Statik yardımcılar ---
campaignSchema.statics.buildShopInfo = (shop) => ({
  name: shop.name,
  slug: shop.slug,
  logoUrl: shop.logo?.url,
  district: shop.district,
  category: shop.category,
  // Onaylı VE hesabı devre dışı bırakılmamış işletmelerin kampanyaları yayında
  isApproved: shop.status === SHOP_STATUS.APPROVED && shop.ownerActive !== false,
  subscriptionEndsAt: shop.subscription?.endsAt ?? null,
});

campaignSchema.statics.syncFromShop = function syncFromShop(shop) {
  return this.updateMany({ shop: shop._id }, { $set: { shopInfo: this.buildShopInfo(shop) } });
};

/** Müşteri tarafında görünür kampanyalar için temel filtre */
campaignSchema.statics.publicFilter = function publicFilter({ district, category, q } = {}, now = new Date()) {
  const filter = {
    isPublished: true,
    isHiddenByAdmin: false,
    'shopInfo.isApproved': true,
    startsAt: { $lte: now },
    endsAt: { $gt: now },
    'shopInfo.subscriptionEndsAt': { $gt: now },
  };
  if (district) filter['shopInfo.district'] = Array.isArray(district) ? { $in: district } : district;
  if (category) filter['shopInfo.category'] = Array.isArray(category) ? { $in: category } : category;
  // Kısmi + Türkçe harf duyarsız arama (başlık, işletme adı, açıklama)
  if (q) Object.assign(filter, multiFieldMatch(['title', 'shopInfo.name', 'description'], q));
  return filter;
};

module.exports = mongoose.model('Campaign', campaignSchema);

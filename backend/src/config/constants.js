// Tüm sistemde (backend + Flutter) ortak kullanılacak sabitler.
// Flutter tarafı bu listeyi GET /api/v1/meta ile çeker; uygulama içinde offline yedek kopyası durur.

const DISTRICTS = Object.freeze([
  { key: 'antakya', label: 'Antakya' },
  { key: 'altinozu', label: 'Altınözü' },
  { key: 'arsuz', label: 'Arsuz' },
  { key: 'belen', label: 'Belen' },
  { key: 'defne', label: 'Defne' },
  { key: 'dortyol', label: 'Dörtyol' },
  { key: 'erzin', label: 'Erzin' },
  { key: 'hassa', label: 'Hassa' },
  { key: 'iskenderun', label: 'İskenderun' },
  { key: 'kirikhan', label: 'Kırıkhan' },
  { key: 'kumlu', label: 'Kumlu' },
  { key: 'payas', label: 'Payas' },
  { key: 'reyhanli', label: 'Reyhanlı' },
  { key: 'samandag', label: 'Samandağ' },
  { key: 'yayladagi', label: 'Yayladağı' },
]);

const CATEGORIES = Object.freeze([
  { key: 'gida-market', label: 'Gıda / Market', icon: 'shopping_cart' },
  { key: 'kasap-manav', label: 'Kasap / Manav', icon: 'set_meal' },
  { key: 'firin-tatli', label: 'Fırın / Tatlıcı', icon: 'bakery_dining' },
  { key: 'kafe-restoran', label: 'Kafe / Restoran', icon: 'restaurant' },
  { key: 'giyim', label: 'Giyim / Ayakkabı', icon: 'checkroom' },
  { key: 'elektronik', label: 'Elektronik / Telefon', icon: 'devices' },
  { key: 'kozmetik', label: 'Kozmetik / Kişisel Bakım', icon: 'spa' },
  { key: 'ev-yasam', label: 'Ev / Yaşam', icon: 'chair' },
  { key: 'hizmet', label: 'Hizmet', icon: 'handyman' },
  { key: 'diger', label: 'Diğer', icon: 'storefront' },
]);

const ROLES = Object.freeze({
  CUSTOMER: 'customer',
  MERCHANT: 'merchant',
  ADMIN: 'admin',
});

const SHOP_STATUS = Object.freeze({
  PENDING: 'pending', // Onay Bekliyor (kayıt sonrası varsayılan)
  APPROVED: 'approved', // Onaylandı
  REJECTED: 'rejected', // Reddedildi (sebep ile)
  SUSPENDED: 'suspended', // Admin tarafından askıya alındı
});

const PAYMENT_STATUS = Object.freeze({
  PENDING: 'pending',
  PAID: 'paid',
  FAILED: 'failed',
  REFUNDED: 'refunded',
});

const SUBSCRIPTION = Object.freeze({
  PERIOD_DAYS: 30,
  TRIAL_DAYS_ON_APPROVAL: 14, // Admin onayda opsiyonel deneme süresi verebilir
});

const CAMPAIGN_LIMITS = Object.freeze({
  MAX_DURATION_DAYS: 45, // Haftalık kampanya odaklı; uzun süreli "kalıcı" ilanları engeller
  MAX_ACTIVE_PER_SHOP: 10,
});

// Kullanıcı şikayetleri (Google Play kullanıcı içeriği politikası: uygulama içi bildirim zorunlu)
const REPORT_REASONS = Object.freeze([
  { key: 'misleading', label: 'Yanıltıcı fiyat veya indirim' },
  { key: 'inappropriate', label: 'Uygunsuz içerik veya görsel' },
  { key: 'fraud', label: 'Dolandırıcılık şüphesi' },
  { key: 'wrong_info', label: 'Yanlış adres veya iletişim bilgisi' },
  { key: 'closed', label: 'İşletme kapanmış' },
  { key: 'other', label: 'Diğer' },
]);

const REPORT_STATUS = Object.freeze({
  OPEN: 'open', // İncelenmeyi bekliyor
  RESOLVED: 'resolved', // Gereği yapıldı (kampanya gizlendi, esnaf uyarıldı vb.)
  DISMISSED: 'dismissed', // Haklı bulunmadı
});

module.exports = {
  DISTRICTS,
  DISTRICT_KEYS: DISTRICTS.map((d) => d.key),
  CATEGORIES,
  CATEGORY_KEYS: CATEGORIES.map((c) => c.key),
  ROLES,
  SHOP_STATUS,
  PAYMENT_STATUS,
  SUBSCRIPTION,
  CAMPAIGN_LIMITS,
  REPORT_REASONS,
  REPORT_REASON_KEYS: REPORT_REASONS.map((r) => r.key),
  REPORT_STATUS,
};

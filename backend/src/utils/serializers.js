/**
 * API yanıt şekilleri. Hem Mongoose dokümanı hem .lean() nesnesiyle çalışır.
 * Flutter modelleri bu alan adlarını birebir kullanır.
 */
const env = require('../config/env');

const DAY_MS = 86_400_000;

const idOf = (v) => (v == null ? null : String(v._id ?? v));

function subscriptionInfo(endsAt) {
  const t = endsAt ? new Date(endsAt).getTime() : 0;
  const isActive = t > Date.now();
  return { endsAt: endsAt ?? null, isActive, daysLeft: isActive ? Math.ceil((t - Date.now()) / DAY_MS) : 0 };
}

const imageOf = (img) => (img?.url ? { url: img.url, publicId: img.publicId ?? null } : null);

/** Müşteriye açık işletme bilgisi */
function toPublicShop(s) {
  if (!s) return null;
  return {
    id: idOf(s),
    name: s.name,
    slug: s.slug,
    description: s.description ?? null,
    category: s.category,
    district: s.district,
    neighborhood: s.neighborhood ?? null,
    address: s.address,
    phone: s.phone,
    whatsapp: s.whatsapp ?? null,
    logoUrl: s.logo?.url ?? null,
    coverUrl: s.cover?.url ?? null,
  };
}

/** Esnafın kendisi ve admin için tam işletme bilgisi */
function toManagedShop(s) {
  if (!s) return null;
  const owner = s.owner && s.owner.email
    ? { id: idOf(s.owner), name: s.owner.name, email: s.owner.email, phone: s.owner.phone ?? null, isActive: s.owner.isActive }
    : null;
  return {
    ...toPublicShop(s),
    logo: imageOf(s.logo),
    cover: imageOf(s.cover),
    status: s.status,
    statusReason: s.statusReason ?? null,
    reviewedAt: s.reviewedAt ?? null,
    subscription: subscriptionInfo(s.subscription?.endsAt),
    owner,
    createdAt: s.createdAt,
    updatedAt: s.updatedAt,
  };
}

/** Oturum yanıtlarında ve /auth/me'de dönen işletme özeti */
function toShopSummary(s) {
  if (!s) return null;
  return {
    id: idOf(s),
    name: s.name,
    slug: s.slug,
    category: s.category,
    district: s.district,
    logoUrl: s.logo?.url ?? null,
    status: s.status,
    statusReason: s.statusReason ?? null,
    subscription: subscriptionInfo(s.subscription?.endsAt),
  };
}

function campaignStatus(c, now = new Date()) {
  if (c.isHiddenByAdmin) return 'hidden';
  if (!c.isPublished) return 'unpublished';
  if (new Date(c.endsAt) <= now) return 'expired';
  if (new Date(c.startsAt) > now) return 'scheduled';
  return 'active';
}

function toCampaign(c) {
  return {
    id: idOf(c),
    title: c.title,
    description: c.description ?? null,
    oldPrice: c.oldPrice ?? null,
    newPrice: c.newPrice ?? null,
    discountPercent: c.discountPercent ?? null,
    unit: c.unit ?? null,
    image: imageOf(c.image),
    startsAt: c.startsAt,
    endsAt: c.endsAt,
    isPublished: c.isPublished,
    isHiddenByAdmin: c.isHiddenByAdmin ?? false,
    status: campaignStatus(c),
    viewCount: c.viewCount ?? 0,
    callCount: c.callCount ?? 0,
    whatsappCount: c.whatsappCount ?? 0,
    createdAt: c.createdAt,
    shop: {
      id: idOf(c.shop),
      name: c.shopInfo?.name,
      slug: c.shopInfo?.slug ?? null,
      logoUrl: c.shopInfo?.logoUrl ?? null,
      district: c.shopInfo?.district,
      category: c.shopInfo?.category,
    },
  };
}

function toPayment(p) {
  return {
    id: idOf(p),
    shop: p.shop?.name ? { id: idOf(p.shop), name: p.shop.name, district: p.shop.district } : { id: idOf(p.shop) },
    amount: p.amount,
    currency: p.currency,
    periodDays: p.periodDays,
    provider: p.provider,
    status: p.status,
    coveredFrom: p.coveredFrom ?? null,
    coveredTo: p.coveredTo ?? null,
    paidAt: p.paidAt ?? null,
    note: p.note ?? null,
    createdAt: p.createdAt,
  };
}

function toUser(u) {
  return {
    id: idOf(u),
    name: u.name,
    email: u.email,
    phone: u.phone ?? null,
    role: u.role,
    isActive: u.isActive,
    mustChangePassword: u.mustChangePassword ?? false,
    // Yöneticiler için onay ekranı gösterilmez
    termsAccepted: u.role === 'admin' || u.legal?.termsVersion === env.legal.version,
    lastLoginAt: u.lastLoginAt ?? null,
    createdAt: u.createdAt,
  };
}

const REPORT_LABELS = Object.fromEntries(require('../config/constants').REPORT_REASONS.map((r) => [r.key, r.label]));

/** Admin şikayet listesi */
function toReport(r) {
  const reporter = r.reporter && r.reporter.email ? { id: idOf(r.reporter), name: r.reporter.name, email: r.reporter.email } : null;
  return {
    id: idOf(r),
    targetType: r.targetType,
    campaignId: idOf(r.campaign),
    shopId: idOf(r.shop),
    campaignTitle: r.snapshot?.campaignTitle ?? null,
    shopName: r.snapshot?.shopName ?? null,
    reason: r.reason,
    reasonLabel: REPORT_LABELS[r.reason] ?? r.reason,
    note: r.note ?? null,
    reporter,
    status: r.status,
    adminNote: r.adminNote ?? null,
    resolvedAt: r.resolvedAt ?? null,
    createdAt: r.createdAt,
  };
}

module.exports = {
  idOf,
  toReport,
  subscriptionInfo,
  toPublicShop,
  toManagedShop,
  toShopSummary,
  toCampaign,
  campaignStatus,
  toPayment,
  toUser,
};

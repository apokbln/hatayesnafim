const { Router } = require('express');
const { z } = require('zod');

const User = require('../../models/User');
const Shop = require('../../models/Shop');
const Campaign = require('../../models/Campaign');
const Payment = require('../../models/Payment');
const Report = require('../../models/Report');
const ClientError = require('../../models/ClientError');
const validate = require('../../middlewares/validate');
const { authenticate, requireRole } = require('../../middlewares/auth');
const ApiError = require('../../utils/ApiError');
const { sendOk } = require('../../utils/response');
const { paginationQuery, toSkip, buildMeta } = require('../../utils/pagination');
const { objectId } = require('../../utils/validators');
const { fieldMatch, multiFieldMatch } = require('../../utils/search');
const { toManagedShop, toCampaign, toPayment, toUser, toReport } = require('../../utils/serializers');
const storage = require('../../services/storage.service');
const { generateTempPassword } = require('../../utils/password');
const authSchemas = require('../auth/auth.schemas');
const { updateShop: updateShopSchema } = require('../merchant/merchant.schemas');
const { ROLES, SHOP_STATUS, SUBSCRIPTION, DISTRICT_KEYS, CATEGORY_KEYS, PAYMENT_STATUS, REPORT_STATUS } = require('../../config/constants');

const DAY_MS = 86_400_000;
const router = Router();
router.use(authenticate, requireRole(ROLES.ADMIN));

const idParam = z.object({ id: objectId });
const reasonBody = z.object({ reason: z.string().trim().min(3, 'Sebep en az 3 karakter olmalı').max(300) });

async function getShopOr404(id) {
  const shop = await Shop.findById(id).populate('owner', 'name email phone isActive');
  if (!shop) throw ApiError.notFound('İşletme bulunamadı', 'SHOP_NOT_FOUND');
  return shop;
}

/** Abonelik uzatma: erken yenilemede kalan gün kaybolmaz (max(şimdi, mevcutBitiş) + gün) */
function extendSubscription(shop, { days, endsAt }, adminId) {
  const now = new Date();
  const current = shop.subscription?.endsAt;
  const from = current && current > now ? current : now;
  const to = endsAt ?? new Date(from.getTime() + days * DAY_MS);
  shop.subscription.endsAt = to;
  shop.subscription.lastExtendedAt = now;
  shop.subscription.lastExtendedBy = adminId;
  return { from, to };
}

// ---------- Dashboard ----------

router.get('/dashboard', async (_req, res) => {
  const now = new Date();
  const week = new Date(now.getTime() + 7 * DAY_MS);
  const monthStart = new Date(now.getFullYear(), now.getMonth(), 1);

  const [pending, activeShops, expiringSoon, expiredShops, activeCampaigns, customers, revenue, openReports, openErrors] = await Promise.all([
    Shop.countDocuments({ status: SHOP_STATUS.PENDING }),
    Shop.countDocuments({ status: SHOP_STATUS.APPROVED, ownerActive: { $ne: false }, 'subscription.endsAt': { $gt: now } }),
    Shop.countDocuments({ status: SHOP_STATUS.APPROVED, 'subscription.endsAt': { $gt: now, $lte: week } }),
    Shop.countDocuments({
      status: SHOP_STATUS.APPROVED,
      $or: [{ 'subscription.endsAt': null }, { 'subscription.endsAt': { $lte: now } }],
    }),
    Campaign.countDocuments(Campaign.publicFilter({}, now)),
    User.countDocuments({ role: ROLES.CUSTOMER }),
    Payment.aggregate([
      { $match: { status: PAYMENT_STATUS.PAID, paidAt: { $gte: monthStart } } },
      { $group: { _id: null, total: { $sum: '$amount' } } },
    ]),
    Report.countDocuments({ status: REPORT_STATUS.OPEN }),
    ClientError.countDocuments({ resolved: false }),
  ]);

  sendOk(res, {
    pendingShops: pending,
    activeShops,
    expiringSoonShops: expiringSoon,
    expiredShops,
    activeCampaigns,
    customers,
    monthRevenueTry: revenue[0]?.total ?? 0,
    openReports,
    openErrors,
  });
});

// ---------- İşletmeler ----------

const shopListQuery = z.object({
  status: z.enum(Object.values(SHOP_STATUS)).optional(),
  subscription: z.enum(['active', 'expired', 'expiring', 'none']).optional(),
  district: z.enum(DISTRICT_KEYS).optional(),
  category: z.enum(CATEGORY_KEYS).optional(),
  q: z.string().trim().max(60).optional(),
  ...paginationQuery,
});

router.get('/shops', validate({ query: shopListQuery }), async (req, res) => {
  const { status, subscription, district, category, q, page, limit } = req.validated.query;
  const now = new Date();
  const filter = {};
  if (status) filter.status = status;
  if (district) filter.district = district;
  if (category) filter.category = category;
  if (q) Object.assign(filter, fieldMatch('name', q));
  if (subscription === 'active') filter['subscription.endsAt'] = { $gt: now };
  if (subscription === 'expired') filter['subscription.endsAt'] = { $lte: now };
  if (subscription === 'none') filter['subscription.endsAt'] = null;
  if (subscription === 'expiring') filter['subscription.endsAt'] = { $gt: now, $lte: new Date(now.getTime() + 7 * DAY_MS) };

  const [items, total] = await Promise.all([
    Shop.find(filter)
      .populate('owner', 'name email phone isActive')
      .sort({ createdAt: -1 })
      .skip(toSkip({ page, limit }))
      .limit(limit)
      .lean(),
    Shop.countDocuments(filter),
  ]);
  sendOk(res, items.map(toManagedShop), { meta: buildMeta({ page, limit }, total) });
});

router.get('/shops/:id', validate({ params: idParam }), async (req, res) => {
  const shop = await getShopOr404(req.validated.params.id);
  const now = new Date();
  const [payments, totalCampaigns, activeCampaigns] = await Promise.all([
    Payment.find({ shop: shop._id }).sort({ createdAt: -1 }).limit(50).lean(),
    Campaign.countDocuments({ shop: shop._id }),
    Campaign.countDocuments({ shop: shop._id, ...Campaign.publicFilter({}, now) }),
  ]);
  sendOk(res, {
    shop: toManagedShop(shop),
    payments: payments.map(toPayment),
    stats: { totalCampaigns, activeCampaigns },
  });
});

// Admin esnaf adına hesap + işletme açar (onaylı, deneme süreli). Geçici şifre bir kez döner.
const createShopBody = z.object({
  owner: z.object({
    name: authSchemas.name,
    email: authSchemas.email,
    phone: authSchemas.mobilePhone.optional(),
  }),
  shop: authSchemas.shopFields,
  trialDays: z.coerce.number().int().min(0).max(90).default(SUBSCRIPTION.TRIAL_DAYS_ON_APPROVAL),
});

router.post('/shops', validate({ body: createShopBody }), async (req, res) => {
  const { owner, shop: shopData, trialDays } = req.validated.body;
  const temporaryPassword = generateTempPassword();

  const user = await User.create({
    ...owner,
    password: temporaryPassword,
    role: ROLES.MERCHANT,
    mustChangePassword: true,
  });

  try {
    const shop = new Shop({
      ...shopData,
      owner: user._id,
      status: SHOP_STATUS.APPROVED,
      reviewedAt: new Date(),
      reviewedBy: req.user._id,
    });
    if (trialDays > 0) extendSubscription(shop, { days: trialDays }, req.user._id);
    await shop.save();
    await shop.populate('owner', 'name email phone isActive');
    res.status(201).json({ success: true, data: { shop: toManagedShop(shop), temporaryPassword } });
  } catch (err) {
    await User.deleteOne({ _id: user._id });
    throw err;
  }
});

// Admin işletme bilgilerini düzenler (kampanyalardaki kopya bilgiler de güncellenir)
router.patch('/shops/:id', validate({ params: idParam, body: updateShopSchema }), async (req, res) => {
  const shop = await getShopOr404(req.validated.params.id);
  for (const [key, value] of Object.entries(req.validated.body)) {
    shop[key] = value === null ? undefined : value;
  }
  await shop.save();
  sendOk(res, toManagedShop(shop));
});

router.patch(
  '/shops/:id/approve',
  validate({
    params: idParam,
    body: z.object({ trialDays: z.coerce.number().int().min(0).max(90).default(SUBSCRIPTION.TRIAL_DAYS_ON_APPROVAL) }),
  }),
  async (req, res) => {
    const shop = await getShopOr404(req.validated.params.id);
    if (![SHOP_STATUS.PENDING, SHOP_STATUS.REJECTED].includes(shop.status)) {
      throw ApiError.conflict('Sadece bekleyen veya reddedilmiş işletmeler onaylanabilir', 'INVALID_STATUS');
    }
    shop.status = SHOP_STATUS.APPROVED;
    shop.statusReason = undefined;
    shop.reviewedAt = new Date();
    shop.reviewedBy = req.user._id;

    const { trialDays } = req.validated.body;
    if (trialDays > 0 && !shop.isSubscriptionActive) {
      extendSubscription(shop, { days: trialDays }, req.user._id);
    }
    await shop.save();
    sendOk(res, toManagedShop(shop));
  }
);

router.patch('/shops/:id/reject', validate({ params: idParam, body: reasonBody }), async (req, res) => {
  const shop = await getShopOr404(req.validated.params.id);
  shop.status = SHOP_STATUS.REJECTED;
  shop.statusReason = req.validated.body.reason;
  shop.reviewedAt = new Date();
  shop.reviewedBy = req.user._id;
  await shop.save();
  sendOk(res, toManagedShop(shop));
});

router.patch('/shops/:id/suspend', validate({ params: idParam, body: reasonBody }), async (req, res) => {
  const shop = await getShopOr404(req.validated.params.id);
  shop.status = SHOP_STATUS.SUSPENDED;
  shop.statusReason = req.validated.body.reason;
  shop.reviewedAt = new Date();
  shop.reviewedBy = req.user._id;
  await shop.save();
  sendOk(res, toManagedShop(shop));
});

router.patch('/shops/:id/reactivate', validate({ params: idParam }), async (req, res) => {
  const shop = await getShopOr404(req.validated.params.id);
  if (shop.status !== SHOP_STATUS.SUSPENDED) {
    throw ApiError.conflict('Sadece askıdaki işletmeler yeniden aktifleştirilebilir', 'INVALID_STATUS');
  }
  shop.status = SHOP_STATUS.APPROVED;
  shop.statusReason = undefined;
  shop.reviewedAt = new Date();
  shop.reviewedBy = req.user._id;
  await shop.save();
  sendOk(res, toManagedShop(shop));
});

const subscriptionBody = z
  .object({
    extendDays: z.coerce.number().int().min(1).max(366).optional(),
    endsAt: z.coerce.date().optional(),
    amount: z.coerce.number().min(0).max(1_000_000).optional(),
    note: z.string().trim().max(300).optional(),
  })
  .refine((d) => (d.extendDays ? 1 : 0) + (d.endsAt ? 1 : 0) === 1, {
    message: '"extendDays" veya "endsAt" alanlarından yalnızca birini gönderin',
  });

// Manuel abonelik yönetimi (MVP ödeme yöntemi)
router.patch('/shops/:id/subscription', validate({ params: idParam, body: subscriptionBody }), async (req, res) => {
  const shop = await getShopOr404(req.validated.params.id);
  const { extendDays, endsAt, amount, note } = req.validated.body;

  const { from, to } = extendSubscription(shop, { days: extendDays, endsAt }, req.user._id);
  await shop.save();

  await Payment.create({
    shop: shop._id,
    amount: amount ?? 0,
    periodDays: extendDays ?? Math.max(0, Math.round((to - from) / DAY_MS)),
    provider: 'manual',
    status: PAYMENT_STATUS.PAID,
    coveredFrom: from,
    coveredTo: to,
    paidAt: new Date(),
    createdBy: req.user._id,
    note: note ?? (endsAt ? 'Bitiş tarihi elle ayarlandı' : `${extendDays} gün uzatıldı`),
  });

  sendOk(res, toManagedShop(shop));
});

// ---------- Kampanya moderasyonu ----------

const campaignListQuery = z.object({
  shopId: objectId.optional(),
  district: z.enum(DISTRICT_KEYS).optional(),
  hidden: z.enum(['true', 'false']).optional(),
  status: z.enum(['active', 'expired']).optional(),
  q: z.string().trim().max(60).optional(),
  ...paginationQuery,
});

router.get('/campaigns', validate({ query: campaignListQuery }), async (req, res) => {
  const { shopId, district, hidden, status, q, page, limit } = req.validated.query;
  const now = new Date();
  const filter = {};
  if (shopId) filter.shop = shopId;
  if (district) filter['shopInfo.district'] = district;
  if (hidden) filter.isHiddenByAdmin = hidden === 'true';
  if (status === 'active') filter.endsAt = { $gt: now };
  if (status === 'expired') filter.endsAt = { $lte: now };
  if (q) Object.assign(filter, multiFieldMatch(['title', 'shopInfo.name'], q));

  const [items, total] = await Promise.all([
    Campaign.find(filter).sort({ createdAt: -1 }).skip(toSkip({ page, limit })).limit(limit).lean(),
    Campaign.countDocuments(filter),
  ]);
  sendOk(res, items.map(toCampaign), { meta: buildMeta({ page, limit }, total) });
});

router.patch(
  '/campaigns/:id/hide',
  validate({ params: idParam, body: z.object({ hidden: z.boolean() }) }),
  async (req, res) => {
    const campaign = await Campaign.findById(req.validated.params.id);
    if (!campaign) throw ApiError.notFound('Kampanya bulunamadı', 'CAMPAIGN_NOT_FOUND');
    campaign.isHiddenByAdmin = req.validated.body.hidden;
    await campaign.save({ validateBeforeSave: false });
    sendOk(res, toCampaign(campaign));
  }
);

router.delete('/campaigns/:id', validate({ params: idParam }), async (req, res) => {
  const campaign = await Campaign.findById(req.validated.params.id);
  if (!campaign) throw ApiError.notFound('Kampanya bulunamadı', 'CAMPAIGN_NOT_FOUND');
  const imageId = campaign.image?.publicId;
  await campaign.deleteOne();
  if (imageId && !(await Campaign.exists({ 'image.publicId': imageId }))) await storage.deleteImage(imageId);
  sendOk(res, { deleted: true });
});

// ---------- Şikayetler ----------

const reportListQuery = z.object({
  status: z.enum(Object.values(REPORT_STATUS)).optional(),
  ...paginationQuery,
});

router.get('/reports', validate({ query: reportListQuery }), async (req, res) => {
  const { status, page, limit } = req.validated.query;
  const filter = status ? { status } : {};
  const [items, total] = await Promise.all([
    Report.find(filter).sort({ createdAt: -1 }).skip(toSkip({ page, limit })).limit(limit).populate('reporter', 'name email').lean(),
    Report.countDocuments(filter),
  ]);
  sendOk(res, items.map(toReport), { meta: buildMeta({ page, limit }, total) });
});

const reportUpdateBody = z.object({
  status: z.enum([REPORT_STATUS.RESOLVED, REPORT_STATUS.DISMISSED, REPORT_STATUS.OPEN]),
  adminNote: z.string().trim().max(300).optional(),
  // "Gereği yapıldı" derken şikayet edilen kampanyayı tek adımda yayından kaldırmak için
  hideCampaign: z.boolean().optional(),
});

router.patch('/reports/:id', validate({ params: idParam, body: reportUpdateBody }), async (req, res) => {
  const { status, adminNote, hideCampaign } = req.validated.body;
  const report = await Report.findById(req.validated.params.id);
  if (!report) throw ApiError.notFound('Şikayet bulunamadı', 'REPORT_NOT_FOUND');

  if (hideCampaign && report.campaign) {
    await Campaign.updateOne({ _id: report.campaign }, { $set: { isHiddenByAdmin: true } });
  }
  report.status = status;
  if (adminNote !== undefined) report.adminNote = adminNote;
  const closed = status !== REPORT_STATUS.OPEN;
  report.resolvedAt = closed ? new Date() : undefined;
  report.resolvedBy = closed ? req.user._id : undefined;
  await report.save();

  // Aynı içerik için açık kalan diğer şikayetler de aynı kararla kapatılır
  if (closed) {
    await Report.updateMany(
      { _id: { $ne: report._id }, shop: report.shop, campaign: report.campaign ?? null, status: REPORT_STATUS.OPEN },
      { $set: { status, resolvedAt: report.resolvedAt, resolvedBy: req.user._id, adminNote: report.adminNote } }
    );
  }
  await report.populate('reporter', 'name email');
  sendOk(res, toReport(report));
});

// ---------- Uygulama hataları ----------

const errorListQuery = z.object({
  resolved: z.enum(['true', 'false']).optional(),
  ...paginationQuery,
});

router.get('/client-errors', validate({ query: errorListQuery }), async (req, res) => {
  const { resolved, page, limit } = req.validated.query;
  const filter = resolved === undefined ? {} : { resolved: resolved === 'true' };
  const [items, total] = await Promise.all([
    ClientError.find(filter).sort({ lastSeenAt: -1 }).skip(toSkip({ page, limit })).limit(limit).lean(),
    ClientError.countDocuments(filter),
  ]);
  sendOk(
    res,
    items.map((e) => ({
      id: String(e._id),
      message: e.message,
      stack: e.stack ?? null,
      context: e.context ?? null,
      fatal: !!e.fatal,
      platform: e.platform ?? null,
      appVersion: e.appVersion ?? null,
      count: e.count,
      firstSeenAt: e.firstSeenAt,
      lastSeenAt: e.lastSeenAt,
      resolved: !!e.resolved,
    })),
    { meta: buildMeta({ page, limit }, total) }
  );
});

router.patch('/client-errors/:id', validate({ params: idParam, body: z.object({ resolved: z.boolean() }) }), async (req, res) => {
  const r = await ClientError.updateOne({ _id: req.validated.params.id }, { $set: { resolved: req.validated.body.resolved } });
  if (!r.matchedCount) throw ApiError.notFound('Kayıt bulunamadı', 'NOT_FOUND');
  sendOk(res, { ok: true });
});

// Çözülmüş hata kayıtlarını temizle
router.delete('/client-errors', async (_req, res) => {
  const r = await ClientError.deleteMany({ resolved: true });
  sendOk(res, { deleted: r.deletedCount });
});

// ---------- Kullanıcılar ----------

const userListQuery = z.object({
  role: z.enum(Object.values(ROLES)).optional(),
  isActive: z.enum(['true', 'false']).optional(),
  q: z.string().trim().max(60).optional(),
  ...paginationQuery,
});

router.get('/users', validate({ query: userListQuery }), async (req, res) => {
  const { role, isActive, q, page, limit } = req.validated.query;
  const filter = {};
  if (role) filter.role = role;
  if (isActive) filter.isActive = isActive === 'true';
  if (q) Object.assign(filter, multiFieldMatch(['name', 'email', 'phone'], q));
  const [items, total] = await Promise.all([
    User.find(filter).sort({ createdAt: -1 }).skip(toSkip({ page, limit })).limit(limit).lean(),
    User.countDocuments(filter),
  ]);
  sendOk(res, items.map(toUser), { meta: buildMeta({ page, limit }, total) });
});

router.patch(
  '/users/:id/status',
  validate({ params: idParam, body: z.object({ isActive: z.boolean() }) }),
  async (req, res) => {
    if (String(req.user._id) === req.validated.params.id) {
      throw ApiError.badRequest('Kendi hesabınızı devre dışı bırakamazsınız', 'SELF_ACTION');
    }
    const user = await User.findById(req.validated.params.id).select('+tokenVersion');
    if (!user) throw ApiError.notFound('Kullanıcı bulunamadı', 'USER_NOT_FOUND');
    user.isActive = req.validated.body.isActive;
    if (!user.isActive) user.tokenVersion = (user.tokenVersion ?? 0) + 1; // tüm oturumlarını kapat
    await user.save();

    // Esnafsa işletmesi ve kampanyaları da yayından kalkar / geri gelir (save → kampanyalar senkronlanır)
    if (user.role === ROLES.MERCHANT) {
      const shop = await Shop.findOne({ owner: user._id });
      if (shop && shop.ownerActive !== user.isActive) {
        shop.ownerActive = user.isActive;
        await shop.save();
      }
    }
    sendOk(res, toUser(user));
  }
);

// Geçici şifre ata: kullanıcı ilk girişte yeni şifre belirlemek zorunda kalır, tüm oturumları kapanır
router.post('/users/:id/reset-password', validate({ params: idParam }), async (req, res) => {
  if (String(req.user._id) === req.validated.params.id) {
    throw ApiError.badRequest('Kendi şifrenizi buradan sıfırlayamazsınız', 'SELF_ACTION');
  }
  const user = await User.findById(req.validated.params.id).select('+tokenVersion');
  if (!user) throw ApiError.notFound('Kullanıcı bulunamadı', 'USER_NOT_FOUND');

  const temporaryPassword = generateTempPassword();
  user.password = temporaryPassword;
  user.mustChangePassword = true;
  user.tokenVersion = (user.tokenVersion ?? 0) + 1;
  await user.save();
  sendOk(res, { user: toUser(user), temporaryPassword });
});

// ---------- Ödemeler ----------

const paymentListQuery = z.object({
  shopId: objectId.optional(),
  ...paginationQuery,
});

router.get('/payments', validate({ query: paymentListQuery }), async (req, res) => {
  const { shopId, page, limit } = req.validated.query;
  const filter = shopId ? { shop: shopId } : {};
  const [items, total] = await Promise.all([
    Payment.find(filter).populate('shop', 'name district').sort({ createdAt: -1 }).skip(toSkip({ page, limit })).limit(limit).lean(),
    Payment.countDocuments(filter),
  ]);
  sendOk(res, items.map(toPayment), { meta: buildMeta({ page, limit }, total) });
});

module.exports = router;

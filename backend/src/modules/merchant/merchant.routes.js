const { Router } = require('express');

const Campaign = require('../../models/Campaign');
const Payment = require('../../models/Payment');
const DailyStat = require('../../models/DailyStat');
const env = require('../../config/env');
const schemas = require('./merchant.schemas');
const validate = require('../../middlewares/validate');
const { authenticate, requireRole } = require('../../middlewares/auth');
const { loadMerchantShop, requireApprovedShop } = require('../../middlewares/shop');
const { singleImage } = require('../../middlewares/upload');
const storage = require('../../services/storage.service');
const ApiError = require('../../utils/ApiError');
const { sendOk, sendCreated } = require('../../utils/response');
const { toManagedShop, toCampaign, toPayment, subscriptionInfo } = require('../../utils/serializers');
const { ROLES, SHOP_STATUS, SUBSCRIPTION, CAMPAIGN_LIMITS } = require('../../config/constants');

const DAY_MS = 86_400_000;
const router = Router();

router.use(authenticate, requireRole(ROLES.MERCHANT), loadMerchantShop);

/** Kampanyanın görseli başka bir kampanyada (kopya) kullanılmıyorsa depodan siler */
async function releaseCampaignImage(publicId) {
  if (!publicId) return;
  const stillUsed = await Campaign.exists({ 'image.publicId': publicId });
  if (!stillUsed) await storage.deleteImage(publicId);
}

/** null → undefined (Mongoose'da alanı kaldırır) */
function assignFields(doc, data) {
  for (const [key, value] of Object.entries(data)) {
    doc[key] = value === null ? undefined : value;
  }
}

async function findOwnCampaign(req) {
  const campaign = await Campaign.findOne({ _id: req.validated.params.id, shop: req.shop._id });
  if (!campaign) throw ApiError.notFound('Kampanya bulunamadı', 'CAMPAIGN_NOT_FOUND');
  return campaign;
}

async function assertActiveLimit(shopId, excludeId) {
  const filter = { shop: shopId, isPublished: true, endsAt: { $gt: new Date() } };
  if (excludeId) filter._id = { $ne: excludeId };
  const count = await Campaign.countDocuments(filter);
  if (count >= CAMPAIGN_LIMITS.MAX_ACTIVE_PER_SHOP) {
    throw ApiError.conflict(
      `Aynı anda en fazla ${CAMPAIGN_LIMITS.MAX_ACTIVE_PER_SHOP} yayında kampanyanız olabilir. Eski bir kampanyayı yayından kaldırın.`,
      'CAMPAIGN_LIMIT'
    );
  }
}

// ---------- İşletme profili ----------

router.get('/shop', (req, res) => sendOk(res, toManagedShop(req.shop)));

router.patch('/shop', validate({ body: schemas.updateShop }), async (req, res) => {
  const shop = req.shop;
  assignFields(shop, req.validated.body);
  // Reddedilen başvuru düzeltilince tekrar incelemeye girer
  if (shop.status === SHOP_STATUS.REJECTED) {
    shop.status = SHOP_STATUS.PENDING;
    shop.statusReason = undefined;
  }
  await shop.save();
  sendOk(res, toManagedShop(shop));
});

async function replaceShopImage(req, res, field) {
  const uploaded = await storage.uploadImage(req.file, field === 'logo' ? 'logos' : 'covers');
  const oldId = req.shop[field]?.publicId;
  req.shop[field] = uploaded;
  await req.shop.save();
  if (oldId) await storage.deleteImage(oldId);
  sendOk(res, toManagedShop(req.shop));
}

router.put('/shop/logo', singleImage, (req, res) => replaceShopImage(req, res, 'logo'));
router.put('/shop/cover', singleImage, (req, res) => replaceShopImage(req, res, 'cover'));

// ---------- Abonelik ----------

router.get('/subscription', (req, res) => {
  sendOk(res, {
    ...subscriptionInfo(req.shop.subscription?.endsAt),
    priceTry: env.subscriptionPriceTry,
    periodDays: SUBSCRIPTION.PERIOD_DAYS,
    support: env.support,
  });
});

router.get('/payments', async (req, res) => {
  const items = await Payment.find({ shop: req.shop._id }).sort({ createdAt: -1 }).limit(50).lean();
  sendOk(res, items.map(toPayment));
});

router.get('/stats', async (req, res) => {
  const now = new Date();
  const shopId = req.shop._id;
  const DAYS = 14;
  const since30 = DailyStat.dayKey(new Date(now.getTime() - 29 * DAY_MS));
  const sinceChart = DailyStat.dayKey(new Date(now.getTime() - (DAYS - 1) * DAY_MS));

  const [agg, active, last30, daily, top] = await Promise.all([
    Campaign.aggregate([
      { $match: { shop: shopId } },
      {
        $group: {
          _id: null,
          total: { $sum: 1 },
          totalViews: { $sum: '$viewCount' },
          totalCalls: { $sum: '$callCount' },
          totalWhatsapps: { $sum: '$whatsappCount' },
        },
      },
    ]),
    Campaign.countDocuments({ shop: shopId, isPublished: true, startsAt: { $lte: now }, endsAt: { $gt: now } }),
    DailyStat.aggregate([
      { $match: { shop: shopId, day: { $gte: since30 } } },
      {
        $group: {
          _id: null,
          campaignViews: { $sum: '$campaignViews' },
          shopViews: { $sum: '$shopViews' },
          calls: { $sum: '$calls' },
          whatsapps: { $sum: '$whatsapps' },
        },
      },
    ]),
    DailyStat.find({ shop: shopId, day: { $gte: sinceChart } }).lean(),
    Campaign.find({ shop: shopId })
      .sort({ viewCount: -1, createdAt: -1 })
      .limit(5)
      .select('title viewCount callCount whatsappCount endsAt image')
      .lean(),
  ]);

  // Son 14 gün (veri olmayan günler 0)
  const byDay = new Map(daily.map((d) => [d.day, d]));
  const days = Array.from({ length: DAYS }, (_, i) => {
    const day = DailyStat.dayKey(new Date(now.getTime() - (DAYS - 1 - i) * DAY_MS));
    const d = byDay.get(day);
    return {
      day,
      views: (d?.campaignViews ?? 0) + (d?.shopViews ?? 0),
      contacts: (d?.calls ?? 0) + (d?.whatsapps ?? 0),
    };
  });

  const l = last30[0] ?? {};
  sendOk(res, {
    totalCampaigns: agg[0]?.total ?? 0,
    activeCampaigns: active,
    totalViews: agg[0]?.totalViews ?? 0,
    totalCalls: agg[0]?.totalCalls ?? 0,
    totalWhatsapps: agg[0]?.totalWhatsapps ?? 0,
    last30: {
      campaignViews: l.campaignViews ?? 0,
      shopViews: l.shopViews ?? 0,
      calls: l.calls ?? 0,
      whatsapps: l.whatsapps ?? 0,
    },
    daily: days,
    topCampaigns: top.map((c) => ({
      id: String(c._id),
      title: c.title,
      imageUrl: c.image?.url ?? null,
      viewCount: c.viewCount ?? 0,
      callCount: c.callCount ?? 0,
      whatsappCount: c.whatsappCount ?? 0,
      isExpired: c.endsAt <= now,
    })),
  });
});

// ---------- Kampanyalar ----------

router.get('/campaigns', validate({ query: schemas.campaignListQuery }), async (req, res) => {
  const now = new Date();
  const byStatus = {
    // Admin'in gizlediği kampanyalar da burada "Admin gizledi" etiketiyle görünür
    active: { isPublished: true, startsAt: { $lte: now }, endsAt: { $gt: now } },
    scheduled: { isPublished: true, startsAt: { $gt: now } },
    expired: { endsAt: { $lte: now } },
    unpublished: { isPublished: false, endsAt: { $gt: now } },
    all: {},
  };
  const items = await Campaign.find({ shop: req.shop._id, ...byStatus[req.validated.query.status] })
    .sort({ createdAt: -1 })
    .limit(100)
    .lean();
  sendOk(res, items.map(toCampaign));
});

router.get('/campaigns/:id', validate({ params: schemas.idParam }), async (req, res) => {
  sendOk(res, toCampaign(await findOwnCampaign(req)));
});

router.post('/campaigns', requireApprovedShop, validate({ body: schemas.createCampaign }), async (req, res) => {
  const data = req.validated.body;
  if (data.isPublished !== false) await assertActiveLimit(req.shop._id);

  const campaign = new Campaign({ shop: req.shop._id, shopInfo: Campaign.buildShopInfo(req.shop) });
  assignFields(campaign, data);
  await campaign.save();
  sendCreated(res, toCampaign(campaign));
});

router.patch(
  '/campaigns/:id',
  requireApprovedShop,
  validate({ params: schemas.idParam, body: schemas.updateCampaign }),
  async (req, res) => {
    const campaign = await findOwnCampaign(req);
    const data = req.validated.body;
    const oldImageId = campaign.image?.publicId;

    if (data.isPublished === true && !campaign.isPublished) await assertActiveLimit(req.shop._id, campaign._id);

    assignFields(campaign, data);
    await campaign.save();

    if (oldImageId && oldImageId !== campaign.image?.publicId) await releaseCampaignImage(oldImageId);
    sendOk(res, toCampaign(campaign));
  }
);

router.patch(
  '/campaigns/:id/publish',
  requireApprovedShop,
  validate({ params: schemas.idParam, body: schemas.publish }),
  async (req, res) => {
    const campaign = await findOwnCampaign(req);
    const { isPublished } = req.validated.body;
    if (isPublished && !campaign.isPublished) await assertActiveLimit(req.shop._id, campaign._id);
    campaign.isPublished = isPublished;
    await campaign.save();
    sendOk(res, toCampaign(campaign));
  }
);

// "Geçen haftanın kampanyasını tekrarla"
router.post(
  '/campaigns/:id/duplicate',
  requireApprovedShop,
  validate({ params: schemas.idParam, body: schemas.duplicate }),
  async (req, res) => {
    const src = await findOwnCampaign(req);
    await assertActiveLimit(req.shop._id);

    const startsAt = req.validated.body.startsAt ?? new Date();
    const maxMs = CAMPAIGN_LIMITS.MAX_DURATION_DAYS * DAY_MS;
    const duration = Math.min(Math.max(src.endsAt - src.startsAt, DAY_MS), maxMs);
    const endsAt = req.validated.body.endsAt ?? new Date(startsAt.getTime() + duration);

    const copy = new Campaign({
      shop: req.shop._id,
      title: src.title,
      description: src.description,
      oldPrice: src.oldPrice,
      newPrice: src.newPrice,
      unit: src.unit,
      image: src.image?.url ? { url: src.image.url, publicId: src.image.publicId } : undefined,
      startsAt,
      endsAt,
      isPublished: true,
      shopInfo: Campaign.buildShopInfo(req.shop),
    });
    await copy.save();
    sendCreated(res, toCampaign(copy));
  }
);

router.delete('/campaigns/:id', validate({ params: schemas.idParam }), async (req, res) => {
  const campaign = await findOwnCampaign(req);
  const imageId = campaign.image?.publicId;
  await campaign.deleteOne();
  await releaseCampaignImage(imageId);
  sendOk(res, { deleted: true });
});

module.exports = router;

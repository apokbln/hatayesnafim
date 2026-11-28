const { Router } = require('express');
const { z } = require('zod');

const Report = require('../../models/Report');
const Campaign = require('../../models/Campaign');
const Shop = require('../../models/Shop');
const validate = require('../../middlewares/validate');
const { optionalAuth } = require('../../middlewares/auth');
const { reportLimiter } = require('../../middlewares/rateLimit');
const ApiError = require('../../utils/ApiError');
const { sendCreated } = require('../../utils/response');
const { objectId } = require('../../utils/validators');
const { clientKey } = require('../../utils/clientKey');
const { REPORT_REASON_KEYS, REPORT_STATUS } = require('../../config/constants');

const DAY_MS = 86_400_000;
const router = Router();

const createBody = z
  .object({
    campaignId: objectId.optional(),
    shopId: objectId.optional(),
    reason: z.enum(REPORT_REASON_KEYS, { message: 'Bir şikayet sebebi seçin' }),
    note: z.string().trim().max(500, 'Açıklama en fazla 500 karakter olabilir').optional(),
  })
  .refine((d) => d.campaignId || d.shopId, { message: 'Şikayet edilen kampanya veya işletme belirtilmeli' })
  .refine((d) => d.reason !== 'other' || (d.note && d.note.length >= 5), {
    message: '"Diğer" seçeneğinde kısa bir açıklama yazın',
    path: ['note'],
  });

// POST /reports — misafir veya giriş yapmış herkes şikayet edebilir
router.post('/', reportLimiter, optionalAuth, validate({ body: createBody }), async (req, res) => {
  const { campaignId, shopId, reason, note } = req.validated.body;

  let campaign = null;
  let shop;
  if (campaignId) {
    campaign = await Campaign.findById(campaignId).select('title shop').lean();
    if (!campaign) throw ApiError.notFound('Kampanya bulunamadı', 'CAMPAIGN_NOT_FOUND');
    shop = await Shop.findById(campaign.shop).select('name').lean();
  } else {
    shop = await Shop.findById(shopId).select('name').lean();
  }
  if (!shop) throw ApiError.notFound('İşletme bulunamadı', 'SHOP_NOT_FOUND');

  const key = clientKey(req);
  const target = { shop: shop._id, campaign: campaign?._id ?? null };

  // Aynı kişi aynı içeriği 24 saat içinde tekrar şikayet ederse yeni kayıt açılmaz
  const recent = await Report.exists({
    reporterKey: key,
    ...target,
    status: REPORT_STATUS.OPEN,
    createdAt: { $gt: new Date(Date.now() - DAY_MS) },
  });
  if (!recent) {
    await Report.create({
      targetType: campaign ? 'campaign' : 'shop',
      ...target,
      snapshot: { campaignTitle: campaign?.title, shopName: shop.name },
      reason,
      note,
      reporter: req.user?._id,
      reporterKey: key,
    });
  }
  sendCreated(res, { received: true });
});

module.exports = router;

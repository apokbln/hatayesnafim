const { Router } = require('express');
const { z } = require('zod');
const mongoose = require('mongoose');

const Campaign = require('../../models/Campaign');
const Shop = require('../../models/Shop');
const DailyStat = require('../../models/DailyStat');
const { optionalAuth } = require('../../middlewares/auth');
const { clientKey } = require('../../utils/clientKey');
const { firstTime } = require('../../utils/dedupe');
const validate = require('../../middlewares/validate');
const ApiError = require('../../utils/ApiError');
const { sendOk } = require('../../utils/response');
const { paginationQuery, toSkip, buildMeta } = require('../../utils/pagination');
const { objectId, csvEnum } = require('../../utils/validators');
const { fieldMatch } = require('../../utils/search');
const { toCampaign, toPublicShop } = require('../../utils/serializers');
const { DISTRICT_KEYS, CATEGORY_KEYS } = require('../../config/constants');

const router = Router();

const SORTS = {
  newest: { createdAt: -1 },
  ending_soon: { endsAt: 1 },
  discount: { discountPercent: -1, createdAt: -1 },
};

const listQuery = z.object({
  district: csvEnum(DISTRICT_KEYS, 'ilçe'),
  category: csvEnum(CATEGORY_KEYS, 'kategori'),
  q: z.string().trim().max(60).optional(),
  sort: z.enum(Object.keys(SORTS)).default('newest'),
  ...paginationQuery,
});

const idParam = z.object({ id: objectId });
const shopParam = z.object({ idOrSlug: z.string().trim().min(1).max(120) });

const VIEW_DEDUPE_MS = 6 * 60 * 60 * 1000; // aynı kişi 6 saat içinde tekrar açarsa tek görüntülenme

async function findPublicShop(idOrSlug) {
  const cond = mongoose.isValidObjectId(idOrSlug) && /^[a-f\d]{24}$/i.test(idOrSlug) ? { _id: idOrSlug } : { slug: idOrSlug };
  const shop = await Shop.findOne({ ...cond, ...Shop.publicFilter() }).lean();
  if (!shop) throw ApiError.notFound('İşletme bulunamadı veya şu an yayında değil', 'SHOP_NOT_FOUND');
  return shop;
}

// GET /campaigns — ana sayfa akışı
router.get('/campaigns', validate({ query: listQuery }), async (req, res) => {
  const { district, category, q, sort, page, limit } = req.validated.query;
  const filter = Campaign.publicFilter({ district, category, q });
  const [items, total] = await Promise.all([
    Campaign.find(filter).sort(SORTS[sort]).skip(toSkip({ page, limit })).limit(limit).lean(),
    Campaign.countDocuments(filter),
  ]);
  sendOk(res, items.map(toCampaign), { meta: buildMeta({ page, limit }, total) });
});

// GET /campaigns/:id — detay + işletme iletişim bilgileri
router.get('/campaigns/:id', optionalAuth, validate({ params: idParam }), async (req, res) => {
  const campaign = await Campaign.findOne({ _id: req.validated.params.id, ...Campaign.publicFilter() }).lean();
  if (!campaign) throw ApiError.notFound('Kampanya bulunamadı veya süresi dolmuş', 'CAMPAIGN_NOT_FOUND');

  const shop = await Shop.findById(campaign.shop).lean();
  if (firstTime(`cv:${clientKey(req)}:${campaign._id}`, VIEW_DEDUPE_MS)) {
    Campaign.updateOne({ _id: campaign._id }, { $inc: { viewCount: 1 } }).catch(() => {});
    DailyStat.bump(campaign.shop, 'campaignViews');
  }

  sendOk(res, { campaign: toCampaign(campaign), shop: toPublicShop(shop) });
});

// GET /shops — yayındaki işletmeler
router.get(
  '/shops',
  validate({ query: listQuery.omit({ sort: true }) }),
  async (req, res) => {
    const { district, category, q, page, limit } = req.validated.query;
    const filter = Shop.publicFilter();
    if (district) filter.district = { $in: district };
    if (category) filter.category = { $in: category };
    if (q) Object.assign(filter, fieldMatch('name', q));

    const [items, total] = await Promise.all([
      Shop.find(filter).sort({ name: 1 }).skip(toSkip({ page, limit })).limit(limit).lean(),
      Shop.countDocuments(filter),
    ]);
    sendOk(res, items.map(toPublicShop), { meta: buildMeta({ page, limit }, total) });
  }
);

// GET /shops/:idOrSlug
router.get('/shops/:idOrSlug', optionalAuth, validate({ params: shopParam }), async (req, res) => {
  const shop = await findPublicShop(req.validated.params.idOrSlug);
  if (firstTime(`sv:${clientKey(req)}:${shop._id}`, VIEW_DEDUPE_MS)) DailyStat.bump(shop._id, 'shopViews');
  sendOk(res, toPublicShop(shop));
});

// GET /shops/:idOrSlug/campaigns
router.get('/shops/:idOrSlug/campaigns', validate({ params: shopParam }), async (req, res) => {
  const shop = await findPublicShop(req.validated.params.idOrSlug);
  const items = await Campaign.find({ shop: shop._id, ...Campaign.publicFilter() }).sort({ createdAt: -1 }).limit(50).lean();
  sendOk(res, items.map(toCampaign));
});

module.exports = router;

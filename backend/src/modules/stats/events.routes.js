const { Router } = require('express');
const { z } = require('zod');

const Campaign = require('../../models/Campaign');
const Shop = require('../../models/Shop');
const DailyStat = require('../../models/DailyStat');
const validate = require('../../middlewares/validate');
const { optionalAuth } = require('../../middlewares/auth');
const { eventLimiter } = require('../../middlewares/rateLimit');
const { sendOk } = require('../../utils/response');
const { objectId } = require('../../utils/validators');
const { clientKey } = require('../../utils/clientKey');
const { firstTime } = require('../../utils/dedupe');

const router = Router();

const FIELDS = {
  call: { daily: 'calls', campaign: 'callCount' },
  whatsapp: { daily: 'whatsapps', campaign: 'whatsappCount' },
};

const eventBody = z.object({
  type: z.enum(Object.keys(FIELDS)),
  shopId: objectId,
  campaignId: objectId.optional(),
});

// POST /events — müşteri "Ara" veya "WhatsApp" butonuna bastığında (sadece sayaç, kişi bilgisi tutulmaz)
router.post('/', eventLimiter, optionalAuth, validate({ body: eventBody }), async (req, res) => {
  const { type, shopId, campaignId } = req.validated.body;
  const f = FIELDS[type];

  // Aynı kişi aynı işletmeyi 10 dk içinde tekrar ararsa tek sayılır
  if (firstTime(`${type}:${clientKey(req)}:${shopId}:${campaignId ?? ''}`, 10 * 60 * 1000) && (await Shop.exists({ _id: shopId }))) {
    await Promise.all([
      DailyStat.bump(shopId, f.daily),
      campaignId ? Campaign.updateOne({ _id: campaignId, shop: shopId }, { $inc: { [f.campaign]: 1 } }).catch(() => {}) : null,
    ]);
  }
  sendOk(res, { ok: true });
});

module.exports = router;

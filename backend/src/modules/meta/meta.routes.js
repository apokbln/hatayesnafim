const { Router } = require('express');
const env = require('../../config/env');
const { DISTRICTS, CATEGORIES, SUBSCRIPTION } = require('../../config/constants');
const { sendOk } = require('../../utils/response');

const router = Router();

// Uygulama açılışında bir kez çekilir; Flutter tarafı offline yedek kopya da tutar.
router.get('/', (_req, res) => {
  res.set('Cache-Control', 'public, max-age=3600');
  sendOk(res, {
    districts: DISTRICTS,
    categories: CATEGORIES,
    subscription: {
      priceTry: env.subscriptionPriceTry,
      periodDays: SUBSCRIPTION.PERIOD_DAYS,
      trialDays: SUBSCRIPTION.TRIAL_DAYS_ON_APPROVAL,
    },
    support: env.support,
    legal: {
      version: env.legal.version,
      paths: { kvkk: '/legal/kvkk', privacy: '/legal/gizlilik', terms: '/legal/kosullar', deletion: '/legal/hesap-silme' },
    },
    minAppVersion: '0.1.0',
  });
});

module.exports = router;

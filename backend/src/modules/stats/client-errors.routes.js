const crypto = require('crypto');
const { Router } = require('express');
const { z } = require('zod');
const rateLimit = require('express-rate-limit');

const ClientError = require('../../models/ClientError');
const validate = require('../../middlewares/validate');
const { sendOk } = require('../../utils/response');

const router = Router();
const MAX_DISTINCT = 2000; // veritabanı şişmesin: bu kadar farklı hatadan sonra sadece mevcutların sayacı artar

const limiter = rateLimit({ windowMs: 15 * 60 * 1000, limit: 30, standardHeaders: 'draft-7', legacyHeaders: false });

const body = z.object({
  message: z.string().trim().min(1).max(1000),
  stack: z.string().max(6000).optional(),
  context: z.string().max(300).optional(),
  fatal: z.boolean().optional(),
  platform: z.string().max(20).optional(),
  appVersion: z.string().max(30).optional(),
});

/** Aynı hatayı tanımak için: mesajın başı + yığının ilk satırları (değişken sayılar silinir) */
function fingerprintOf({ message, stack }) {
  const norm = (s) => (s || '').replace(/\d+/g, '#').slice(0, 300);
  const frames = (stack || '').split('\n').slice(0, 4).map(norm).join('|');
  return crypto.createHash('sha1').update(`${norm(message)}|${frames}`).digest('hex');
}

// POST /client-errors — uygulama yakalanmamış bir hata olduğunda gönderir
router.post('/', limiter, validate({ body }), async (req, res) => {
  const b = req.validated.body;
  const fingerprint = fingerprintOf(b);
  const now = new Date();

  const updated = await ClientError.updateOne(
    { fingerprint },
    { $inc: { count: 1 }, $set: { lastSeenAt: now, appVersion: b.appVersion, platform: b.platform, resolved: false } }
  );
  if (updated.matchedCount === 0 && (await ClientError.estimatedDocumentCount()) < MAX_DISTINCT) {
    await ClientError.create({ fingerprint, ...b, firstSeenAt: now, lastSeenAt: now }).catch(() => {}); // eşzamanlı aynı hata → unique çakışması önemsiz
  }
  sendOk(res, { ok: true });
});

module.exports = router;

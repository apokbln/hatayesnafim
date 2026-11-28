const { Router } = require('express');
const { authenticate, requireRole } = require('../../middlewares/auth');
const { loadMerchantShop, requireApprovedShop } = require('../../middlewares/shop');
const { singleImage } = require('../../middlewares/upload');
const storage = require('../../services/storage.service');
const { sendCreated } = require('../../utils/response');
const { ROLES } = require('../../config/constants');

const router = Router();

// POST /uploads/image — kampanya görseli (multipart, alan: image) → { url, publicId }
// Dönen nesne kampanya oluşturma/güncelleme isteğinde "image" alanına konur.
router.post(
  '/image',
  authenticate,
  requireRole(ROLES.MERCHANT),
  loadMerchantShop,
  requireApprovedShop,
  singleImage,
  async (req, res) => {
    sendCreated(res, await storage.uploadImage(req.file, 'campaigns'));
  }
);

module.exports = router;

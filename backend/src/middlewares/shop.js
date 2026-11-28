const Shop = require('../models/Shop');
const ApiError = require('../utils/ApiError');
const { SHOP_STATUS } = require('../config/constants');

/** Esnafın kendi işletmesini req.shop olarak yükler (authenticate + requireRole('merchant') sonrası) */
async function loadMerchantShop(req, _res, next) {
  const shop = await Shop.findOne({ owner: req.user._id });
  if (!shop) throw ApiError.notFound('Hesabınıza bağlı işletme bulunamadı', 'SHOP_NOT_FOUND');
  req.shop = shop;
  next();
}

const NOT_APPROVED_MESSAGES = {
  [SHOP_STATUS.PENDING]: 'İşletmeniz henüz onaylanmadı. Onaylandıktan sonra kampanya ekleyebilirsiniz.',
  [SHOP_STATUS.REJECTED]: 'İşletme başvurunuz reddedildi. Bilgilerinizi güncelleyip tekrar başvurabilirsiniz.',
  [SHOP_STATUS.SUSPENDED]: 'İşletmeniz askıya alındı. Detay için destek ile iletişime geçin.',
};

/** Sadece onaylı işletmelerin yapabileceği işlemler için (kampanya oluşturma vb.) */
function requireApprovedShop(req, _res, next) {
  if (req.shop.status !== SHOP_STATUS.APPROVED) {
    throw ApiError.forbidden(NOT_APPROVED_MESSAGES[req.shop.status], 'SHOP_NOT_APPROVED');
  }
  next();
}

module.exports = { loadMerchantShop, requireApprovedShop };

const Shop = require('../models/Shop');
const Campaign = require('../models/Campaign');
const DailyStat = require('../models/DailyStat');
const storage = require('./storage.service');

/**
 * Bir esnafın işletmesini, tüm kampanyalarını ve görsellerini siler.
 * Ödeme (Payment) kayıtları muhasebe geçmişi için bilerek silinmez.
 */
async function deleteShopCascade(ownerId) {
  const shop = await Shop.findOne({ owner: ownerId });
  if (!shop) return;

  const campaigns = await Campaign.find({ shop: shop._id }).select('image').lean();
  const imageIds = new Set(campaigns.map((c) => c.image?.publicId).filter(Boolean));
  if (shop.logo?.publicId) imageIds.add(shop.logo.publicId);
  if (shop.cover?.publicId) imageIds.add(shop.cover.publicId);

  await Campaign.deleteMany({ shop: shop._id });
  await DailyStat.deleteMany({ shop: shop._id });
  await Shop.deleteOne({ _id: shop._id });

  await Promise.all([...imageIds].map((id) => storage.deleteImage(id)));
}

module.exports = { deleteShopCascade };

const crypto = require('crypto');
const jwt = require('jsonwebtoken');
const env = require('../../config/env');
const User = require('../../models/User');
const Shop = require('../../models/Shop');
const ApiError = require('../../utils/ApiError');
const { toShopSummary, toUser } = require('../../utils/serializers');
const { ROLES } = require('../../config/constants');
const { deleteShopCascade } = require('../../services/shop.service');
const mail = require('../../services/mail.service');
const Report = require('../../models/Report');

/**
 * Token stratejisi (MVP):
 *  - accessToken  (15 dk): { sub, role }
 *  - refreshToken (30 gün): { sub, tv }  → tv = user.tokenVersion
 *  - Çıkış / şifre değişimi tokenVersion'ı artırır → o kullanıcının TÜM cihazlardaki refresh token'ları geçersizleşir.
 */
function issueTokens(user) {
  return {
    accessToken: jwt.sign({ sub: user.id, role: user.role }, env.jwt.accessSecret, {
      expiresIn: env.jwt.accessExpiresIn,
    }),
    refreshToken: jwt.sign({ sub: user.id, tv: user.tokenVersion ?? 0 }, env.jwt.refreshSecret, {
      expiresIn: env.jwt.refreshExpiresIn,
    }),
  };
}

async function findShopForUser(user) {
  return user.role === ROLES.MERCHANT ? Shop.findOne({ owner: user._id }) : null;
}

function buildSession(user, shop) {
  return { user: toUser(user), shop: toShopSummary(shop), ...issueTokens(user) };
}

const legalStamp = () => ({ termsVersion: env.legal.version, termsAcceptedAt: new Date() });

async function registerCustomer({ acceptTerms: _accepted, ...data }) {
  const user = await User.create({ ...data, role: ROLES.CUSTOMER, legal: legalStamp() });
  return buildSession(user, null);
}

/**
 * Esnaf kaydı: User + Shop(pending).
 * MongoDB transaction yerine "telafi edici silme" kullanılır; böylece yerel standalone
 * MongoDB'de de çalışır (transaction replica set gerektirir).
 */
async function registerMerchant({ owner, shop: shopData }) {
  const user = await User.create({ ...owner, role: ROLES.MERCHANT, legal: legalStamp() });
  try {
    const shop = await Shop.create({ ...shopData, owner: user._id });
    return buildSession(user, shop);
  } catch (err) {
    await User.deleteOne({ _id: user._id });
    throw err;
  }
}

async function login({ email, password }) {
  const user = await User.findOne({ email }).select('+password +tokenVersion');
  if (!user || !(await user.comparePassword(password))) {
    throw ApiError.unauthorized('E-posta veya şifre hatalı', 'INVALID_CREDENTIALS');
  }
  if (!user.isActive) {
    throw ApiError.forbidden('Hesabınız devre dışı bırakılmış', 'ACCOUNT_DISABLED');
  }

  await User.updateOne({ _id: user._id }, { $set: { lastLoginAt: new Date() } });
  const shop = await findShopForUser(user);
  return buildSession(user, shop);
}

async function refresh(refreshToken) {
  let payload;
  try {
    payload = jwt.verify(refreshToken, env.jwt.refreshSecret);
  } catch {
    throw ApiError.unauthorized('Oturumunuz sona erdi, lütfen tekrar giriş yapın', 'INVALID_REFRESH_TOKEN');
  }

  const user = await User.findById(payload.sub).select('+tokenVersion');
  if (!user || !user.isActive || (user.tokenVersion ?? 0) !== payload.tv) {
    throw ApiError.unauthorized('Oturumunuz sona erdi, lütfen tekrar giriş yapın', 'INVALID_REFRESH_TOKEN');
  }
  return issueTokens(user);
}

async function logout(userId) {
  await User.updateOne({ _id: userId }, { $inc: { tokenVersion: 1 } });
}

async function getMe(user) {
  const shop = await findShopForUser(user);
  return { user: toUser(user), shop: toShopSummary(shop) };
}

async function updateMe(user, { name, phone }) {
  if (name !== undefined) user.name = name;
  if (phone === null) user.phone = undefined;
  else if (phone !== undefined) user.phone = phone;
  await user.save();
  return getMe(user);
}

async function changePassword(userId, { currentPassword, newPassword }) {
  const user = await User.findById(userId).select('+password +tokenVersion');
  if (!(await user.comparePassword(currentPassword))) {
    throw ApiError.badRequest('Mevcut şifre hatalı', 'INVALID_PASSWORD');
  }
  user.password = newPassword;
  user.mustChangePassword = false;
  user.tokenVersion = (user.tokenVersion ?? 0) + 1; // diğer cihazlardan çıkış
  await user.save();
  return issueTokens(user); // mevcut cihaz oturumda kalır
}

/** Güncel Kullanım Koşulları sürümünün kabulü (yönetici açtığı hesaplar, metin güncellemeleri) */
async function acceptTerms(user) {
  user.legal = legalStamp();
  await user.save();
  return getMe(user);
}

/**
 * Hesap silme (App Store / Google Play zorunluluğu). Şifre doğrulaması ister.
 * Esnafsa işletmesi, kampanyaları ve görselleri de silinir.
 */
async function deleteAccount(userId, password) {
  const user = await User.findById(userId).select('+password');
  if (!user) throw ApiError.notFound('Hesap bulunamadı', 'USER_NOT_FOUND');
  if (user.role === ROLES.ADMIN) {
    throw ApiError.forbidden('Yönetici hesapları uygulamadan silinemez', 'ADMIN_DELETE_FORBIDDEN');
  }
  if (!(await user.comparePassword(password))) {
    throw ApiError.badRequest('Şifre hatalı', 'INVALID_PASSWORD');
  }
  if (user.role === ROLES.MERCHANT) await deleteShopCascade(user._id);
  // Kullanıcının gönderdiği şikayetler moderasyon geçmişi için kalır ama kişiyle bağı koparılır
  await Report.updateMany({ reporter: user._id }, { $unset: { reporter: 1, reporterKey: 1 } });
  await user.deleteOne();
}

// ---------- Şifremi unuttum ----------

const RESET_TTL_MS = 15 * 60 * 1000;
const RESET_RESEND_MS = 60 * 1000;
const RESET_MAX_ATTEMPTS = 5;

const resetHash = (userId, code) => crypto.createHmac('sha256', env.jwt.accessSecret).update(`${userId}:${code}`).digest('hex');

/**
 * E-postaya 6 haneli kod gönderir. Hesabın var olup olmadığı yanıttan anlaşılmaz
 * (e-posta adresi taramasına karşı): her durumda aynı başarılı yanıt döner.
 */
async function requestPasswordReset({ email }) {
  if (!mail.isConfigured() && env.isProd) {
    throw new ApiError(503, 'MAIL_NOT_CONFIGURED', 'Şifre sıfırlama şu an kullanılamıyor. Lütfen destek hattıyla iletişime geçin.');
  }
  const user = await User.findOne({ email }).select('+passwordReset');
  if (!user || !user.isActive) return;

  const now = Date.now();
  const sentAt = user.passwordReset?.sentAt?.getTime() ?? 0;
  if (now - sentAt < RESET_RESEND_MS) return; // çok sık istek: önceki kod hâlâ geçerli

  const code = crypto.randomInt(0, 1_000_000).toString().padStart(6, '0');
  user.passwordReset = { codeHash: resetHash(user.id, code), expiresAt: new Date(now + RESET_TTL_MS), attempts: 0, sentAt: new Date(now) };
  await user.save({ validateBeforeSave: false });

  try {
    await mail.sendPasswordResetCode(user, code);
  } catch (err) {
    console.error('[mail] Şifre sıfırlama e-postası gönderilemedi:', err.message);
    throw new ApiError(503, 'MAIL_FAILED', 'E-posta şu an gönderilemedi. Lütfen biraz sonra tekrar deneyin.');
  }
}

async function resetPassword({ email, code, newPassword }) {
  const invalid = () => ApiError.badRequest('Kod hatalı veya süresi dolmuş', 'INVALID_RESET_CODE');
  const user = await User.findOne({ email }).select('+password +tokenVersion +passwordReset');
  const pr = user?.passwordReset;
  if (!user || !user.isActive || !pr?.codeHash || !pr.expiresAt || pr.expiresAt.getTime() < Date.now()) throw invalid();

  if ((pr.attempts ?? 0) >= RESET_MAX_ATTEMPTS) {
    user.passwordReset = undefined;
    await user.save({ validateBeforeSave: false });
    throw ApiError.badRequest('Çok fazla hatalı deneme yapıldı. Lütfen yeni kod isteyin.', 'RESET_CODE_LOCKED');
  }

  const a = Buffer.from(resetHash(user.id, code));
  const b = Buffer.from(pr.codeHash);
  if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) {
    user.passwordReset.attempts = (pr.attempts ?? 0) + 1;
    await user.save({ validateBeforeSave: false });
    throw invalid();
  }

  user.password = newPassword;
  user.mustChangePassword = false;
  user.passwordReset = undefined;
  user.tokenVersion = (user.tokenVersion ?? 0) + 1; // tüm cihazlardaki oturumlar kapanır
  await user.save();
}

module.exports = {
  registerCustomer,
  registerMerchant,
  login,
  refresh,
  logout,
  getMe,
  updateMe,
  changePassword,
  deleteAccount,
  acceptTerms,
  requestPasswordReset,
  resetPassword,
};

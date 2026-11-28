const jwt = require('jsonwebtoken');
const env = require('../config/env');
const User = require('../models/User');
const ApiError = require('../utils/ApiError');

function extractToken(req) {
  const [scheme, token] = (req.headers.authorization || '').split(' ');
  return scheme === 'Bearer' && token ? token : null;
}

async function resolveUser(token) {
  let payload;
  try {
    payload = jwt.verify(token, env.jwt.accessSecret);
  } catch (err) {
    if (err.name === 'TokenExpiredError') {
      // Flutter interceptor bu kodu görünce /auth/refresh çağırır
      throw ApiError.unauthorized('Oturum süreniz doldu', 'TOKEN_EXPIRED');
    }
    throw ApiError.unauthorized('Geçersiz oturum', 'INVALID_TOKEN');
  }

  const user = await User.findById(payload.sub);
  if (!user) throw ApiError.unauthorized('Hesap bulunamadı', 'INVALID_TOKEN');
  if (!user.isActive) throw ApiError.forbidden('Hesabınız devre dışı bırakılmış', 'ACCOUNT_DISABLED');
  return user;
}

/** Zorunlu oturum */
async function authenticate(req, _res, next) {
  const token = extractToken(req);
  if (!token) throw ApiError.unauthorized();
  req.user = await resolveUser(token);
  next();
}

/** Opsiyonel oturum: token varsa kullanıcıyı yükler, yoksa misafir olarak devam eder */
async function optionalAuth(req, _res, next) {
  const token = extractToken(req);
  if (token) {
    try {
      req.user = await resolveUser(token);
    } catch {
      req.user = undefined;
    }
  }
  next();
}

/** Rol kontrolü — authenticate'ten sonra kullanılır */
const requireRole =
  (...roles) =>
  (req, _res, next) => {
    if (!req.user || !roles.includes(req.user.role)) {
      throw ApiError.forbidden();
    }
    next();
  };

module.exports = { authenticate, optionalAuth, requireRole };

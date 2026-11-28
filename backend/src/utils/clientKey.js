const crypto = require('crypto');
const env = require('../config/env');

/**
 * İsteği yapan kişi için kalıcı olmayan, geri döndürülemez bir anahtar.
 * Giriş yapmış kullanıcıda kullanıcı kimliği; misafirde IP adresinin gizli anahtarla özetlenmiş hâli.
 * IP adresinin kendisi hiçbir yerde saklanmaz (KVKK: veri minimizasyonu).
 */
function clientKey(req) {
  if (req.user) return `u:${req.user._id}`;
  const ip = req.ip || req.socket?.remoteAddress || 'unknown';
  return `ip:${crypto.createHmac('sha256', env.jwt.accessSecret).update(ip).digest('hex').slice(0, 32)}`;
}

module.exports = { clientKey };

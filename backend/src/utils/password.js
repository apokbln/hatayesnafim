const crypto = require('node:crypto');

// Karışabilecek karakterler (0/O, 1/l/I) çıkarıldı: telefonda okunup yazılması kolay olsun
const LETTERS = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz';
const DIGITS = '23456789';

/** Esnafa telefonda/WhatsApp'ta iletilecek geçici şifre, ör. "Kp7mWx3Rta" (10 karakter, en az 2 rakam) */
function generateTempPassword(length = 10) {
  const pick = (set) => set[crypto.randomInt(set.length)];
  const chars = [pick(DIGITS), pick(DIGITS)];
  while (chars.length < length) chars.push(pick(LETTERS + DIGITS));
  // Karıştır
  for (let i = chars.length - 1; i > 0; i--) {
    const j = crypto.randomInt(i + 1);
    [chars[i], chars[j]] = [chars[j], chars[i]];
  }
  return chars.join('');
}

module.exports = { generateTempPassword };

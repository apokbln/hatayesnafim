/**
 * Aynı kişinin aynı olayı kısa sürede tekrar tekrar saydırmasını önleyen bellek içi filtre.
 * (Sayfayı yenilemek, geri gelip tekrar açmak görüntülenmeyi şişirmesin.)
 * Sunucu yeniden başlarsa sıfırlanır; istatistik için bu kabul edilebilir.
 */
const MAX_KEYS = 100_000;
const seen = new Map(); // key → bitiş zamanı (ms)

function firstTime(key, ttlMs) {
  const now = Date.now();
  const until = seen.get(key);
  if (until && until > now) return false;
  if (seen.size >= MAX_KEYS) {
    for (const [k, v] of seen) if (v <= now) seen.delete(k);
    if (seen.size >= MAX_KEYS) seen.clear();
  }
  seen.set(key, now + ttlMs);
  return true;
}

module.exports = { firstTime };

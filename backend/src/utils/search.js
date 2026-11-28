/**
 * Türkçe dostu, kısmi kelime araması için regex üretir.
 *  - Kısmi eşleşme:        "kün"       → "Künefe"
 *  - Türkçe harf duyarsız: "kunefe"    → "Künefe",  "iskenderun" → "İskenderun",  "sut" → "Süt"
 *  - Büyük/küçük harf:     "ANTAKYA"   → "Antakya"
 * Kelimeler ayrı ayrı aranır ve hepsinin geçmesi gerekir: "ali usta" → "Usta Ali Künefe" eşleşir.
 */

// Her harf için hem Türkçe hem ASCII karşılıklarını, büyük ve küçük haliyle kapsayan karakter sınıfı
const GROUPS = [
  'cçCÇ',
  'gğGĞ',
  'iıİIî',
  'oöOÖ',
  'sşSŞ',
  'uüUÜû',
  'aâAÂ',
];

const CLASS_BY_CHAR = {};
for (const group of GROUPS) {
  for (const ch of group) CLASS_BY_CHAR[ch] = `[${group}]`;
}

const escapeChar = (ch) => (/[.*+?^${}()|[\]\\]/.test(ch) ? `\\${ch}` : ch);

function wordPattern(word) {
  return [...word].map((ch) => CLASS_BY_CHAR[ch] ?? escapeChar(ch)).join('');
}

function splitWords(q) {
  return String(q || '')
    .trim()
    .split(/\s+/)
    .filter(Boolean)
    .slice(0, 5); // aşırı uzun sorguları sınırla
}

/** Tek bir alan için: { name: { $regex, $options } } ya da kelime sayısına göre $and */
function fieldMatch(field, q) {
  const words = splitWords(q);
  if (!words.length) return {};
  const conds = words.map((w) => ({ [field]: { $regex: wordPattern(w), $options: 'i' } }));
  return conds.length === 1 ? conds[0] : { $and: conds };
}

/** Birden fazla alanda arama: her kelime alanlardan en az birinde geçmeli */
function multiFieldMatch(fields, q) {
  const words = splitWords(q);
  if (!words.length) return {};
  const conds = words.map((w) => {
    const rx = { $regex: wordPattern(w), $options: 'i' };
    return { $or: fields.map((f) => ({ [f]: rx })) };
  });
  return conds.length === 1 ? conds[0] : { $and: conds };
}

module.exports = { fieldMatch, multiFieldMatch, wordPattern };

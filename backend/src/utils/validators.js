const { z } = require('zod');

const objectId = z.string().regex(/^[a-f\d]{24}$/i, 'Geçersiz kimlik');

/** "antakya,defne" → ['antakya','defne'] (geçerli anahtarlarla sınırlı) */
const csvEnum = (keys, label) =>
  z
    .string()
    .optional()
    .transform((s) => (s ? s.split(',').map((x) => x.trim()).filter(Boolean) : undefined))
    .pipe(z.array(z.enum(keys, { message: `Geçersiz ${label}` })).optional());

const optionalText = (max) => z.string().trim().max(max).nullable().optional();

const escapeRegex = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

const nonEmpty = (d) => Object.keys(d).length > 0;
const NON_EMPTY_MSG = { message: 'Güncellenecek en az bir alan gönderin' };

module.exports = { objectId, csvEnum, optionalText, escapeRegex, nonEmpty, NON_EMPTY_MSG };

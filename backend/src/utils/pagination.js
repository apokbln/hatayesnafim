const { z } = require('zod');

const MAX_LIMIT = 50;

/** Tüm listeleme uç noktalarında kullanılacak ortak query şeması parçası */
const paginationQuery = {
  page: z.coerce.number().int().min(1).default(1),
  limit: z.coerce.number().int().min(1).max(MAX_LIMIT).default(20),
};

function toSkip({ page, limit }) {
  return (page - 1) * limit;
}

function buildMeta({ page, limit }, total) {
  return { page, limit, total, hasMore: page * limit < total };
}

module.exports = { paginationQuery, toSkip, buildMeta, MAX_LIMIT };

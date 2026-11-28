const ApiError = require('../utils/ApiError');

/**
 * Zod ile params / query / body doğrulaması.
 * Express 5'te req.query salt-okunur olduğu için temizlenmiş veriler req.validated altına yazılır:
 *   req.validated.body, req.validated.query, req.validated.params
 */
const validate = (schemas) => (req, _res, next) => {
  req.validated = req.validated || {};

  for (const key of ['params', 'query', 'body']) {
    const schema = schemas[key];
    if (!schema) continue;

    const result = schema.safeParse(req[key] ?? {});
    if (!result.success) {
      const details = result.error.issues.map((issue) => ({
        field: issue.path.join('.'),
        message: issue.message,
      }));
      throw ApiError.badRequest('Gönderilen bilgiler geçersiz', 'VALIDATION_ERROR', details);
    }
    req.validated[key] = result.data;
  }

  next();
};

module.exports = validate;

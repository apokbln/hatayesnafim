const mongoose = require('mongoose');
const ApiError = require('../utils/ApiError');
const env = require('../config/env');

const DUPLICATE_MESSAGES = {
  email: 'Bu e-posta adresiyle kayıtlı bir hesap zaten var',
  owner: 'Bu hesaba bağlı bir işletme zaten var',
  slug: 'Bu isimde bir işletme zaten var, farklı bir isim deneyin',
};

function normalizeError(err) {
  if (err instanceof ApiError) return err;

  // Mongoose şema doğrulama hataları
  if (err instanceof mongoose.Error.ValidationError) {
    const details = Object.values(err.errors).map((e) => ({ field: e.path, message: e.message }));
    return ApiError.badRequest('Gönderilen bilgiler geçersiz', 'VALIDATION_ERROR', details);
  }

  // Geçersiz ObjectId
  if (err instanceof mongoose.Error.CastError) {
    return ApiError.badRequest(`Geçersiz değer: ${err.path}`, 'INVALID_ID');
  }

  // Unique index ihlali
  if (err?.code === 11000) {
    const field = Object.keys(err.keyValue || err.keyPattern || {})[0];
    return ApiError.conflict(DUPLICATE_MESSAGES[field] || 'Bu kayıt zaten mevcut', 'DUPLICATE', { field });
  }

  // Bozuk JSON gövdesi
  if (err?.type === 'entity.parse.failed') {
    return ApiError.badRequest('İstek gövdesi geçerli bir JSON değil', 'INVALID_JSON');
  }
  if (err?.type === 'entity.too.large') {
    return new ApiError(413, 'PAYLOAD_TOO_LARGE', 'İstek gövdesi çok büyük');
  }

  // Multer (dosya yükleme)
  if (err?.name === 'MulterError') {
    const message = err.code === 'LIMIT_FILE_SIZE' ? 'Dosya boyutu en fazla 5 MB olabilir' : 'Dosya yüklenemedi';
    return ApiError.badRequest(message, 'UPLOAD_ERROR');
  }

  // Diğer HTTP hataları (ör. express.static 404)
  const status = err?.status ?? err?.statusCode;
  if (status === 404) return ApiError.notFound('Dosya bulunamadı', 'FILE_NOT_FOUND');
  if (err?.expose && status >= 400 && status < 500) return new ApiError(status, 'HTTP_ERROR', err.message);

  return null;
}

function notFoundHandler(req, _res, next) {
  next(ApiError.notFound(`Uç nokta bulunamadı: ${req.method} ${req.originalUrl}`, 'ROUTE_NOT_FOUND'));
}

// eslint-disable-next-line no-unused-vars
function errorHandler(err, req, res, _next) {
  const apiError = normalizeError(err);

  if (!apiError) {
    console.error('[error]', req.method, req.originalUrl, err);
    return res.status(500).json({
      success: false,
      error: {
        code: 'INTERNAL_ERROR',
        message: 'Beklenmeyen bir hata oluştu, lütfen tekrar deneyin',
        ...(env.isProd ? {} : { debug: err?.message }),
      },
    });
  }

  return res.status(apiError.status).json({
    success: false,
    error: {
      code: apiError.code,
      message: apiError.message,
      ...(apiError.details ? { details: apiError.details } : {}),
    },
  });
}

module.exports = { notFoundHandler, errorHandler };

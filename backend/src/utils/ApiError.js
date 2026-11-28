/**
 * Uygulama genelinde fırlatılan kontrollü hata.
 * `code` alanı makine tarafından okunur (Flutter tarafı buna göre davranır, ör. TOKEN_EXPIRED → refresh),
 * `message` kullanıcıya gösterilebilir Türkçe metindir.
 */
class ApiError extends Error {
  constructor(status, code, message, details) {
    super(message);
    this.name = 'ApiError';
    this.status = status;
    this.code = code;
    this.details = details;
  }

  static badRequest(message, code = 'BAD_REQUEST', details) {
    return new ApiError(400, code, message, details);
  }

  static unauthorized(message = 'Oturum açmanız gerekiyor', code = 'AUTH_REQUIRED') {
    return new ApiError(401, code, message);
  }

  static forbidden(message = 'Bu işlem için yetkiniz yok', code = 'FORBIDDEN') {
    return new ApiError(403, code, message);
  }

  static notFound(message = 'Kayıt bulunamadı', code = 'NOT_FOUND') {
    return new ApiError(404, code, message);
  }

  static conflict(message, code = 'CONFLICT', details) {
    return new ApiError(409, code, message, details);
  }
}

module.exports = ApiError;

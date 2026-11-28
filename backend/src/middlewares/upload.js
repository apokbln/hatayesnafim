const multer = require('multer');
const ApiError = require('../utils/ApiError');

const ALLOWED_MIME = ['image/jpeg', 'image/png', 'image/webp'];
const ALLOWED_EXT = /\.(jpe?g|png|webp)$/i;

const upload = multer({
  storage: multer.memoryStorage(),
  limits: { fileSize: 5 * 1024 * 1024, files: 1 },
  fileFilter: (_req, file, cb) => {
    if (ALLOWED_MIME.includes(file.mimetype) || ALLOWED_EXT.test(file.originalname || '')) return cb(null, true);
    return cb(ApiError.badRequest('Sadece JPG, PNG veya WEBP görsel yükleyebilirsiniz', 'UPLOAD_ERROR'));
  },
});

/** multipart/form-data, alan adı "image" */
const singleImage = [
  upload.single('image'),
  (req, _res, next) => {
    if (!req.file) throw ApiError.badRequest('Görsel dosyası gönderilmedi (alan adı: image)', 'UPLOAD_ERROR');
    next();
  },
];

module.exports = { singleImage };

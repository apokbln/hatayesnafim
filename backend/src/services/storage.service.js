/**
 * Görsel depolama.
 *  - CLOUDINARY_* değişkenleri doluysa → Cloudinary
 *  - Boşsa → yerel disk (backend/uploads), /uploads/... yolundan servis edilir (geliştirme için)
 * Yerel modda url göreli döner ("/uploads/x.jpg"); Flutter bunu API adresine göre tamamlar.
 */
const fs = require('node:fs/promises');
const path = require('node:path');
const crypto = require('node:crypto');
const env = require('../config/env');

const LOCAL_DIR = path.join(__dirname, '../../uploads');
const useCloudinary = Boolean(env.cloudinary.cloudName && env.cloudinary.apiKey && env.cloudinary.apiSecret);

let cloudinary = null;
if (useCloudinary) {
  cloudinary = require('cloudinary').v2;
  cloudinary.config({
    cloud_name: env.cloudinary.cloudName,
    api_key: env.cloudinary.apiKey,
    api_secret: env.cloudinary.apiSecret,
    secure: true,
  });
}

const EXT_BY_MIME = { 'image/jpeg': '.jpg', 'image/png': '.png', 'image/webp': '.webp' };

async function uploadImage(file, subfolder) {
  if (useCloudinary) {
    const result = await new Promise((resolve, reject) => {
      const stream = cloudinary.uploader.upload_stream(
        {
          folder: `${env.cloudinary.folder}/${subfolder}`,
          resource_type: 'image',
          transformation: [{ width: 1600, height: 1600, crop: 'limit' }],
        },
        (err, res) => (err ? reject(err) : resolve(res))
      );
      stream.end(file.buffer);
    });
    return { url: result.secure_url, publicId: result.public_id };
  }

  const ext = EXT_BY_MIME[file.mimetype] || path.extname(file.originalname || '').toLowerCase() || '.jpg';
  const name = `${subfolder}-${Date.now()}-${crypto.randomBytes(6).toString('hex')}${ext}`;
  await fs.mkdir(LOCAL_DIR, { recursive: true });
  await fs.writeFile(path.join(LOCAL_DIR, name), file.buffer);
  return { url: `/uploads/${name}`, publicId: `local:${name}` };
}

async function deleteImage(publicId) {
  if (!publicId) return;
  try {
    if (publicId.startsWith('local:')) {
      await fs.unlink(path.join(LOCAL_DIR, path.basename(publicId.slice(6))));
    } else if (useCloudinary) {
      await cloudinary.uploader.destroy(publicId);
    }
  } catch (err) {
    console.warn('[storage] Görsel silinemedi:', publicId, err.message);
  }
}

if (!useCloudinary) {
  console.log('[storage] Cloudinary ayarlı değil → görseller yerel diske kaydedilecek (backend/uploads)');
}

module.exports = { uploadImage, deleteImage, useCloudinary, LOCAL_DIR };

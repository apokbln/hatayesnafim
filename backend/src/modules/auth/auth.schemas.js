const { z } = require('zod');
const { DISTRICT_KEYS, CATEGORY_KEYS } = require('../../config/constants');

// "0532 123 45 67", "(0532) 123-45-67" gibi girişleri normalize eder
const stripPhone = (s) => s.replace(/[\s()-]/g, '');

const mobilePhone = z
  .string()
  .transform(stripPhone)
  .pipe(z.string().regex(/^(\+90|0)?5\d{9}$/, 'Geçerli bir cep telefonu girin (05XX XXX XX XX)'));

const businessPhone = z
  .string()
  .transform(stripPhone)
  .pipe(z.string().regex(/^(\+90|0)?[2-5]\d{9}$/, 'Geçerli bir telefon numarası girin'));

const email = z.string().trim().toLowerCase().email('Geçerli bir e-posta girin');
const password = z.string().min(8, 'Şifre en az 8 karakter olmalı').max(72, 'Şifre en fazla 72 karakter olabilir');
const name = z.string().trim().min(2, 'Ad soyad en az 2 karakter olmalı').max(80);

// Kullanım Koşulları kabulü (aydınlatma metni ayrıca gösterilir, onaya bağlanmaz)
const acceptTerms = z
  .boolean({ message: 'Kullanım Koşulları kabul edilmelidir' })
  .refine((v) => v === true, { message: 'Kullanım Koşulları kabul edilmelidir' });

const register = z.object({
  name,
  email,
  password,
  phone: mobilePhone.optional(),
  acceptTerms,
});

// Esnaf hesabı ve işletme alanları (esnaf kaydı + admin'in esnaf açması ortak kullanır)
const ownerFields = z.object({
  name,
  email,
  password,
  phone: mobilePhone,
});

const shopFields = z.object({
  name: z.string().trim().min(2, 'İşletme adı en az 2 karakter olmalı').max(80),
  category: z.enum(CATEGORY_KEYS, { message: 'Geçerli bir kategori seçin' }),
  district: z.enum(DISTRICT_KEYS, { message: 'Geçerli bir ilçe seçin' }),
  neighborhood: z.string().trim().max(60).optional(),
  address: z.string().trim().min(10, 'Açık adres en az 10 karakter olmalı').max(300),
  phone: businessPhone,
  whatsapp: businessPhone.optional(),
  description: z.string().trim().max(500).optional(),
});

const registerMerchant = z.object({
  owner: ownerFields,
  shop: shopFields,
  acceptTerms,
});

const login = z.object({
  email,
  password: z.string().min(1, 'Şifre zorunludur'),
});

const refresh = z.object({
  refreshToken: z.string().min(1, 'Refresh token zorunludur'),
});

const updateMe = z
  .object({
    name: name.optional(),
    phone: mobilePhone.nullable().optional(), // null → telefonu kaldır
  })
  .refine((d) => Object.keys(d).length > 0, { message: 'Güncellenecek en az bir alan gönderin' });

const changePassword = z
  .object({
    currentPassword: z.string().min(1, 'Mevcut şifre zorunludur'),
    newPassword: password,
  })
  .refine((d) => d.currentPassword !== d.newPassword, {
    message: 'Yeni şifre mevcut şifreden farklı olmalı',
    path: ['newPassword'],
  });

const deleteAccount = z.object({
  password: z.string().min(1, 'Hesabınızı silmek için şifrenizi girin'),
});

const forgotPassword = z.object({ email });

const resetPassword = z.object({
  email,
  code: z.string().trim().regex(/^\d{6}$/, 'Kod 6 haneli olmalı'),
  newPassword: password,
});

module.exports = {
  forgotPassword,
  resetPassword,
  register,
  registerMerchant,
  login,
  refresh,
  updateMe,
  changePassword,
  deleteAccount,
  ownerFields,
  shopFields,
  mobilePhone,
  businessPhone,
  name,
  email,
};

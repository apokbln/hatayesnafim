// Eski backend/src/modules/auth/auth.schemas.js'in karşılığı (işletme alanları veritabanında doğrulanır)
import { z } from 'npm:zod@3.25.76';

const stripPhone = (s: string) => s.replace(/[\s()-]/g, '');

export const mobilePhone = z
  .string()
  .transform(stripPhone)
  .pipe(z.string().regex(/^(\+90|0)?5\d{9}$/, 'Geçerli bir cep telefonu girin (05XX XXX XX XX)'));

export const email = z.string().trim().toLowerCase().email('Geçerli bir e-posta girin');
export const password = z.string().min(8, 'Şifre en az 8 karakter olmalı').max(72, 'Şifre en fazla 72 karakter olabilir');
export const name = z.string().trim().min(2, 'Ad soyad en az 2 karakter olmalı').max(80);

export const acceptTerms = z
  .boolean({ message: 'Kullanım Koşulları kabul edilmelidir' })
  .refine((v) => v === true, { message: 'Kullanım Koşulları kabul edilmelidir' });

// Boş string → alan yok sayılır
const optional = <T extends z.ZodTypeAny>(s: T) =>
  z.preprocess((v) => (typeof v === 'string' && v.trim() === '' ? undefined : v ?? undefined), s.optional());

export const registerCustomer = z.object({
  name,
  email,
  password,
  phone: optional(mobilePhone),
  acceptTerms,
});

export const registerMerchant = z.object({
  owner: z.object({ name, email, password, phone: mobilePhone }),
  shop: z.record(z.unknown(), { message: 'İşletme bilgileri eksik' }),
  acceptTerms,
});

export const adminCreateShop = z.object({
  owner: z.object({ name, email, phone: optional(mobilePhone) }),
  shop: z.record(z.unknown(), { message: 'İşletme bilgileri eksik' }),
  trialDays: z.coerce.number().int().min(0).max(90).optional(),
});

export const adminCreateAdmin = z.object({
  name,
  email,
  adminRole: z.enum(['super', 'moderator', 'accountant'], { message: 'Geçerli bir rol seçin' }),
});

export const uuid = z.string().uuid('Geçersiz kimlik');

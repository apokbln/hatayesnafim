/**
 * Hesap işlemleri (Auth yönetici API'si gerektirenler):
 *   { action: 'register_customer', name, email, password, phone?, acceptTerms }
 *   { action: 'register_merchant', owner: { name, email, password, phone }, shop: {...}, acceptTerms }
 *   { action: 'delete_account', password }            (oturum gerekli)
 *
 * Kayıt sonrası istemci signInWithPassword ile oturum açar. E-posta doğrulaması beklenmez
 * (eski API ile aynı davranış); hesap doğrudan onaylı oluşturulur.
 */
import { z } from 'npm:zod@3.25.76';
import { ApiError, clientIp, json, parse, serve } from '../_shared/http.ts';
import { admin, anonClient, isEmailTaken, removeFolder, requireCaller, rpc } from '../_shared/supabase.ts';
import * as schemas from '../_shared/schemas.ts';

const AUTH_LIMIT = { max: 20, windowSeconds: 15 * 60, message: 'Çok fazla deneme yapıldı, 15 dakika sonra tekrar deneyin' };

async function limit(req: Request, scope: string) {
  await rpc('svc_rate_limit', {
    p_key: `${scope}:${clientIp(req)}`,
    p_max: AUTH_LIMIT.max,
    p_window_seconds: AUTH_LIMIT.windowSeconds,
    p_message: AUTH_LIMIT.message,
  });
}

async function createAuthUser(params: {
  email: string;
  password: string;
  name: string;
  phone?: string;
  role: 'customer' | 'merchant';
}): Promise<string> {
  const { data, error } = await admin.auth.admin.createUser({
    email: params.email,
    password: params.password,
    email_confirm: true,
    user_metadata: { name: params.name, phone: params.phone ?? null },
    app_metadata: { role: params.role },
  });
  if (error) {
    if (isEmailTaken(error)) {
      throw new ApiError(409, 'DUPLICATE', 'Bu e-posta adresiyle kayıtlı bir hesap zaten var', [
        { field: 'email', message: 'Bu e-posta adresiyle kayıtlı bir hesap zaten var' },
      ]);
    }
    if ((error as { code?: string }).code === 'weak_password') {
      throw ApiError.badRequest('Şifre çok zayıf, daha güçlü bir şifre seçin', 'VALIDATION_ERROR', 'password');
    }
    console.error('[auth] createUser', error);
    throw new ApiError(500, 'INTERNAL_ERROR', 'Hesap oluşturulamadı, lütfen tekrar deneyin');
  }
  return data.user.id;
}

async function registerCustomer(req: Request, body: unknown) {
  await limit(req, 'register');
  const b = parse(schemas.registerCustomer, body);
  const userId = await createAuthUser({ ...b, role: 'customer' });
  try {
    await rpc('svc_finish_registration', { p_user: userId, p_shop: null });
  } catch (err) {
    await admin.auth.admin.deleteUser(userId);
    throw err;
  }
  return json({ ok: true }, 201);
}

async function registerMerchant(req: Request, body: unknown) {
  await limit(req, 'register');
  const b = parse(schemas.registerMerchant, body);
  // İşletme alanlarını hesap açmadan önce doğrula (hata alanları "shop.xxx")
  await rpc('svc_validate_shop', { p_body: b.shop }, 'shop.');

  const userId = await createAuthUser({ ...b.owner, role: 'merchant' });
  try {
    await rpc('svc_finish_registration', { p_user: userId, p_shop: b.shop }, 'shop.');
  } catch (err) {
    // Telafi edici silme: işletme oluşturulamazsa hesap da kalmasın
    await admin.auth.admin.deleteUser(userId);
    throw err;
  }
  return json({ ok: true }, 201);
}

/**
 * Hesap silme (App Store / Google Play zorunluluğu). Şifre doğrulaması ister.
 * Esnafsa işletmesi, kampanyaları ve görselleri de silinir (veritabanında cascade).
 * Ödeme kayıtları muhasebe için saklanır.
 */
async function deleteAccount(req: Request, body: unknown) {
  await limit(req, 'delete');
  const caller = await requireCaller(req);
  const { password } = parse(z.object({ password: z.string().min(1, 'Hesabınızı silmek için şifrenizi girin') }), body);

  if (caller.role === 'admin') {
    throw ApiError.forbidden('Yönetici hesapları uygulamadan silinemez', 'ADMIN_DELETE_FORBIDDEN');
  }
  const { error: pwError } = await anonClient().auth.signInWithPassword({ email: caller.user.email!, password });
  if (pwError) throw ApiError.badRequest('Şifre hatalı', 'INVALID_PASSWORD', 'password');

  const prep = await rpc<{ shopId: string | null }>('svc_prepare_account_deletion', { p_user: caller.user.id });
  if (prep.shopId) await removeFolder('images', `shops/${prep.shopId}`);

  const { error } = await admin.auth.admin.deleteUser(caller.user.id);
  if (error) {
    console.error('[auth] deleteUser', error);
    throw new ApiError(500, 'INTERNAL_ERROR', 'Hesap silinemedi, lütfen tekrar deneyin');
  }
  return json({ deleted: true });
}

serve(async (req, body) => {
  switch (body.action) {
    case 'register_customer':
      return registerCustomer(req, body);
    case 'register_merchant':
      return registerMerchant(req, body);
    case 'delete_account':
      return deleteAccount(req, body);
    default:
      throw ApiError.badRequest('Geçersiz işlem', 'INVALID_ACTION');
  }
});

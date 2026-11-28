/**
 * Yönetici işlemleri (Auth yönetici API'si gerektirenler; diğer admin işlemleri doğrudan RPC):
 *   { action: 'create_shop', owner: { name, email, phone? }, shop: {...}, trialDays? }
 *       → { shop, temporaryPassword }   Esnaf adına hesap + onaylı işletme
 *   { action: 'reset_password', userId } → { user, temporaryPassword }
 *       Geçici şifre: kullanıcı ilk girişte yeni şifre belirler, tüm oturumları kapanır
 *   { action: 'set_user_status', userId, isActive } → user
 *       Kapatılan hesap Auth'ta yasaklanır; esnafsa işletmesi ve kampanyaları yayından kalkar
 */
import { z } from 'npm:zod@3.25.76';
import { ApiError, json, parse, serve } from '../_shared/http.ts';
import { admin, generateTempPassword, isEmailTaken, requireAdmin, rpc } from '../_shared/supabase.ts';
import * as schemas from '../_shared/schemas.ts';

const BAN_FOREVER = '876000h'; // ~100 yıl

async function createShop(adminId: string, body: unknown) {
  const b = parse(schemas.adminCreateShop, body);
  await rpc('svc_validate_shop', { p_body: b.shop }, 'shop.');

  const temporaryPassword = generateTempPassword();
  const { data, error } = await admin.auth.admin.createUser({
    email: b.owner.email,
    password: temporaryPassword,
    email_confirm: true,
    user_metadata: { name: b.owner.name, phone: b.owner.phone ?? null },
    app_metadata: { role: 'merchant', must_change_password: true },
  });
  if (error) {
    if (isEmailTaken(error)) {
      throw new ApiError(409, 'DUPLICATE', 'Bu e-posta adresiyle kayıtlı bir hesap zaten var', [
        { field: 'owner.email', message: 'Bu e-posta adresiyle kayıtlı bir hesap zaten var' },
      ]);
    }
    console.error('[auth] createUser', error);
    throw new ApiError(500, 'INTERNAL_ERROR', 'Hesap oluşturulamadı');
  }

  try {
    const shop = await rpc('svc_create_approved_shop', {
      p_owner: data.user.id,
      p_shop: b.shop,
      p_admin: adminId,
      p_trial_days: b.trialDays ?? null,
    }, 'shop.');
    return json({ shop, temporaryPassword }, 201);
  } catch (err) {
    await admin.auth.admin.deleteUser(data.user.id);
    throw err;
  }
}

async function resetPassword(adminId: string, body: unknown) {
  const { userId } = parse(z.object({ userId: schemas.uuid }), body);
  if (userId === adminId) throw ApiError.badRequest('Kendi şifrenizi buradan sıfırlayamazsınız', 'SELF_ACTION');

  const temporaryPassword = generateTempPassword();
  const { error } = await admin.auth.admin.updateUserById(userId, { password: temporaryPassword });
  if (error) {
    if ((error as { status?: number }).status === 404) throw new ApiError(404, 'USER_NOT_FOUND', 'Kullanıcı bulunamadı');
    console.error('[auth] updateUser', error);
    throw new ApiError(500, 'INTERNAL_ERROR', 'Şifre sıfırlanamadı');
  }
  // Sıra önemli: şifre değişimi tetikleyicisi bayrağı indirir, ardından tekrar kaldırıyoruz
  const user = await rpc('svc_mark_temp_password', { p_user: userId });
  await rpc('svc_revoke_sessions', { p_user: userId });
  return json({ user, temporaryPassword });
}

async function setUserStatus(adminId: string, body: unknown) {
  const { userId, isActive } = parse(z.object({ userId: schemas.uuid, isActive: z.boolean() }), body);
  if (userId === adminId) throw ApiError.badRequest('Kendi hesabınızı devre dışı bırakamazsınız', 'SELF_ACTION');

  const { error } = await admin.auth.admin.updateUserById(userId, { ban_duration: isActive ? 'none' : BAN_FOREVER });
  if (error) {
    if ((error as { status?: number }).status === 404) throw new ApiError(404, 'USER_NOT_FOUND', 'Kullanıcı bulunamadı');
    console.error('[auth] ban', error);
    throw new ApiError(500, 'INTERNAL_ERROR', 'Hesap durumu değiştirilemedi');
  }
  const user = await rpc('svc_set_user_active', { p_user: userId, p_active: isActive });
  if (!isActive) await rpc('svc_revoke_sessions', { p_user: userId });
  return json(user);
}

serve(async (req, body) => {
  const caller = await requireAdmin(req);
  switch (body.action) {
    case 'create_shop':
      return createShop(caller.user.id, body);
    case 'reset_password':
      return resetPassword(caller.user.id, body);
    case 'set_user_status':
      return setUserStatus(caller.user.id, body);
    default:
      throw ApiError.badRequest('Geçersiz işlem', 'INVALID_ACTION');
  }
});

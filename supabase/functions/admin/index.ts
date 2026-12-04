/**
 * Yönetici işlemleri (Auth yönetici API'si gerektirenler; diğer admin işlemleri doğrudan RPC).
 * Hepsi süper admin yetkisi ister ve işlem kaydına (audit_log) yazılır.
 *
 *   { action: 'create_shop', owner: { name, email, phone? }, shop: {...}, trialDays? }
 *       → { shop, temporaryPassword }   Esnaf adına hesap + onaylı işletme
 *   { action: 'create_admin', name, email, adminRole: 'super'|'moderator'|'accountant' }
 *       → { user, temporaryPassword }   Yeni yönetici (ilk girişte şifresini değiştirir)
 *   { action: 'reset_password', userId } → { user, temporaryPassword }
 *       Geçici şifre: kullanıcı ilk girişte yeni şifre belirler, tüm oturumları kapanır
 *   { action: 'set_user_status', userId, isActive } → user
 *       Kapatılan hesap Auth'ta yasaklanır; esnafsa işletmesi ve kampanyaları yayından kalkar
 *   { action: 'delete_user', userId } → { deleted: true }
 *       KVKK silme talebi: hesap, işletme, kampanyalar ve görseller silinir (ödeme kayıtları saklanır)
 *   { action: 'reset_demo_data', confirm: 'ONAYLIYORUM' } → { deletedUsers, failedUsers, counts }
 *       Demo betiklerinin ürettiği tüm verileri siler (demo hesaplar ve sabit kimlikli demo kayıtları); yöneticilere dokunmaz
 */
import { z } from 'npm:zod@3.25.76';
import { ApiError, json, parse, serve } from '../_shared/http.ts';
import { admin, audit, generateTempPassword, isEmailTaken, removeFolder, requireAdmin, rpc } from '../_shared/supabase.ts';
import * as schemas from '../_shared/schemas.ts';

const BAN_FOREVER = '876000h'; // ~100 yıl

type Profile = { id: string; name: string; email: string; role: string };

async function profile(userId: string): Promise<Profile> {
  const p = await rpc<Profile | null>('svc_get_profile', { p_user: userId });
  if (!p) throw new ApiError(404, 'USER_NOT_FOUND', 'Kullanıcı bulunamadı');
  return p;
}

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
    const shop = await rpc<{ id: string; name: string }>('svc_create_approved_shop', {
      p_owner: data.user.id,
      p_shop: b.shop,
      p_admin: adminId,
      p_trial_days: b.trialDays ?? null,
    }, 'shop.');
    await audit(adminId, 'shop.create', 'shop', shop.id, shop.name, { owner: b.owner.email, trialDays: b.trialDays });
    return json({ shop, temporaryPassword }, 201);
  } catch (err) {
    await admin.auth.admin.deleteUser(data.user.id);
    throw err;
  }
}

async function createAdmin(adminId: string, body: unknown) {
  const b = parse(schemas.adminCreateAdmin, body);
  const temporaryPassword = generateTempPassword();
  const { data, error } = await admin.auth.admin.createUser({
    email: b.email,
    password: temporaryPassword,
    email_confirm: true,
    user_metadata: { name: b.name },
    app_metadata: { role: 'admin', admin_role: b.adminRole, must_change_password: true },
  });
  if (error) {
    if (isEmailTaken(error)) {
      throw new ApiError(409, 'DUPLICATE', 'Bu e-posta adresiyle kayıtlı bir hesap zaten var', [
        { field: 'email', message: 'Bu e-posta adresiyle kayıtlı bir hesap zaten var' },
      ]);
    }
    console.error('[auth] createUser', error);
    throw new ApiError(500, 'INTERNAL_ERROR', 'Hesap oluşturulamadı');
  }
  const user = await rpc('svc_mark_temp_password', { p_user: data.user.id });
  await audit(adminId, 'user.create_admin', 'user', data.user.id, b.name, { email: b.email, adminRole: b.adminRole });
  return json({ user, temporaryPassword }, 201);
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
  const user = await rpc<Profile>('svc_mark_temp_password', { p_user: userId });
  await rpc('svc_revoke_sessions', { p_user: userId });
  await audit(adminId, 'user.reset_password', 'user', userId, user?.name ?? null);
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
  const user = await rpc<Profile>('svc_set_user_active', { p_user: userId, p_active: isActive });
  if (!isActive) await rpc('svc_revoke_sessions', { p_user: userId });
  await audit(adminId, isActive ? 'user.activate' : 'user.deactivate', 'user', userId, user?.name ?? null);
  return json(user);
}

/** KVKK silme talebi: hesabı ve ilişkili verileri siler (hesap sahibinin uygulamadan yaptığı silmeyle aynı) */
async function deleteUser(adminId: string, body: unknown) {
  const { userId } = parse(z.object({ userId: schemas.uuid }), body);
  if (userId === adminId) throw ApiError.badRequest('Kendi hesabınızı silemezsiniz', 'SELF_ACTION');
  const p = await profile(userId);
  if (p.role === 'admin') throw ApiError.forbidden('Yönetici hesapları silinemez; önce devre dışı bırakın', 'ADMIN_DELETE_FORBIDDEN');

  const prep = await rpc<{ shopId: string | null }>('svc_prepare_account_deletion', { p_user: userId });
  if (prep.shopId) await removeFolder('images', `shops/${prep.shopId}`);
  const { error } = await admin.auth.admin.deleteUser(userId);
  if (error) {
    console.error('[auth] deleteUser', error);
    throw new ApiError(500, 'INTERNAL_ERROR', 'Hesap silinemedi, lütfen tekrar deneyin');
  }
  await audit(adminId, 'user.delete', 'user', userId, p.name, { email: p.email, role: p.role });
  return json({ deleted: true });
}

/** Demo verisini sıfırlar: önce hesaba bağlı olmayan demo kayıtları (RPC), sonra demo hesapları (cascade ile işletme/kampanya) */
async function resetDemoData(adminId: string, body: unknown) {
  parse(z.object({ confirm: z.literal('ONAYLIYORUM', { errorMap: () => ({ message: 'Onay için ONAYLIYORUM yazın' }) }) }), body);

  const r = await rpc<{ userIds: string[]; shopIds: string[]; counts: Record<string, number> }>('svc_reset_demo_data', {});
  for (const shopId of r.shopIds) await removeFolder('images', `shops/${shopId}`);

  const failed: string[] = [];
  const ids = r.userIds.filter((id) => id !== adminId);
  for (let i = 0; i < ids.length; i += 10) {
    await Promise.all(
      ids.slice(i, i + 10).map(async (id) => {
        const { error } = await admin.auth.admin.deleteUser(id);
        if (error && (error as { status?: number }).status !== 404) {
          console.error('[auth] deleteUser (demo)', id, error);
          failed.push(id);
        }
      }),
    );
  }
  await audit(adminId, 'system.reset_demo', 'system', null, 'Demo verisi sıfırlandı', { ...r.counts, failedUsers: failed.length });
  return json({ deletedUsers: ids.length - failed.length, failedUsers: failed.length, counts: r.counts });
}

serve(async (req, body) => {
  const caller = await requireAdmin(req, 'super');
  switch (body.action) {
    case 'create_shop':
      return createShop(caller.user.id, body);
    case 'create_admin':
      return createAdmin(caller.user.id, body);
    case 'reset_password':
      return resetPassword(caller.user.id, body);
    case 'set_user_status':
      return setUserStatus(caller.user.id, body);
    case 'delete_user':
      return deleteUser(caller.user.id, body);
    case 'reset_demo_data':
      return resetDemoData(caller.user.id, body);
    default:
      throw ApiError.badRequest('Geçersiz işlem', 'INVALID_ACTION');
  }
});

// Supabase istemcileri ve oturum doğrulama
import { createClient, type SupabaseClient, type User } from 'npm:@supabase/supabase-js@2.86.0';
import { ApiError, fromPostgrest } from './http.ts';

const URL = Deno.env.get('SUPABASE_URL')!;
const SERVICE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY')!;

const noSession = { auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false } };

/** RLS'yi aşan yönetici istemcisi — yalnızca sunucu tarafında */
export const admin: SupabaseClient = createClient(URL, SERVICE_KEY, noSession);

/** Oturum açmadan kullanılan istemci (şifre doğrulama için) */
export function anonClient(): SupabaseClient {
  return createClient(URL, ANON_KEY, noSession);
}

/** İsteği yapan kullanıcının yetkileriyle çalışan istemci (RPC'ler auth.uid() görür) */
export function userClient(req: Request): SupabaseClient {
  return createClient(URL, ANON_KEY, {
    ...noSession,
    global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } },
  });
}

export type AdminRole = 'super' | 'moderator' | 'accountant';
export type Perm = 'any' | 'moderation' | 'finance' | 'super';
export type Caller = { user: User; role: 'customer' | 'merchant' | 'admin'; adminRole: AdminRole | null; isActive: boolean };

/** Authorization başlığındaki JWT'yi doğrular, profil rolünü getirir */
export async function requireCaller(req: Request): Promise<Caller> {
  const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '');
  if (!token) throw ApiError.unauthorized();
  const { data, error } = await admin.auth.getUser(token);
  if (error || !data.user) throw ApiError.unauthorized('Oturumunuz sona erdi, lütfen tekrar giriş yapın', 'INVALID_TOKEN');
  const profile = await rpc<{ role: Caller['role']; adminRole: AdminRole | null; isActive: boolean } | null>('svc_get_profile', {
    p_user: data.user.id,
  });
  if (!profile) throw ApiError.unauthorized('Hesap bulunamadı', 'INVALID_TOKEN');
  if (!profile.isActive) throw ApiError.forbidden('Hesabınız devre dışı bırakılmış', 'ACCOUNT_DISABLED');
  return { user: data.user, role: profile.role, adminRole: profile.adminRole ?? null, isActive: profile.isActive };
}

/** Admin rolleri ve yetkileri veritabanındaki private.has_perm ile aynı */
export function hasPerm(adminRole: AdminRole | null, perm: Perm): boolean {
  const r = adminRole ?? 'super';
  if (perm === 'any') return true;
  if (perm === 'moderation') return r === 'super' || r === 'moderator';
  if (perm === 'finance') return r === 'super' || r === 'accountant';
  return r === 'super';
}

export async function requireAdmin(req: Request, perm: Perm = 'super'): Promise<Caller> {
  const caller = await requireCaller(req);
  if (caller.role !== 'admin' || !hasPerm(caller.adminRole, perm)) throw ApiError.forbidden();
  return caller;
}

/** İşlem kaydı (yönetici işlemleri) — hata işlemi durdurmaz */
export async function audit(
  actor: string,
  action: string,
  targetType: string | null,
  targetId: string | null,
  label: string | null,
  details?: Record<string, unknown>,
): Promise<void> {
  const { error } = await admin.rpc('svc_audit', {
    p_actor: actor,
    p_action: action,
    p_type: targetType,
    p_id: targetId,
    p_label: label,
    p_details: details ?? null,
  });
  if (error) console.error('[audit]', error);
}

/** service_role ile RPC; hata → ApiError */
export async function rpc<T = unknown>(fn: string, params: Record<string, unknown>, fieldPrefix = ''): Promise<T> {
  const { data, error } = await admin.rpc(fn, params);
  if (error) throw fromPostgrest(error, fieldPrefix);
  return data as T;
}

/** Karışabilecek karakterler (0/O, 1/l/I) çıkarıldı: telefonda okunup yazılması kolay olsun. Örn. "Kp7mWx3Rta" */
export function generateTempPassword(length = 10): string {
  const LETTERS = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz';
  const DIGITS = '23456789';
  const rand = (n: number) => crypto.getRandomValues(new Uint32Array(1))[0] % n;
  const pick = (set: string) => set[rand(set.length)];
  const chars = [pick(DIGITS), pick(DIGITS)];
  while (chars.length < length) chars.push(pick(LETTERS + DIGITS));
  for (let i = chars.length - 1; i > 0; i--) {
    const j = rand(i + 1);
    [chars[i], chars[j]] = [chars[j], chars[i]];
  }
  return chars.join('');
}

/** Auth "kullanıcı zaten var" hatası mı? */
export function isEmailTaken(err: { code?: string; message?: string; status?: number }): boolean {
  return err.code === 'email_exists' || err.code === 'user_already_exists' || /already (been )?registered|already exists/i.test(err.message ?? '');
}

/** Bir klasördeki tüm dosyaları siler (images/shops/<id>/...) */
export async function removeFolder(bucket: string, prefix: string): Promise<void> {
  for (let i = 0; i < 20; i++) {
    const { data, error } = await admin.storage.from(bucket).list(prefix, { limit: 1000 });
    if (error || !data?.length) return;
    const paths = data.filter((f) => f.id).map((f) => `${prefix}/${f.name}`);
    if (!paths.length) return;
    await admin.storage.from(bucket).remove(paths);
    if (data.length < 1000) return;
  }
}

-- =====================================================================================
-- Hatay Mobil Esnafım — Kullanıcı rolü eşitleme
--
-- Sorun: Supabase Auth yönetici API'si (auth.admin.createUser) kullanıcı satırını önce ekliyor,
-- app_metadata'yı (role, admin_role, must_change_password) ayrı bir UPDATE ile sonradan yazıyor.
-- profiles'ı oluşturan AFTER INSERT tetikleyicisi bu yüzden rolü göremiyor ve herkes "customer" oluyordu:
--   * Uygulamadan esnaf kaydı → esnaf müşteri ekranına düşüyor, başvuru durumunu ve onayı göremiyordu
--   * Panelden "Esnaf ekle" → aynı sorun + "ilk girişte şifreyi değiştir" kayboluyordu
--   * Panelden "Yönetici ekle" → yeni yönetici panele giremiyordu
--
-- Çözüm (iki katman):
--   1. app_metadata'daki rol sonradan değişirse profile yansıtılır (yalnızca service_role yazabilir → güvenilir)
--   2. Kayıt / esnaf oluşturma fonksiyonları rolü ayrıca kendileri yazar (Auth davranışından bağımsız)
--   3. Etkilenmiş mevcut hesaplar düzeltilir
-- =====================================================================================

-- -------------------------------------------------------------------------------------
-- 1. app_metadata güncellemesi → profiles
-- -------------------------------------------------------------------------------------
create or replace function private.on_auth_user_app_meta_updated() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_role text := new.raw_app_meta_data ->> 'role';
  v_admin text;
begin
  -- Yalnızca "role" anahtarı gerçekten değiştiyse (girişte sağlayıcı listesinin güncellenmesi vb. rolü ezmesin)
  if v_role is distinct from (old.raw_app_meta_data ->> 'role') and v_role in ('customer', 'merchant', 'admin') then
    if v_role = 'admin' then
      v_admin := coalesce(nullif(new.raw_app_meta_data ->> 'admin_role', ''), 'super');
      if v_admin not in ('super', 'moderator', 'accountant') then v_admin := 'super'; end if;
    end if;
    update public.profiles
    set role = v_role::public.user_role, admin_role = v_admin
    where id = new.id and (role::text is distinct from v_role or admin_role is distinct from v_admin);
  end if;

  if coalesce((new.raw_app_meta_data ->> 'must_change_password')::boolean, false)
     and not coalesce((old.raw_app_meta_data ->> 'must_change_password')::boolean, false) then
    update public.profiles set must_change_password = true where id = new.id and not must_change_password;
  end if;
  return new;
end $$;

drop trigger if exists on_auth_user_app_meta_updated on auth.users;
create trigger on_auth_user_app_meta_updated after update of raw_app_meta_data on auth.users
  for each row when (old.raw_app_meta_data is distinct from new.raw_app_meta_data)
  execute function private.on_auth_user_app_meta_updated();

-- -------------------------------------------------------------------------------------
-- 2. Kayıt fonksiyonları rolü kendileri yazar
-- -------------------------------------------------------------------------------------

-- Uygulamadan kayıt: esnafsa rol "merchant", işletme onay bekliyor olarak oluşturulur
create or replace function public.svc_finish_registration(p_user uuid, p_shop jsonb default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  o jsonb;
begin
  update public.profiles set terms_version = (private.cfg()).legal_version, terms_accepted_at = now() where id = p_user;
  if p_shop is not null then
    o := private.shop_input(p_shop, false);
    update public.profiles set role = 'merchant' where id = p_user and role = 'customer';
    insert into public.shops (owner_id, name, category, district, neighborhood, address, phone, whatsapp, description)
    values (p_user, o ->> 'name', o ->> 'category', o ->> 'district', o ->> 'neighborhood', o ->> 'address',
            o ->> 'phone', o ->> 'whatsapp', o ->> 'description');
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- Panelden "Esnaf ekle": rol "merchant" + geçici şifre bayrağı (20261202000000_crud_fixes.sql'deki sürüm + rol)
create or replace function public.svc_create_approved_shop(p_owner uuid, p_shop jsonb, p_admin uuid, p_trial_days int default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  o jsonb := private.shop_input(p_shop, false);
  s public.shops;
  v_trial int := coalesce(p_trial_days, (private.cfg()).trial_days);
  r record;
begin
  if v_trial not between 0 and 90 then perform private.verr('trialDays', 'Deneme süresi 0-90 gün olmalı'); end if;
  update public.profiles set role = 'merchant', must_change_password = true where id = p_owner and role = 'customer';
  insert into public.shops (owner_id, name, category, district, neighborhood, address, phone, whatsapp, description,
                            status, reviewed_at, reviewed_by)
  values (p_owner, o ->> 'name', o ->> 'category', o ->> 'district', o ->> 'neighborhood', o ->> 'address',
          o ->> 'phone', o ->> 'whatsapp', o ->> 'description', 'approved', now(), p_admin)
  returning * into s;
  if v_trial > 0 then
    select * into r from private.extend_subscription(s.id, v_trial, null, p_admin);
    -- admin_approve_shop ile aynı: deneme süresi de abonelik geçmişine yazılır
    insert into public.payments (shop_id, shop_name, amount, period_days, provider, status, covered_from, covered_to, paid_at, created_by, note)
    values (s.id, s.name, 0, v_trial, 'manual', 'paid', r.covered_from, r.covered_to, now(), p_admin, 'Ücretsiz deneme süresi');
  end if;
  select * into s from public.shops where id = s.id;
  return private.j_managed_shop(s);
end $$;

revoke execute on function public.svc_finish_registration(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.svc_finish_registration(uuid, jsonb) to service_role;
revoke execute on function public.svc_create_approved_shop(uuid, jsonb, uuid, int) from public, anon, authenticated;
grant execute on function public.svc_create_approved_shop(uuid, jsonb, uuid, int) to service_role;

-- -------------------------------------------------------------------------------------
-- 3. Etkilenmiş mevcut hesaplar
-- -------------------------------------------------------------------------------------

-- app_metadata'da rolü olup profilde farklı kalanlar (yönetici yetkisi buradan düşürülmez)
update public.profiles p
set role = (u.raw_app_meta_data ->> 'role')::public.user_role,
    admin_role = case when u.raw_app_meta_data ->> 'role' = 'admin'
                      then coalesce(nullif(u.raw_app_meta_data ->> 'admin_role', ''), 'super') end
from auth.users u
where u.id = p.id
  and u.raw_app_meta_data ->> 'role' in ('customer', 'merchant', 'admin')
  and p.role::text <> u.raw_app_meta_data ->> 'role'
  and p.role <> 'admin';

-- İşletmesi olup hâlâ müşteri görünen hesaplar (ör. rolsüz oluşturulmuş)
update public.profiles p set role = 'merchant'
where p.role = 'customer' and exists (select 1 from public.shops s where s.owner_id = p.id);

-- Panelden geçici şifreyle açılıp bayrağı kaybolan hesaplar (henüz hiç giriş yapmamışlarsa)
update public.profiles p set must_change_password = true
from auth.users u
where u.id = p.id and not p.must_change_password and u.last_sign_in_at is null
  and coalesce((u.raw_app_meta_data ->> 'must_change_password')::boolean, false);

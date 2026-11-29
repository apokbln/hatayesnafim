-- =====================================================================================
-- Hatay Mobil Esnafım — CRUD düzeltmeleri
--
--   1. Yönetim panelinden "Esnaf ekle": deneme süresi abonelik geçmişine yazılmıyordu
--      (admin_approve_shop yazıyor; gelir/yenileme raporu ve esnafın ödeme geçmişi eksik kalıyordu)
--   2. Abonelik bitişi elle geri çekilince ödeme kaydında kapsam başlangıcı bitişten sonra kalıyordu
--   3. Vitrin listesi: süresi dolan öne çıkarma bilgisi null dönüyordu → panel "Bitti" rozeti gösteremiyor,
--      tür/sıra kayboluyordu
--   4. İşletmenin ilçe / kategorisi değişince esnafın cihaz kaydı eski ilçe/kategoride kalıyordu
--      (hedefli bildirimler yanlış kitleye gidiyordu; cihaz uygulamayı yeniden açana kadar)
-- =====================================================================================

-- -------------------------------------------------------------------------------------
-- 1. Admin "Esnaf ekle": deneme süresi ödeme geçmişine (0 TL) yazılır
-- -------------------------------------------------------------------------------------
create or replace function public.svc_create_approved_shop(p_owner uuid, p_shop jsonb, p_admin uuid, p_trial_days int default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  o jsonb := private.shop_input(p_shop, false);
  s public.shops;
  v_trial int := coalesce(p_trial_days, (private.cfg()).trial_days);
  r record;
begin
  if v_trial not between 0 and 90 then perform private.verr('trialDays', 'Deneme süresi 0-90 gün olmalı'); end if;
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

-- -------------------------------------------------------------------------------------
-- 2. Abonelik bitişi elle (geriye) ayarlanınca kapsam aralığı ters dönmesin
-- -------------------------------------------------------------------------------------
create or replace function private.extend_subscription(p_shop uuid, p_days int, p_ends_at timestamptz, p_admin uuid,
  out covered_from timestamptz, out covered_to timestamptz)
language plpgsql security definer set search_path = '' as $$
declare
  v_current timestamptz;
begin
  select subscription_ends_at into v_current from public.shops where id = p_shop for update;
  covered_from := greatest(now(), coalesce(v_current, now()));
  covered_to := coalesce(p_ends_at, covered_from + make_interval(days => coalesce(p_days, 0)));
  -- Süre kısaltıldıysa (bitiş mevcut bitişten önce) kayıt [bitiş, bitiş] olur; süre 0 gün yazılır
  covered_from := least(covered_from, covered_to);
  update public.shops set
    subscription_ends_at = covered_to, subscription_extended_at = now(), subscription_extended_by = p_admin
  where id = p_shop;
end $$;

-- -------------------------------------------------------------------------------------
-- 3. Vitrin yönetimi: süresi dolmuş kayıtlar da tür / bitiş / sıra bilgisiyle döner
-- -------------------------------------------------------------------------------------
create or replace function public.admin_list_featured() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_perm('super');
  return coalesce((
    select jsonb_agg(private.j_campaign(c, s) || jsonb_build_object(
             'isPublic', private.campaign_is_public(c, s),
             -- j_featured süresi dolanlarda null döner; panel "Bitti" rozeti için ham bilgiyi kullanır
             'featured', jsonb_build_object('kind', c.featured_kind, 'until', c.featured_until, 'rank', c.featured_rank))
           order by (c.featured_kind = 'sponsored') desc, c.featured_rank, c.created_at desc)
    from public.campaigns c join public.shops s on s.id = c.shop_id
    where c.featured_kind is not null
  ), '[]'::jsonb);
end $$;

-- -------------------------------------------------------------------------------------
-- 4. İşletmenin ilçe / kategorisi değişince esnafın cihaz kayıtları da güncellenir
-- -------------------------------------------------------------------------------------
create function private.shops_sync_device_targets() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.device_tokens set district = new.district, category = new.category
  where user_id = new.owner_id and audience = 'merchant'
    and (district is distinct from new.district or category is distinct from new.category);
  return null;
end $$;

create trigger shops_sync_device_targets after update of district, category on public.shops
  for each row when (old.district is distinct from new.district or old.category is distinct from new.category)
  execute function private.shops_sync_device_targets();

-- -------------------------------------------------------------------------------------
-- Yetkiler (create or replace mevcut yetkileri korur; yine de açıkça belirtilir)
-- -------------------------------------------------------------------------------------
revoke execute on function public.svc_create_approved_shop(uuid, jsonb, uuid, int) from public, anon, authenticated;
grant execute on function public.svc_create_approved_shop(uuid, jsonb, uuid, int) to service_role;
revoke execute on function public.admin_list_featured() from public, anon;
grant execute on function public.admin_list_featured() to authenticated;

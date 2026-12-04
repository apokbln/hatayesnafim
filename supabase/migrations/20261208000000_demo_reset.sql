-- =====================================================================================
-- Demo verisini sıfırlama (yönetim paneli → Ayarlar → Demo verisi)
--
-- Silinenler (yalnızca demo betiklerinin ürettiği kayıtlar; gerçek kullanıcı verisine dokunulmaz):
--   * Demo hesaplar: *@hatayesnafim.test (seed_demo.sql) ve demo-*@hatayesnafim.com (seed.mjs --demo)
--     → profilleri, işletmeleri, kampanyaları, istatistikleri, gösterimleri cascade ile silinir.
--     Hesapların kendisi Edge Function (admin → reset_demo_data) tarafından Auth API ile silinir.
--   * seed_demo.sql'in sabit kimlikli kayıtları: şikayet, ödeme, banner, duyuru, bildirim geçmişi,
--     KVKK başvurusu ve sentetik cihazların takip / fırsat alarmı kayıtları.
-- Yönetici hesapları hiçbir koşulda silinmez.
-- Görseller: kayıtlar silinince storage_assets tetikleyicileri görselleri "orphaned" yapar, günlük temizlik siler.
-- =====================================================================================

create function private.demo_did(k text) returns uuid
language sql immutable set search_path = '' as $$ select md5('hatayesnafim-demo:' || k)::uuid $$;

create function private.demo_dev(i int) returns text
language sql immutable set search_path = '' as $$
  select 'd:' || left(encode(extensions.digest('hatayesnafim-demo-device-' || lpad(i::text, 2, '0'), 'sha256'), 'hex'), 32)
$$;

-- Demo hesapları (yöneticiler hariç)
create function private.demo_user_ids() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select u.id from auth.users u
  left join public.profiles p on p.id = u.id
  where (lower(u.email) like '%@hatayesnafim.test' or lower(u.email) like 'demo-%@hatayesnafim.com')
    and coalesce(p.role::text, '') <> 'admin'
    and coalesce(u.raw_app_meta_data ->> 'role', '') <> 'admin'
$$;

-- seed_demo.sql'in sabit kimlikli (hesaba bağlı olmayan) kayıtları
create function private.demo_fixed_ids(p_prefix text, p_max int) returns setof uuid
language sql immutable set search_path = '' as $$
  select private.demo_did(p_prefix || ':' || i) from generate_series(1, p_max) i
$$;

create function private.demo_counts() returns jsonb
language sql stable security definer set search_path = '' as $$
  with u as (select private.demo_user_ids() id),
       s as (select id from public.shops where owner_id in (select id from u))
  select jsonb_build_object(
    'users',         (select count(*) from u),
    'customers',     (select count(*) from public.profiles where id in (select id from u) and role = 'customer'),
    'merchants',     (select count(*) from public.profiles where id in (select id from u) and role = 'merchant'),
    'shops',         (select count(*) from s),
    'campaigns',     (select count(*) from public.campaigns where shop_id in (select id from s)),
    'reports',       (select count(*) from public.reports where id in (select private.demo_fixed_ids('report', 500))
                                                          or shop_id in (select id from s)
                                                          or campaign_id in (select id from public.campaigns where shop_id in (select id from s))),
    'payments',      (select count(*) from public.payments where id in (select private.demo_fixed_ids('payment', 2000))),
    'banners',       (select count(*) from public.banners where id in (select private.demo_fixed_ids('banner', 50))),
    'announcements', (select count(*) from public.announcements where id in (select private.demo_fixed_ids('announcement', 50))),
    'notifications', (select count(*) from public.push_notifications where id in (select private.demo_fixed_ids('push', 50))),
    'privacyRequests', (select count(*) from public.privacy_requests where id in (select private.demo_fixed_ids('privacy', 50))),
    'follows',       (select count(*) from public.shop_follows where client_key in (select private.demo_dev(i) from generate_series(1, 99) i)),
    'alerts',        (select count(*) from public.deal_alerts where client_key in (select private.demo_dev(i) from generate_series(1, 99) i))
  )
$$;

-- Panel: silinecek kayıtların özeti (süper admin)
create function public.admin_demo_data_summary() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_perm('super');
  return private.demo_counts();
end $$;

-- Edge Function (service_role): hesaba bağlı olmayan demo kayıtlarını siler, silinecek hesapları ve işletmeleri döndürür
create function public.svc_reset_demo_data() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_counts jsonb := private.demo_counts();
  v_users uuid[];
  v_shops uuid[];
begin
  select coalesce(array_agg(id), '{}') into v_users from private.demo_user_ids() id;
  select coalesce(array_agg(id), '{}') into v_shops from public.shops where owner_id = any (v_users);

  delete from public.reports            where id in (select private.demo_fixed_ids('report', 500));
  delete from public.payments           where id in (select private.demo_fixed_ids('payment', 2000));
  delete from public.banners            where id in (select private.demo_fixed_ids('banner', 50));
  delete from public.announcements      where id in (select private.demo_fixed_ids('announcement', 50));
  delete from public.push_notifications where id in (select private.demo_fixed_ids('push', 50));
  delete from public.privacy_requests   where id in (select private.demo_fixed_ids('privacy', 50));
  delete from public.deal_alerts        where client_key in (select private.demo_dev(i) from generate_series(1, 99) i);
  delete from public.shop_follows       where client_key in (select private.demo_dev(i) from generate_series(1, 99) i);
  -- Demo işletmelere ait ödeme ve şikayet kayıtları (seed.mjs veya panelden eklenmiş olabilir)
  delete from public.payments           where shop_id = any (v_shops);
  delete from public.reports            where shop_id = any (v_shops)
                                           or campaign_id in (select id from public.campaigns where shop_id = any (v_shops));
  -- Demo hesapların takip / alarm kayıtları ve cihaz bağları
  delete from public.shop_follows       where client_key in (select 'u:' || id from unnest(v_users) id);
  delete from public.deal_alerts        where client_key in (select 'u:' || id from unnest(v_users) id);
  update public.device_tokens set user_id = null, client_key = null, audience = 'customer', district = null
   where user_id = any (v_users);

  return jsonb_build_object('userIds', to_jsonb(v_users), 'shopIds', to_jsonb(v_shops), 'counts', v_counts);
end $$;

revoke execute on function private.demo_user_ids(), private.demo_counts() from public, anon, authenticated;
revoke execute on function public.admin_demo_data_summary(), public.svc_reset_demo_data() from public, anon, authenticated;
grant execute on function public.admin_demo_data_summary() to authenticated;
grant execute on function public.svc_reset_demo_data() to service_role;

-- ============================================================================
-- Hatay Esnafım: yeni işletme duyurusu + özetin tüm müşterilere açılması
--   * Bir işletmenin ilk kampanyası yayına girince tüm müşterilere bir kez duyurulur
--     (istenirse bekleme: private.settings new_shop_delay_min, dakika; şu an 0).
--   * Günde en fazla 2 işletme (new_shop_daily_cap); 22:00-09:00 arasında gitmez. Takip / alarm bildirimleri aynen sürer.
--   * Panel → özellik anahtarları → "Yeni işletme duyurusu" ile açılır / kapatılır. KAPALI kurulur.
-- ============================================================================
begin;

alter table public.push_notifications drop constraint push_notifications_audience_check;
alter table public.push_notifications add constraint push_notifications_audience_check
  check (audience in ('customers', 'merchants', 'all', 'merchants_active', 'merchants_expiring', 'merchants_expired', 'digest', 'new_shop'));

insert into public.feature_flags (key, label, description, enabled, audience) values
  ('new_shop_announcement', 'Yeni işletme duyurusu', 'Yeni işletmenin ilk kampanyası tüm müşterilere bir kez duyurulur', false, 'customers')
on conflict (key) do nothing;
update public.feature_flags set description = 'Tüm müşterilere saat 18:00''de (en fazla 2 günde bir) yeni kampanyaların özeti gönderilir' where key = 'campaign_digest';
insert into private.settings (key, value) values ('new_shop_delay_min', '0'), ('new_shop_daily_cap', '2') on conflict (key) do nothing;

-- Her işletme bir kez duyurulur (kampanya silinip yeniden eklense de)
create table private.shop_announcements (
  shop_id uuid primary key references public.shops (id) on delete cascade,
  campaign_id uuid,
  announced_at timestamptz -- null: bu özellikten önce kampanyası olan işletme, duyurulmaz
);
alter table private.shop_announcements enable row level security;
revoke all on private.shop_announcements from public, anon, authenticated;
insert into private.shop_announcements (shop_id) select distinct shop_id from public.campaigns on conflict do nothing;

-- Şu an gönderilmekte olan duyurunun kampanyası
create function private.announcing_campaign() returns table (shop_id uuid, district text, category text, is_flash boolean, discount int)
language sql stable security definer set search_path = '' as $$
  select s.id, s.district, s.category, c.is_flash, c.discount_percent::int
  from public.push_notifications n
  join public.campaigns c on n.route = '/campaign/' || c.id
  join public.shops s on s.id = c.shop_id
  where n.audience = 'new_shop' and n.status = 'sending'
  order by n.scheduled_at desc limit 1
$$;

create or replace function private.push_tokens(p_audience text, p_district text, p_category text) returns text[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(t.token), '{}')
  from public.device_tokens t
  left join public.shops s on t.audience = 'merchant' and s.owner_id = t.user_id
  where case p_audience
      when 'all' then true
      when 'customers' then t.audience = 'customer'
      when 'merchants' then t.audience = 'merchant'
      when 'merchants_active' then t.audience = 'merchant' and s.subscription_ends_at > now()
      when 'merchants_expiring' then t.audience = 'merchant' and s.subscription_ends_at > now() and s.subscription_ends_at <= now() + interval '7 days'
      when 'merchants_expired' then t.audience = 'merchant' and s.status = 'approved' and (s.subscription_ends_at is null or s.subscription_ends_at <= now())
      -- Kampanya özeti: tüm müşteriler ("her yer, her kategori" alarmı olanlar hariç; her kampanyayı zaten tek tek alıyorlar)
      when 'digest' then t.audience = 'customer'
        and not exists (select 1 from public.deal_alerts a where a.client_key = t.client_key and a.is_active and a.kind = 'category'
                          and a.district is null and a.category is null and coalesce(a.min_discount, 0) = 0)
      -- Yeni işletme duyurusu: tüm müşteriler (bu kampanyanın bildirimini takip / alarmla zaten alanlar hariç)
      when 'new_shop' then t.audience = 'customer'
        and not exists (select 1 from private.announcing_campaign() n join public.deal_alerts a on a.client_key = t.client_key and a.is_active
                        where (a.kind = 'follows' and exists (select 1 from public.shop_follows f where f.client_key = a.client_key and f.shop_id = n.shop_id))
                           or (a.kind = 'flash' and n.is_flash and (a.district is null or a.district = n.district) and (a.category is null or a.category = n.category))
                           or (a.kind = 'category' and (a.district is null or a.district = n.district) and (a.category is null or a.category = n.category)
                               and coalesce(n.discount, 0) >= coalesce(a.min_discount, 0)))
      else false
    end
    -- Kampanya / duyuru bildirimini kapatan müşteriye hiçbir toplu bildirim gitmez
    and (t.audience <> 'customer' or t.marketing)
    and (nullif(p_district, '') is null or t.district = p_district)
    and (nullif(p_category, '') is null or t.category = p_category)
$$;

-- p_since'ten beri yayına giren kampanyalardan bildirim metnini hazırlar (kampanya yoksa satır dönmez)
create or replace function private.digest_content(p_since timestamptz) returns table (title text, body text, route text, campaign_count int)
language sql volatile set search_path = '' as $$
  with fresh as (
    select k.id, k.title, k.discount_percent as discount, s.id as shop_id, s.name as shop
    from public.campaigns k join public.shops s on s.id = k.shop_id
    where private.campaign_is_public(k, s) and coalesce(k.stock_left, 1) > 0 and k.ends_at > now() + interval '1 hour'
      and not exists (select 1 from private.shop_announcements n where n.campaign_id = k.id) -- herkese zaten duyuruldu
      and greatest(k.starts_at, k.created_at, coalesce(k.notified_at, k.created_at)) > p_since
  ),
  -- İşletme adları rastgele sırayla (hep aynı esnaf öne çıkmasın)
  shops as (select array_agg(private.clip(x.shop, 60) order by random()) as names, count(*)::int as n from (select distinct shop_id, shop from fresh) x),
  total as (select count(*)::int as n from fresh)
  select private.clip(f.shop || ' yeni kampanya paylaştı', 65),
         private.clip(f.title || case when coalesce(f.discount, 0) > 0 then ' · %' || f.discount || ' indirim' else '' end, 240),
         '/campaign/' || f.id, 1
  from fresh f, total t where t.n = 1
  union all
  select 'Hatay''da ' || t.n || ' yeni fırsat var 👀',
         s.names[1] || case when s.n = 1 then '' when s.n = 2 then ' ve ' || s.names[2]
           else ', ' || s.names[2] || ' ve ' || (s.n - 2) || ' işletme daha' end || '. Kaçırmadan göz at.',
         '/', t.n
  from shops s, total t where t.n > 1
$$;

create function private.run_new_shop_announcement() returns text
language plpgsql security definer set search_path = '' as $$
declare
  c record; v_delay int; v_cap int;
begin
  if not coalesce((select enabled from public.feature_flags where key = 'new_shop_announcement'), false) then return 'kapalı'; end if;
  if private.is_quiet_hour() then return 'gece'; end if;
  v_delay := greatest(coalesce((select value::int from private.settings where key = 'new_shop_delay_min'), 0), 0);
  v_cap := greatest(coalesce((select value::int from private.settings where key = 'new_shop_daily_cap'), 2), 1);
  if (select count(*) from private.shop_announcements where announced_at >= private.today_start()) >= v_cap then return 'günlük sınır'; end if;
  -- Aynı anda tek duyuru (alıcılar gönderim anında hesaplanır)
  if exists (select 1 from public.push_notifications where audience = 'new_shop' and status in ('scheduled', 'sending')) then return 'sürüyor'; end if;

  select k.id, k.title, k.discount_percent as discount, s.id as shop_id, s.name as shop into c
  from public.campaigns k join public.shops s on s.id = k.shop_id
  where private.campaign_is_public(k, s) and coalesce(k.stock_left, 1) > 0 and k.ends_at > now() + interval '1 hour'
    and k.notified_at between now() - interval '3 days' and now() - make_interval(mins => v_delay)
    and not exists (select 1 from private.shop_announcements a where a.shop_id = s.id)
  order by k.notified_at limit 1;
  if c.id is null then return 'yeni işletme yok'; end if;

  insert into private.shop_announcements (shop_id, campaign_id, announced_at) values (c.shop_id, c.id, now());
  insert into public.push_notifications (channel, title, body, audience, route, status, scheduled_at)
  values ('push', 'Aramıza yeni katıldı: ' || private.clip(c.shop, 38) || ' 🎉',
          private.clip(c.title || case when coalesce(c.discount, 0) > 0 then ' · %' || c.discount || ' indirim' else '' end, 240),
          'new_shop', '/campaign/' || c.id, 'scheduled', now());
  return 'hazırlandı';
end $$;
revoke all on function private.announcing_campaign(), private.run_new_shop_announcement() from public;

do $$ begin
  perform cron.schedule('new-shop-announcement', '* * * * *', 'select private.run_new_shop_announcement()');
exception when others then raise notice 'pg_cron görevi eklenemedi: %', sqlerrm; end $$;
commit;

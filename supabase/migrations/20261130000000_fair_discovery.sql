-- =====================================================================================
-- Hatay Mobil Esnafım — Adil gösterim + keşif özellikleri
--
--   1. Adil gösterim algoritması (Fair Exposure): ana sayfa ve esnaf listesi artık sabit sırada değil.
--      Puan = adil gösterim hakkı %40 + ilçe/konum alakası %25 + güncellik %15 + kategori ilgisi %10
--             + kampanya kalitesi %5 + oturum bazlı rastgelelik %5 (+ yeni işletme keşif desteği)
--      * Son 7 günde az gösterilen işletme otomatik öne çıkar (ilçe bazında ayrı ayrı hesaplanır)
--      * Önce her işletmenin en iyi kampanyası gelir → çok kampanya giren işletme diğerlerinin hakkını tüketmez
--      * Aynı oturumda sıra sabittir (p_seed), oturum değişince adil şekilde döner
--   2. Gösterim ölçümü: kartlar ekranda görüldükçe işletme bazında sayılır (cihaz/gün başına bir kez)
--   3. Esnafa Görünürlük Merkezi (merchant_visibility)
--   4. Anlık fırsat (flash deal): saatlik, isteğe bağlı stoklu kampanya + günlük sınır
--   5. Harita: işletme konumu (lat/lng) + harita pinleri
--   6. İşletme takibi + fırsat alarmları: yeni kampanya yalnızca ilgilenen cihazlara bildirilir
--      (cihaz başına günlük üst sınır, işletme başına günlük üst sınır → spam yok)
--   7. Vitrin: aynı anda en fazla 5 sponsorlu kampanya, vitrin sırası oturum bazında döner
--
-- Kurallar önceki migration'larla aynı: tablolar RLS açık + politikasız, erişim SECURITY DEFINER RPC'lerle.
-- =====================================================================================

-- -------------------------------------------------------------------------------------
-- 1. Şema
-- -------------------------------------------------------------------------------------

alter table public.app_config
  add column flash_max_hours smallint not null default 6 check (flash_max_hours between 1 and 24),
  add column flash_daily_limit smallint not null default 2 check (flash_daily_limit between 0 and 20),
  add column alert_daily_cap smallint not null default 4 check (alert_daily_cap between 1 and 20),
  add column shop_alert_daily_cap smallint not null default 2 check (shop_alert_daily_cap between 0 and 20),
  add column sponsored_slots smallint not null default 5 check (sponsored_slots between 0 and 20);

-- İşletme konumu (harita). Hatay ve çevresi dışındaki koordinatlar kabul edilmez.
alter table public.shops
  add column lat double precision check (lat between 35.0 and 38.0),
  add column lng double precision check (lng between 34.5 and 37.5),
  add constraint shops_latlng_pair_chk check ((lat is null) = (lng is null));

-- Anlık fırsat + stok + bildirim durumu
alter table public.campaigns
  add column is_flash boolean not null default false,
  add column stock_total int check (stock_total between 1 and 100000),
  add column stock_left int check (stock_left >= 0),
  add column notified_at timestamptz,
  add constraint campaigns_stock_chk check (stock_left is null or (stock_total is not null and stock_left <= stock_total));

-- Mevcut kampanyalar için geriye dönük bildirim gönderilmez
update public.campaigns set notified_at = now() where notified_at is null;
create index campaigns_notify_idx on public.campaigns (starts_at) where notified_at is null;
create index campaigns_flash_idx on public.campaigns (shop_id, created_at desc) where is_flash;

-- Ana sayfa / liste gösterimleri (esnaf görünürlük raporu)
alter table public.daily_stats add column feed_impressions int not null default 0;

-- İşletme bazında gösterim (adil gösterim puanının girdisi). scope: ilçe anahtarı veya '*' (Tüm Hatay)
create table public.shop_exposure (
  shop_id uuid not null references public.shops (id) on delete cascade,
  scope text not null,
  day date not null,
  impressions int not null default 0,
  primary key (scope, day, shop_id)
);
create index shop_exposure_shop_idx on public.shop_exposure (shop_id, day);

-- Aynı cihazın aynı işletmeyi aynı gün tekrar tekrar saymasını önler (günlük temizlenir)
create table private.impression_seen (
  day date not null,
  client text not null,
  shop_id uuid not null,
  primary key (day, client, shop_id)
);

-- Cihazın kalıcı anahtarı (takip / alarm eşleştirmesi; kişisel veri değil, kurulum kimliğinin özeti)
alter table public.device_tokens add column client_key text;
create index device_tokens_client_idx on public.device_tokens (client_key) where client_key is not null;

-- İşletme takibi (cihaz bazında; üyelik gerekmez)
create table public.shop_follows (
  client_key text not null,
  shop_id uuid not null references public.shops (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (client_key, shop_id)
);
create index shop_follows_shop_idx on public.shop_follows (shop_id);

-- Fırsat alarmları
--   follows  → takip ettiğim işletmeler yeni kampanya paylaşınca
--   flash    → (ilçe/kategori) anlık fırsatlar
--   category → (ilçe/kategori/en az indirim) yeni kampanyalar
create table public.deal_alerts (
  id uuid primary key default gen_random_uuid(),
  client_key text not null,
  kind text not null check (kind in ('follows', 'flash', 'category')),
  district text references public.districts (key) on delete cascade,
  category text references public.categories (key) on delete cascade,
  min_discount smallint check (min_discount between 0 and 90),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index deal_alerts_client_idx on public.deal_alerts (client_key);
create index deal_alerts_match_idx on public.deal_alerts (kind, district, category) where is_active;
create trigger deal_alerts_touch before update on public.deal_alerts for each row execute function private.touch_updated_at();

-- Kampanya bildirimi gönderim kaydı (işletme başına günlük sınır için)
create table public.alert_log (
  campaign_id uuid primary key references public.campaigns (id) on delete cascade,
  shop_id uuid not null references public.shops (id) on delete cascade,
  target_count int not null default 0,
  success_count int not null default 0,
  sent_at timestamptz not null default now()
);
create index alert_log_shop_idx on public.alert_log (shop_id, sent_at desc);

-- Cihaz başına günlük bildirim kotası
create table private.alert_quota (
  day date not null,
  token text not null,
  count int not null default 0,
  primary key (day, token)
);

alter table public.shop_exposure enable row level security;
alter table public.shop_follows enable row level security;
alter table public.deal_alerts enable row level security;
alter table public.alert_log enable row level security;
revoke all on public.shop_exposure, public.shop_follows, public.deal_alerts, public.alert_log from anon, authenticated;
revoke all on private.impression_seen, private.alert_quota from anon, authenticated;

-- -------------------------------------------------------------------------------------
-- 2. Yardımcılar
-- -------------------------------------------------------------------------------------

-- Türkiye saatine göre bugün
create function private.today() returns date
language sql stable as $$ select (now() at time zone 'Europe/Istanbul')::date $$;

-- Türkiye saatine göre bugünün başlangıcı
create function private.today_start() returns timestamptz
language sql stable as $$ select (private.today())::timestamp at time zone 'Europe/Istanbul' $$;

-- Tohumlu, tekrarlanabilir rastgele sayı [0, 1): aynı oturumda aynı sıra, farklı oturumda farklı sıra
create function private.seeded(p_seed text, p_id uuid) returns double precision
language sql immutable parallel safe as $$
  select (('x' || substr(md5(coalesce(p_seed, '') || p_id::text), 1, 8))::bit(32)::bigint::double precision + 2147483648.0) / 4294967296.0
$$;

-- İki koordinat arası mesafe (km, haversine)
create function private.km(lat1 double precision, lng1 double precision, lat2 double precision, lng2 double precision)
returns double precision
language sql immutable parallel safe as $$
  select case when lat1 is null or lng1 is null or lat2 is null or lng2 is null then null else
    12742 * asin(least(1, sqrt(
      power(sin(radians(lat2 - lat1) / 2), 2) + cos(radians(lat1)) * cos(radians(lat2)) * power(sin(radians(lng2 - lng1) / 2), 2)
    ))) end
$$;

-- Cihaz anahtarı: oturum açık olsa da olmasa da aynı cihaz için aynıdır (takip / alarm)
create function private.device_key(p_client text) returns text
language plpgsql stable security definer set search_path = '' as $$
begin
  if char_length(btrim(coalesce(p_client, ''))) < 8 then perform private.verr(null, 'Cihaz kimliği gerekli'); end if;
  return 'd:' || left(encode(extensions.digest(btrim(p_client), 'sha256'), 'hex'), 32);
end $$;

-- Stok alanı (yok / null → stok takibi yok)
create function private.jstock(p jsonb, k text) returns int
language plpgsql immutable as $$
begin
  if not (p ? k) or jsonb_typeof(p -> k) = 'null' then return null; end if;
  return private.jint(p, k, 1, 100000, 'Stok adedi 1 ile 100.000 arasında olmalı');
end $$;

-- Koordinat alanı
create function private.jcoord(p jsonb, k text, p_min double precision, p_max double precision) returns double precision
language plpgsql immutable as $$
declare
  v double precision;
begin
  if not (p ? k) or jsonb_typeof(p -> k) = 'null' then return null; end if;
  if jsonb_typeof(p -> k) <> 'number' then perform private.verr('location', 'Geçersiz konum'); end if;
  v := (p ->> k)::double precision;
  if v < p_min or v > p_max then perform private.verr('location', 'Konum Hatay sınırları dışında görünüyor'); end if;
  return v;
end $$;

-- Günlük anlık fırsat sınırı
create function private.assert_flash_limit(p_shop uuid) returns void
language plpgsql stable security definer set search_path = '' as $$
declare
  v_max int := (private.cfg()).flash_daily_limit;
begin
  if v_max = 0 then perform private.err(403, 'FLASH_DISABLED', 'Anlık fırsat şu an kullanılamıyor'); end if;
  if (select count(*) from public.campaigns where shop_id = p_shop and is_flash and created_at >= private.today_start()) >= v_max then
    perform private.err(409, 'FLASH_LIMIT', 'Günde en fazla ' || v_max || ' anlık fırsat oluşturabilirsiniz. Yarın tekrar deneyebilirsiniz.');
  end if;
end $$;

-- -------------------------------------------------------------------------------------
-- 3. JSON şekilleri
-- -------------------------------------------------------------------------------------

create or replace function private.j_public_shop(s public.shops) returns jsonb
language sql stable as $$
  select jsonb_build_object(
    'id', s.id, 'name', s.name, 'slug', s.slug, 'description', s.description,
    'category', s.category, 'district', s.district, 'neighborhood', s.neighborhood,
    'address', s.address, 'phone', s.phone, 'whatsapp', s.whatsapp,
    'logoUrl', s.logo_url, 'coverUrl', s.cover_url, 'isVerified', s.is_verified,
    'lat', s.lat, 'lng', s.lng
  )
$$;

create or replace function private.j_campaign(c public.campaigns, s public.shops) returns jsonb
language sql stable as $$
  select jsonb_build_object(
    'id', c.id, 'title', c.title, 'description', c.description,
    'oldPrice', c.old_price, 'newPrice', c.new_price, 'discountPercent', c.discount_percent, 'unit', c.unit,
    'image', private.j_image(c.image_url, c.image_path),
    'startsAt', c.starts_at, 'endsAt', c.ends_at,
    'isPublished', c.is_published, 'isHiddenByAdmin', c.is_hidden_by_admin,
    'status', private.campaign_status(c),
    'moderationStatus', c.moderation_status, 'moderationNote', c.moderation_note,
    'featured', private.j_featured(c),
    'isFlash', c.is_flash, 'stockTotal', c.stock_total, 'stockLeft', c.stock_left,
    'soldOut', coalesce(c.stock_left = 0, false),
    'viewCount', c.view_count, 'callCount', c.call_count, 'whatsappCount', c.whatsapp_count,
    'createdAt', c.created_at,
    'shop', jsonb_build_object('id', s.id, 'name', s.name, 'slug', s.slug, 'logoUrl', s.logo_url, 'district', s.district,
                               'category', s.category, 'isVerified', s.is_verified, 'lat', s.lat, 'lng', s.lng)
  )
$$;

-- -------------------------------------------------------------------------------------
-- 4. Meta: yeni ayarlar + özellik anahtarları
-- -------------------------------------------------------------------------------------

create or replace function public.get_meta() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'districts', (select jsonb_agg(jsonb_build_object('key', key, 'label', label, 'active', is_active) order by sort, label) from public.districts),
    'categories', (select jsonb_agg(jsonb_build_object('key', key, 'label', label, 'icon', icon, 'active', is_active) order by sort, label) from public.categories),
    'reportReasons', (select jsonb_agg(jsonb_build_object('key', key, 'label', label, 'active', is_active) order by sort, label) from public.report_reasons),
    'subscription', jsonb_build_object('priceTry', c.subscription_price_try, 'periodDays', c.subscription_period_days, 'trialDays', c.trial_days),
    'support', jsonb_build_object('phone', c.support_phone, 'whatsapp', c.support_whatsapp, 'email', c.support_email),
    'legal', jsonb_build_object(
      'version', c.legal_version, 'baseUrl', c.legal_base_url,
      'docs', coalesce((select jsonb_agg(jsonb_build_object('key', d.key, 'title', d.title, 'inApp', coalesce(d.body, '') <> '') order by d.sort, d.key)
                        from public.legal_docs d), '[]'::jsonb)
    ),
    'minAppVersion', c.min_app_version,
    'storeUrls', jsonb_build_object('android', c.store_url_android, 'ios', c.store_url_ios),
    'maintenance', jsonb_build_object('enabled', c.maintenance_mode, 'message', c.maintenance_message),
    'campaignApproval', c.require_campaign_approval,
    'maxCampaignDays', c.max_campaign_days,
    'flash', jsonb_build_object('maxHours', c.flash_max_hours, 'dailyLimit', c.flash_daily_limit),
    'alerts', jsonb_build_object('dailyCap', c.alert_daily_cap),
    'flags', coalesce((select jsonb_object_agg(f.key, jsonb_build_object('enabled', f.enabled, 'audience', f.audience)) from public.feature_flags f), '{}'::jsonb)
  )
  from public.app_config c where c.id
$$;

-- -------------------------------------------------------------------------------------
-- 5. Adil sıralamalı kampanya akışı
-- -------------------------------------------------------------------------------------

drop function public.list_campaigns(text[], text[], text, text, int, int);
create function public.list_campaigns(
  p_district text[] default null,
  p_category text[] default null,
  p_q text default null,
  p_sort text default 'smart',
  p_page int default 1,
  p_limit int default 20,
  p_seed text default null,
  p_lat double precision default null,
  p_lng double precision default null,
  p_interests text[] default null,
  p_flash boolean default false
) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_page int := private.clamp_page(p_page);
  v_limit int := private.clamp_limit(p_limit);
  v_sort text := coalesce(nullif(p_sort, ''), 'smart');
  v_words text[] := private.search_words(left(p_q, 60));
  v_district text[] := private.clean_keys(p_district);
  v_category text[] := private.clean_keys(p_category);
  v_interests text[] := private.clean_keys(p_interests[1:5]);
  v_seed text := coalesce(nullif(left(btrim(coalesce(p_seed, '')), 64), ''), to_char(now() at time zone 'Europe/Istanbul', 'YYYYMMDDHH24'));
  v_today date := private.today();
  v_scope text;
  v_lat double precision := case when p_lat between 35.0 and 38.0 and p_lng between 34.5 and 37.5 then p_lat end;
  v_lng double precision := case when p_lat between 35.0 and 38.0 and p_lng between 34.5 and 37.5 then p_lng end;
  v_total bigint;
  v_items jsonb;
begin
  if v_sort not in ('smart', 'newest', 'ending_soon', 'discount', 'nearest') then perform private.verr('sort', 'Geçersiz sıralama'); end if;
  if v_sort = 'nearest' and v_lat is null then v_sort := 'smart'; end if;
  -- Adil gösterim ilçe bazında ayrı hesaplanır (tek ilçe seçiliyse o ilçe, değilse Tüm Hatay)
  v_scope := case when cardinality(v_district) = 1 then v_district[1] else '*' end;

  with base as (
    select c.id as cid, s.id as sid, c.created_at, c.starts_at, c.ends_at, c.discount_percent, c.is_flash,
           c.image_url is not null as has_image, c.new_price is not null as has_price,
           s.category, s.reviewed_at,
           private.km(v_lat, v_lng, s.lat, s.lng) as km
    from public.campaigns c
    join public.shops s on s.id = c.shop_id
    where c.is_published and not c.is_hidden_by_admin and c.moderation_status = 'approved'
      and c.starts_at <= now() and c.ends_at > now()
      and coalesce(c.stock_left, 1) > 0
      and s.status = 'approved' and s.owner_active and s.subscription_ends_at > now()
      and (v_district is null or s.district = any (v_district))
      and (v_category is null or s.category = any (v_category))
      and (not coalesce(p_flash, false) or c.is_flash)
      and private.matches_all(v_words, array[c.search_text, s.search_name])
  ),
  -- Son 7 günün gösterimi (bugün hariç: gün içinde sıra kaymasın, sayfalama tutarlı kalsın)
  exposure as (
    select e.shop_id, sum(e.impressions)::double precision as imp
    from public.shop_exposure e
    where e.scope = v_scope and e.day >= v_today - 7 and e.day < v_today
      and e.shop_id in (select distinct b.sid from base b)
    group by e.shop_id
  ),
  avg_exposure as (
    select greatest(avg(coalesce(x.imp, 0)), 1) as a
    from (select distinct b.sid from base b) d left join exposure x on x.shop_id = d.sid
  ),
  scored as (
    select b.*,
      -- adil gösterim hakkı: az gösterilen → 1'e yakın, çok gösterilen → 0'a yakın
        0.40 * (1.0 / (1.0 + coalesce(x.imp, 0) / a.a))
      -- ilçe / konum alakası
      + 0.25 * case when b.km is not null then 1.0 / (1.0 + b.km / 3.0) when v_district is not null then 1.0 else 0.6 end
      -- güncellik (72 saatte sönümlenir)
      + 0.15 * greatest(0, 1 - extract(epoch from now() - greatest(b.created_at, b.starts_at)) / 259200.0)
      -- kullanıcının ilgilendiği kategoriler (cihazdaki gezinme geçmişinden)
      + 0.10 * case when v_interests is not null and b.category = any (v_interests) then 1 else 0 end
      -- kampanya kalitesi: görsel, fiyat, gerçek indirim oranı
      + 0.05 * ((case when b.has_image then 0.4 else 0 end) + (case when b.has_price then 0.3 else 0 end)
                + 0.3 * least(coalesce(b.discount_percent, 0), 50) / 50.0)
      -- oturum bazlı rastgelelik
      + 0.05 * private.seeded(v_seed, b.cid)
      -- yeni işletmeye ilk 7 gün keşfedilme desteği
      + case when b.reviewed_at > now() - interval '7 days' then 0.08 else 0 end
      -- ilk 24 saatteki yüksek indirimli kampanyaya küçük destek
      + case when b.created_at > now() - interval '24 hours' and coalesce(b.discount_percent, 0) >= 20 then 0.04 else 0 end
      as score
    from base b
    left join exposure x on x.shop_id = b.sid
    cross join avg_exposure a
  ),
  ranked as (
    -- İşletmenin kampanyaları kendi içinde sıralanır: önce her işletmenin en iyi kampanyası gösterilir
    select sc.*, row_number() over (partition by sc.sid order by sc.score desc, sc.cid) as shop_rank
    from scored sc
  ),
  pg as (
    select r.cid, r.sid, row_number() over (order by
      case when v_sort = 'smart' then r.shop_rank end asc,
      case when v_sort = 'smart' then r.score end desc,
      case when v_sort = 'nearest' then r.km end asc nulls last,
      case when v_sort = 'ending_soon' then r.ends_at end asc,
      case when v_sort = 'discount' then r.discount_percent end desc nulls last,
      r.created_at desc, r.cid) as rn
    from ranked r
    order by rn
    limit v_limit offset (v_page - 1) * v_limit
  )
  select
    (select count(*) from base),
    coalesce((
      select jsonb_agg(private.j_campaign(c, s) order by pg.rn)
      from pg join public.campaigns c on c.id = pg.cid join public.shops s on s.id = pg.sid
    ), '[]'::jsonb)
  into v_total, v_items;

  return jsonb_build_object('data', v_items, 'meta', private.page_meta(v_page, v_limit, v_total));
end $$;

-- Kaydedilen kampanyalar (cihazda tutulan kimlikler → güncel bilgiler)
create function public.list_campaigns_by_ids(p_ids uuid[]) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(private.j_campaign(c, s) order by c.ends_at), '[]'::jsonb)
  from public.campaigns c join public.shops s on s.id = c.shop_id
  where c.id = any (coalesce(p_ids[1:100], '{}')) and private.campaign_is_public(c, s)
$$;

-- -------------------------------------------------------------------------------------
-- 6. Gösterim ölçümü
-- -------------------------------------------------------------------------------------

-- Kartlar ekranda görüldükçe istemci toplu gönderir (en fazla 40 işletme / istek).
-- Aynı cihaz aynı işletmeyi aynı gün aynı ilçe görünümünde bir kez sayar.
create function public.track_impressions(p_shop_ids uuid[], p_scope text default null, p_client text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_key text := private.client_key(p_client);
  v_today date := private.today();
  v_scope text := coalesce(nullif(btrim(coalesce(p_scope, '')), ''), '*');
  v_count int;
begin
  if v_key is null or coalesce(cardinality(p_shop_ids), 0) = 0 then return jsonb_build_object('ok', true, 'counted', 0); end if;
  if v_scope <> '*' and not exists (select 1 from public.districts where key = v_scope) then v_scope := '*'; end if;
  perform private.rate_limit('im:' || v_key, 120, interval '15 minutes', 'Çok fazla istek gönderildi');

  with ids as (
    select distinct x as shop_id from unnest(p_shop_ids[1:40]) x where x is not null
  ),
  fresh as (
    insert into private.impression_seen (day, client, shop_id)
    select v_today, v_key || '|' || v_scope, i.shop_id
    from ids i join public.shops s on s.id = i.shop_id
    on conflict do nothing
    returning shop_id
  ),
  exposure as (
    insert into public.shop_exposure as e (shop_id, scope, day, impressions)
    select f.shop_id, v_scope, v_today, 1 from fresh f
    on conflict (scope, day, shop_id) do update set impressions = e.impressions + 1
    returning e.shop_id
  ),
  stats as (
    insert into public.daily_stats as d (shop_id, day, feed_impressions)
    select x.shop_id, v_today, 1 from exposure x
    on conflict (shop_id, day) do update set feed_impressions = d.feed_impressions + 1
    returning d.shop_id
  )
  select count(*) into v_count from stats;

  return jsonb_build_object('ok', true, 'counted', v_count);
end $$;

-- -------------------------------------------------------------------------------------
-- 7. Esnaflar sekmesi: alfabetik sıra yerine adil sıra (+ en yakın)
-- -------------------------------------------------------------------------------------

drop function public.list_shops(text[], text[], text, int, int);
create function public.list_shops(
  p_district text[] default null,
  p_category text[] default null,
  p_q text default null,
  p_page int default 1,
  p_limit int default 50,
  p_seed text default null,
  p_lat double precision default null,
  p_lng double precision default null,
  p_sort text default 'smart'
) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_page int := private.clamp_page(p_page);
  v_limit int := private.clamp_limit(p_limit);
  v_words text[] := private.search_words(left(p_q, 60));
  v_district text[] := private.clean_keys(p_district);
  v_category text[] := private.clean_keys(p_category);
  v_seed text := coalesce(nullif(left(btrim(coalesce(p_seed, '')), 64), ''), to_char(now() at time zone 'Europe/Istanbul', 'YYYYMMDDHH24'));
  v_today date := private.today();
  v_scope text;
  v_sort text := coalesce(nullif(p_sort, ''), 'smart');
  v_lat double precision := case when p_lat between 35.0 and 38.0 and p_lng between 34.5 and 37.5 then p_lat end;
  v_lng double precision := case when p_lat between 35.0 and 38.0 and p_lng between 34.5 and 37.5 then p_lng end;
  v_total bigint;
  v_items jsonb;
begin
  if v_sort not in ('smart', 'nearest', 'name') then perform private.verr('sort', 'Geçersiz sıralama'); end if;
  if v_sort = 'nearest' and v_lat is null then v_sort := 'smart'; end if;
  v_scope := case when cardinality(v_district) = 1 then v_district[1] else '*' end;

  with base as (
    select s.id, s.name, s.reviewed_at, private.km(v_lat, v_lng, s.lat, s.lng) as km
    from public.shops s
    where s.status = 'approved' and s.owner_active and s.subscription_ends_at > now()
      and (v_district is null or s.district = any (v_district))
      and (v_category is null or s.category = any (v_category))
      and private.matches_all(v_words, array[s.search_name])
  ),
  exposure as (
    select e.shop_id, sum(e.impressions)::double precision as imp
    from public.shop_exposure e
    where e.scope = v_scope and e.day >= v_today - 7 and e.day < v_today and e.shop_id in (select b.id from base b)
    group by e.shop_id
  ),
  avg_exposure as (
    select greatest(avg(coalesce(x.imp, 0)), 1) as a from base b left join exposure x on x.shop_id = b.id
  ),
  scored as (
    select b.id, b.name, b.km,
      0.6 * (1.0 / (1.0 + coalesce(x.imp, 0) / a.a)) + 0.4 * private.seeded(v_seed, b.id)
      + case when b.reviewed_at > now() - interval '7 days' then 0.1 else 0 end as score
    from base b left join exposure x on x.shop_id = b.id cross join avg_exposure a
  ),
  pg as (
    select sc.id, row_number() over (order by
      case when v_sort = 'nearest' then sc.km end asc nulls last,
      case when v_sort = 'name' then sc.name end asc,
      sc.score desc, sc.id) as rn
    from scored sc order by rn limit v_limit offset (v_page - 1) * v_limit
  )
  select (select count(*) from base),
         coalesce((
           select jsonb_agg(private.j_public_shop(s) || jsonb_build_object(
             'activeCampaignCount', (select count(*) from public.campaigns c
                                     where c.shop_id = s.id and private.campaign_is_public(c, s) and coalesce(c.stock_left, 1) > 0),
             'maxDiscount', (select max(c.discount_percent) from public.campaigns c
                             where c.shop_id = s.id and private.campaign_is_public(c, s) and coalesce(c.stock_left, 1) > 0)
           ) order by pg.rn)
           from pg join public.shops s on s.id = pg.id
         ), '[]'::jsonb)
  into v_total, v_items;

  return jsonb_build_object('data', v_items, 'meta', private.page_meta(v_page, v_limit, v_total));
end $$;

-- -------------------------------------------------------------------------------------
-- 8. Ana sayfa vitrini: sponsorlu kampanyalar oturum bazında döner (sabit "1. sıra" yok)
-- -------------------------------------------------------------------------------------

drop function public.get_home(text, text);
create function public.get_home(p_district text default null, p_audience text default 'customers', p_seed text default null) returns jsonb
language sql stable security definer set search_path = '' as $$
  with params as (
    select nullif(btrim(coalesce(p_district, '')), '') as d,
           case when p_audience = 'merchants' then 'merchants' else 'customers' end as aud,
           coalesce(nullif(left(btrim(coalesce(p_seed, '')), 64), ''), to_char(now() at time zone 'Europe/Istanbul', 'YYYYMMDDHH24')) as seed
  )
  select jsonb_build_object(
    'banners', case when (select aud from params) = 'merchants' then '[]'::jsonb else coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', b.id, 'title', b.title, 'subtitle', b.subtitle, 'imageUrl', b.image_url, 'bgColor', b.bg_color,
        'linkType', b.link_type, 'linkValue', b.link_value
      ) order by b.sort, b.created_at desc)
      from public.banners b, params
      where b.is_active and (b.starts_at is null or b.starts_at <= now()) and (b.ends_at is null or b.ends_at > now())
        and (b.district is null or b.district = params.d)
    ), '[]'::jsonb) end,
    'announcements', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', a.id, 'title', a.title, 'body', a.body, 'kind', a.kind, 'dismissible', a.dismissible,
        'linkType', a.link_type, 'linkValue', a.link_value, 'updatedAt', a.updated_at
      ) order by a.sort, a.created_at desc)
      from public.announcements a, params
      where a.is_active and (a.starts_at is null or a.starts_at <= now()) and (a.ends_at is null or a.ends_at > now())
        and a.audience in ('all', params.aud)
        and (a.district is null or a.district = params.d)
    ), '[]'::jsonb),
    'featured', case when (select aud from params) = 'merchants' then '[]'::jsonb else coalesce((
      select jsonb_agg(private.j_campaign(x.c, x.s) order by x.ord)
      from (
        select c, s, row_number() over (
          -- sponsorlu (Vitrin Paketi) önce; kendi aralarında her oturumda farklı sıra
          order by (c.featured_kind = 'sponsored') desc, private.seeded(params.seed, c.id), c.featured_rank
        ) as ord
        from public.campaigns c join public.shops s on s.id = c.shop_id, params
        where c.featured_kind is not null and (c.featured_until is null or c.featured_until > now())
          and private.campaign_is_public(c, s)
          and coalesce(c.stock_left, 1) > 0
          and (params.d is null or s.district = params.d)
        order by ord
        limit 12
      ) x
    ), '[]'::jsonb) end
  )
$$;

-- Vitrin Paketi: aynı anda en fazla N sponsorlu kampanya (varsayılan 5)
create or replace function public.admin_feature_campaign(p_id uuid, p_kind text default null, p_until timestamptz default null, p_rank int default 0)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  c public.campaigns;
  s public.shops;
  v_kind text := nullif(p_kind, '');
  v_slots int := (private.cfg()).sponsored_slots;
begin
  perform private.require_perm('super');
  if v_kind is not null and v_kind not in ('featured', 'sponsored') then perform private.verr('kind', 'Geçersiz tür'); end if;
  if v_kind is not null and p_until is not null and p_until <= now() then perform private.verr('until', 'Bitiş tarihi gelecekte olmalı'); end if;
  if coalesce(p_rank, 0) not between 0 and 999 then perform private.verr('rank', 'Sıra 0-999 arasında olmalı'); end if;
  if v_kind = 'sponsored' and (
    select count(*) from public.campaigns x
    where x.id <> p_id and x.featured_kind = 'sponsored' and (x.featured_until is null or x.featured_until > now()) and x.ends_at > now()
  ) >= v_slots then
    perform private.err(409, 'SPONSORED_FULL', 'Vitrin dolu: aynı anda en fazla ' || v_slots || ' sponsorlu kampanya olabilir');
  end if;
  update public.campaigns set
    featured_kind = v_kind,
    featured_until = case when v_kind is null then null else p_until end,
    featured_rank = case when v_kind is null then 0 else coalesce(p_rank, 0) end
  where id = p_id returning * into c;
  if not found then perform private.err(404, 'CAMPAIGN_NOT_FOUND', 'Kampanya bulunamadı'); end if;
  select * into s from public.shops where id = c.shop_id;
  perform private.audit(case when v_kind is null then 'campaign.unfeature' else 'campaign.feature' end, 'campaign', c.id::text, c.title,
                        jsonb_build_object('kind', v_kind, 'until', p_until, 'rank', p_rank, 'shop', s.name));
  return private.j_campaign(c, s);
end $$;

-- -------------------------------------------------------------------------------------
-- 9. İşletme profili: takipçi sayısı + takip durumu; tükenen anlık fırsatlar gizlenir
-- -------------------------------------------------------------------------------------

create or replace function public.get_shop(p_id_or_slug text, p_client text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops;
  v_key text := btrim(coalesce(p_id_or_slug, ''));
  v_device text;
begin
  if v_key ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    select * into s from public.shops where id = v_key::uuid;
  else
    select * into s from public.shops where slug = left(v_key, 120);
  end if;
  if s.id is null or not private.shop_is_public(s) then
    perform private.err(404, 'SHOP_NOT_FOUND', 'İşletme bulunamadı veya şu an yayında değil');
  end if;

  if private.first_time('sv:' || coalesce(private.client_key(p_client), '') || ':' || s.id, interval '6 hours') then
    perform private.bump(s.id, 'shop_views');
  end if;
  if char_length(btrim(coalesce(p_client, ''))) >= 8 then v_device := private.device_key(p_client); end if;

  return jsonb_build_object(
    'shop', private.j_public_shop(s) || jsonb_build_object(
      'followerCount', (select count(*) from public.shop_follows f where f.shop_id = s.id),
      'isFollowing', v_device is not null and exists (select 1 from public.shop_follows f where f.shop_id = s.id and f.client_key = v_device)
    ),
    'campaigns', coalesce((
      select jsonb_agg(private.j_campaign(c, s) order by c.is_flash desc, c.created_at desc)
      from public.campaigns c
      where c.id in (
        select x.id from public.campaigns x
        where x.shop_id = s.id and x.is_published and not x.is_hidden_by_admin and x.moderation_status = 'approved'
          and x.starts_at <= now() and x.ends_at > now() and coalesce(x.stock_left, 1) > 0
        order by x.created_at desc limit 50
      )
    ), '[]'::jsonb)
  );
end $$;

-- -------------------------------------------------------------------------------------
-- 10. Harita
-- -------------------------------------------------------------------------------------

-- Konumu olan ve aktif kampanyası bulunan işletmeler (her işletme tek pin). Filtreleme istemcide yapılır:
-- Hatay ölçeğinde veri küçüktür, harita kaydırıldıkça yeniden istek atılmaz.
create function public.map_pins() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'shopId', x.id, 'name', x.name, 'slug', x.slug, 'logoUrl', x.logo_url, 'category', x.category, 'district', x.district,
    'lat', x.lat, 'lng', x.lng, 'isVerified', x.is_verified,
    'campaignCount', x.n, 'maxDiscount', x.max_disc, 'hasFlash', x.has_flash, 'soonestEnd', x.soonest,
    'top', x.top
  )), '[]'::jsonb)
  from (
    select s.id, s.name, s.slug, s.logo_url, s.category, s.district, s.lat, s.lng, s.is_verified,
           count(*) as n, max(c.discount_percent) as max_disc, bool_or(c.is_flash) as has_flash, min(c.ends_at) as soonest,
           (array_agg(jsonb_build_object(
              'id', c.id, 'title', c.title, 'imageUrl', c.image_url, 'oldPrice', c.old_price, 'newPrice', c.new_price,
              'discountPercent', c.discount_percent, 'unit', c.unit, 'endsAt', c.ends_at, 'isFlash', c.is_flash, 'stockLeft', c.stock_left
            ) order by c.is_flash desc, c.discount_percent desc nulls last, c.ends_at))[1] as top
    from public.shops s
    join public.campaigns c on c.shop_id = s.id
    where s.lat is not null and s.status = 'approved' and s.owner_active and s.subscription_ends_at > now()
      and c.is_published and not c.is_hidden_by_admin and c.moderation_status = 'approved'
      and c.starts_at <= now() and c.ends_at > now() and coalesce(c.stock_left, 1) > 0
    group by s.id
    limit 1000
  ) x
$$;

-- -------------------------------------------------------------------------------------
-- 11. Takip ve fırsat alarmları (cihaz bazında; üyelik gerekmez)
-- -------------------------------------------------------------------------------------

create function private.j_alert(a public.deal_alerts) returns jsonb
language sql stable as $$
  select jsonb_build_object('id', a.id, 'kind', a.kind, 'district', a.district, 'category', a.category,
                            'minDiscount', a.min_discount, 'isActive', a.is_active, 'createdAt', a.created_at)
$$;

create function public.follow_shop(p_shop_id uuid, p_follow boolean, p_client text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_key text := private.device_key(p_client);
  v_alert_created boolean := false;
begin
  perform private.rate_limit('fl:' || v_key, 60, interval '15 minutes', 'Çok fazla istek gönderildi');
  if not exists (select 1 from public.shops s where s.id = p_shop_id and private.shop_is_public(s)) then
    perform private.err(404, 'SHOP_NOT_FOUND', 'İşletme bulunamadı');
  end if;

  if coalesce(p_follow, false) then
    if (select count(*) from public.shop_follows where client_key = v_key) >= 200 then
      perform private.err(409, 'FOLLOW_LIMIT', 'En fazla 200 işletme takip edebilirsiniz');
    end if;
    insert into public.shop_follows (client_key, shop_id) values (v_key, p_shop_id) on conflict do nothing;
    -- İlk takipte "takip ettiklerim" alarmı otomatik açılır (kullanıcı Fırsat alarmlarım'dan kapatabilir)
    if not exists (select 1 from public.deal_alerts where client_key = v_key and kind = 'follows') then
      insert into public.deal_alerts (client_key, kind) values (v_key, 'follows');
      v_alert_created := true;
    end if;
  else
    delete from public.shop_follows where client_key = v_key and shop_id = p_shop_id;
  end if;

  return jsonb_build_object(
    'following', coalesce(p_follow, false),
    'followerCount', (select count(*) from public.shop_follows where shop_id = p_shop_id),
    'alertCreated', v_alert_created
  );
end $$;

-- Takip edilen işletmeler (yayında olmayanlar listelenmez)
create function public.my_follows(p_client text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(private.j_public_shop(s) || jsonb_build_object(
    'activeCampaignCount', (select count(*) from public.campaigns c
                            where c.shop_id = s.id and private.campaign_is_public(c, s) and coalesce(c.stock_left, 1) > 0),
    'followedAt', f.created_at
  ) order by f.created_at desc), '[]'::jsonb)
  from public.shop_follows f join public.shops s on s.id = f.shop_id
  where f.client_key = private.device_key(p_client) and private.shop_is_public(s)
$$;

create function public.list_alerts(p_client text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(private.j_alert(a) order by a.kind = 'follows' desc, a.created_at), '[]'::jsonb)
  from public.deal_alerts a where a.client_key = private.device_key(p_client)
$$;

create function public.save_alert(p_body jsonb, p_client text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_key text := private.device_key(p_client);
  p jsonb := coalesce(p_body, '{}'::jsonb);
  a public.deal_alerts;
  v_id uuid;
  v text;
begin
  perform private.rate_limit('al:' || v_key, 60, interval '15 minutes', 'Çok fazla istek gönderildi');
  if jsonb_typeof(p) <> 'object' then perform private.verr(null, 'Gönderilen bilgiler geçersiz'); end if;

  v := private.jtext(p, 'id');
  if v is not null then
    begin
      v_id := v::uuid;
    exception when others then
      perform private.verr('id', 'Geçersiz alarm');
    end;
    select * into a from public.deal_alerts where id = v_id and client_key = v_key for update;
    if not found then perform private.err(404, 'ALERT_NOT_FOUND', 'Alarm bulunamadı'); end if;
  else
    if (select count(*) from public.deal_alerts where client_key = v_key) >= 10 then
      perform private.err(409, 'ALERT_LIMIT', 'En fazla 10 alarm oluşturabilirsiniz');
    end if;
    a.client_key := v_key;
    a.is_active := true;
    a.kind := private.jtext(p, 'kind');
    if a.kind not in ('follows', 'flash', 'category') then perform private.verr('kind', 'Geçersiz alarm türü'); end if;
    if a.kind = 'follows' and exists (select 1 from public.deal_alerts where client_key = v_key and kind = 'follows') then
      perform private.err(409, 'ALERT_EXISTS', 'Bu alarm zaten var');
    end if;
  end if;

  if a.kind <> 'follows' then
    if p ? 'district' then
      v := private.jtext(p, 'district');
      if v is not null and not exists (select 1 from public.districts where key = v) then perform private.verr('district', 'Geçerli bir ilçe seçin'); end if;
      a.district := v;
    end if;
    if p ? 'category' then
      v := private.jtext(p, 'category');
      if v is not null and not exists (select 1 from public.categories where key = v) then perform private.verr('category', 'Geçerli bir kategori seçin'); end if;
      a.category := v;
    end if;
    if p ? 'minDiscount' then
      a.min_discount := case when jsonb_typeof(p -> 'minDiscount') = 'null' then null
                             else private.jint(p, 'minDiscount', 0, 90, 'İndirim oranı 0-90 arasında olmalı') end;
    end if;
    if a.kind = 'flash' then a.min_discount := null; end if;
  end if;
  if p ? 'isActive' then a.is_active := private.jbool(p, 'isActive', true); end if;

  if v_id is null then
    insert into public.deal_alerts (client_key, kind, district, category, min_discount, is_active)
    values (a.client_key, a.kind, a.district, a.category, a.min_discount, a.is_active)
    returning * into a;
  else
    update public.deal_alerts set district = a.district, category = a.category, min_discount = a.min_discount, is_active = a.is_active
    where id = v_id returning * into a;
  end if;
  return private.j_alert(a);
end $$;

create function public.delete_alert(p_id uuid, p_client text) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.deal_alerts where id = p_id and client_key = private.device_key(p_client);
  return jsonb_build_object('ok', true);
end $$;

-- Cihaz kaydı: kalıcı cihaz anahtarı da tutulur (takip / alarm bildirimlerinin hedefi)
drop function public.register_device(text, text, text, text);
create function public.register_device(
  p_token text, p_platform text, p_district text default null, p_category text default null, p_client text default null
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_token text := btrim(coalesce(p_token, ''));
  v_audience text := 'customer';
  v_district text := nullif(btrim(coalesce(p_district, '')), '');
  v_category text := nullif(btrim(coalesce(p_category, '')), '');
  v_client text;
  v_user uuid := auth.uid();
  v_role public.user_role;
begin
  if char_length(v_token) not between 20 and 4096 then perform private.verr('token', 'Geçersiz token'); end if;
  if p_platform not in ('android', 'ios') then perform private.verr('platform', 'Geçersiz platform'); end if;
  if v_district is not null and not exists (select 1 from public.districts where key = v_district) then v_district := null; end if;
  if v_category is not null and not exists (select 1 from public.categories where key = v_category) then v_category := null; end if;
  if char_length(btrim(coalesce(p_client, ''))) >= 8 then v_client := private.device_key(p_client); end if;
  perform private.rate_limit('dv:' || coalesce(private.client_key(null), 'anon'), 60, interval '15 minutes', 'Çok fazla istek gönderildi');

  if v_user is not null then
    select role into v_role from public.profiles where id = v_user and is_active;
    if v_role is null then
      v_user := null;
    elsif v_role = 'merchant' then
      v_audience := 'merchant';
      select district, category into v_district, v_category from public.shops where owner_id = v_user;
    end if;
  end if;

  -- Aynı cihazın eski token'ı (yeniden kurulum / token yenileme) silinir: aynı bildirim iki kez gitmesin
  if v_client is not null then
    delete from public.device_tokens where client_key = v_client and token <> v_token;
  end if;

  insert into public.device_tokens as t (token, platform, user_id, audience, district, category, client_key, last_seen_at)
  values (v_token, p_platform, v_user, v_audience, v_district, v_category, v_client, now())
  on conflict (token) do update set
    platform = excluded.platform, user_id = excluded.user_id, audience = excluded.audience,
    district = excluded.district, category = excluded.category,
    client_key = coalesce(excluded.client_key, t.client_key), last_seen_at = now();
  return jsonb_build_object('ok', true);
end $$;

-- -------------------------------------------------------------------------------------
-- 12. Esnaf: işletme konumu
-- -------------------------------------------------------------------------------------

create or replace function public.merchant_update_shop(p_body jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops := private.my_shop(true);
  p jsonb := coalesce(p_body, '{}'::jsonb);
  v_rest jsonb;
  v_lat double precision;
  v_lng double precision;
begin
  if jsonb_typeof(p) <> 'object' then perform private.verr(null, 'Gönderilen bilgiler geçersiz'); end if;
  v_rest := p - 'lat' - 'lng';

  if p ? 'lat' or p ? 'lng' then
    v_lat := private.jcoord(p, 'lat', 35.0, 38.0);
    v_lng := private.jcoord(p, 'lng', 34.5, 37.5);
    if (v_lat is null) <> (v_lng is null) then perform private.verr('location', 'Geçersiz konum'); end if;
    update public.shops set lat = v_lat, lng = v_lng where id = s.id returning * into s;
  end if;

  if v_rest <> '{}'::jsonb then
    s := private.apply_shop_input(s, private.shop_input(v_rest, true));
    -- Reddedilen başvuru düzeltilince tekrar incelemeye girer
    if s.status = 'rejected' then
      s.status := 'pending';
      s.status_reason := null;
    end if;
    s := private.save_shop_fields(s);
  elsif not (p ? 'lat' or p ? 'lng') then
    perform private.verr(null, 'Güncellenecek en az bir alan gönderin');
  end if;
  return private.j_managed_shop(s);
end $$;

-- -------------------------------------------------------------------------------------
-- 13. Esnaf: anlık fırsat + stok
-- -------------------------------------------------------------------------------------

create or replace function public.merchant_create_campaign(p_body jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops := private.my_shop(true);
  c public.campaigns;
  p jsonb := coalesce(p_body, '{}'::jsonb);
  cfg public.app_config := private.cfg();
  v_flash boolean;
  v_hours int;
  v_stock int;
begin
  perform private.require_approved(s);
  if jsonb_typeof(p) <> 'object' then perform private.verr(null, 'Gönderilen bilgiler geçersiz'); end if;
  v_flash := private.jbool(p, 'isFlash', false);
  v_stock := private.jstock(p, 'stockTotal');

  -- Anlık fırsat: hemen başlar, saat cinsinden süre (gerçek geri sayım), günlük sınır
  if v_flash then
    v_hours := private.jint(p, 'flashHours', 1, cfg.flash_max_hours, 'Anlık fırsat süresi 1-' || cfg.flash_max_hours || ' saat olmalı');
    perform private.assert_flash_limit(s.id);
    p := p || jsonb_build_object('startsAt', now(), 'endsAt', now() + make_interval(hours => v_hours));
  end if;

  c.shop_id := s.id;
  c.starts_at := now();
  c.is_published := true;
  c.is_hidden_by_admin := false;
  c := private.apply_campaign_input(c, p - 'isFlash' - 'flashHours' - 'stockTotal', true);
  if c.is_published then perform private.assert_active_limit(s.id); end if;

  insert into public.campaigns (shop_id, title, description, old_price, new_price, unit, image_url, image_path, starts_at, ends_at,
                                is_published, moderation_status, is_flash, stock_total, stock_left)
  values (c.shop_id, c.title, c.description, c.old_price, c.new_price, c.unit, c.image_url, c.image_path, c.starts_at, c.ends_at,
          c.is_published, private.initial_moderation(), v_flash, v_stock, v_stock)
  returning * into c;
  return private.j_campaign(c, s);
end $$;

create or replace function public.merchant_update_campaign(p_id uuid, p_body jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops := private.my_shop(true);
  c public.campaigns;
  o public.campaigns;
  p jsonb := coalesce(p_body, '{}'::jsonb);
  v_rest jsonb;
  v_stock int;
  v_max_hours int := (private.cfg()).flash_max_hours;
begin
  perform private.require_approved(s);
  if jsonb_typeof(p) <> 'object' then perform private.verr(null, 'Gönderilen bilgiler geçersiz'); end if;
  select * into c from public.campaigns where id = p_id and shop_id = s.id for update;
  if not found then perform private.err(404, 'CAMPAIGN_NOT_FOUND', 'Kampanya bulunamadı'); end if;
  o := c;

  -- Anlık fırsat türü sonradan değiştirilemez
  v_rest := p - 'isFlash' - 'flashHours' - 'stockTotal';
  if v_rest <> '{}'::jsonb then
    c := private.apply_campaign_input(c, v_rest, false);
  elsif not (p ? 'stockTotal') then
    perform private.verr(null, 'Güncellenecek en az bir alan gönderin');
  end if;

  if p ? 'stockTotal' then
    v_stock := private.jstock(p, 'stockTotal');
    if v_stock is null then
      c.stock_total := null; c.stock_left := null;
    elsif o.stock_total is null then
      c.stock_total := v_stock; c.stock_left := v_stock;
    else
      -- Toplam değişirse satılan adet korunur
      c.stock_left := greatest(0, least(v_stock, coalesce(o.stock_left, o.stock_total) + (v_stock - o.stock_total)));
      c.stock_total := v_stock;
    end if;
  end if;

  if c.is_flash and c.ends_at > c.starts_at + make_interval(hours => v_max_hours) then
    perform private.verr('endsAt', 'Anlık fırsat en fazla ' || v_max_hours || ' saat sürebilir');
  end if;
  if c.is_published and not o.is_published then perform private.assert_active_limit(s.id, c.id); end if;

  -- İçerik değiştiyse (onay açıksa) tekrar incelemeye girer
  if (c.title, c.description, c.old_price, c.new_price, c.unit, c.image_path, c.image_url)
     is distinct from (o.title, o.description, o.old_price, o.new_price, o.unit, o.image_path, o.image_url) then
    c.moderation_status := private.initial_moderation();
    c.moderation_note := null;
  end if;

  update public.campaigns set
    title = c.title, description = c.description, old_price = c.old_price, new_price = c.new_price, unit = c.unit,
    image_url = c.image_url, image_path = c.image_path, starts_at = c.starts_at, ends_at = c.ends_at, is_published = c.is_published,
    moderation_status = c.moderation_status, moderation_note = c.moderation_note,
    stock_total = c.stock_total, stock_left = c.stock_left
  where id = c.id returning * into c;

  return jsonb_build_object(
    'campaign', private.j_campaign(c, s),
    'orphanedImage', case when o.image_path is distinct from c.image_path then private.orphan_path(o.image_path) end
  );
end $$;

-- Kalan stok (hızlı güncelleme: "3 adet kaldı", "Tükendi")
create function public.merchant_update_stock(p_id uuid, p_stock_left int) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops := private.my_shop();
  c public.campaigns;
begin
  perform private.require_approved(s);
  select * into c from public.campaigns where id = p_id and shop_id = s.id for update;
  if not found then perform private.err(404, 'CAMPAIGN_NOT_FOUND', 'Kampanya bulunamadı'); end if;
  if c.stock_total is null then perform private.verr('stockLeft', 'Bu kampanyada stok takibi yok'); end if;
  if p_stock_left is null or p_stock_left < 0 or p_stock_left > c.stock_total then
    perform private.verr('stockLeft', 'Kalan adet 0 ile ' || c.stock_total || ' arasında olmalı');
  end if;
  update public.campaigns set stock_left = p_stock_left where id = c.id returning * into c;
  return private.j_campaign(c, s);
end $$;

create or replace function public.merchant_duplicate_campaign(p_id uuid, p_starts_at timestamptz default null, p_ends_at timestamptz default null)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops := private.my_shop(true);
  src public.campaigns;
  c public.campaigns;
  cfg public.app_config := private.cfg();
  v_max interval := make_interval(days => cfg.max_campaign_days);
  v_flash_max interval := make_interval(hours => cfg.flash_max_hours);
begin
  perform private.require_approved(s);
  select * into src from public.campaigns where id = p_id and shop_id = s.id;
  if not found then perform private.err(404, 'CAMPAIGN_NOT_FOUND', 'Kampanya bulunamadı'); end if;
  perform private.assert_active_limit(s.id);

  c := src;
  if src.is_flash then
    -- Anlık fırsat kopyası: hemen başlar, aynı süre (en fazla izin verilen saat)
    perform private.assert_flash_limit(s.id);
    c.starts_at := now();
    c.ends_at := now() + least(greatest(src.ends_at - src.starts_at, interval '1 hour'), v_flash_max);
  else
    c.starts_at := coalesce(p_starts_at, now());
    c.ends_at := coalesce(p_ends_at, c.starts_at + least(greatest(src.ends_at - src.starts_at, interval '1 day'), v_max));
    if c.ends_at <= c.starts_at then perform private.verr('endsAt', 'Bitiş tarihi başlangıçtan sonra olmalıdır'); end if;
    if c.ends_at > c.starts_at + v_max then perform private.verr('endsAt', 'Kampanya süresi çok uzun'); end if;
  end if;
  perform private.assert_clean(c.title, 'title');
  perform private.assert_clean(c.description, 'description');

  insert into public.campaigns (shop_id, title, description, old_price, new_price, unit, image_url, image_path, starts_at, ends_at,
                                is_published, moderation_status, is_flash, stock_total, stock_left)
  values (s.id, c.title, c.description, c.old_price, c.new_price, c.unit, c.image_url, c.image_path, c.starts_at, c.ends_at,
          true, private.initial_moderation(), src.is_flash, src.stock_total, src.stock_total)
  returning * into c;
  return private.j_campaign(c, s);
end $$;

-- -------------------------------------------------------------------------------------
-- 14. Esnaf: Görünürlük Merkezi
-- -------------------------------------------------------------------------------------

-- Son 7 gün vs önceki 7 gün. Arama / WhatsApp sayıları "dokunma" olarak raporlanır, satış değildir.
create function public.merchant_visibility() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops := private.my_shop();
  v_today date := private.today();
  cur record;
  prev record;
  v_district_avg double precision;
  v_district_shops int;
  v_flash_today int;
  cfg public.app_config := private.cfg();
begin
  select coalesce(sum(feed_impressions), 0) as impressions, coalesce(sum(campaign_views), 0) as campaign_views,
         coalesce(sum(shop_views), 0) as shop_views, coalesce(sum(calls), 0) as calls, coalesce(sum(whatsapps), 0) as whatsapps
  into cur from public.daily_stats where shop_id = s.id and day between v_today - 6 and v_today;

  select coalesce(sum(feed_impressions), 0) as impressions, coalesce(sum(campaign_views), 0) as campaign_views,
         coalesce(sum(shop_views), 0) as shop_views, coalesce(sum(calls), 0) as calls, coalesce(sum(whatsapps), 0) as whatsapps
  into prev from public.daily_stats where shop_id = s.id and day between v_today - 13 and v_today - 7;

  -- İlçedeki yayında işletmelerin ortalama gösterimi (kıyaslama; diğer işletmelerin adı/verisi gösterilmez)
  select count(*), coalesce(avg(t.imp), 0) into v_district_shops, v_district_avg
  from (
    select x.id, coalesce((select sum(d.feed_impressions) from public.daily_stats d
                           where d.shop_id = x.id and d.day between v_today - 6 and v_today), 0) as imp
    from public.shops x
    where x.district = s.district and x.status = 'approved' and x.owner_active and x.subscription_ends_at > now()
  ) t;

  select count(*) into v_flash_today from public.campaigns where shop_id = s.id and is_flash and created_at >= private.today_start();

  return jsonb_build_object(
    'current', jsonb_build_object('impressions', cur.impressions, 'campaignViews', cur.campaign_views, 'shopViews', cur.shop_views,
                                  'calls', cur.calls, 'whatsapps', cur.whatsapps),
    'previous', jsonb_build_object('impressions', prev.impressions, 'campaignViews', prev.campaign_views, 'shopViews', prev.shop_views,
                                   'calls', prev.calls, 'whatsapps', prev.whatsapps),
    'daily', (
      select jsonb_agg(jsonb_build_object(
        'day', to_char(g.d, 'YYYY-MM-DD'),
        'impressions', coalesce(ds.feed_impressions, 0),
        'views', coalesce(ds.campaign_views, 0) + coalesce(ds.shop_views, 0),
        'contacts', coalesce(ds.calls, 0) + coalesce(ds.whatsapps, 0)
      ) order by g.d)
      from (select v_today - 6 + i as d from generate_series(0, 6) i) g
      left join public.daily_stats ds on ds.shop_id = s.id and ds.day = g.d
    ),
    'district', jsonb_build_object('key', s.district, 'shopCount', v_district_shops, 'avgImpressions', round(v_district_avg)),
    'followerCount', (select count(*) from public.shop_follows where shop_id = s.id),
    'newShopBoostUntil', case when s.reviewed_at > now() - interval '7 days' then s.reviewed_at + interval '7 days' end,
    'hasLocation', s.lat is not null,
    'activeCampaigns', (select count(*) from public.campaigns c where c.shop_id = s.id and private.campaign_is_public(c, s)),
    'flash', jsonb_build_object('usedToday', v_flash_today, 'dailyLimit', cfg.flash_daily_limit, 'maxHours', cfg.flash_max_hours),
    'fairExposure', true
  );
end $$;

-- -------------------------------------------------------------------------------------
-- 15. Bildirim eşleştirme (push Edge Function → run_alerts)
-- -------------------------------------------------------------------------------------

-- Yayına giren ve henüz bildirimi yapılmamış kampanyaları sahiplenir (aynı kampanya iki kez bildirilmez)
create function public.svc_claim_alert_campaigns(p_limit int default 10) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v jsonb;
  v_cap int := (private.cfg()).shop_alert_daily_cap;
begin
  -- Yayına girmeden süresi biten / silinen kampanyalar beklemede kalmasın
  update public.campaigns set notified_at = now() where notified_at is null and ends_at <= now();

  with due as (
    select c.id from public.campaigns c join public.shops s on s.id = c.shop_id
    where c.notified_at is null and private.campaign_is_public(c, s)
    order by c.starts_at
    limit least(greatest(coalesce(p_limit, 10), 1), 50)
    for update of c skip locked
  ),
  claimed as (
    update public.campaigns x set notified_at = now() from due where x.id = due.id returning x.*
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', cl.id, 'title', cl.title, 'shopId', s.id, 'shopName', s.name, 'district', s.district, 'category', s.category,
    'discountPercent', cl.discount_percent, 'newPrice', cl.new_price, 'isFlash', cl.is_flash, 'endsAt', cl.ends_at,
    'stockLeft', cl.stock_left,
    -- İşletme başına günlük bildirim sınırı (esnaf kampanya yağdırarak kullanıcıları rahatsız edemez)
    'skip', (select count(*) from public.alert_log l where l.shop_id = s.id and l.sent_at >= private.today_start()) >= v_cap
  )), '[]'::jsonb)
  into v
  from claimed cl join public.shops s on s.id = cl.shop_id;
  return v;
end $$;

-- Kampanyayla ilgilenen cihazların token'ları (öncelik: takip > anlık fırsat > kategori alarmı).
-- Cihaz başına günlük kota burada ayrılır.
create function public.svc_alert_targets(p_campaign uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  c public.campaigns;
  s public.shops;
  v_today date := private.today();
  v_cap int := (private.cfg()).alert_daily_cap;
  v jsonb;
begin
  select * into c from public.campaigns where id = p_campaign;
  if found then select * into s from public.shops where id = c.shop_id; end if;
  -- Yayında olmayan veya stoğu tükenen kampanya bildirilmez
  if c.id is null or s.id is null or not private.campaign_is_public(c, s) or coalesce(c.stock_left, 1) = 0 then
    return '[]'::jsonb;
  end if;
  if random() < 0.05 then delete from private.alert_quota where day < v_today - 1; end if;

  with matched as (
    select t.token, min(m.prio) as prio
    from (
      select a.client_key, 1 as prio
      from public.deal_alerts a join public.shop_follows f on f.client_key = a.client_key and f.shop_id = s.id
      where a.kind = 'follows' and a.is_active
      union all
      select a.client_key, 2
      from public.deal_alerts a
      where c.is_flash and a.kind = 'flash' and a.is_active
        and (a.district is null or a.district = s.district) and (a.category is null or a.category = s.category)
      union all
      select a.client_key, 3
      from public.deal_alerts a
      where a.kind = 'category' and a.is_active
        and (a.district is null or a.district = s.district) and (a.category is null or a.category = s.category)
        and (a.min_discount is null or coalesce(c.discount_percent, 0) >= a.min_discount)
    ) m
    join public.device_tokens t on t.client_key = m.client_key
    where t.user_id is distinct from s.owner_id
    group by t.token
  ),
  allowed as (
    select m.token, m.prio
    from matched m left join private.alert_quota q on q.day = v_today and q.token = m.token
    where coalesce(q.count, 0) < v_cap
  ),
  reserve as (
    insert into private.alert_quota as q (day, token, count)
    select v_today, a.token, 1 from allowed a
    on conflict (day, token) do update set count = q.count + 1
    returning q.token
  )
  select coalesce(jsonb_agg(jsonb_build_object('token', a.token,
           'reason', case a.prio when 1 then 'follow' when 2 then 'flash' else 'category' end)), '[]'::jsonb)
  into v
  from allowed a
  where a.token in (select r.token from reserve r);
  return v;
end $$;

create function public.svc_finish_alert(p_campaign uuid, p_shop uuid, p_target int, p_success int) returns void
language sql security definer set search_path = '' as $$
  insert into public.alert_log (campaign_id, shop_id, target_count, success_count)
  values (p_campaign, p_shop, coalesce(p_target, 0), coalesce(p_success, 0))
  on conflict (campaign_id) do nothing
$$;

-- pg_cron her dakika: bildirimi bekleyen kampanya varsa push fonksiyonunu tetikler
create function private.dispatch_campaign_alerts() returns void
language plpgsql security definer set search_path = '' as $$
begin
  if exists (
    select 1 from public.campaigns c join public.shops s on s.id = c.shop_id
    where c.notified_at is null and c.starts_at <= now() and c.ends_at > now() and private.campaign_is_public(c, s)
  ) then
    perform net.http_post(
      url := (select value from private.settings where key = 'functions_url') || '/push',
      body := jsonb_build_object('action', 'run_alerts'),
      headers := jsonb_build_object('Content-Type', 'application/json',
                                    'x-cron-secret', (select value from private.settings where key = 'cron_secret')),
      timeout_milliseconds := 60000
    );
  end if;
end $$;

-- Günlük temizlik: gösterim tekrar kayıtları, eski gösterim satırları, bildirim kotaları
create function private.cleanup_discovery() returns void
language sql security definer set search_path = '' as $$
  delete from private.impression_seen where day < private.today() - 1;
  delete from public.shop_exposure where day < private.today() - 60;
  delete from private.alert_quota where day < private.today() - 1;
$$;

do $$
begin
  begin
    perform cron.schedule('dispatch-campaign-alerts', '* * * * *', 'select private.dispatch_campaign_alerts()');
    perform cron.schedule('cleanup-discovery', '17 3 * * *', 'select private.cleanup_discovery()');
  exception when others then
    raise notice 'pg_cron görevleri eklenemedi: % — Dashboard → Database → Extensions → pg_cron açın', sqlerrm;
  end;
end $$;

-- -------------------------------------------------------------------------------------
-- 16. Yönetim paneli ayarları: yeni alanlar
-- -------------------------------------------------------------------------------------

create or replace function private.j_config(c public.app_config) returns jsonb
language sql stable as $$
  select jsonb_build_object(
    'subscriptionPriceTry', c.subscription_price_try, 'subscriptionPeriodDays', c.subscription_period_days,
    'trialDays', c.trial_days, 'maxCampaignDays', c.max_campaign_days, 'maxActiveCampaigns', c.max_active_campaigns,
    'supportPhone', c.support_phone, 'supportWhatsapp', c.support_whatsapp, 'supportEmail', c.support_email,
    'legalVersion', c.legal_version, 'legalBaseUrl', c.legal_base_url, 'minAppVersion', c.min_app_version,
    'storeUrlAndroid', c.store_url_android, 'storeUrlIos', c.store_url_ios,
    'maintenanceMode', c.maintenance_mode, 'maintenanceMessage', c.maintenance_message,
    'requireCampaignApproval', c.require_campaign_approval, 'bannedWords', to_jsonb(c.banned_words),
    'flashMaxHours', c.flash_max_hours, 'flashDailyLimit', c.flash_daily_limit,
    'alertDailyCap', c.alert_daily_cap, 'shopAlertDailyCap', c.shop_alert_daily_cap, 'sponsoredSlots', c.sponsored_slots,
    'updatedAt', c.updated_at
  )
$$;

-- Yeni ayarlar ayrı bir RPC ile değil, mevcut admin_update_config'in sonunda uygulanır: önce eski alanlar,
-- sonra keşif ayarları. Böylece panelin tek "Kaydet" çağrısı ikisini birden günceller.
alter function public.admin_update_config(jsonb) rename to admin_update_config_base;
revoke execute on function public.admin_update_config_base(jsonb) from public, anon, authenticated;

create function public.admin_update_config(p_body jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  p jsonb := coalesce(p_body, '{}'::jsonb);
  d jsonb := p - 'flashMaxHours' - 'flashDailyLimit' - 'alertDailyCap' - 'shopAlertDailyCap' - 'sponsoredSlots';
  c public.app_config;
begin
  perform private.require_perm('super');
  if d <> '{}'::jsonb then perform public.admin_update_config_base(d); end if;
  select * into c from public.app_config where id for update;
  if p ? 'flashMaxHours' then c.flash_max_hours := private.jint(p, 'flashMaxHours', 1, 24, 'Anlık fırsat süresi 1-24 saat olmalı'); end if;
  if p ? 'flashDailyLimit' then c.flash_daily_limit := private.jint(p, 'flashDailyLimit', 0, 20, 'Günlük anlık fırsat sınırı 0-20 olmalı'); end if;
  if p ? 'alertDailyCap' then c.alert_daily_cap := private.jint(p, 'alertDailyCap', 1, 20, 'Günlük bildirim sınırı 1-20 olmalı'); end if;
  if p ? 'shopAlertDailyCap' then c.shop_alert_daily_cap := private.jint(p, 'shopAlertDailyCap', 0, 20, 'İşletme başına günlük bildirim 0-20 olmalı'); end if;
  if p ? 'sponsoredSlots' then c.sponsored_slots := private.jint(p, 'sponsoredSlots', 0, 20, 'Vitrin kapasitesi 0-20 olmalı'); end if;
  update public.app_config set
    flash_max_hours = c.flash_max_hours, flash_daily_limit = c.flash_daily_limit, alert_daily_cap = c.alert_daily_cap,
    shop_alert_daily_cap = c.shop_alert_daily_cap, sponsored_slots = c.sponsored_slots, updated_at = now()
  where id returning * into c;
  if d = '{}'::jsonb then
    perform private.audit('config.update', 'config', null, 'Uygulama ayarları', jsonb_build_object('fields', (select jsonb_agg(k) from jsonb_object_keys(p) k)));
  end if;
  return private.j_config(c);
end $$;

-- -------------------------------------------------------------------------------------
-- 17. Özellik anahtarları (yönetim panelinden açılıp kapatılabilir)
-- -------------------------------------------------------------------------------------
insert into public.feature_flags (key, label, description, enabled, audience) values
  ('map_discovery', 'Harita ile keşfet', 'Müşterinin yakındaki kampanyaları haritada görmesi (OpenStreetMap)', true, 'customers'),
  ('flash_deals', 'Anlık fırsatlar', 'Esnafın saatlik / stoklu anlık fırsat oluşturması ve ana sayfadaki şerit', true, 'all'),
  ('deal_alerts', 'Fırsat alarmları', 'Müşterinin kategori / ilçe / indirim oranına göre bildirim alarmı kurması', true, 'customers'),
  ('shop_follow', 'İşletme takibi', 'Müşterinin işletmeleri takip edip yeni kampanyalarından haberdar olması', true, 'customers'),
  ('visibility_center', 'Görünürlük Merkezi', 'Esnaf panelindeki gösterim ve görünürlük raporu', true, 'merchants')
on conflict (key) do nothing;

insert into public.faqs (question, answer, audience, sort) values
  ('Kampanyalar hangi sırayla gösteriliyor?',
   'Sıralama tamamen otomatiktir ve kimseye torpil yapılmaz. Son günlerde az gösterilen işletmeler öne alınır, seçtiğiniz ilçe ve konumunuz, kampanyanın güncelliği ve ilgilendiğiniz kategoriler dikkate alınır. Her işletmenin önce en iyi kampanyası gösterilir; tek bir işletme listeyi kaplayamaz. "Sponsorlu" etiketli kampanyalar ayrıca ücretli vitrin alanındadır.',
   'all', 6),
  ('Neden başka bir işletme benden üstte görünüyor?',
   'Sıra her oturumda adil şekilde döner: siz de diğer müşterilerin ekranında üst sıralarda görünürsünüz. Son 7 günde az gösterim alan işletmeler otomatik olarak öne alınır. Görünürlüğünüzü esnaf panelindeki "Görünürlük" sekmesinden takip edebilirsiniz. Güncel ve görselli kampanya eklemek ve işletme konumunuzu haritada işaretlemek görünürlüğünüzü artırır.',
   'merchants', 7),
  ('Anlık fırsat nedir?',
   'Birkaç saatle sınırlı, isteğe bağlı stok adedi olan kampanyadır (ör. kapanışa 2 saat kala kalan ürünlere indirim). Bu fırsatları takip eden ve alarm kuran müşterilere bildirim gider. Süre ve stok bilgisi gerçek olmalıdır; kalan adedi panelden güncelleyebilirsiniz.',
   'all', 8);

-- -------------------------------------------------------------------------------------
-- 18. Yetkiler (yeni fonksiyonlar; Supabase varsayılan yetkileri kaldırılır)
-- -------------------------------------------------------------------------------------
revoke execute on function
  public.list_campaigns(text[], text[], text, text, int, int, text, double precision, double precision, text[], boolean),
  public.list_campaigns_by_ids(uuid[]),
  public.track_impressions(uuid[], text, text),
  public.list_shops(text[], text[], text, int, int, text, double precision, double precision, text),
  public.get_home(text, text, text),
  public.map_pins(),
  public.follow_shop(uuid, boolean, text),
  public.my_follows(text),
  public.list_alerts(text),
  public.save_alert(jsonb, text),
  public.delete_alert(uuid, text),
  public.register_device(text, text, text, text, text),
  public.merchant_update_stock(uuid, int),
  public.merchant_visibility(),
  public.admin_update_config(jsonb),
  public.svc_claim_alert_campaigns(int),
  public.svc_alert_targets(uuid),
  public.svc_finish_alert(uuid, uuid, int, int)
from public, anon, authenticated;

grant execute on function
  public.list_campaigns(text[], text[], text, text, int, int, text, double precision, double precision, text[], boolean),
  public.list_campaigns_by_ids(uuid[]),
  public.track_impressions(uuid[], text, text),
  public.list_shops(text[], text[], text, int, int, text, double precision, double precision, text),
  public.get_home(text, text, text),
  public.map_pins(),
  public.follow_shop(uuid, boolean, text),
  public.my_follows(text),
  public.list_alerts(text),
  public.save_alert(jsonb, text),
  public.delete_alert(uuid, text),
  public.register_device(text, text, text, text, text)
to anon, authenticated;

grant execute on function
  public.merchant_update_stock(uuid, int),
  public.merchant_visibility(),
  public.admin_update_config(jsonb)
to authenticated;

grant execute on function
  public.svc_claim_alert_campaigns(int),
  public.svc_alert_targets(uuid),
  public.svc_finish_alert(uuid, uuid, int, int)
to service_role;
grant execute on all functions in schema public to service_role;

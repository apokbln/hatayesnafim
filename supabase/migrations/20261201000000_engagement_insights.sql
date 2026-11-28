-- =====================================================================================
-- Hatay Mobil Esnafım — Etkileşim içgörüleri
--
--   1. Yol tarifi metriği: müşterinin "Yol tarifi" dokunuşu sayılır (fiziksel mağaza için değerli)
--   2. Canlı durum notu: esnaf "Bugün açığız", "Taze ürün geldi" gibi kısa bir not paylaşır (gün sonunda kalkar)
--   3. Aylık performans raporu (uygulama içi) + her ayın 1'inde esnafa özet bildirimi
--   4. Kategori ortalamasıyla kıyas: rakip adı/verisi yok, yalnızca benzer esnafın ortalaması
--   5. Bildirim sınırı: cihaz başına günde varsayılan en fazla 2 kampanya bildirimi
-- =====================================================================================

-- -------------------------------------------------------------------------------------
-- 1. Şema
-- -------------------------------------------------------------------------------------
alter table public.daily_stats add column directions int not null default 0;

alter table public.shops
  add column live_note text check (char_length(live_note) between 2 and 60),
  add column live_note_until timestamptz;

-- Spam önleme: günde en fazla 2 kampanya bildirimi (önceki varsayılan 4 idi; elle değiştirilmişse dokunulmaz)
alter table public.app_config alter column alert_daily_cap set default 2;
update public.app_config set alert_daily_cap = 2 where alert_daily_cap = 4;

-- -------------------------------------------------------------------------------------
-- 2. Sayaçlar: yol tarifi
-- -------------------------------------------------------------------------------------
create or replace function private.bump(p_shop uuid, p_field text) returns void
language sql security definer set search_path = '' as $$
  insert into public.daily_stats as d (shop_id, day, campaign_views, shop_views, calls, whatsapps, directions)
  values (
    p_shop, (now() at time zone 'Europe/Istanbul')::date,
    (p_field = 'campaign_views')::int, (p_field = 'shop_views')::int, (p_field = 'calls')::int,
    (p_field = 'whatsapps')::int, (p_field = 'directions')::int
  )
  on conflict (shop_id, day) do update set
    campaign_views = d.campaign_views + excluded.campaign_views,
    shop_views = d.shop_views + excluded.shop_views,
    calls = d.calls + excluded.calls,
    whatsapps = d.whatsapps + excluded.whatsapps,
    directions = d.directions + excluded.directions
$$;

create or replace function public.track_event(p_type text, p_shop_id uuid, p_campaign_id uuid default null, p_client text default null)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_key text := private.client_key(p_client);
begin
  if p_type not in ('call', 'whatsapp', 'directions') then perform private.verr('type', 'Geçersiz olay'); end if;
  perform private.rate_limit('ev:' || coalesce(v_key, 'anon'), 60, interval '15 minutes', 'Çok fazla istek gönderildi');

  -- Aynı kişi aynı işletme için 10 dk içinde tekrar dokunursa tek sayılır
  if private.first_time(p_type || ':' || coalesce(v_key, '') || ':' || p_shop_id || ':' || coalesce(p_campaign_id::text, ''), interval '10 minutes')
     and exists (select 1 from public.shops where id = p_shop_id) then
    perform private.bump(p_shop_id, case p_type when 'call' then 'calls' when 'whatsapp' then 'whatsapps' else 'directions' end);
    if p_campaign_id is not null and p_type <> 'directions' then
      if p_type = 'call' then
        update public.campaigns set call_count = call_count + 1 where id = p_campaign_id and shop_id = p_shop_id;
      else
        update public.campaigns set whatsapp_count = whatsapp_count + 1 where id = p_campaign_id and shop_id = p_shop_id;
      end if;
    end if;
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- -------------------------------------------------------------------------------------
-- 3. Canlı durum notu
-- -------------------------------------------------------------------------------------
create function private.live_note(s public.shops) returns text
language sql stable as $$ select case when s.live_note_until > now() then s.live_note end $$;

create or replace function private.j_public_shop(s public.shops) returns jsonb
language sql stable as $$
  select jsonb_build_object(
    'id', s.id, 'name', s.name, 'slug', s.slug, 'description', s.description,
    'category', s.category, 'district', s.district, 'neighborhood', s.neighborhood,
    'address', s.address, 'phone', s.phone, 'whatsapp', s.whatsapp,
    'logoUrl', s.logo_url, 'coverUrl', s.cover_url, 'isVerified', s.is_verified,
    'lat', s.lat, 'lng', s.lng,
    'liveNote', private.live_note(s), 'liveNoteUntil', case when s.live_note_until > now() then s.live_note_until end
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
                               'category', s.category, 'isVerified', s.is_verified, 'lat', s.lat, 'lng', s.lng,
                               'liveNote', private.live_note(s))
  )
$$;

-- Not gün sonunda (Türkiye saati) kendiliğinden kalkar. p_note boş → not kaldırılır.
create function public.merchant_set_live_note(p_note text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops := private.my_shop(true);
  v text := private.v_text(p_note, 'note', 0, 60);
begin
  perform private.require_approved(s);
  if v is not null and char_length(v) < 2 then perform private.verr('note', 'Not en az 2 karakter olmalı'); end if;
  perform private.assert_clean(v, 'note');
  perform private.rate_limit('ln:' || s.id, 30, interval '1 hour', 'Çok sık güncellediniz, biraz sonra tekrar deneyin');
  update public.shops set
    live_note = v,
    live_note_until = case when v is null then null else (private.today() + 1)::timestamp at time zone 'Europe/Istanbul' end
  where id = s.id returning * into s;
  return private.j_managed_shop(s);
end $$;

-- -------------------------------------------------------------------------------------
-- 4. Görünürlük Merkezi: yol tarifi + kategori ortalaması
-- -------------------------------------------------------------------------------------

-- Kategori kıyası: aynı kategorideki yayında diğer işletmelerin son 7 gün ortalaması.
-- Dönüşüm = (arama + WhatsApp + yol tarifi dokunuşu) / (kampanya + profil görüntülenmesi)
create function private.category_benchmark(s public.shops) returns jsonb
language sql stable security definer set search_path = '' as $$
  with peers as (
    select x.id,
           coalesce(sum(d.campaign_views + d.shop_views), 0) as views,
           coalesce(sum(d.calls + d.whatsapps + d.directions), 0) as contacts
    from public.shops x
    left join public.daily_stats d on d.shop_id = x.id and d.day between private.today() - 6 and private.today()
    where x.category = s.category and x.id <> s.id and x.status = 'approved' and x.owner_active and x.subscription_ends_at > now()
    group by x.id
  )
  select jsonb_build_object(
    'key', s.category,
    'shopCount', (select count(*) from peers),
    'avgViews', coalesce((select round(avg(views)) from peers), 0),
    -- Ağırlıklı ortalama: az görüntülenen tek bir işletme oranı bozmasın
    'avgConversion', coalesce((select round(sum(contacts)::numeric / nullif(sum(views), 0) * 100, 1) from peers), 0)
  )
$$;

create or replace function public.merchant_visibility() returns jsonb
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
         coalesce(sum(shop_views), 0) as shop_views, coalesce(sum(calls), 0) as calls, coalesce(sum(whatsapps), 0) as whatsapps,
         coalesce(sum(directions), 0) as directions
  into cur from public.daily_stats where shop_id = s.id and day between v_today - 6 and v_today;

  select coalesce(sum(feed_impressions), 0) as impressions, coalesce(sum(campaign_views), 0) as campaign_views,
         coalesce(sum(shop_views), 0) as shop_views, coalesce(sum(calls), 0) as calls, coalesce(sum(whatsapps), 0) as whatsapps,
         coalesce(sum(directions), 0) as directions
  into prev from public.daily_stats where shop_id = s.id and day between v_today - 13 and v_today - 7;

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
                                  'calls', cur.calls, 'whatsapps', cur.whatsapps, 'directions', cur.directions),
    'previous', jsonb_build_object('impressions', prev.impressions, 'campaignViews', prev.campaign_views, 'shopViews', prev.shop_views,
                                   'calls', prev.calls, 'whatsapps', prev.whatsapps, 'directions', prev.directions),
    'daily', (
      select jsonb_agg(jsonb_build_object(
        'day', to_char(g.d, 'YYYY-MM-DD'),
        'impressions', coalesce(ds.feed_impressions, 0),
        'views', coalesce(ds.campaign_views, 0) + coalesce(ds.shop_views, 0),
        'contacts', coalesce(ds.calls, 0) + coalesce(ds.whatsapps, 0) + coalesce(ds.directions, 0)
      ) order by g.d)
      from (select v_today - 6 + i as d from generate_series(0, 6) i) g
      left join public.daily_stats ds on ds.shop_id = s.id and ds.day = g.d
    ),
    'district', jsonb_build_object('key', s.district, 'shopCount', v_district_shops, 'avgImpressions', round(v_district_avg)),
    'category', private.category_benchmark(s),
    'followerCount', (select count(*) from public.shop_follows where shop_id = s.id),
    'newShopBoostUntil', case when s.reviewed_at > now() - interval '7 days' then s.reviewed_at + interval '7 days' end,
    'hasLocation', s.lat is not null,
    'activeCampaigns', (select count(*) from public.campaigns c where c.shop_id = s.id and private.campaign_is_public(c, s)),
    'flash', jsonb_build_object('usedToday', v_flash_today, 'dailyLimit', cfg.flash_daily_limit, 'maxHours', cfg.flash_max_hours),
    'liveNote', private.live_note(s),
    'fairExposure', true
  );
end $$;

-- -------------------------------------------------------------------------------------
-- 5. Aylık performans raporu
-- -------------------------------------------------------------------------------------

create function private.month_summary(p_shop uuid, p_from date, p_to date) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'impressions', coalesce(sum(feed_impressions), 0),
    'views', coalesce(sum(campaign_views + shop_views), 0),
    'calls', coalesce(sum(calls), 0),
    'whatsapps', coalesce(sum(whatsapps), 0),
    'directions', coalesce(sum(directions), 0),
    'newFollowers', (select count(*) from public.shop_follows f
                     where f.shop_id = p_shop and (f.created_at at time zone 'Europe/Istanbul')::date between p_from and p_to)
  )
  from public.daily_stats where shop_id = p_shop and day between p_from and p_to
$$;

-- p_month: ayın herhangi bir günü (null → bu ay). Önceki ayla birlikte döner.
create function public.merchant_monthly_report(p_month date default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops := private.my_shop();
  v_from date := date_trunc('month', coalesce(p_month, private.today()))::date;
  v_to date := least((v_from + interval '1 month - 1 day')::date, private.today());
  v_prev_from date := (v_from - interval '1 month')::date;
  v_prev_to date := (v_from - 1);
begin
  if v_from > private.today() or v_from < private.today() - 400 then perform private.verr('month', 'Geçersiz ay'); end if;
  return jsonb_build_object(
    'month', to_char(v_from, 'YYYY-MM'),
    'from', v_from, 'to', v_to,
    'isCurrent', v_from = date_trunc('month', private.today())::date,
    'current', private.month_summary(s.id, v_from, v_to),
    'previous', private.month_summary(s.id, v_prev_from, v_prev_to),
    'campaignsCreated', (select count(*) from public.campaigns c
                         where c.shop_id = s.id and (c.created_at at time zone 'Europe/Istanbul')::date between v_from and v_to)
  );
end $$;

-- Her ayın 1'i: geçen ayın özetini esnafların cihazlarına bildirim olarak gönder (push fonksiyonu çağırır)
create function public.svc_monthly_reports() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_from date := (date_trunc('month', private.today()) - interval '1 month')::date;
  v_to date := (date_trunc('month', private.today()) - interval '1 day')::date;
  v_key text := to_char(v_from, 'YYYY-MM');
  v jsonb;
begin
  -- Aynı ay için iki kez gönderilmez
  if exists (select 1 from private.settings where key = 'monthly_report_sent' and value >= v_key) then
    return jsonb_build_object('month', v_key, 'items', '[]'::jsonb);
  end if;
  insert into private.settings (key, value) values ('monthly_report_sent', v_key)
  on conflict (key) do update set value = excluded.value;

  select coalesce(jsonb_agg(jsonb_build_object('tokens', x.tokens, 'summary', x.summary, 'shopName', x.name)), '[]'::jsonb)
  into v
  from (
    select s.name, private.month_summary(s.id, v_from, v_to) as summary,
           (select array_agg(t.token) from public.device_tokens t where t.user_id = s.owner_id and t.audience = 'merchant') as tokens
    from public.shops s
    where s.status = 'approved' and s.owner_active
  ) x
  where x.tokens is not null and (x.summary ->> 'views')::int + (x.summary ->> 'impressions')::int > 0;
  return jsonb_build_object('month', v_key, 'items', v);
end $$;

create function private.dispatch_monthly_reports() returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform net.http_post(
    url := (select value from private.settings where key = 'functions_url') || '/push',
    body := jsonb_build_object('action', 'run_monthly_reports'),
    headers := jsonb_build_object('Content-Type', 'application/json',
                                  'x-cron-secret', (select value from private.settings where key = 'cron_secret')),
    timeout_milliseconds := 60000
  );
end $$;

do $$
begin
  begin
    -- Her ayın 1'i 10:00 (Türkiye) = 07:00 UTC
    perform cron.schedule('monthly-merchant-reports', '0 7 1 * *', 'select private.dispatch_monthly_reports()');
  exception when others then
    raise notice 'pg_cron görevi eklenemedi: %', sqlerrm;
  end;
end $$;

-- Esnafın kampanya ve aylık rapor bildirimine dokununca açılacak sayfalar (yönetim panelindeki bağlantı doğrulaması)
create or replace function private.v_link(p_type text, p_value text) returns text
language plpgsql immutable as $$
declare
  v text := nullif(btrim(coalesce(p_value, '')), '');
begin
  if p_type not in ('none', 'campaign', 'shop', 'url', 'route') then perform private.verr('linkType', 'Geçersiz bağlantı türü'); end if;
  if p_type = 'none' then return null; end if;
  if v is null then perform private.verr('linkValue', 'Bağlantı hedefini girin'); end if;
  if p_type = 'campaign' and v !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    perform private.verr('linkValue', 'Geçerli bir kampanya seçin');
  elsif p_type = 'shop' and v !~ '^[A-Za-z0-9-]{2,120}$' then
    perform private.verr('linkValue', 'Geçerli bir işletme seçin');
  elsif p_type = 'url' and v !~* '^https?://[^\s]{3,}$' then
    perform private.verr('linkValue', 'Adres http:// veya https:// ile başlamalı');
  elsif p_type = 'route' and v !~ '^/(shops|account|faq|map|favorites|alerts|merchant/(campaigns|stats|shop|subscription))?$' then
    perform private.verr('linkValue', 'Geçersiz uygulama sayfası');
  end if;
  return v;
end $$;

-- -------------------------------------------------------------------------------------
-- 6. Yetkiler
-- -------------------------------------------------------------------------------------
revoke execute on function
  public.merchant_set_live_note(text),
  public.merchant_monthly_report(date),
  public.svc_monthly_reports()
from public, anon, authenticated;

grant execute on function public.merchant_set_live_note(text), public.merchant_monthly_report(date) to authenticated;
grant execute on function public.svc_monthly_reports() to service_role;

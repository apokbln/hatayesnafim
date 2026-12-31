-- ============================================================================
-- Hatay Esnafım: kampanya özeti bildirimi
--   * Yalnızca aktif takibi / alarmı OLMAYAN müşteri telefonlarına (üye veya misafir) gider.
--   * Saat 18:00'de (Türkiye), son özetten beri yeni kampanya varsa ve en az digest_gap_days gün geçtiyse.
--   * Tek kampanya: kampanyanın kendisi. Birden fazla: özet, ana sayfayı açar.
--   * Mevcut zamanlanmış mesaj sistemi gönderir; panelde Bildirim geçmişinde görünür.
--   * Panel → özellik anahtarları → "Kampanya özeti bildirimi" ile açılır / kapatılır. KAPALI kurulur.
-- ============================================================================
begin;

-- Canlıda zaten var (elle eklenmişti), projedeki dosyalarda yoktu: kampanya / duyuru bildirimi tercihi
alter table public.device_tokens add column if not exists marketing boolean not null default true;

alter table public.push_notifications drop constraint push_notifications_audience_check;
alter table public.push_notifications add constraint push_notifications_audience_check
  check (audience in ('customers', 'merchants', 'all', 'merchants_active', 'merchants_expiring', 'merchants_expired', 'digest'));

insert into public.feature_flags (key, label, description, enabled, audience) values
  ('campaign_digest', 'Kampanya özeti bildirimi', 'Takibi ve alarmı olmayan müşterilere saat 18:00''de yeni kampanyaların özeti gönderilir', false, 'customers')
on conflict (key) do nothing;
insert into private.settings (key, value) values ('digest_gap_days', '2') on conflict (key) do nothing;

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
      -- Kampanya özeti: otomatik kampanya bildirimi alamayan müşteriler
      when 'digest' then t.audience = 'customer'
        and not exists (select 1 from public.deal_alerts a where a.client_key = t.client_key and a.is_active and a.kind <> 'follows')
        and not exists (select 1 from public.deal_alerts a join public.shop_follows f on f.client_key = a.client_key
                        where a.client_key = t.client_key and a.is_active and a.kind = 'follows')
      else false
    end
    -- Kampanya / duyuru bildirimini kapatan müşteriye hiçbir toplu bildirim gitmez
    and (t.audience <> 'customer' or t.marketing)
    and (nullif(p_district, '') is null or t.district = p_district)
    and (nullif(p_category, '') is null or t.category = p_category)
$$;

create function private.clip(p text, n int) returns text language sql immutable set search_path = '' as $$
  select case when char_length(p) > n then left(p, n - 1) || '…' else p end
$$;

-- p_since'ten beri yayına giren kampanyalardan bildirim metnini hazırlar (kampanya yoksa satır dönmez)
create function private.digest_content(p_since timestamptz) returns table (title text, body text, route text, campaign_count int)
language sql volatile set search_path = '' as $$
  with fresh as (
    select k.id, k.title, k.discount_percent as discount, s.id as shop_id, s.name as shop
    from public.campaigns k join public.shops s on s.id = k.shop_id
    where private.campaign_is_public(k, s) and coalesce(k.stock_left, 1) > 0 and k.ends_at > now() + interval '1 hour'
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

create function private.run_campaign_digest() returns text
language plpgsql security definer set search_path = '' as $$
declare
  v_last timestamptz; v_gap int; m record;
begin
  if not coalesce((select enabled from public.feature_flags where key = 'campaign_digest'), false) then return 'kapalı'; end if;
  v_gap := greatest(coalesce((select value::int from private.settings where key = 'digest_gap_days'), 2), 1);
  select max(created_at) into v_last from public.push_notifications where audience = 'digest' and status in ('scheduled', 'sending', 'sent');
  if v_last > now() - make_interval(days => v_gap) + interval '2 hours' then return 'erken'; end if;
  -- Panelden müşterilere az önce elle bildirim gittiyse üst üste gelmesin (kampanyalar ertesi günkü özete kalır)
  if exists (select 1 from public.push_notifications where channel = 'push' and audience in ('customers', 'all') and status = 'sent'
             and coalesce(sent_at, created_at) > now() - interval '4 hours') then return 'elle gönderim var'; end if;
  if cardinality(private.push_tokens('digest', null, null)) = 0 then return 'alıcı yok'; end if;
  select * into m from private.digest_content(greatest(coalesce(v_last, '-infinity'), now() - interval '4 days'));
  if m.title is null then return 'yeni kampanya yok'; end if;
  insert into public.push_notifications (channel, title, body, audience, route, status, scheduled_at)
  values ('push', m.title, m.body, 'digest', m.route, 'scheduled', now());
  return 'hazırlandı';
end $$;

revoke all on function private.clip(text, int), private.digest_content(timestamptz), private.run_campaign_digest() from public;

do $$ begin
  -- 15:00 UTC = 18:00 Türkiye
  perform cron.schedule('campaign-digest', '0 15 * * *', 'select private.run_campaign_digest()');
exception when others then raise notice 'pg_cron görevi eklenemedi: %', sqlerrm; end $$;
commit;

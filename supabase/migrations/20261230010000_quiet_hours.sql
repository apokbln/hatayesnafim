-- Gece sessizliği: 22:00-09:00 arasında (Türkiye saati) otomatik kampanya bildirimi gönderilmez.
-- Gece yayına giren kampanyalar sıraya kalır, sabah 09:00'da bildirilir (o saate kadar bitenler bildirilmez).
-- Panelden elle gönderilen / zamanlanan mesajlar etkilenmez.
create or replace function private.is_quiet_hour(p_at timestamptz default now()) returns boolean
language sql stable set search_path = '' as $$
  select (p_at at time zone 'Europe/Istanbul')::time >= time '22:00'
      or (p_at at time zone 'Europe/Istanbul')::time < time '09:00'
$$;

create or replace function private.dispatch_campaign_alerts() returns void
language plpgsql security definer set search_path = '' as $$
begin
  if private.is_quiet_hour() then return; end if;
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

revoke all on function private.is_quiet_hour(timestamptz) from public;

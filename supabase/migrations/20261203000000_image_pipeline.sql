-- =====================================================================================
-- Merkezi görsel hattı (Cloudflare R2)
--
--   İstemci (mobil / panel) görseli önce kendisi küçültür → "images" Edge Function'ı
--   yeniden boyutlandırır, EXIF'i uygular ve siler, sRGB'ye çevirir, WebP'ye adaptif sıkıştırır
--   → SHA-256 adıyla R2'ye yükler → burada storage_assets'e kaydeder.
--
--   Anahtar biçimi (CDN): campaigns/<sha256>.webp, logos/…, businesses/…, banners/…, thumbnails/…
--   Aynı içerik = aynı anahtar → tek kopya. Dosya adı içerikten türediği için CDN önbelleği "immutable".
--
--   Kayıt durumu tetikleyicilerle izlenir:
--     pending   → yüklendi, henüz bir kayda bağlanmadı (24 saat sonra silinir)
--     attached  → en az bir kampanya / işletme / banner kullanıyor
--     orphaned  → artık kimse kullanmıyor (24 saat sonra silinir)
--     deleting  → günlük temizlik R2'den siliyor
--
--   Bütçe (uygulama seviyesinde kota; Cloudflare faturasına güvenilmez):
--     0–5 GB normal · 5–7 GB panelde bilgi · 7–8 GB arşiv temizliği hızlanır
--     8–9 GB uyarı + sıkı temizlik · 9 GB ve üzeri yeni yükleme reddedilir
-- =====================================================================================

create table public.storage_assets (
  key text primary key,                                   -- campaigns/<hash>.webp
  kind text not null check (kind in ('campaign', 'logo', 'cover', 'banner', 'avatar', 'category', 'thumbnail')),
  url text not null check (char_length(url) <= 500),      -- herkese açık CDN adresi
  hash text not null check (hash ~ '^[0-9a-f]{64}$'),     -- çıktı dosyasının SHA-256'sı
  source_hash text check (source_hash ~ '^[0-9a-f]{64}$'),-- yüklenen dosyanın SHA-256'sı (işlemeden önce tekrar kontrolü)
  parent_key text references public.storage_assets (key) on delete cascade, -- küçük resim → ana görsel
  bytes int not null check (bytes > 0),
  width int,
  height int,
  shop_id uuid references public.shops (id) on delete set null,
  uploaded_by uuid references public.profiles (id) on delete set null,
  status text not null default 'pending' check (status in ('pending', 'attached', 'orphaned', 'deleting')),
  status_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

create index storage_assets_status_idx on public.storage_assets (status, status_at);
create index storage_assets_source_idx on public.storage_assets (kind, source_hash) where source_hash is not null;
create index storage_assets_uploader_idx on public.storage_assets (uploaded_by, created_at desc);
create index storage_assets_parent_idx on public.storage_assets (parent_key) where parent_key is not null;
create index shops_logo_path_idx on public.shops (logo_path) where logo_path is not null;
create index shops_cover_path_idx on public.shops (cover_path) where cover_path is not null;
create index banners_image_path_idx on public.banners (image_path) where image_path is not null;

alter table public.storage_assets enable row level security;
revoke all on public.storage_assets from anon, authenticated;

-- Ayarlar (GB). Panelden değiştirilebilir değil; gerektiğinde SQL ile güncellenir.
insert into private.settings (key, value) values
  ('storage_info_gb', '5'),
  ('storage_cleanup_gb', '7'),
  ('storage_warn_gb', '8'),
  ('storage_block_gb', '9'),
  ('storage_archive_days', '90'),     -- bitmiş kampanya görselleri bu kadar gün sonra silinir
  ('storage_uploads_per_hour', '60')  -- kullanıcı başına (yöneticiler 5 katı)
on conflict (key) do nothing;

create function private.setting_num(p_key text, p_default numeric) returns numeric
language sql stable security definer set search_path = '' as $$
  select coalesce((select value::numeric from private.settings where key = p_key), p_default)
$$;

-- -------------------------------------------------------------------------------------
-- Kullanım ve bütçe seviyesi
-- -------------------------------------------------------------------------------------
create function private.storage_usage() returns bigint
language sql stable security definer set search_path = '' as $$
  select coalesce(sum(bytes), 0)::bigint from public.storage_assets
$$;

-- normal | info | cleanup | warn | blocked
create function private.storage_level(p_bytes bigint) returns text
language sql stable security definer set search_path = '' as $$
  select case
    when p_bytes >= private.setting_num('storage_block_gb', 9) * 1073741824 then 'blocked'
    when p_bytes >= private.setting_num('storage_warn_gb', 8) * 1073741824 then 'warn'
    when p_bytes >= private.setting_num('storage_cleanup_gb', 7) * 1073741824 then 'cleanup'
    when p_bytes >= private.setting_num('storage_info_gb', 5) * 1073741824 then 'info'
    else 'normal'
  end
$$;

-- -------------------------------------------------------------------------------------
-- Kullanım takibi: bir anahtar hâlâ bir kayıtta geçiyor mu?
-- -------------------------------------------------------------------------------------
create function private.asset_in_use(p_key text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.campaigns where image_path = p_key)
      or exists (select 1 from public.shops where logo_path = p_key or cover_path = p_key)
      or exists (select 1 from public.banners where image_path = p_key)
$$;

-- Eski yollar bırakıldı, yeniler bağlandı: durumları güncelle (küçük resimler ana görseli izler)
create function private.assets_sync(p_old text[], p_new text[]) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_new text[] := array_remove(coalesce(p_new, '{}'), null);
  v_old text[] := array(select x from unnest(coalesce(p_old, '{}')) x where x is not null and not (x = any(v_new)));
begin
  if cardinality(v_new) > 0 then
    update public.storage_assets a set status = 'attached', status_at = now()
    where (a.key = any(v_new) or a.parent_key = any(v_new)) and a.status <> 'attached';
  end if;
  if cardinality(v_old) > 0 then
    update public.storage_assets a set status = 'orphaned', status_at = now()
    where (a.key = any(v_old) or a.parent_key = any(v_old)) and a.status = 'attached'
      and not private.asset_in_use(coalesce(a.parent_key, a.key));
  end if;
end $$;

create function private.campaigns_assets_sync() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform private.assets_sync(
    case when tg_op <> 'INSERT' then array[old.image_path] end,
    case when tg_op <> 'DELETE' then array[new.image_path] end);
  return null;
end $$;

create function private.shops_assets_sync() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform private.assets_sync(
    case when tg_op <> 'INSERT' then array[old.logo_path, old.cover_path] end,
    case when tg_op <> 'DELETE' then array[new.logo_path, new.cover_path] end);
  return null;
end $$;

create function private.banners_assets_sync() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform private.assets_sync(
    case when tg_op <> 'INSERT' then array[old.image_path] end,
    case when tg_op <> 'DELETE' then array[new.image_path] end);
  return null;
end $$;

create trigger campaigns_assets after insert or delete or update of image_path on public.campaigns
  for each row execute function private.campaigns_assets_sync();
create trigger shops_assets after insert or delete or update of logo_path, cover_path on public.shops
  for each row execute function private.shops_assets_sync();
create trigger banners_assets after insert or delete or update of image_path on public.banners
  for each row execute function private.banners_assets_sync();

-- URL istemciden alınmaz: R2 anahtarı ise adres kayıttan yazılır (sahte adres bağlanamaz)
create function private.asset_url(p_key text) returns text
language sql stable security definer set search_path = '' as $$
  select url from public.storage_assets where key = p_key
$$;

create function private.campaigns_asset_url() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.image_path is not null and (tg_op = 'INSERT' or new.image_path is distinct from old.image_path) then
    new.image_url := coalesce(private.asset_url(new.image_path), new.image_url);
  end if;
  return new;
end $$;

create function private.shops_asset_url() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.logo_path is not null and (tg_op = 'INSERT' or new.logo_path is distinct from old.logo_path) then
    new.logo_url := coalesce(private.asset_url(new.logo_path), new.logo_url);
  end if;
  if new.cover_path is not null and (tg_op = 'INSERT' or new.cover_path is distinct from old.cover_path) then
    new.cover_url := coalesce(private.asset_url(new.cover_path), new.cover_url);
  end if;
  return new;
end $$;

create function private.banners_asset_url() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.image_path is not null and (tg_op = 'INSERT' or new.image_path is distinct from old.image_path) then
    new.image_url := coalesce(private.asset_url(new.image_path), new.image_url);
  end if;
  return new;
end $$;

create trigger campaigns_asset_url before insert or update of image_path on public.campaigns
  for each row execute function private.campaigns_asset_url();
create trigger shops_asset_url before insert or update of logo_path, cover_path on public.shops
  for each row execute function private.shops_asset_url();
create trigger banners_asset_url before insert or update of image_path on public.banners
  for each row execute function private.banners_asset_url();

-- -------------------------------------------------------------------------------------
-- Bağlama doğrulaması: yeni R2 anahtarı (türü uygun, işletmenin veya ortak) ya da eski Storage yolu
-- -------------------------------------------------------------------------------------
create function private.image_path_ok(p_path text, p_kind text, p_shop uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select case
    when p_path is null then true
    -- Eski Supabase Storage yolları (geçiş dönemi)
    when p_kind in ('campaign', 'logo', 'cover') and p_path like 'shops/' || p_shop || '/%' then true
    when p_kind = 'banner' and p_path like 'content/%' then true
    -- R2: aynı türde kayıtlı görsel. Tekrar engelleme nedeniyle aynı dosya başka işletmeden gelmiş olabilir;
    -- görseller zaten herkese açık olduğundan bu bir sızıntı değildir.
    else exists (select 1 from public.storage_assets a where a.key = p_path and a.kind = p_kind and a.status <> 'deleting')
  end
$$;

-- Kampanya ve banner doğrulamasındaki eski yol kontrolünü yeni kontrolle değiştir.
-- Fonksiyonun tamamı kopyalanmaz (önceki migration'lardaki düzeltmeler korunur); beklenen satır yoksa migration durur.
do $$
declare
  v_def text;
  v_old text;
  v_new text;
begin
  v_def := pg_get_functiondef('private.apply_campaign_input(public.campaigns, jsonb, boolean)'::regprocedure);
  v_old := $q$v_path not like 'shops/' || c.shop_id || '/%'$q$;
  v_new := $q$not private.image_path_ok(v_path, 'campaign', c.shop_id)$q$;
  if position(v_old in v_def) = 0 then raise exception 'apply_campaign_input: görsel yolu kontrolü bulunamadı'; end if;
  execute replace(v_def, v_old, v_new);

  v_def := pg_get_functiondef('public.admin_save_banner(uuid, jsonb)'::regprocedure);
  v_old := $q$v_path not like 'content/%'$q$;
  v_new := $q$not private.image_path_ok(v_path, 'banner', null)$q$;
  if position(v_old in v_def) = 0 then raise exception 'admin_save_banner: görsel yolu kontrolü bulunamadı'; end if;
  execute replace(v_def, v_old, v_new);
end $$;

create or replace function public.merchant_set_shop_image(p_kind text, p_url text, p_path text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops := private.my_shop(true);
  v_old text;
begin
  if p_kind not in ('logo', 'cover') then perform private.verr('kind', 'Geçersiz görsel türü'); end if;
  if nullif(btrim(coalesce(p_path, '')), '') is null or nullif(btrim(coalesce(p_url, '')), '') is null
     or not private.image_path_ok(p_path, p_kind, s.id) then
    perform private.verr('image', 'Geçersiz görsel');
  end if;
  if p_kind = 'logo' then
    v_old := s.logo_path;
    update public.shops set logo_url = p_url, logo_path = p_path where id = s.id returning * into s;
  else
    v_old := s.cover_path;
    update public.shops set cover_url = p_url, cover_path = p_path where id = s.id returning * into s;
  end if;
  return jsonb_build_object('shop', private.j_managed_shop(s), 'orphanedImage', private.orphan_path(nullif(v_old, p_path)));
end $$;

-- Yalnızca eski Storage yolları istemciye "sil" diye döner; R2 görsellerini günlük temizlik siler.
create or replace function private.orphan_path(p_path text) returns text
language sql stable security definer set search_path = '' as $$
  select p_path where p_path is not null
    and (p_path like 'shops/%' or p_path like 'content/%')
    and not exists (select 1 from public.campaigns where image_path = p_path)
    and not exists (select 1 from public.shops where logo_path = p_path or cover_path = p_path)
    and not exists (select 1 from public.banners where image_path = p_path)
$$;

-- -------------------------------------------------------------------------------------
-- Edge Function (images) için servis fonksiyonları — yalnızca service_role
-- -------------------------------------------------------------------------------------

-- Yüklemeden önce: yetki, hız sınırı, bütçe ve aynı dosyanın daha önce işlenip işlenmediği
create function public.svc_image_prepare(p_user uuid, p_kind text, p_shop uuid, p_source_hash text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v public.profiles;
  v_shop uuid;
  v_usage bigint := private.storage_usage();
  v_limit int := private.setting_num('storage_uploads_per_hour', 60)::int;
  a public.storage_assets;
begin
  select * into v from public.profiles where id = p_user;
  if not found or not v.is_active then perform private.err(403, 'FORBIDDEN', 'Bu işlem için yetkiniz yok'); end if;
  if p_kind not in ('campaign', 'logo', 'cover', 'banner', 'avatar', 'category') then
    perform private.verr('kind', 'Geçersiz görsel türü');
  end if;

  if p_kind in ('campaign', 'logo', 'cover') then
    if v.role = 'merchant' then
      select id into v_shop from public.shops where owner_id = p_user;
      if v_shop is null then perform private.err(403, 'FORBIDDEN', 'Önce işletme bilgilerinizi tamamlayın'); end if;
    elsif v.role = 'admin' and private.has_perm(coalesce(v.admin_role, 'super'), 'moderation') then
      v_shop := p_shop; -- yönetici bir işletme adına yükleyebilir (isteğe bağlı)
    else
      perform private.err(403, 'FORBIDDEN', 'Bu işlem için yetkiniz yok');
    end if;
  elsif p_kind in ('banner', 'category') then
    if not (v.role = 'admin' and private.has_perm(coalesce(v.admin_role, 'super'), 'super')) then
      perform private.err(403, 'FORBIDDEN', 'Bu işlem için yetkiniz yok');
    end if;
  end if;

  if (select count(*) from public.storage_assets where uploaded_by = p_user and created_at > now() - interval '1 hour' and parent_key is null)
     >= v_limit * (case when v.role = 'admin' then 5 else 1 end) then
    perform private.err(429, 'RATE_LIMITED', 'Çok fazla görsel yüklediniz. Lütfen biraz sonra tekrar deneyin.');
  end if;

  -- Aynı dosya daha önce işlendiyse yeniden işlemeye gerek yok (bütçe dolu olsa bile yeni yer kaplamaz)
  if p_source_hash is not null then
    select * into a from public.storage_assets
    where kind = p_kind and source_hash = p_source_hash and status <> 'deleting'
    order by created_at desc limit 1;
    if found then
      if a.status = 'orphaned' then
        update public.storage_assets set status = 'pending', status_at = now() where key = a.key or parent_key = a.key;
      end if;
      return jsonb_build_object('shopId', v_shop, 'existing', private.j_asset(a));
    end if;
  end if;

  if private.storage_level(v_usage) = 'blocked' then
    perform private.err(507, 'STORAGE_FULL', 'Görsel depolama alanı geçici olarak dolu. Lütfen daha sonra tekrar deneyin.');
  end if;
  return jsonb_build_object('shopId', v_shop, 'existing', null, 'level', private.storage_level(v_usage));
end $$;

create function private.j_asset(a public.storage_assets) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'url', a.url, 'publicId', a.key, 'kind', a.kind, 'bytes', a.bytes, 'width', a.width, 'height', a.height,
    'thumbUrl', (select t.url from public.storage_assets t where t.parent_key = a.key limit 1)
  )
$$;

-- İşlenmiş dosya R2'ye yüklendikten sonra kayıt (aynı anahtar varsa canlandırılır)
create function public.svc_image_register(
  p_user uuid, p_kind text, p_shop uuid, p_key text, p_url text, p_hash text, p_source_hash text,
  p_bytes int, p_width int, p_height int, p_parent text default null
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  a public.storage_assets;
begin
  insert into public.storage_assets as t (key, kind, url, hash, source_hash, parent_key, bytes, width, height, shop_id, uploaded_by)
  values (p_key, p_kind, p_url, p_hash, p_source_hash, p_parent, p_bytes, p_width, p_height, p_shop, p_user)
  on conflict (key) do update set
    status = case when t.status = 'attached' then 'attached' else 'pending' end,
    status_at = case when t.status = 'attached' then t.status_at else now() end,
    source_hash = coalesce(t.source_hash, excluded.source_hash)
  returning * into a;
  -- Zaten bir kayıtta kullanılıyorsa (ör. aynı afiş ikinci kez yüklendi) bağlı say
  if a.status = 'pending' and private.asset_in_use(coalesce(a.parent_key, a.key)) then
    update public.storage_assets set status = 'attached', status_at = now() where key = a.key returning * into a;
  end if;
  return private.j_asset(a);
end $$;

-- Günlük temizlik: silinecek anahtarları "deleting" olarak işaretleyip döndürür
create function public.svc_storage_cleanup_claim(p_limit int default 500) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_usage bigint := private.storage_usage();
  v_level text := private.storage_level(v_usage);
  v_days int := case v_level
    when 'blocked' then 7 when 'warn' then 14 when 'cleanup' then 30
    else private.setting_num('storage_archive_days', 90)::int end;
  v_archived int;
  v_keys text[];
begin
  -- 1) Arşiv: uzun süre önce bitmiş kampanyaların R2 görselleri kayıttan çıkarılır (tetikleyici "orphaned" yapar;
  --    aynı görseli kullanan güncel bir kampanya/işletme varsa görsel korunur)
  with old as (
    update public.campaigns c set image_url = null, image_path = null
    where c.ends_at < now() - make_interval(days => v_days)
      and c.image_path in (select key from public.storage_assets where kind = 'campaign')
    returning 1
  ) select count(*) into v_archived from old;

  -- 2) Bağlanmamış (24 saat) ve artık kullanılmayan (24 saat) görseller + yarıda kalmış silmeler (1 saat)
  with picked as (
    select a.key from public.storage_assets a
    where a.parent_key is null and (
      (a.status in ('pending', 'orphaned') and a.status_at < now() - interval '24 hours'
        and not private.asset_in_use(a.key))
      or (a.status = 'deleting' and a.status_at < now() - interval '1 hour')
    )
    order by a.status_at
    limit greatest(1, least(p_limit, 1000))
    for update skip locked
  ), marked as (
    update public.storage_assets a set status = 'deleting', status_at = now()
    where a.key in (select key from picked) or a.parent_key in (select key from picked)
    returning a.key
  ) select coalesce(array_agg(key), '{}') into v_keys from marked;

  return jsonb_build_object('keys', to_jsonb(v_keys), 'archivedCampaigns', v_archived,
                            'level', v_level, 'usageBytes', v_usage, 'archiveDays', v_days);
end $$;

create function public.svc_storage_cleanup_finish(p_deleted text[], p_failed text[], p_summary jsonb) returns void
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.storage_assets where key = any(coalesce(p_deleted, '{}')) and status = 'deleting';
  update public.storage_assets set status = 'orphaned', status_at = now()
  where key = any(coalesce(p_failed, '{}')) and status = 'deleting';
  insert into private.settings (key, value)
  values ('storage_last_cleanup', (coalesce(p_summary, '{}'::jsonb)
    || jsonb_build_object('at', now(), 'deleted', cardinality(coalesce(p_deleted, '{}')),
                          'failed', cardinality(coalesce(p_failed, '{}')), 'usageBytes', private.storage_usage()))::text)
  on conflict (key) do update set value = excluded.value;
end $$;

-- -------------------------------------------------------------------------------------
-- Yönetim paneli: depolama durumu
-- -------------------------------------------------------------------------------------
create function public.admin_storage_overview() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_usage bigint := private.storage_usage();
begin
  perform private.require_perm('any');
  return jsonb_build_object(
    'usageBytes', v_usage,
    'level', private.storage_level(v_usage),
    'limits', jsonb_build_object(
      'infoGb', private.setting_num('storage_info_gb', 5),
      'cleanupGb', private.setting_num('storage_cleanup_gb', 7),
      'warnGb', private.setting_num('storage_warn_gb', 8),
      'blockGb', private.setting_num('storage_block_gb', 9),
      'archiveDays', private.setting_num('storage_archive_days', 90)),
    'totalCount', (select count(*) from public.storage_assets),
    'byKind', coalesce((select jsonb_agg(jsonb_build_object('kind', kind, 'count', n, 'bytes', b, 'avgBytes', b / greatest(n, 1)) order by b desc)
                        from (select kind, count(*) n, sum(bytes)::bigint b from public.storage_assets group by kind) k), '[]'::jsonb),
    'byStatus', coalesce((select jsonb_object_agg(status, jsonb_build_object('count', n, 'bytes', b))
                          from (select status, count(*) n, sum(bytes)::bigint b from public.storage_assets group by status) s), '{}'::jsonb),
    'uploads7d', (select count(*) from public.storage_assets where created_at > now() - interval '7 days' and parent_key is null),
    'lastCleanup', (select value::jsonb from private.settings where key = 'storage_last_cleanup')
  );
end $$;

-- -------------------------------------------------------------------------------------
-- Zamanlama: her gün 03:30 (Türkiye) = 00:30 UTC
-- -------------------------------------------------------------------------------------
create function private.dispatch_storage_cleanup() returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform net.http_post(
    url := (select value from private.settings where key = 'functions_url') || '/images',
    body := jsonb_build_object('action', 'cleanup'),
    headers := jsonb_build_object('Content-Type', 'application/json',
                                  'x-cron-secret', (select value from private.settings where key = 'cron_secret')),
    timeout_milliseconds := 60000
  );
end $$;

do $$
begin
  begin
    perform cron.schedule('storage-cleanup', '30 0 * * *', 'select private.dispatch_storage_cleanup()');
  exception when others then
    raise notice 'pg_cron görevi eklenemedi: %', sqlerrm;
  end;
end $$;

-- -------------------------------------------------------------------------------------
-- Yetkiler
-- -------------------------------------------------------------------------------------
revoke execute on function
  public.svc_image_prepare(uuid, text, uuid, text),
  public.svc_image_register(uuid, text, uuid, text, text, text, text, int, int, int, text),
  public.svc_storage_cleanup_claim(int),
  public.svc_storage_cleanup_finish(text[], text[], jsonb),
  public.admin_storage_overview()
from public, anon, authenticated;

grant execute on function
  public.svc_image_prepare(uuid, text, uuid, text),
  public.svc_image_register(uuid, text, uuid, text, text, text, text, int, int, int, text),
  public.svc_storage_cleanup_claim(int),
  public.svc_storage_cleanup_finish(text[], text[], jsonb)
to service_role;

grant execute on function public.admin_storage_overview() to authenticated;

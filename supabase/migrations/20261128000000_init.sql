-- =====================================================================================
-- Hatay Mobil Esnafım — Supabase şeması (MongoDB + Express API'nin yerini alır)
--
-- Mimari:
--   * Tablolar `public` şemasında, hepsinde RLS açık ve HİÇ politika yok → istemci tablolara
--     doğrudan erişemez. Tüm okuma/yazma, aşağıdaki SECURITY DEFINER RPC fonksiyonlarıyla yapılır
--     (eski Express uç noktalarının birebir karşılığı; aynı JSON şekillerini döndürür).
--   * Yardımcılar `private` şemasında (PostgREST tarafından dışarı açılmaz).
--   * Kimlik: Supabase Auth (auth.users) + public.profiles (rol, aktiflik, koşul onayı).
--   * Görseller: Storage "images" kovası (herkese açık okuma, esnaf yalnızca kendi klasörüne yazar).
--   * Hatalar: RAISE ... ERRCODE 'PT4xx' → PostgREST HTTP durum kodunu ayarlar;
--     DETAIL = makine kodu (ör. CAMPAIGN_LIMIT), HINT = form alanı.
-- =====================================================================================

create extension if not exists pgcrypto with schema extensions;

create schema if not exists private;
revoke all on schema private from public;
grant usage on schema private to anon, authenticated, service_role;

-- -------------------------------------------------------------------------------------
-- Türler
-- -------------------------------------------------------------------------------------
create type public.user_role as enum ('customer', 'merchant', 'admin');
create type public.shop_status as enum ('pending', 'approved', 'rejected', 'suspended');
create type public.payment_status as enum ('pending', 'paid', 'failed', 'refunded');
create type public.report_status as enum ('open', 'resolved', 'dismissed');

-- -------------------------------------------------------------------------------------
-- Saf yardımcılar (tablolardan önce: üretilen kolonlarda kullanılıyor)
-- -------------------------------------------------------------------------------------

-- Türkçe harf + büyük/küçük harf duyarsız karşılaştırma için katlama: "İskenderun" → "iskenderun", "Künefe" → "kunefe"
create function private.tr_fold(t text) returns text
language sql immutable parallel safe
as $$ select lower(translate(coalesce(t, ''), 'ÇĞİIÖŞÜÂÎÛçğıöşüâîû', 'cgiiosuaiucgiosuaiu')) $$;

create function private.tr_slug(t text) returns text
language sql immutable parallel safe
as $$ select trim(both '-' from regexp_replace(private.tr_fold(t), '[^a-z0-9]+', '-', 'g')) $$;

-- -------------------------------------------------------------------------------------
-- Sabit listeler (eski backend/src/config/constants.js)
-- -------------------------------------------------------------------------------------
create table public.districts (
  key text primary key,
  label text not null,
  sort smallint not null
);

create table public.categories (
  key text primary key,
  label text not null,
  icon text not null,
  sort smallint not null
);

create table public.report_reasons (
  key text primary key,
  label text not null,
  sort smallint not null
);

insert into public.districts (key, label, sort) values
  ('antakya', 'Antakya', 1), ('altinozu', 'Altınözü', 2), ('arsuz', 'Arsuz', 3), ('belen', 'Belen', 4),
  ('defne', 'Defne', 5), ('dortyol', 'Dörtyol', 6), ('erzin', 'Erzin', 7), ('hassa', 'Hassa', 8),
  ('iskenderun', 'İskenderun', 9), ('kirikhan', 'Kırıkhan', 10), ('kumlu', 'Kumlu', 11), ('payas', 'Payas', 12),
  ('reyhanli', 'Reyhanlı', 13), ('samandag', 'Samandağ', 14), ('yayladagi', 'Yayladağı', 15);

insert into public.categories (key, label, icon, sort) values
  ('gida-market', 'Gıda / Market', 'shopping_cart', 1),
  ('kasap-manav', 'Kasap / Manav', 'set_meal', 2),
  ('firin-tatli', 'Fırın / Tatlıcı', 'bakery_dining', 3),
  ('kafe-restoran', 'Kafe / Restoran', 'restaurant', 4),
  ('giyim', 'Giyim / Ayakkabı', 'checkroom', 5),
  ('elektronik', 'Elektronik / Telefon', 'devices', 6),
  ('kozmetik', 'Kozmetik / Kişisel Bakım', 'spa', 7),
  ('ev-yasam', 'Ev / Yaşam', 'chair', 8),
  ('hizmet', 'Hizmet', 'handyman', 9),
  ('diger', 'Diğer', 'storefront', 10);

insert into public.report_reasons (key, label, sort) values
  ('misleading', 'Yanıltıcı fiyat veya indirim', 1),
  ('inappropriate', 'Uygunsuz içerik veya görsel', 2),
  ('fraud', 'Dolandırıcılık şüphesi', 3),
  ('wrong_info', 'Yanlış adres veya iletişim bilgisi', 4),
  ('closed', 'İşletme kapanmış', 5),
  ('other', 'Diğer', 6);

-- Uygulama ayarları (eski .env: SUBSCRIPTION_PRICE_TRY, SUPPORT_*, LEGAL_VERSION ...). Tek satır.
create table public.app_config (
  id boolean primary key default true check (id),
  subscription_price_try numeric(12, 2) not null default 0,
  subscription_period_days int not null default 30,
  trial_days int not null default 14,
  max_campaign_days int not null default 45,
  max_active_campaigns int not null default 10,
  support_phone text,
  support_whatsapp text,
  support_email text,
  legal_version text not null default '2026-11-22',
  legal_base_url text,
  min_app_version text not null default '0.1.0',
  updated_at timestamptz not null default now()
);

insert into public.app_config (subscription_price_try, support_phone, support_whatsapp, support_email)
values (250, '05358577789', '905358577789', 'destek@hatayesnafim.com');

-- Sunucu tarafı gizli değerler (misafir IP özetinde tuz). Hiçbir role açık değil.
create table private.settings (
  key text primary key,
  value text not null
);
insert into private.settings (key, value) values ('salt', encode(extensions.gen_random_bytes(32), 'hex'));

-- -------------------------------------------------------------------------------------
-- Ana tablolar
-- -------------------------------------------------------------------------------------
create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  name text not null check (char_length(name) between 1 and 80),
  email text not null,
  phone text,
  role public.user_role not null default 'customer',
  is_active boolean not null default true,
  -- Admin geçici şifre atadığında true; kullanıcı yeni şifre belirleyince (auth.users tetikleyicisi) false olur
  must_change_password boolean not null default false,
  terms_version text,
  terms_accepted_at timestamptz,
  last_login_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  search_text text generated always as (private.tr_fold(name || ' ' || email || ' ' || coalesce(phone, ''))) stored
);
create index profiles_role_created_idx on public.profiles (role, created_at desc);

create table public.shops (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null unique references public.profiles (id) on delete cascade, -- 1 esnaf = 1 işletme
  name text not null check (char_length(name) between 2 and 80),
  slug text not null unique,
  description text check (char_length(description) <= 500),
  category text not null references public.categories (key),
  district text not null references public.districts (key),
  neighborhood text check (char_length(neighborhood) <= 60),
  address text not null check (char_length(address) between 10 and 300),
  phone text not null,
  whatsapp text,
  logo_url text,
  logo_path text,
  cover_url text,
  cover_path text,
  status public.shop_status not null default 'pending',
  status_reason text check (char_length(status_reason) <= 300),
  reviewed_at timestamptz,
  reviewed_by uuid references public.profiles (id) on delete set null,
  -- Admin esnafın hesabını kapatırsa false: işletme ve kampanyaları yayından kalkar
  owner_active boolean not null default true,
  -- Abonelik bitişinin TEK doğruluk kaynağı (null = hiç başlamamış)
  subscription_ends_at timestamptz,
  subscription_extended_at timestamptz,
  subscription_extended_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  search_name text generated always as (private.tr_fold(name)) stored
);
create index shops_public_idx on public.shops (district, category, name) where status = 'approved' and owner_active;
create index shops_status_created_idx on public.shops (status, created_at desc);
create index shops_subscription_idx on public.shops (subscription_ends_at);

-- Not: MongoDB'deki "shopInfo" kopyası (denormalizasyon) artık gerekmiyor; kampanyalar işletmeyle
-- indeksli JOIN ile okunur. Böylece senkron hook'larına ve tutarsızlık riskine gerek kalmadı.
create table public.campaigns (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops (id) on delete cascade,
  title text not null check (char_length(title) between 3 and 100),
  description text check (char_length(description) <= 1000),
  old_price numeric(12, 2) check (old_price between 0 and 1000000),
  new_price numeric(12, 2) check (new_price between 0 and 1000000),
  unit text check (char_length(unit) <= 20),
  discount_percent smallint generated always as (
    case when old_price > 0 and new_price is not null then round((old_price - new_price) / old_price * 100)::smallint end
  ) stored,
  image_url text,
  image_path text,
  starts_at timestamptz not null default now(),
  ends_at timestamptz not null,
  is_published boolean not null default true,
  is_hidden_by_admin boolean not null default false,
  view_count int not null default 0,
  call_count int not null default 0,
  whatsapp_count int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  search_text text generated always as (private.tr_fold(title || ' ' || coalesce(description, ''))) stored,
  constraint campaigns_dates_chk check (ends_at > starts_at),
  constraint campaigns_price_pair_chk check ((old_price is null) = (new_price is null)),
  constraint campaigns_price_order_chk check (new_price is null or new_price < old_price)
);
-- Müşteri akışı: yayındaki kampanyalar (kısmi indeksler küçük kalır)
create index campaigns_feed_new_idx on public.campaigns (created_at desc) where is_published and not is_hidden_by_admin;
create index campaigns_feed_ending_idx on public.campaigns (ends_at) where is_published and not is_hidden_by_admin;
create index campaigns_shop_idx on public.campaigns (shop_id, created_at desc);
create index campaigns_image_path_idx on public.campaigns (image_path) where image_path is not null;

-- Abonelik ödemeleri (geçmiş/muhasebe). İşletme silinse de kayıt kalır (shop_name kopyası).
create table public.payments (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid references public.shops (id) on delete set null,
  shop_name text,
  amount numeric(12, 2) not null check (amount >= 0),
  currency text not null default 'TRY',
  period_days int not null default 30,
  provider text not null default 'manual' check (provider in ('manual', 'iyzico', 'paytr')),
  provider_ref text,
  status public.payment_status not null default 'pending',
  covered_from timestamptz,
  covered_to timestamptz,
  paid_at timestamptz,
  created_by uuid references public.profiles (id) on delete set null,
  note text check (char_length(note) <= 300),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index payments_shop_idx on public.payments (shop_id, created_at desc);
create index payments_created_idx on public.payments (created_at desc);
create index payments_paid_idx on public.payments (paid_at) where status = 'paid';

create table public.reports (
  id uuid primary key default gen_random_uuid(),
  target_type text not null check (target_type in ('campaign', 'shop')),
  campaign_id uuid references public.campaigns (id) on delete set null,
  shop_id uuid references public.shops (id) on delete set null,
  campaign_title text,
  shop_name text,
  reason text not null references public.report_reasons (key),
  note text check (char_length(note) <= 500),
  reporter_id uuid references public.profiles (id) on delete set null,
  reporter_key text,
  status public.report_status not null default 'open',
  admin_note text check (char_length(admin_note) <= 300),
  resolved_by uuid references public.profiles (id) on delete set null,
  resolved_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index reports_status_idx on public.reports (status, created_at desc);
create index reports_dedupe_idx on public.reports (reporter_key, shop_id, campaign_id, created_at desc);

-- İşletme başına günlük sayaçlar (kişisel veri yok). day: Türkiye saatine göre.
create table public.daily_stats (
  shop_id uuid not null references public.shops (id) on delete cascade,
  day date not null,
  campaign_views int not null default 0,
  shop_views int not null default 0,
  calls int not null default 0,
  whatsapps int not null default 0,
  primary key (shop_id, day)
);

-- Uygulama hata kayıtları (kendi çökme takibimiz). Aynı hata → sayaç artar.
create table public.client_errors (
  id uuid primary key default gen_random_uuid(),
  fingerprint text not null unique,
  message text not null check (char_length(message) <= 1000),
  stack text check (char_length(stack) <= 6000),
  context text check (char_length(context) <= 300),
  fatal boolean not null default false,
  platform text check (char_length(platform) <= 20),
  app_version text check (char_length(app_version) <= 30),
  count int not null default 1,
  first_seen_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  resolved boolean not null default false
);
create index client_errors_last_seen_idx on public.client_errors (resolved, last_seen_at desc);

-- FCM cihaz kayıtları (misafir cihazlar da: user_id null)
create table public.device_tokens (
  token text primary key check (char_length(token) between 20 and 4096),
  platform text not null check (platform in ('android', 'ios')),
  user_id uuid references public.profiles (id) on delete set null,
  audience text not null default 'customer' check (audience in ('customer', 'merchant')),
  district text references public.districts (key) on delete set null,
  last_seen_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);
create index device_tokens_audience_idx on public.device_tokens (audience, district);
create index device_tokens_user_idx on public.device_tokens (user_id) where user_id is not null;

create table public.push_notifications (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(title) <= 65),
  body text not null check (char_length(body) <= 240),
  audience text not null check (audience in ('customers', 'merchants', 'all')),
  district text references public.districts (key) on delete set null,
  route text,
  target_count int not null default 0,
  success_count int not null default 0,
  failure_count int not null default 0,
  sent_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now()
);
create index push_notifications_created_idx on public.push_notifications (created_at desc);

-- Tekrar sayımı önleme (görüntülenme / arama) ve basit hız sınırı — eski bellek içi filtrelerin kalıcı hâli
create table private.event_dedupe (
  key text primary key,
  expires_at timestamptz not null
);
create table private.rate_limits (
  key text primary key,
  window_start timestamptz not null,
  count int not null
);

-- -------------------------------------------------------------------------------------
-- RLS: hepsi açık, politika yok → doğrudan tablo erişimi kapalı (yalnızca RPC + service_role)
-- -------------------------------------------------------------------------------------
alter table public.districts enable row level security;
alter table public.categories enable row level security;
alter table public.report_reasons enable row level security;
alter table public.app_config enable row level security;
alter table public.profiles enable row level security;
alter table public.shops enable row level security;
alter table public.campaigns enable row level security;
alter table public.payments enable row level security;
alter table public.reports enable row level security;
alter table public.daily_stats enable row level security;
alter table public.client_errors enable row level security;
alter table public.device_tokens enable row level security;
alter table public.push_notifications enable row level security;

revoke all on all tables in schema public from anon, authenticated;
revoke all on all tables in schema private from anon, authenticated;

-- -------------------------------------------------------------------------------------
-- Tetikleyiciler
-- -------------------------------------------------------------------------------------
create function private.touch_updated_at() returns trigger
language plpgsql as $$
begin
  new.updated_at := now();
  return new;
end $$;

create trigger profiles_touch before update on public.profiles for each row execute function private.touch_updated_at();
create trigger shops_touch before update on public.shops for each row execute function private.touch_updated_at();
create trigger payments_touch before update on public.payments for each row execute function private.touch_updated_at();
create trigger reports_touch before update on public.reports for each row execute function private.touch_updated_at();
-- Sayaç artışları (görüntülenme vb.) updated_at'i değiştirmesin
create trigger campaigns_touch
  before update of title, description, old_price, new_price, unit, image_url, image_path, starts_at, ends_at, is_published, is_hidden_by_admin
  on public.campaigns for each row execute function private.touch_updated_at();

-- Benzersiz slug: "kunefeci-ali-usta-4f2a"
create function private.shops_slug() returns trigger
language plpgsql as $$
begin
  if tg_op = 'INSERT' or new.name is distinct from old.name then
    new.slug := nullif(private.tr_slug(new.name), '') || '-' || right(replace(new.id::text, '-', ''), 4);
    if new.slug is null then
      new.slug := 'isletme-' || right(replace(new.id::text, '-', ''), 6);
    end if;
  end if;
  return new;
end $$;
create trigger shops_slug before insert or update of name on public.shops for each row execute function private.shops_slug();

-- auth.users → profiles. Rol yalnızca app_metadata'dan okunur (onu sadece service_role yazabilir).
create function private.on_auth_user_created() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_role public.user_role := 'customer';
begin
  if new.raw_app_meta_data ->> 'role' in ('customer', 'merchant', 'admin') then
    v_role := (new.raw_app_meta_data ->> 'role')::public.user_role;
  end if;
  insert into public.profiles (id, name, email, phone, role, must_change_password)
  values (
    new.id,
    left(coalesce(nullif(trim(new.raw_user_meta_data ->> 'name'), ''), split_part(new.email, '@', 1)), 80),
    lower(coalesce(new.email, '')),
    nullif(trim(new.raw_user_meta_data ->> 'phone'), ''),
    v_role,
    coalesce((new.raw_app_meta_data ->> 'must_change_password')::boolean, false)
  );
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users for each row execute function private.on_auth_user_created();

-- Şifre değişince "geçici şifre" bayrağı kalkar; e-posta değişince profile yansır.
create function private.on_auth_user_updated() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.encrypted_password is distinct from old.encrypted_password then
    update public.profiles set must_change_password = false where id = new.id and must_change_password;
  end if;
  if new.email is distinct from old.email then
    update public.profiles set email = lower(coalesce(new.email, '')) where id = new.id;
  end if;
  return new;
end $$;
create trigger on_auth_user_updated after update of encrypted_password, email on auth.users
  for each row execute function private.on_auth_user_updated();

-- -------------------------------------------------------------------------------------
-- Hata ve doğrulama yardımcıları
-- -------------------------------------------------------------------------------------
create function private.err(p_status int, p_code text, p_message text) returns void
language plpgsql as $$
begin
  raise exception using errcode = 'PT' || p_status::text, message = p_message, detail = p_code;
end $$;

create function private.verr(p_field text, p_message text) returns void
language plpgsql as $$
begin
  raise exception using errcode = 'PT400', message = p_message, detail = 'VALIDATION_ERROR', hint = coalesce(p_field, '');
end $$;

create function private.cfg() returns public.app_config
language sql stable as $$ select * from public.app_config where id $$;

-- Metin alanı: kırpar, boşsa null döner; zorunluluk ve uzunluk kontrolü
create function private.v_text(p_value text, p_field text, p_min int, p_max int, p_min_message text default null)
returns text
language plpgsql immutable as $$
declare
  v text := nullif(btrim(coalesce(p_value, '')), '');
begin
  if v is null then
    if p_min > 0 then perform private.verr(p_field, coalesce(p_min_message, 'Bu alan zorunludur')); end if;
    return null;
  end if;
  if char_length(v) < p_min then perform private.verr(p_field, coalesce(p_min_message, 'En az ' || p_min || ' karakter girin')); end if;
  if char_length(v) > p_max then perform private.verr(p_field, 'En fazla ' || p_max || ' karakter girebilirsiniz'); end if;
  return v;
end $$;

-- "0532 123 45 67", "(0532) 123-45-67" → "05321234567"
create function private.v_phone(p_value text, p_field text, p_mobile boolean, p_required boolean)
returns text
language plpgsql immutable as $$
declare
  v text := regexp_replace(coalesce(p_value, ''), '[\s()-]', '', 'g');
begin
  if v = '' then
    if p_required then
      perform private.verr(p_field, case when p_mobile then 'Geçerli bir cep telefonu girin (05XX XXX XX XX)' else 'Geçerli bir telefon numarası girin' end);
    end if;
    return null;
  end if;
  if p_mobile and v !~ '^(\+90|0)?5\d{9}$' then
    perform private.verr(p_field, 'Geçerli bir cep telefonu girin (05XX XXX XX XX)');
  elsif not p_mobile and v !~ '^(\+90|0)?[2-5]\d{9}$' then
    perform private.verr(p_field, 'Geçerli bir telefon numarası girin');
  end if;
  return v;
end $$;

-- JSON gövdesinden metin değeri (null / yok → null)
create function private.jtext(p jsonb, k text) returns text
language sql immutable as $$ select case when jsonb_typeof(p -> k) in ('string', 'number', 'boolean') then p ->> k end $$;

create function private.page_meta(p_page int, p_limit int, p_total bigint) returns jsonb
language sql immutable as $$
  select jsonb_build_object('page', p_page, 'limit', p_limit, 'total', p_total, 'hasMore', p_page::bigint * p_limit < p_total)
$$;

create function private.clamp_page(p int) returns int language sql immutable as $$ select greatest(coalesce(p, 1), 1) $$;
create function private.clamp_limit(p int) returns int language sql immutable as $$ select least(greatest(coalesce(p, 20), 1), 50) $$;

-- Arama: kelimeler ayrı ayrı, hepsi geçmeli, Türkçe harf duyarsız, kısmi ("ali usta" → "Usta Ali Künefe")
create function private.search_words(q text) returns text[]
language sql immutable as $$
  select coalesce(array_agg(w order by i), '{}')
  from (
    select replace(replace(replace(private.tr_fold(w), '\', '\\'), '%', '\%'), '_', '\_') as w, i
    from regexp_split_to_table(btrim(coalesce(q, '')), '\s+') with ordinality as t(w, i)
    where w <> ''
    order by i
    limit 5
  ) x
$$;

create function private.matches_all(p_words text[], p_haystacks text[]) returns boolean
language sql immutable as $$
  select coalesce(cardinality(p_words), 0) = 0 or not exists (
    select 1 from unnest(p_words) w
    where not exists (select 1 from unnest(p_haystacks) h where h like '%' || w || '%')
  )
$$;

create function private.clean_keys(p text[]) returns text[]
language sql immutable as $$
  select nullif(array(select x from unnest(coalesce(p, '{}')) x where nullif(btrim(x), '') is not null), '{}')
$$;

-- -------------------------------------------------------------------------------------
-- Oturum / yetki yardımcıları
-- -------------------------------------------------------------------------------------
create function private.me() returns public.profiles
language plpgsql stable security definer set search_path = '' as $$
declare
  v public.profiles;
begin
  if auth.uid() is null then perform private.err(401, 'AUTH_REQUIRED', 'Oturum açmanız gerekiyor'); end if;
  select * into v from public.profiles where id = auth.uid();
  if not found then perform private.err(401, 'INVALID_TOKEN', 'Hesap bulunamadı'); end if;
  if not v.is_active then perform private.err(403, 'ACCOUNT_DISABLED', 'Hesabınız devre dışı bırakılmış'); end if;
  return v;
end $$;

create function private.require_admin() returns public.profiles
language plpgsql stable security definer set search_path = '' as $$
declare
  v public.profiles := private.me();
begin
  if v.role <> 'admin' then perform private.err(403, 'FORBIDDEN', 'Bu işlem için yetkiniz yok'); end if;
  return v;
end $$;

create function private.is_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin' and is_active)
$$;

-- Esnafın kendi işletmesi (storage politikalarında da kullanılır)
create function private.my_shop_id() returns uuid
language sql stable security definer set search_path = '' as $$
  select s.id from public.shops s join public.profiles p on p.id = s.owner_id
  where s.owner_id = auth.uid() and p.is_active and p.role = 'merchant'
$$;

create function private.my_shop(p_for_update boolean default false) returns public.shops
language plpgsql security definer set search_path = '' as $$
declare
  v_me public.profiles := private.me();
  v public.shops;
begin
  if v_me.role <> 'merchant' then perform private.err(403, 'FORBIDDEN', 'Bu işlem için yetkiniz yok'); end if;
  if p_for_update then
    select * into v from public.shops where owner_id = v_me.id for update;
  else
    select * into v from public.shops where owner_id = v_me.id;
  end if;
  if not found then perform private.err(404, 'SHOP_NOT_FOUND', 'Hesabınıza bağlı işletme bulunamadı'); end if;
  return v;
end $$;

create function private.require_approved(s public.shops) returns void
language plpgsql as $$
begin
  if s.status = 'approved' then return; end if;
  perform private.err(403, 'SHOP_NOT_APPROVED', case s.status
    when 'pending' then 'İşletmeniz henüz onaylanmadı. Onaylandıktan sonra kampanya ekleyebilirsiniz.'
    when 'rejected' then 'İşletme başvurunuz reddedildi. Bilgilerinizi güncelleyip tekrar başvurabilirsiniz.'
    else 'İşletmeniz askıya alındı. Detay için destek ile iletişime geçin.'
  end);
end $$;

-- Tekrar sayımı önleme anahtarı: giriş yapmışsa kullanıcı, değilse cihaz kimliği, o da yoksa IP özeti (IP saklanmaz)
create function private.client_key(p_client text) returns text
language plpgsql stable security definer set search_path = '' as $$
declare
  h json;
  ip text;
begin
  if auth.uid() is not null then return 'u:' || auth.uid(); end if;
  if nullif(btrim(coalesce(p_client, '')), '') is not null then
    return 'd:' || left(encode(extensions.digest(p_client, 'sha256'), 'hex'), 32);
  end if;
  begin
    h := nullif(current_setting('request.headers', true), '')::json;
  exception when others then
    h := null;
  end;
  ip := coalesce(h ->> 'cf-connecting-ip', btrim(split_part(h ->> 'x-forwarded-for', ',', 1)));
  if nullif(ip, '') is null then return null; end if;
  return 'ip:' || left(encode(extensions.hmac(ip, (select value from private.settings where key = 'salt'), 'sha256'), 'hex'), 32);
end $$;

-- Anahtar ilk kez mi görülüyor? (ttl boyunca tekrarları yok sayar)
create function private.first_time(p_key text, p_ttl interval) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  ok boolean;
begin
  if p_key is null then return true; end if;
  if random() < 0.01 then delete from private.event_dedupe where expires_at < now(); end if;
  insert into private.event_dedupe as d (key, expires_at) values (p_key, now() + p_ttl)
  on conflict (key) do update set expires_at = excluded.expires_at where d.expires_at < now()
  returning true into ok;
  return coalesce(ok, false);
end $$;

-- Basit hız sınırı (pencere başına en fazla p_max istek)
create function private.rate_limit(p_key text, p_max int, p_window interval, p_message text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare
  c int;
begin
  if p_key is null then return; end if;
  if random() < 0.01 then delete from private.rate_limits where window_start < now() - interval '1 day'; end if;
  insert into private.rate_limits as r (key, window_start, count) values (p_key, now(), 1)
  on conflict (key) do update set
    count = case when r.window_start < now() - p_window then 1 else r.count + 1 end,
    window_start = case when r.window_start < now() - p_window then now() else r.window_start end
  returning count into c;
  if c > p_max then
    perform private.err(429, 'RATE_LIMITED', coalesce(p_message, 'Çok fazla istek gönderildi, lütfen biraz bekleyin'));
  end if;
end $$;

-- Günlük sayaç (Türkiye saatine göre gün)
create function private.bump(p_shop uuid, p_field text) returns void
language sql security definer set search_path = '' as $$
  insert into public.daily_stats as d (shop_id, day, campaign_views, shop_views, calls, whatsapps)
  values (
    p_shop, (now() at time zone 'Europe/Istanbul')::date,
    (p_field = 'campaign_views')::int, (p_field = 'shop_views')::int, (p_field = 'calls')::int, (p_field = 'whatsapps')::int
  )
  on conflict (shop_id, day) do update set
    campaign_views = d.campaign_views + excluded.campaign_views,
    shop_views = d.shop_views + excluded.shop_views,
    calls = d.calls + excluded.calls,
    whatsapps = d.whatsapps + excluded.whatsapps
$$;

-- Görsel artık hiçbir kayıtta kullanılmıyorsa yolunu döndürür (istemci depodan siler)
create function private.orphan_path(p_path text) returns text
language sql stable security definer set search_path = '' as $$
  select p_path where p_path is not null
    and not exists (select 1 from public.campaigns where image_path = p_path)
    and not exists (select 1 from public.shops where logo_path = p_path or cover_path = p_path)
$$;

-- -------------------------------------------------------------------------------------
-- Görünürlük kuralları (abonelik bitince otomatik gizleme = sorgu filtresi, cron yok)
-- -------------------------------------------------------------------------------------
create function private.shop_is_public(s public.shops) returns boolean
language sql stable as $$
  select s.status = 'approved' and s.owner_active and coalesce(s.subscription_ends_at > now(), false)
$$;

create function private.campaign_is_public(c public.campaigns, s public.shops) returns boolean
language sql stable as $$
  select c.is_published and not c.is_hidden_by_admin and c.starts_at <= now() and c.ends_at > now()
    and private.shop_is_public(s)
$$;

-- -------------------------------------------------------------------------------------
-- JSON şekilleri (eski backend/src/utils/serializers.js — Flutter modelleri bu alanları kullanır)
-- -------------------------------------------------------------------------------------
create function private.j_sub(p_ends_at timestamptz) returns jsonb
language sql stable as $$
  select jsonb_build_object(
    'endsAt', p_ends_at,
    'isActive', coalesce(p_ends_at > now(), false),
    'daysLeft', case when p_ends_at > now() then ceil(extract(epoch from p_ends_at - now()) / 86400)::int else 0 end
  )
$$;

create function private.j_image(p_url text, p_path text) returns jsonb
language sql immutable as $$
  select case when p_url is null then null else jsonb_build_object('url', p_url, 'publicId', p_path) end
$$;

create function private.j_public_shop(s public.shops) returns jsonb
language sql stable as $$
  select jsonb_build_object(
    'id', s.id, 'name', s.name, 'slug', s.slug, 'description', s.description,
    'category', s.category, 'district', s.district, 'neighborhood', s.neighborhood,
    'address', s.address, 'phone', s.phone, 'whatsapp', s.whatsapp,
    'logoUrl', s.logo_url, 'coverUrl', s.cover_url
  )
$$;

create function private.j_managed_shop(s public.shops) returns jsonb
language sql stable security definer set search_path = '' as $$
  select private.j_public_shop(s) || jsonb_build_object(
    'logo', private.j_image(s.logo_url, s.logo_path),
    'cover', private.j_image(s.cover_url, s.cover_path),
    'status', s.status,
    'statusReason', s.status_reason,
    'reviewedAt', s.reviewed_at,
    'subscription', private.j_sub(s.subscription_ends_at),
    'owner', (
      select jsonb_build_object('id', p.id, 'name', p.name, 'email', p.email, 'phone', p.phone, 'isActive', p.is_active)
      from public.profiles p where p.id = s.owner_id
    ),
    'createdAt', s.created_at,
    'updatedAt', s.updated_at
  )
$$;

create function private.j_shop_summary(s public.shops) returns jsonb
language sql stable as $$
  select case when s.id is null then null else jsonb_build_object(
    'id', s.id, 'name', s.name, 'slug', s.slug, 'category', s.category, 'district', s.district,
    'logoUrl', s.logo_url, 'status', s.status, 'statusReason', s.status_reason,
    'subscription', private.j_sub(s.subscription_ends_at)
  ) end
$$;

create function private.campaign_status(c public.campaigns) returns text
language sql stable as $$
  select case
    when c.is_hidden_by_admin then 'hidden'
    when not c.is_published then 'unpublished'
    when c.ends_at <= now() then 'expired'
    when c.starts_at > now() then 'scheduled'
    else 'active'
  end
$$;

create function private.j_campaign(c public.campaigns, s public.shops) returns jsonb
language sql stable as $$
  select jsonb_build_object(
    'id', c.id, 'title', c.title, 'description', c.description,
    'oldPrice', c.old_price, 'newPrice', c.new_price, 'discountPercent', c.discount_percent, 'unit', c.unit,
    'image', private.j_image(c.image_url, c.image_path),
    'startsAt', c.starts_at, 'endsAt', c.ends_at,
    'isPublished', c.is_published, 'isHiddenByAdmin', c.is_hidden_by_admin,
    'status', private.campaign_status(c),
    'viewCount', c.view_count, 'callCount', c.call_count, 'whatsappCount', c.whatsapp_count,
    'createdAt', c.created_at,
    'shop', jsonb_build_object('id', s.id, 'name', s.name, 'slug', s.slug, 'logoUrl', s.logo_url, 'district', s.district, 'category', s.category)
  )
$$;

create function private.j_payment(p public.payments) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', p.id,
    'shop', coalesce(
      (select jsonb_build_object('id', s.id, 'name', s.name, 'district', s.district) from public.shops s where s.id = p.shop_id),
      jsonb_build_object('id', p.shop_id, 'name', p.shop_name)
    ),
    'amount', p.amount, 'currency', p.currency, 'periodDays', p.period_days, 'provider', p.provider, 'status', p.status,
    'coveredFrom', p.covered_from, 'coveredTo', p.covered_to, 'paidAt', p.paid_at, 'note', p.note, 'createdAt', p.created_at
  )
$$;

create function private.j_user(u public.profiles) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', u.id, 'name', u.name, 'email', u.email, 'phone', u.phone, 'role', u.role, 'isActive', u.is_active,
    'mustChangePassword', u.must_change_password,
    -- Yöneticilere onay ekranı gösterilmez
    'termsAccepted', u.role = 'admin' or u.terms_version = (select legal_version from public.app_config where id),
    'lastLoginAt', u.last_login_at, 'createdAt', u.created_at
  )
$$;

create function private.j_report(r public.reports) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', r.id, 'targetType', r.target_type, 'campaignId', r.campaign_id, 'shopId', r.shop_id,
    'campaignTitle', r.campaign_title, 'shopName', r.shop_name, 'reason', r.reason,
    'reasonLabel', coalesce((select label from public.report_reasons where key = r.reason), r.reason),
    'note', r.note,
    'reporter', (select jsonb_build_object('id', p.id, 'name', p.name, 'email', p.email) from public.profiles p where p.id = r.reporter_id),
    'status', r.status, 'adminNote', r.admin_note, 'resolvedAt', r.resolved_at, 'createdAt', r.created_at
  )
$$;

create function private.j_session(u public.profiles) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'user', private.j_user(u),
    'shop', (select private.j_shop_summary(s) from public.shops s where s.owner_id = u.id and u.role = 'merchant')
  )
$$;

-- -------------------------------------------------------------------------------------
-- Girdi doğrulama (eski zod şemaları)
-- -------------------------------------------------------------------------------------

-- İşletme alanları → normalize edilmiş jsonb (yalnızca gönderilen anahtarlar)
create function private.shop_input(p jsonb, p_partial boolean) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  o jsonb := '{}'::jsonb;
  v text;
begin
  p := coalesce(p, '{}'::jsonb);
  if jsonb_typeof(p) <> 'object' then perform private.verr(null, 'Gönderilen bilgiler geçersiz'); end if;

  if not p_partial or p ? 'name' then
    o := o || jsonb_build_object('name', private.v_text(private.jtext(p, 'name'), 'name', 2, 80, 'İşletme adı en az 2 karakter olmalı'));
  end if;
  if not p_partial or p ? 'category' then
    v := private.jtext(p, 'category');
    if v is null or not exists (select 1 from public.categories where key = v) then perform private.verr('category', 'Geçerli bir kategori seçin'); end if;
    o := o || jsonb_build_object('category', v);
  end if;
  if not p_partial or p ? 'district' then
    v := private.jtext(p, 'district');
    if v is null or not exists (select 1 from public.districts where key = v) then perform private.verr('district', 'Geçerli bir ilçe seçin'); end if;
    o := o || jsonb_build_object('district', v);
  end if;
  if p ? 'neighborhood' then
    o := o || jsonb_build_object('neighborhood', private.v_text(private.jtext(p, 'neighborhood'), 'neighborhood', 0, 60));
  end if;
  if not p_partial or p ? 'address' then
    o := o || jsonb_build_object('address', private.v_text(private.jtext(p, 'address'), 'address', 10, 300, 'Açık adres en az 10 karakter olmalı'));
  end if;
  if not p_partial or p ? 'phone' then
    o := o || jsonb_build_object('phone', private.v_phone(private.jtext(p, 'phone'), 'phone', false, true));
  end if;
  if p ? 'whatsapp' then
    o := o || jsonb_build_object('whatsapp', private.v_phone(private.jtext(p, 'whatsapp'), 'whatsapp', false, false));
  end if;
  if p ? 'description' then
    o := o || jsonb_build_object('description', private.v_text(private.jtext(p, 'description'), 'description', 0, 500));
  end if;

  if p_partial and o = '{}'::jsonb then perform private.verr(null, 'Güncellenecek en az bir alan gönderin'); end if;
  return o;
end $$;

create function private.apply_shop_input(s public.shops, o jsonb) returns public.shops
language plpgsql immutable as $$
begin
  if o ? 'name' then s.name := o ->> 'name'; end if;
  if o ? 'category' then s.category := o ->> 'category'; end if;
  if o ? 'district' then s.district := o ->> 'district'; end if;
  if o ? 'neighborhood' then s.neighborhood := o ->> 'neighborhood'; end if;
  if o ? 'address' then s.address := o ->> 'address'; end if;
  if o ? 'phone' then s.phone := o ->> 'phone'; end if;
  if o ? 'whatsapp' then s.whatsapp := o ->> 'whatsapp'; end if;
  if o ? 'description' then s.description := o ->> 'description'; end if;
  return s;
end $$;

create function private.save_shop_fields(s public.shops) returns public.shops
language plpgsql security definer set search_path = '' as $$
begin
  update public.shops set
    name = s.name, category = s.category, district = s.district, neighborhood = s.neighborhood,
    address = s.address, phone = s.phone, whatsapp = s.whatsapp, description = s.description,
    status = s.status, status_reason = s.status_reason
  where id = s.id
  returning * into s;
  return s;
end $$;

create function private.jprice(p jsonb, k text) returns numeric
language plpgsql immutable as $$
declare
  t text := jsonb_typeof(p -> k);
  v numeric;
begin
  if t is null or t = 'null' then return null; end if;
  if t <> 'number' then perform private.verr(k, 'Fiyat sayı olmalı'); end if;
  v := (p ->> k)::numeric;
  if v < 0 or v > 1000000 then perform private.verr(k, 'Fiyat 0 ile 1.000.000 arasında olmalı'); end if;
  return round(v, 2);
end $$;

create function private.jtime(p jsonb, k text, p_message text) returns timestamptz
language plpgsql stable as $$
begin
  if jsonb_typeof(p -> k) is null or jsonb_typeof(p -> k) = 'null' then return null; end if;
  begin
    return (p ->> k)::timestamptz;
  exception when others then
    perform private.verr(k, p_message);
  end;
end $$;

-- Kampanya alanlarını uygular + çapraz doğrulama (tarih aralığı, süre sınırı, fiyat çifti)
create function private.apply_campaign_input(c public.campaigns, p jsonb, p_create boolean) returns public.campaigns
language plpgsql stable security definer set search_path = '' as $$
declare
  v_img jsonb;
  v_url text;
  v_path text;
  v_max int := (private.cfg()).max_campaign_days;
  v_touched boolean := false;
begin
  p := coalesce(p, '{}'::jsonb);
  if jsonb_typeof(p) <> 'object' then perform private.verr(null, 'Gönderilen bilgiler geçersiz'); end if;

  if p_create or p ? 'title' then
    c.title := private.v_text(private.jtext(p, 'title'), 'title', 3, 100, 'Başlık en az 3 karakter olmalı'); v_touched := true;
  end if;
  if p ? 'description' then c.description := private.v_text(private.jtext(p, 'description'), 'description', 0, 1000); v_touched := true; end if;
  if p ? 'oldPrice' then c.old_price := private.jprice(p, 'oldPrice'); v_touched := true; end if;
  if p ? 'newPrice' then c.new_price := private.jprice(p, 'newPrice'); v_touched := true; end if;
  if p ? 'unit' then c.unit := private.v_text(private.jtext(p, 'unit'), 'unit', 0, 20); v_touched := true; end if;
  if p ? 'image' then
    v_touched := true;
    v_img := p -> 'image';
    if v_img is null or jsonb_typeof(v_img) = 'null' then
      c.image_url := null; c.image_path := null;
    else
      if jsonb_typeof(v_img) <> 'object' then perform private.verr('image', 'Geçersiz görsel'); end if;
      v_url := private.v_text(private.jtext(v_img, 'url'), 'image', 1, 500, 'Geçersiz görsel');
      v_path := private.v_text(private.jtext(v_img, 'publicId'), 'image', 0, 300);
      -- Esnaf yalnızca kendi klasöründeki görselleri bağlayabilir
      if v_path is not null and v_path not like 'shops/' || c.shop_id || '/%' then perform private.verr('image', 'Geçersiz görsel'); end if;
      c.image_url := v_url; c.image_path := v_path;
    end if;
  end if;
  if p ? 'startsAt' then
    c.starts_at := coalesce(private.jtime(p, 'startsAt', 'Geçerli bir başlangıç tarihi girin'), case when p_create then now() else c.starts_at end);
    v_touched := true;
  end if;
  if p_create or p ? 'endsAt' then
    c.ends_at := private.jtime(p, 'endsAt', 'Geçerli bir bitiş tarihi girin');
    if c.ends_at is null then perform private.verr('endsAt', 'Geçerli bir bitiş tarihi girin'); end if;
    v_touched := true;
  end if;
  if p ? 'isPublished' then
    if jsonb_typeof(p -> 'isPublished') <> 'boolean' then perform private.verr('isPublished', 'Geçersiz değer'); end if;
    c.is_published := (p ->> 'isPublished')::boolean; v_touched := true;
  end if;

  if not p_create and not v_touched then perform private.verr(null, 'Güncellenecek en az bir alan gönderin'); end if;

  -- Çapraz kurallar
  if c.ends_at <= c.starts_at then perform private.verr('endsAt', 'Bitiş tarihi başlangıçtan sonra olmalıdır'); end if;
  if c.ends_at > c.starts_at + make_interval(days => v_max) then
    perform private.verr('endsAt', 'Kampanya süresi en fazla ' || v_max || ' gün olabilir');
  end if;
  if (c.old_price is null) <> (c.new_price is null) then
    perform private.verr(case when c.old_price is null then 'oldPrice' else 'newPrice' end, 'Eski ve yeni fiyat birlikte girilmelidir');
  end if;
  if c.new_price is not null and c.new_price >= c.old_price then
    perform private.verr('newPrice', 'İndirimli fiyat eski fiyattan düşük olmalıdır');
  end if;
  return c;
end $$;

create function private.assert_active_limit(p_shop uuid, p_exclude uuid default null) returns void
language plpgsql stable security definer set search_path = '' as $$
declare
  v_max int := (private.cfg()).max_active_campaigns;
begin
  if (select count(*) from public.campaigns
      where shop_id = p_shop and is_published and ends_at > now() and (p_exclude is null or id <> p_exclude)) >= v_max then
    perform private.err(409, 'CAMPAIGN_LIMIT',
      'Aynı anda en fazla ' || v_max || ' yayında kampanyanız olabilir. Eski bir kampanyayı yayından kaldırın.');
  end if;
end $$;

-- Abonelik uzatma: erken yenilemede kalan gün kaybolmaz → max(şimdi, mevcutBitiş) + gün
create function private.extend_subscription(p_shop uuid, p_days int, p_ends_at timestamptz, p_admin uuid,
  out covered_from timestamptz, out covered_to timestamptz)
language plpgsql security definer set search_path = '' as $$
declare
  v_current timestamptz;
begin
  select subscription_ends_at into v_current from public.shops where id = p_shop for update;
  covered_from := greatest(now(), coalesce(v_current, now()));
  covered_to := coalesce(p_ends_at, covered_from + make_interval(days => coalesce(p_days, 0)));
  update public.shops set
    subscription_ends_at = covered_to, subscription_extended_at = now(), subscription_extended_by = p_admin
  where id = p_shop;
end $$;

-- =====================================================================================
-- RPC: Herkese açık (misafir dahil)
-- =====================================================================================

-- GET /meta
create function public.get_meta() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'districts', (select jsonb_agg(jsonb_build_object('key', key, 'label', label) order by sort) from public.districts),
    'categories', (select jsonb_agg(jsonb_build_object('key', key, 'label', label, 'icon', icon) order by sort) from public.categories),
    'reportReasons', (select jsonb_agg(jsonb_build_object('key', key, 'label', label) order by sort) from public.report_reasons),
    'subscription', jsonb_build_object('priceTry', c.subscription_price_try, 'periodDays', c.subscription_period_days, 'trialDays', c.trial_days),
    'support', jsonb_build_object('phone', c.support_phone, 'whatsapp', c.support_whatsapp, 'email', c.support_email),
    'legal', jsonb_build_object('version', c.legal_version, 'baseUrl', c.legal_base_url),
    'minAppVersion', c.min_app_version
  )
  from public.app_config c where c.id
$$;

-- GET /campaigns — ana sayfa akışı
create function public.list_campaigns(
  p_district text[] default null,
  p_category text[] default null,
  p_q text default null,
  p_sort text default 'newest',
  p_page int default 1,
  p_limit int default 20
) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_page int := private.clamp_page(p_page);
  v_limit int := private.clamp_limit(p_limit);
  v_sort text := coalesce(p_sort, 'newest');
  v_words text[] := private.search_words(left(p_q, 60));
  v_district text[] := private.clean_keys(p_district);
  v_category text[] := private.clean_keys(p_category);
  v_total bigint;
  v_items jsonb;
begin
  if v_sort not in ('newest', 'ending_soon', 'discount') then perform private.verr('sort', 'Geçersiz sıralama'); end if;

  with base as (
    select c.id as cid, s.id as sid, c.created_at, c.ends_at, c.discount_percent
    from public.campaigns c
    join public.shops s on s.id = c.shop_id
    where c.is_published and not c.is_hidden_by_admin
      and c.starts_at <= now() and c.ends_at > now()
      and s.status = 'approved' and s.owner_active and s.subscription_ends_at > now()
      and (v_district is null or s.district = any (v_district))
      and (v_category is null or s.category = any (v_category))
      and private.matches_all(v_words, array[c.search_text, s.search_name])
  ),
  pg as (
    select b.*, row_number() over (order by
      case when v_sort = 'ending_soon' then b.ends_at end asc,
      case when v_sort = 'discount' then b.discount_percent end desc nulls last,
      b.created_at desc, b.cid) as rn
    from base b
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

-- GET /campaigns/:id — detay + işletme iletişim bilgileri (görüntülenme sayılır)
create function public.get_campaign(p_id uuid, p_client text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  c public.campaigns;
  s public.shops;
begin
  select * into c from public.campaigns where id = p_id;
  if found then select * into s from public.shops where id = c.shop_id; end if;
  if c.id is null or s.id is null or not private.campaign_is_public(c, s) then
    perform private.err(404, 'CAMPAIGN_NOT_FOUND', 'Kampanya bulunamadı veya süresi dolmuş');
  end if;

  if private.first_time('cv:' || coalesce(private.client_key(p_client), '') || ':' || c.id, interval '6 hours') then
    update public.campaigns set view_count = view_count + 1 where id = c.id returning * into c;
    perform private.bump(s.id, 'campaign_views');
  end if;

  return jsonb_build_object('campaign', private.j_campaign(c, s), 'shop', private.j_public_shop(s));
end $$;

-- GET /shops — yayındaki işletmeler ("Esnaflar" sekmesi)
create function public.list_shops(
  p_district text[] default null,
  p_category text[] default null,
  p_q text default null,
  p_page int default 1,
  p_limit int default 50
) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_page int := private.clamp_page(p_page);
  v_limit int := private.clamp_limit(p_limit);
  v_words text[] := private.search_words(left(p_q, 60));
  v_district text[] := private.clean_keys(p_district);
  v_category text[] := private.clean_keys(p_category);
  v_total bigint;
  v_items jsonb;
begin
  with base as (
    select s.id, s.name from public.shops s
    where s.status = 'approved' and s.owner_active and s.subscription_ends_at > now()
      and (v_district is null or s.district = any (v_district))
      and (v_category is null or s.category = any (v_category))
      and private.matches_all(v_words, array[s.search_name])
  ),
  pg as (
    select b.id, row_number() over (order by b.name, b.id) as rn from base b order by rn limit v_limit offset (v_page - 1) * v_limit
  )
  select (select count(*) from base),
         coalesce((select jsonb_agg(private.j_public_shop(s) order by pg.rn) from pg join public.shops s on s.id = pg.id), '[]'::jsonb)
  into v_total, v_items;

  return jsonb_build_object('data', v_items, 'meta', private.page_meta(v_page, v_limit, v_total));
end $$;

-- GET /shops/:idOrSlug + /shops/:idOrSlug/campaigns (tek istekte)
create function public.get_shop(p_id_or_slug text, p_client text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops;
  v_key text := btrim(coalesce(p_id_or_slug, ''));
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

  return jsonb_build_object(
    'shop', private.j_public_shop(s),
    'campaigns', coalesce((
      select jsonb_agg(private.j_campaign(c, s) order by c.created_at desc)
      from public.campaigns c
      where c.id in (
        select x.id from public.campaigns x
        where x.shop_id = s.id and x.is_published and not x.is_hidden_by_admin and x.starts_at <= now() and x.ends_at > now()
        order by x.created_at desc limit 50
      )
    ), '[]'::jsonb)
  );
end $$;

-- POST /events — "Ara" / "WhatsApp" tıklama sayacı (kişi bilgisi tutulmaz)
create function public.track_event(p_type text, p_shop_id uuid, p_campaign_id uuid default null, p_client text default null)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_key text := private.client_key(p_client);
begin
  if p_type not in ('call', 'whatsapp') then perform private.verr('type', 'Geçersiz olay'); end if;
  perform private.rate_limit('ev:' || coalesce(v_key, 'anon'), 60, interval '15 minutes', 'Çok fazla istek gönderildi');

  -- Aynı kişi aynı işletmeyi 10 dk içinde tekrar ararsa tek sayılır
  if private.first_time(p_type || ':' || coalesce(v_key, '') || ':' || p_shop_id || ':' || coalesce(p_campaign_id::text, ''), interval '10 minutes')
     and exists (select 1 from public.shops where id = p_shop_id) then
    perform private.bump(p_shop_id, case p_type when 'call' then 'calls' else 'whatsapps' end);
    if p_campaign_id is not null then
      if p_type = 'call' then
        update public.campaigns set call_count = call_count + 1 where id = p_campaign_id and shop_id = p_shop_id;
      else
        update public.campaigns set whatsapp_count = whatsapp_count + 1 where id = p_campaign_id and shop_id = p_shop_id;
      end if;
    end if;
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- POST /reports — misafir veya giriş yapmış herkes şikayet edebilir
create function public.create_report(
  p_campaign_id uuid default null,
  p_shop_id uuid default null,
  p_reason text default null,
  p_note text default null,
  p_client text default null
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_key text := private.client_key(p_client);
  v_note text := private.v_text(p_note, 'note', 0, 500);
  c public.campaigns;
  s public.shops;
begin
  if p_reason is null or not exists (select 1 from public.report_reasons where key = p_reason) then
    perform private.verr('reason', 'Bir şikayet sebebi seçin');
  end if;
  if p_campaign_id is null and p_shop_id is null then
    perform private.verr(null, 'Şikayet edilen kampanya veya işletme belirtilmeli');
  end if;
  if p_reason = 'other' and coalesce(char_length(v_note), 0) < 5 then
    perform private.verr('note', '"Diğer" seçeneğinde kısa bir açıklama yazın');
  end if;
  perform private.rate_limit('rp:' || coalesce(v_key, 'anon'), 10, interval '1 hour',
    'Çok fazla bildirim gönderdiniz, lütfen daha sonra tekrar deneyin');

  if p_campaign_id is not null then
    select * into c from public.campaigns where id = p_campaign_id;
    if not found then perform private.err(404, 'CAMPAIGN_NOT_FOUND', 'Kampanya bulunamadı'); end if;
    select * into s from public.shops where id = c.shop_id;
  else
    select * into s from public.shops where id = p_shop_id;
  end if;
  if s.id is null then perform private.err(404, 'SHOP_NOT_FOUND', 'İşletme bulunamadı'); end if;

  -- Aynı kişi aynı içeriği 24 saat içinde tekrar şikayet ederse yeni kayıt açılmaz
  if not exists (
    select 1 from public.reports
    where reporter_key = v_key and shop_id = s.id and campaign_id is not distinct from c.id
      and status = 'open' and created_at > now() - interval '1 day'
  ) then
    insert into public.reports (target_type, campaign_id, shop_id, campaign_title, shop_name, reason, note, reporter_id, reporter_key)
    values (case when c.id is null then 'shop' else 'campaign' end, c.id, s.id, c.title, s.name, p_reason, v_note, auth.uid(), v_key);
  end if;
  return jsonb_build_object('received', true);
end $$;

-- POST /client-errors — yakalanmamış uygulama hatası
create function public.log_client_error(
  p_message text,
  p_stack text default null,
  p_context text default null,
  p_fatal boolean default false,
  p_platform text default null,
  p_app_version text default null
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_msg text := left(btrim(coalesce(p_message, '')), 1000);
  v_fp text;
  v_frames text;
  v_updated int;
begin
  if v_msg = '' then perform private.verr('message', 'Hata mesajı boş olamaz'); end if;
  perform private.rate_limit('ce:' || coalesce(private.client_key(null), 'anon'), 30, interval '15 minutes');

  select string_agg(left(regexp_replace(l, '\d+', '#', 'g'), 300), '|' order by i) into v_frames
  from (select l, i from regexp_split_to_table(coalesce(p_stack, ''), E'\n') with ordinality t(l, i) order by i limit 4) x;
  v_fp := encode(extensions.digest(left(regexp_replace(v_msg, '\d+', '#', 'g'), 300) || '|' || coalesce(v_frames, ''), 'sha1'), 'hex');

  update public.client_errors set
    count = count + 1, last_seen_at = now(), resolved = false,
    app_version = coalesce(left(p_app_version, 30), app_version), platform = coalesce(left(p_platform, 20), platform)
  where fingerprint = v_fp;
  get diagnostics v_updated = row_count;

  -- Veritabanı şişmesin: 2000 farklı hatadan sonra yalnızca mevcutların sayacı artar
  if v_updated = 0 and (select count(*) from public.client_errors) < 2000 then
    insert into public.client_errors (fingerprint, message, stack, context, fatal, platform, app_version)
    values (v_fp, v_msg, left(p_stack, 6000), left(p_context, 300), coalesce(p_fatal, false), left(p_platform, 20), left(p_app_version, 30))
    on conflict (fingerprint) do update set count = public.client_errors.count + 1, last_seen_at = now();
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- POST /devices — FCM token kaydı (oturum varsa kullanıcıya bağlanır)
create function public.register_device(p_token text, p_platform text, p_district text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_token text := btrim(coalesce(p_token, ''));
  v_audience text := 'customer';
  v_district text := nullif(btrim(coalesce(p_district, '')), '');
  v_user uuid := auth.uid();
  v_role public.user_role;
begin
  if char_length(v_token) not between 20 and 4096 then perform private.verr('token', 'Geçersiz token'); end if;
  if p_platform not in ('android', 'ios') then perform private.verr('platform', 'Geçersiz platform'); end if;
  if v_district is not null and not exists (select 1 from public.districts where key = v_district) then
    perform private.verr('district', 'Geçerli bir ilçe seçin');
  end if;
  perform private.rate_limit('dv:' || coalesce(private.client_key(null), 'anon'), 60, interval '15 minutes', 'Çok fazla istek gönderildi');

  if v_user is not null then
    select role into v_role from public.profiles where id = v_user and is_active;
    if v_role is null then
      v_user := null;
    elsif v_role = 'merchant' then
      v_audience := 'merchant';
      v_district := (select district from public.shops where owner_id = v_user);
    end if;
  end if;

  insert into public.device_tokens (token, platform, user_id, audience, district, last_seen_at)
  values (v_token, p_platform, v_user, v_audience, v_district, now())
  on conflict (token) do update set
    platform = excluded.platform, user_id = excluded.user_id, audience = excluded.audience,
    district = excluded.district, last_seen_at = now();
  return jsonb_build_object('ok', true);
end $$;

create function public.unregister_device(p_token text) returns jsonb
language sql security definer set search_path = '' as $$
  delete from public.device_tokens where token = btrim(coalesce(p_token, ''));
  select jsonb_build_object('ok', true);
$$;

-- =====================================================================================
-- RPC: Oturum (giriş yapmış kullanıcı)
-- =====================================================================================

-- GET /auth/me  (p_login: girişten hemen sonra son giriş zamanını yazar)
create function public.get_me(p_login boolean default false) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  u public.profiles := private.me();
begin
  if p_login then
    update public.profiles set last_login_at = now() where id = u.id returning * into u;
  end if;
  return private.j_session(u);
end $$;

-- PATCH /auth/me
create function public.update_me(p_body jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  u public.profiles := private.me();
  v_changed boolean := false;
begin
  p_body := coalesce(p_body, '{}'::jsonb);
  if p_body ? 'name' then
    u.name := private.v_text(private.jtext(p_body, 'name'), 'name', 2, 80, 'Ad soyad en az 2 karakter olmalı'); v_changed := true;
  end if;
  if p_body ? 'phone' then
    u.phone := private.v_phone(private.jtext(p_body, 'phone'), 'phone', true, false); v_changed := true;
  end if;
  if not v_changed then perform private.verr(null, 'Güncellenecek en az bir alan gönderin'); end if;
  update public.profiles set name = u.name, phone = u.phone where id = u.id returning * into u;
  return private.j_session(u);
end $$;

-- POST /auth/me/accept-terms
create function public.accept_terms() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  u public.profiles := private.me();
begin
  update public.profiles set terms_version = (private.cfg()).legal_version, terms_accepted_at = now()
  where id = u.id returning * into u;
  return private.j_session(u);
end $$;

-- =====================================================================================
-- RPC: Esnaf paneli
-- =====================================================================================

create function public.merchant_get_shop() returns jsonb
language sql security definer set search_path = '' as $$ select private.j_managed_shop(private.my_shop()) $$;

create function public.merchant_update_shop(p_body jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops := private.my_shop(true);
begin
  s := private.apply_shop_input(s, private.shop_input(p_body, true));
  -- Reddedilen başvuru düzeltilince tekrar incelemeye girer
  if s.status = 'rejected' then
    s.status := 'pending';
    s.status_reason := null;
  end if;
  return private.j_managed_shop(private.save_shop_fields(s));
end $$;

-- Logo / kapak: istemci görseli Storage'a yükler, sonra bunu çağırır. Eski görselin yolu döner (istemci siler).
create function public.merchant_set_shop_image(p_kind text, p_url text, p_path text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops := private.my_shop(true);
  v_old text;
begin
  if p_kind not in ('logo', 'cover') then perform private.verr('kind', 'Geçersiz görsel türü'); end if;
  if coalesce(p_path, '') not like 'shops/' || s.id || '/%' or nullif(btrim(coalesce(p_url, '')), '') is null then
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

create function public.merchant_subscription() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops := private.my_shop();
  c public.app_config := private.cfg();
begin
  return private.j_sub(s.subscription_ends_at) || jsonb_build_object(
    'priceTry', c.subscription_price_try,
    'periodDays', c.subscription_period_days,
    'support', jsonb_build_object('phone', c.support_phone, 'whatsapp', c.support_whatsapp, 'email', c.support_email)
  );
end $$;

create function public.merchant_payments() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops := private.my_shop();
begin
  return coalesce((
    select jsonb_agg(private.j_payment(p) order by p.created_at desc)
    from public.payments p
    where p.id in (select x.id from public.payments x where x.shop_id = s.id order by x.created_at desc limit 50)
  ), '[]'::jsonb);
end $$;

create function public.merchant_stats() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops := private.my_shop();
  v_today date := (now() at time zone 'Europe/Istanbul')::date;
  v_totals record;
  v_last30 record;
begin
  select count(*) as total, coalesce(sum(view_count), 0) as views, coalesce(sum(call_count), 0) as calls,
         coalesce(sum(whatsapp_count), 0) as whatsapps,
         count(*) filter (where is_published and starts_at <= now() and ends_at > now()) as active
  into v_totals from public.campaigns where shop_id = s.id;

  select coalesce(sum(campaign_views), 0) as campaign_views, coalesce(sum(shop_views), 0) as shop_views,
         coalesce(sum(calls), 0) as calls, coalesce(sum(whatsapps), 0) as whatsapps
  into v_last30 from public.daily_stats where shop_id = s.id and day >= v_today - 29;

  return jsonb_build_object(
    'totalCampaigns', v_totals.total,
    'activeCampaigns', v_totals.active,
    'totalViews', v_totals.views,
    'totalCalls', v_totals.calls,
    'totalWhatsapps', v_totals.whatsapps,
    'last30', jsonb_build_object('campaignViews', v_last30.campaign_views, 'shopViews', v_last30.shop_views,
                                 'calls', v_last30.calls, 'whatsapps', v_last30.whatsapps),
    -- Son 14 gün (veri olmayan günler 0)
    'daily', (
      select jsonb_agg(jsonb_build_object(
        'day', to_char(g.d, 'YYYY-MM-DD'),
        'views', coalesce(ds.campaign_views, 0) + coalesce(ds.shop_views, 0),
        'contacts', coalesce(ds.calls, 0) + coalesce(ds.whatsapps, 0)
      ) order by g.d)
      from (select v_today - 13 + i as d from generate_series(0, 13) i) g
      left join public.daily_stats ds on ds.shop_id = s.id and ds.day = g.d
    ),
    'topCampaigns', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', c.id, 'title', c.title, 'imageUrl', c.image_url, 'viewCount', c.view_count,
        'callCount', c.call_count, 'whatsappCount', c.whatsapp_count, 'isExpired', c.ends_at <= now()
      ) order by c.view_count desc, c.created_at desc)
      from (select id, title, image_url, view_count, call_count, whatsapp_count, ends_at, created_at
            from public.campaigns where shop_id = s.id order by view_count desc, created_at desc limit 5) c
    ), '[]'::jsonb)
  );
end $$;

create function public.merchant_list_campaigns(p_status text default 'active') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops := private.my_shop();
  v_status text := coalesce(p_status, 'active');
begin
  if v_status not in ('active', 'scheduled', 'expired', 'unpublished', 'all') then perform private.verr('status', 'Geçersiz durum'); end if;
  return coalesce((
    select jsonb_agg(private.j_campaign(c, s) order by c.created_at desc)
    from public.campaigns c
    where c.id in (
      select x.id from public.campaigns x
      where x.shop_id = s.id and case v_status
        -- Admin'in gizlediği kampanyalar da burada "Admin gizledi" etiketiyle görünür
        when 'active' then x.is_published and x.starts_at <= now() and x.ends_at > now()
        when 'scheduled' then x.is_published and x.starts_at > now()
        when 'expired' then x.ends_at <= now()
        when 'unpublished' then not x.is_published and x.ends_at > now()
        else true
      end
      order by x.created_at desc limit 100
    )
  ), '[]'::jsonb);
end $$;

create function public.merchant_get_campaign(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops := private.my_shop();
  c public.campaigns;
begin
  select * into c from public.campaigns where id = p_id and shop_id = s.id;
  if not found then perform private.err(404, 'CAMPAIGN_NOT_FOUND', 'Kampanya bulunamadı'); end if;
  return private.j_campaign(c, s);
end $$;

create function public.merchant_create_campaign(p_body jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops := private.my_shop(true);
  c public.campaigns;
begin
  perform private.require_approved(s);
  c.shop_id := s.id;
  c.starts_at := now();
  c.is_published := true;
  c.is_hidden_by_admin := false;
  c := private.apply_campaign_input(c, p_body, true);
  if c.is_published then perform private.assert_active_limit(s.id); end if;

  insert into public.campaigns (shop_id, title, description, old_price, new_price, unit, image_url, image_path, starts_at, ends_at, is_published)
  values (c.shop_id, c.title, c.description, c.old_price, c.new_price, c.unit, c.image_url, c.image_path, c.starts_at, c.ends_at, c.is_published)
  returning * into c;
  return private.j_campaign(c, s);
end $$;

create function public.merchant_update_campaign(p_id uuid, p_body jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops := private.my_shop(true);
  c public.campaigns;
  v_was_published boolean;
  v_old_path text;
begin
  perform private.require_approved(s);
  select * into c from public.campaigns where id = p_id and shop_id = s.id for update;
  if not found then perform private.err(404, 'CAMPAIGN_NOT_FOUND', 'Kampanya bulunamadı'); end if;
  v_was_published := c.is_published;
  v_old_path := c.image_path;

  c := private.apply_campaign_input(c, p_body, false);
  if c.is_published and not v_was_published then perform private.assert_active_limit(s.id, c.id); end if;

  update public.campaigns set
    title = c.title, description = c.description, old_price = c.old_price, new_price = c.new_price, unit = c.unit,
    image_url = c.image_url, image_path = c.image_path, starts_at = c.starts_at, ends_at = c.ends_at, is_published = c.is_published
  where id = c.id returning * into c;

  return jsonb_build_object(
    'campaign', private.j_campaign(c, s),
    'orphanedImage', case when v_old_path is distinct from c.image_path then private.orphan_path(v_old_path) end
  );
end $$;

create function public.merchant_set_published(p_id uuid, p_value boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops := private.my_shop(true);
  c public.campaigns;
begin
  perform private.require_approved(s);
  select * into c from public.campaigns where id = p_id and shop_id = s.id for update;
  if not found then perform private.err(404, 'CAMPAIGN_NOT_FOUND', 'Kampanya bulunamadı'); end if;
  if p_value and not c.is_published then perform private.assert_active_limit(s.id, c.id); end if;
  update public.campaigns set is_published = coalesce(p_value, false) where id = c.id returning * into c;
  return private.j_campaign(c, s);
end $$;

-- "Geçen haftanın kampanyasını tekrarla"
create function public.merchant_duplicate_campaign(p_id uuid, p_starts_at timestamptz default null, p_ends_at timestamptz default null)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops := private.my_shop(true);
  src public.campaigns;
  c public.campaigns;
  v_max interval := make_interval(days => (private.cfg()).max_campaign_days);
begin
  perform private.require_approved(s);
  select * into src from public.campaigns where id = p_id and shop_id = s.id;
  if not found then perform private.err(404, 'CAMPAIGN_NOT_FOUND', 'Kampanya bulunamadı'); end if;
  perform private.assert_active_limit(s.id);

  c := src;
  c.starts_at := coalesce(p_starts_at, now());
  c.ends_at := coalesce(p_ends_at, c.starts_at + least(greatest(src.ends_at - src.starts_at, interval '1 day'), v_max));
  if c.ends_at <= c.starts_at then perform private.verr('endsAt', 'Bitiş tarihi başlangıçtan sonra olmalıdır'); end if;
  if c.ends_at > c.starts_at + v_max then perform private.verr('endsAt', 'Kampanya süresi çok uzun'); end if;

  insert into public.campaigns (shop_id, title, description, old_price, new_price, unit, image_url, image_path, starts_at, ends_at, is_published)
  values (s.id, c.title, c.description, c.old_price, c.new_price, c.unit, c.image_url, c.image_path, c.starts_at, c.ends_at, true)
  returning * into c;
  return private.j_campaign(c, s);
end $$;

create function public.merchant_delete_campaign(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops := private.my_shop();
  v_path text;
begin
  delete from public.campaigns where id = p_id and shop_id = s.id returning image_path into v_path;
  if not found then perform private.err(404, 'CAMPAIGN_NOT_FOUND', 'Kampanya bulunamadı'); end if;
  return jsonb_build_object('deleted', true, 'orphanedImage', private.orphan_path(v_path));
end $$;

-- =====================================================================================
-- RPC: Yönetim paneli
-- =====================================================================================

create function public.admin_dashboard() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_month_start timestamptz := date_trunc('month', now() at time zone 'Europe/Istanbul') at time zone 'Europe/Istanbul';
begin
  perform private.require_admin();
  return jsonb_build_object(
    'pendingShops', (select count(*) from public.shops where status = 'pending'),
    'activeShops', (select count(*) from public.shops where status = 'approved' and owner_active and subscription_ends_at > now()),
    'expiringSoonShops', (select count(*) from public.shops where status = 'approved'
                          and subscription_ends_at > now() and subscription_ends_at <= now() + interval '7 days'),
    'expiredShops', (select count(*) from public.shops where status = 'approved'
                     and (subscription_ends_at is null or subscription_ends_at <= now())),
    'activeCampaigns', (select count(*) from public.campaigns c join public.shops s on s.id = c.shop_id
                        where c.is_published and not c.is_hidden_by_admin and c.starts_at <= now() and c.ends_at > now()
                          and s.status = 'approved' and s.owner_active and s.subscription_ends_at > now()),
    'customers', (select count(*) from public.profiles where role = 'customer'),
    'monthRevenueTry', (select coalesce(sum(amount), 0) from public.payments where status = 'paid' and paid_at >= v_month_start),
    'openReports', (select count(*) from public.reports where status = 'open'),
    'openErrors', (select count(*) from public.client_errors where not resolved)
  );
end $$;

create function public.admin_list_shops(
  p_status text default null,
  p_subscription text default null,
  p_district text default null,
  p_category text default null,
  p_q text default null,
  p_page int default 1,
  p_limit int default 20
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_page int := private.clamp_page(p_page);
  v_limit int := private.clamp_limit(p_limit);
  v_words text[] := private.search_words(left(p_q, 60));
  v_status text := nullif(p_status, '');
  v_sub text := nullif(p_subscription, '');
  v_total bigint;
  v_items jsonb;
begin
  perform private.require_admin();
  if v_status is not null and v_status not in ('pending', 'approved', 'rejected', 'suspended') then perform private.verr('status', 'Geçersiz durum'); end if;
  if v_sub is not null and v_sub not in ('active', 'expired', 'expiring', 'none') then perform private.verr('subscription', 'Geçersiz filtre'); end if;

  with base as (
    select s.id, s.created_at from public.shops s
    where (v_status is null or s.status = v_status::public.shop_status)
      and (nullif(p_district, '') is null or s.district = p_district)
      and (nullif(p_category, '') is null or s.category = p_category)
      and private.matches_all(v_words, array[s.search_name])
      and case v_sub
        when 'active' then s.subscription_ends_at > now()
        when 'expired' then s.subscription_ends_at <= now()
        when 'none' then s.subscription_ends_at is null
        when 'expiring' then s.subscription_ends_at > now() and s.subscription_ends_at <= now() + interval '7 days'
        else true
      end
  ),
  pg as (select * from base order by created_at desc, id limit v_limit offset (v_page - 1) * v_limit)
  select (select count(*) from base),
         coalesce((select jsonb_agg(private.j_managed_shop(s) order by pg.created_at desc, pg.id)
                   from pg join public.shops s on s.id = pg.id), '[]'::jsonb)
  into v_total, v_items;
  return jsonb_build_object('data', v_items, 'meta', private.page_meta(v_page, v_limit, v_total));
end $$;

create function public.admin_get_shop(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops;
begin
  perform private.require_admin();
  select * into s from public.shops where id = p_id;
  if not found then perform private.err(404, 'SHOP_NOT_FOUND', 'İşletme bulunamadı'); end if;
  return jsonb_build_object(
    'shop', private.j_managed_shop(s),
    'payments', coalesce((
      select jsonb_agg(private.j_payment(p) order by p.created_at desc)
      from public.payments p
      where p.id in (select x.id from public.payments x where x.shop_id = s.id order by x.created_at desc limit 50)
    ), '[]'::jsonb),
    'stats', jsonb_build_object(
      'totalCampaigns', (select count(*) from public.campaigns where shop_id = s.id),
      'activeCampaigns', (select count(*) from public.campaigns c where c.shop_id = s.id and private.campaign_is_public(c, s))
    )
  );
end $$;

create function private.admin_shop_for_update(p_id uuid) returns public.shops
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops;
begin
  select * into s from public.shops where id = p_id for update;
  if not found then perform private.err(404, 'SHOP_NOT_FOUND', 'İşletme bulunamadı'); end if;
  return s;
end $$;

create function public.admin_update_shop(p_id uuid, p_body jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops;
begin
  perform private.require_admin();
  s := private.admin_shop_for_update(p_id);
  s := private.apply_shop_input(s, private.shop_input(p_body, true));
  return private.j_managed_shop(private.save_shop_fields(s));
end $$;

create function public.admin_approve_shop(p_id uuid, p_trial_days int default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  a public.profiles := private.require_admin();
  s public.shops := private.admin_shop_for_update(p_id);
  v_trial int := coalesce(p_trial_days, (private.cfg()).trial_days);
begin
  if v_trial not between 0 and 90 then perform private.verr('trialDays', 'Deneme süresi 0-90 gün olmalı'); end if;
  if s.status not in ('pending', 'rejected') then
    perform private.err(409, 'INVALID_STATUS', 'Sadece bekleyen veya reddedilmiş işletmeler onaylanabilir');
  end if;
  update public.shops set status = 'approved', status_reason = null, reviewed_at = now(), reviewed_by = a.id where id = s.id;
  if v_trial > 0 and not coalesce(s.subscription_ends_at > now(), false) then
    perform private.extend_subscription(s.id, v_trial, null, a.id);
  end if;
  select * into s from public.shops where id = p_id;
  return private.j_managed_shop(s);
end $$;

create function private.admin_set_status(p_id uuid, p_status public.shop_status, p_reason text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  a public.profiles := private.require_admin();
  s public.shops := private.admin_shop_for_update(p_id);
begin
  update public.shops set status = p_status, status_reason = p_reason, reviewed_at = now(), reviewed_by = a.id
  where id = s.id returning * into s;
  return private.j_managed_shop(s);
end $$;

create function public.admin_reject_shop(p_id uuid, p_reason text) returns jsonb
language sql security definer set search_path = '' as $$
  select private.admin_set_status(p_id, 'rejected', private.v_text(p_reason, 'reason', 3, 300, 'Sebep en az 3 karakter olmalı'))
$$;

create function public.admin_suspend_shop(p_id uuid, p_reason text) returns jsonb
language sql security definer set search_path = '' as $$
  select private.admin_set_status(p_id, 'suspended', private.v_text(p_reason, 'reason', 3, 300, 'Sebep en az 3 karakter olmalı'))
$$;

create function public.admin_reactivate_shop(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_admin();
  if (select status from public.shops where id = p_id) is distinct from 'suspended' then
    perform private.err(409, 'INVALID_STATUS', 'Sadece askıdaki işletmeler yeniden aktifleştirilebilir');
  end if;
  return private.admin_set_status(p_id, 'approved', null);
end $$;

-- Manuel abonelik yönetimi (MVP ödeme yöntemi): extendDays VEYA endsAt + isteğe bağlı tutar/not
create function public.admin_update_subscription(
  p_id uuid,
  p_extend_days int default null,
  p_ends_at timestamptz default null,
  p_amount numeric default null,
  p_note text default null
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  a public.profiles := private.require_admin();
  s public.shops := private.admin_shop_for_update(p_id);
  v_note text := private.v_text(p_note, 'note', 0, 300);
  r record;
begin
  if (p_extend_days is not null)::int + (p_ends_at is not null)::int <> 1 then
    perform private.verr(null, '"extendDays" veya "endsAt" alanlarından yalnızca birini gönderin');
  end if;
  if p_extend_days is not null and p_extend_days not between 1 and 366 then perform private.verr('extendDays', 'Gün sayısı 1-366 arasında olmalı'); end if;
  if p_amount is not null and p_amount not between 0 and 1000000 then perform private.verr('amount', 'Geçersiz tutar'); end if;

  select * into r from private.extend_subscription(s.id, p_extend_days, p_ends_at, a.id);
  insert into public.payments (shop_id, shop_name, amount, period_days, provider, status, covered_from, covered_to, paid_at, created_by, note)
  values (
    s.id, s.name, coalesce(p_amount, 0),
    coalesce(p_extend_days, greatest(0, round(extract(epoch from r.covered_to - r.covered_from) / 86400)::int)),
    'manual', 'paid', r.covered_from, r.covered_to, now(), a.id,
    coalesce(v_note, case when p_ends_at is not null then 'Bitiş tarihi elle ayarlandı' else p_extend_days || ' gün uzatıldı' end)
  );
  select * into s from public.shops where id = p_id;
  return private.j_managed_shop(s);
end $$;

create function public.admin_list_campaigns(
  p_shop_id uuid default null,
  p_district text default null,
  p_hidden boolean default null,
  p_status text default null,
  p_q text default null,
  p_page int default 1,
  p_limit int default 20
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_page int := private.clamp_page(p_page);
  v_limit int := private.clamp_limit(p_limit);
  v_words text[] := private.search_words(left(p_q, 60));
  v_total bigint;
  v_items jsonb;
begin
  perform private.require_admin();
  with base as (
    select c.id as cid, s.id as sid, c.created_at
    from public.campaigns c join public.shops s on s.id = c.shop_id
    where (p_shop_id is null or c.shop_id = p_shop_id)
      and (nullif(p_district, '') is null or s.district = p_district)
      and (p_hidden is null or c.is_hidden_by_admin = p_hidden)
      and case nullif(p_status, '') when 'active' then c.ends_at > now() when 'expired' then c.ends_at <= now() else true end
      and private.matches_all(v_words, array[c.search_text, s.search_name])
  ),
  pg as (select * from base order by created_at desc, cid limit v_limit offset (v_page - 1) * v_limit)
  select (select count(*) from base),
         coalesce((select jsonb_agg(private.j_campaign(c, s) order by pg.created_at desc, pg.cid)
                   from pg join public.campaigns c on c.id = pg.cid join public.shops s on s.id = pg.sid), '[]'::jsonb)
  into v_total, v_items;
  return jsonb_build_object('data', v_items, 'meta', private.page_meta(v_page, v_limit, v_total));
end $$;

create function public.admin_hide_campaign(p_id uuid, p_hidden boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  c public.campaigns;
  s public.shops;
begin
  perform private.require_admin();
  update public.campaigns set is_hidden_by_admin = coalesce(p_hidden, false) where id = p_id returning * into c;
  if not found then perform private.err(404, 'CAMPAIGN_NOT_FOUND', 'Kampanya bulunamadı'); end if;
  select * into s from public.shops where id = c.shop_id;
  return private.j_campaign(c, s);
end $$;

create function public.admin_delete_campaign(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_path text;
begin
  perform private.require_admin();
  delete from public.campaigns where id = p_id returning image_path into v_path;
  if not found then perform private.err(404, 'CAMPAIGN_NOT_FOUND', 'Kampanya bulunamadı'); end if;
  return jsonb_build_object('deleted', true, 'orphanedImage', private.orphan_path(v_path));
end $$;

create function public.admin_list_reports(p_status text default null, p_page int default 1, p_limit int default 20) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_page int := private.clamp_page(p_page);
  v_limit int := private.clamp_limit(p_limit);
  v_status text := nullif(p_status, '');
begin
  perform private.require_admin();
  if v_status is not null and v_status not in ('open', 'resolved', 'dismissed') then perform private.verr('status', 'Geçersiz durum'); end if;
  return jsonb_build_object(
    'data', coalesce((
      select jsonb_agg(private.j_report(r) order by r.created_at desc, r.id)
      from public.reports r
      where r.id in (select x.id from public.reports x where v_status is null or x.status = v_status::public.report_status
                     order by x.created_at desc, x.id limit v_limit offset (v_page - 1) * v_limit)
    ), '[]'::jsonb),
    'meta', private.page_meta(v_page, v_limit,
      (select count(*) from public.reports where v_status is null or status = v_status::public.report_status))
  );
end $$;

create function public.admin_update_report(p_id uuid, p_status text, p_admin_note text default null, p_hide_campaign boolean default false)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  a public.profiles := private.require_admin();
  r public.reports;
  v_note text := private.v_text(p_admin_note, 'adminNote', 0, 300);
  v_closed boolean;
begin
  if p_status not in ('open', 'resolved', 'dismissed') then perform private.verr('status', 'Geçersiz durum'); end if;
  select * into r from public.reports where id = p_id for update;
  if not found then perform private.err(404, 'REPORT_NOT_FOUND', 'Şikayet bulunamadı'); end if;

  if coalesce(p_hide_campaign, false) and r.campaign_id is not null then
    update public.campaigns set is_hidden_by_admin = true where id = r.campaign_id;
  end if;
  v_closed := p_status <> 'open';
  update public.reports set
    status = p_status::public.report_status,
    admin_note = coalesce(v_note, admin_note),
    resolved_at = case when v_closed then now() end,
    resolved_by = case when v_closed then a.id end
  where id = r.id returning * into r;

  -- Aynı içerik için açık kalan diğer şikayetler de aynı kararla kapatılır
  if v_closed then
    update public.reports set status = r.status, resolved_at = r.resolved_at, resolved_by = a.id, admin_note = r.admin_note
    where id <> r.id and shop_id is not distinct from r.shop_id and campaign_id is not distinct from r.campaign_id and status = 'open';
  end if;
  return private.j_report(r);
end $$;

create function public.admin_list_client_errors(p_resolved boolean default null, p_page int default 1, p_limit int default 20) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_page int := private.clamp_page(p_page);
  v_limit int := private.clamp_limit(p_limit);
begin
  perform private.require_admin();
  return jsonb_build_object(
    'data', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', e.id, 'message', e.message, 'stack', e.stack, 'context', e.context, 'fatal', e.fatal,
        'platform', e.platform, 'appVersion', e.app_version, 'count', e.count,
        'firstSeenAt', e.first_seen_at, 'lastSeenAt', e.last_seen_at, 'resolved', e.resolved
      ) order by e.last_seen_at desc)
      from (select * from public.client_errors where p_resolved is null or resolved = p_resolved
            order by last_seen_at desc limit v_limit offset (v_page - 1) * v_limit) e
    ), '[]'::jsonb),
    'meta', private.page_meta(v_page, v_limit, (select count(*) from public.client_errors where p_resolved is null or resolved = p_resolved))
  );
end $$;

create function public.admin_set_client_error_resolved(p_id uuid, p_resolved boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_admin();
  update public.client_errors set resolved = coalesce(p_resolved, false) where id = p_id;
  if not found then perform private.err(404, 'NOT_FOUND', 'Kayıt bulunamadı'); end if;
  return jsonb_build_object('ok', true);
end $$;

create function public.admin_delete_resolved_client_errors() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  n int;
begin
  perform private.require_admin();
  delete from public.client_errors where resolved;
  get diagnostics n = row_count;
  return jsonb_build_object('deleted', n);
end $$;

create function public.admin_list_users(
  p_role text default null,
  p_is_active boolean default null,
  p_q text default null,
  p_page int default 1,
  p_limit int default 20
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_page int := private.clamp_page(p_page);
  v_limit int := private.clamp_limit(p_limit);
  v_words text[] := private.search_words(left(p_q, 60));
  v_role text := nullif(p_role, '');
  v_total bigint;
  v_items jsonb;
begin
  perform private.require_admin();
  if v_role is not null and v_role not in ('customer', 'merchant', 'admin') then perform private.verr('role', 'Geçersiz rol'); end if;
  with base as (
    select u.id, u.created_at from public.profiles u
    where (v_role is null or u.role = v_role::public.user_role)
      and (p_is_active is null or u.is_active = p_is_active)
      and private.matches_all(v_words, array[u.search_text])
  ),
  pg as (select * from base order by created_at desc, id limit v_limit offset (v_page - 1) * v_limit)
  select (select count(*) from base),
         coalesce((select jsonb_agg(private.j_user(u) order by pg.created_at desc, pg.id)
                   from pg join public.profiles u on u.id = pg.id), '[]'::jsonb)
  into v_total, v_items;
  return jsonb_build_object('data', v_items, 'meta', private.page_meta(v_page, v_limit, v_total));
end $$;

create function public.admin_list_payments(p_shop_id uuid default null, p_page int default 1, p_limit int default 20) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_page int := private.clamp_page(p_page);
  v_limit int := private.clamp_limit(p_limit);
begin
  perform private.require_admin();
  return jsonb_build_object(
    'data', coalesce((
      select jsonb_agg(private.j_payment(p) order by p.created_at desc, p.id)
      from public.payments p
      where p.id in (select x.id from public.payments x where p_shop_id is null or x.shop_id = p_shop_id
                     order by x.created_at desc, x.id limit v_limit offset (v_page - 1) * v_limit)
    ), '[]'::jsonb),
    'meta', private.page_meta(v_page, v_limit, (select count(*) from public.payments where p_shop_id is null or shop_id = p_shop_id))
  );
end $$;

-- Push hedef kitle sayıları (gönderim öncesi önizleme)
create function public.admin_push_audience(p_district text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_c bigint;
  v_m bigint;
begin
  perform private.require_admin();
  select count(*) filter (where audience = 'customer'), count(*) filter (where audience = 'merchant')
  into v_c, v_m
  from public.device_tokens where nullif(p_district, '') is null or district = p_district;
  return jsonb_build_object('customers', v_c, 'merchants', v_m, 'all', v_c + v_m);
end $$;

create function public.admin_list_push(p_page int default 1, p_limit int default 20) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_page int := private.clamp_page(p_page);
  v_limit int := private.clamp_limit(p_limit);
begin
  perform private.require_admin();
  return jsonb_build_object(
    'data', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', n.id, 'title', n.title, 'body', n.body, 'audience', n.audience, 'district', n.district, 'route', n.route,
        'targetCount', n.target_count, 'successCount', n.success_count, 'failureCount', n.failure_count,
        'sentByName', (select name from public.profiles where id = n.sent_by), 'createdAt', n.created_at
      ) order by n.created_at desc)
      from (select * from public.push_notifications order by created_at desc limit v_limit offset (v_page - 1) * v_limit) n
    ), '[]'::jsonb),
    'meta', private.page_meta(v_page, v_limit, (select count(*) from public.push_notifications))
  );
end $$;

-- =====================================================================================
-- RPC: Yalnızca Edge Function'lar (service_role) — Auth yönetici API'siyle birlikte kullanılır
-- =====================================================================================

-- Kayıt formu: işletme alanlarını hesap oluşturmadan ÖNCE doğrular
create function public.svc_validate_shop(p_body jsonb) returns jsonb
language sql stable security definer set search_path = '' as $$ select private.shop_input(p_body, false) $$;

-- Kayıt sonrası: koşul onayını işler, esnafsa işletmeyi (onay bekliyor) oluşturur
create function public.svc_finish_registration(p_user uuid, p_shop jsonb default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  o jsonb;
begin
  update public.profiles set terms_version = (private.cfg()).legal_version, terms_accepted_at = now() where id = p_user;
  if p_shop is not null then
    o := private.shop_input(p_shop, false);
    insert into public.shops (owner_id, name, category, district, neighborhood, address, phone, whatsapp, description)
    values (p_user, o ->> 'name', o ->> 'category', o ->> 'district', o ->> 'neighborhood', o ->> 'address',
            o ->> 'phone', o ->> 'whatsapp', o ->> 'description');
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- Admin esnaf adına onaylı işletme açar (deneme süresiyle)
create function public.svc_create_approved_shop(p_owner uuid, p_shop jsonb, p_admin uuid, p_trial_days int default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  o jsonb := private.shop_input(p_shop, false);
  s public.shops;
  v_trial int := coalesce(p_trial_days, (private.cfg()).trial_days);
begin
  if v_trial not between 0 and 90 then perform private.verr('trialDays', 'Deneme süresi 0-90 gün olmalı'); end if;
  insert into public.shops (owner_id, name, category, district, neighborhood, address, phone, whatsapp, description,
                            status, reviewed_at, reviewed_by)
  values (p_owner, o ->> 'name', o ->> 'category', o ->> 'district', o ->> 'neighborhood', o ->> 'address',
          o ->> 'phone', o ->> 'whatsapp', o ->> 'description', 'approved', now(), p_admin)
  returning * into s;
  if v_trial > 0 then perform private.extend_subscription(s.id, v_trial, null, p_admin); end if;
  select * into s from public.shops where id = s.id;
  return private.j_managed_shop(s);
end $$;

-- Edge Function'larda hız sınırı (kayıt, hesap silme)
create function public.svc_rate_limit(p_key text, p_max int, p_window_seconds int, p_message text default null) returns void
language sql security definer set search_path = '' as $$
  select private.rate_limit(p_key, p_max, make_interval(secs => p_window_seconds), p_message);
$$;

-- Kullanıcının tüm oturumlarını kapatır (refresh token'lar geçersizleşir)
create function public.svc_revoke_sessions(p_user uuid) returns void
language sql security definer set search_path = '' as $$
  delete from auth.sessions where user_id = p_user;
$$;

-- Hesabı aç/kapat: esnafsa işletmesi ve kampanyaları da yayından kalkar / geri gelir
create function public.svc_set_user_active(p_user uuid, p_active boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  u public.profiles;
begin
  update public.profiles set is_active = p_active where id = p_user returning * into u;
  if not found then perform private.err(404, 'USER_NOT_FOUND', 'Kullanıcı bulunamadı'); end if;
  update public.shops set owner_active = p_active where owner_id = p_user and owner_active is distinct from p_active;
  if not p_active then
    -- Bildirim listesinden çıkar (cihaz misafir müşteri olarak kalır)
    update public.device_tokens set user_id = null, audience = 'customer', district = null where user_id = p_user;
  end if;
  return private.j_user(u);
end $$;

create function public.svc_mark_temp_password(p_user uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  u public.profiles;
begin
  update public.profiles set must_change_password = true where id = p_user returning * into u;
  if not found then perform private.err(404, 'USER_NOT_FOUND', 'Kullanıcı bulunamadı'); end if;
  return private.j_user(u);
end $$;

-- Hesap silme hazırlığı: silinecek görsel klasörünü döndürür, şikayet/cihaz kayıtlarının kişiyle bağını koparır
create function public.svc_prepare_account_deletion(p_user uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  u public.profiles;
  v_shop uuid;
begin
  select * into u from public.profiles where id = p_user;
  if not found then perform private.err(404, 'USER_NOT_FOUND', 'Hesap bulunamadı'); end if;
  if u.role = 'admin' then perform private.err(403, 'ADMIN_DELETE_FORBIDDEN', 'Yönetici hesapları uygulamadan silinemez'); end if;
  select id into v_shop from public.shops where owner_id = p_user;
  -- Kullanıcının gönderdiği şikayetler moderasyon geçmişi için kalır ama kişiyle bağı koparılır
  update public.reports set reporter_id = null, reporter_key = null where reporter_id = p_user or reporter_key = 'u:' || p_user;
  -- Cihaz uygulamayı kullanmaya devam edebilir: misafir müşteri cihazına çevrilir
  update public.device_tokens set user_id = null, audience = 'customer', district = null where user_id = p_user;
  -- Ödeme kayıtları muhasebe için kalır (işletme adı kopyası ile)
  update public.payments p set shop_name = s.name from public.shops s where s.id = p.shop_id and s.id = v_shop;
  return jsonb_build_object('shopId', v_shop, 'role', u.role);
end $$;

create function public.svc_get_profile(p_user uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', id, 'role', role, 'isActive', is_active, 'email', email, 'name', name)
  from public.profiles where id = p_user
$$;

-- Push gönderimi için hedef token listesi + geçmiş kaydı
-- (dizi olarak döner: PostgREST'in satır sınırına takılmaz)
create function public.svc_push_tokens(p_audience text, p_district text default null) returns text[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(token), '{}') from public.device_tokens
  where (p_audience = 'all' or audience = case p_audience when 'customers' then 'customer' when 'merchants' then 'merchant' end)
    and (nullif(p_district, '') is null or district = p_district)
$$;

create function public.svc_delete_tokens(p_tokens text[]) returns void
language sql security definer set search_path = '' as $$
  delete from public.device_tokens where token = any (p_tokens);
$$;

-- =====================================================================================
-- Yetkiler: varsayılan EXECUTE hakkını kaldır, rollere tek tek ver
-- =====================================================================================
revoke execute on all functions in schema public from public, anon, authenticated;

grant execute on function
  public.get_meta(),
  public.list_campaigns(text[], text[], text, text, int, int),
  public.get_campaign(uuid, text),
  public.list_shops(text[], text[], text, int, int),
  public.get_shop(text, text),
  public.track_event(text, uuid, uuid, text),
  public.create_report(uuid, uuid, text, text, text),
  public.log_client_error(text, text, text, boolean, text, text),
  public.register_device(text, text, text),
  public.unregister_device(text)
to anon, authenticated;

grant execute on function
  public.get_me(boolean),
  public.update_me(jsonb),
  public.accept_terms(),
  public.merchant_get_shop(),
  public.merchant_update_shop(jsonb),
  public.merchant_set_shop_image(text, text, text),
  public.merchant_subscription(),
  public.merchant_payments(),
  public.merchant_stats(),
  public.merchant_list_campaigns(text),
  public.merchant_get_campaign(uuid),
  public.merchant_create_campaign(jsonb),
  public.merchant_update_campaign(uuid, jsonb),
  public.merchant_set_published(uuid, boolean),
  public.merchant_duplicate_campaign(uuid, timestamptz, timestamptz),
  public.merchant_delete_campaign(uuid),
  public.admin_dashboard(),
  public.admin_list_shops(text, text, text, text, text, int, int),
  public.admin_get_shop(uuid),
  public.admin_update_shop(uuid, jsonb),
  public.admin_approve_shop(uuid, int),
  public.admin_reject_shop(uuid, text),
  public.admin_suspend_shop(uuid, text),
  public.admin_reactivate_shop(uuid),
  public.admin_update_subscription(uuid, int, timestamptz, numeric, text),
  public.admin_list_campaigns(uuid, text, boolean, text, text, int, int),
  public.admin_hide_campaign(uuid, boolean),
  public.admin_delete_campaign(uuid),
  public.admin_list_reports(text, int, int),
  public.admin_update_report(uuid, text, text, boolean),
  public.admin_list_client_errors(boolean, int, int),
  public.admin_set_client_error_resolved(uuid, boolean),
  public.admin_delete_resolved_client_errors(),
  public.admin_list_users(text, boolean, text, int, int),
  public.admin_list_payments(uuid, int, int),
  public.admin_push_audience(text),
  public.admin_list_push(int, int)
to authenticated;

grant execute on all functions in schema public to service_role;

-- Bundan sonra oluşturulacak fonksiyonlar da varsayılan olarak herkese açık olmasın
-- (PUBLIC hakkı global varsayılandır; şema bazlı değil, global olarak kaldırılmalı)
alter default privileges revoke execute on functions from public;
alter default privileges in schema public revoke execute on functions from anon, authenticated;

-- =====================================================================================
-- Storage: "images" kovası
--   shops/<shopId>/<tür>-<zaman>-<rastgele>.<uzantı>
--   Okuma herkese açık; yazma/silme yalnızca işletme sahibi (kendi klasörü) ve admin.
-- =====================================================================================
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('images', 'images', true, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set public = excluded.public, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

grant execute on function private.my_shop_id(), private.is_admin() to authenticated;

create policy "images: esnaf kendi klasörünü görür" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'images'
    and (storage.foldername(name))[1] = 'shops'
    and (storage.foldername(name))[2] = private.my_shop_id()::text
  );

create policy "images: esnaf kendi klasörüne yükler" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'images'
    and (storage.foldername(name))[1] = 'shops'
    and (storage.foldername(name))[2] = private.my_shop_id()::text
  );

create policy "images: esnaf kendi görsellerini siler, admin hepsini" on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'images'
    and (
      ((storage.foldername(name))[1] = 'shops' and (storage.foldername(name))[2] = private.my_shop_id()::text)
      or private.is_admin()
    )
  );

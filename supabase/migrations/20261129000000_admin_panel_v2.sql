-- =====================================================================================
-- Hatay Mobil Esnafım — Yönetim paneli v2
--
--   * Admin rolleri (süper admin / moderatör / muhasebe) + yetki kontrolü
--   * İşlem kaydı (audit log)
--   * Uygulama ayarları: bakım modu, kampanya onayı, yasaklı kelimeler, mağaza adresleri
--   * İlçe / kategori / şikayet sebebi yönetimi (aktif-pasif, sıralama)
--   * Vitrin: ana sayfa bannerları, duyurular, öne çıkan / sponsorlu kampanyalar
--   * Kampanya moderasyonu (onay akışı)
--   * Yasal metinler ve SSS (uygulama içinde gösterilir)
--   * İşletme doğrulama rozeti
--   * Bildirimler: hedefli push / e-posta / SMS, zamanlanmış gönderim (pg_cron), şablonlar
--   * Raporlama: analiz, gelir ve abonelik yenileme, CSV dışa aktarma
--   * Özellik anahtarları (feature flags)
--   * KVKK başvuruları
--
-- İlk migration'daki (20261128000000_init.sql) kurallar geçerlidir: tablolar RLS açık ve politikasız,
-- tüm erişim SECURITY DEFINER RPC'lerle.
-- =====================================================================================

-- -------------------------------------------------------------------------------------
-- 1. Şema değişiklikleri
-- -------------------------------------------------------------------------------------

-- Admin rolü (yalnızca role = 'admin' kullanıcılar için anlamlı)
alter table public.profiles add column admin_role text
  check (admin_role in ('super', 'moderator', 'accountant'));
update public.profiles set admin_role = 'super' where role = 'admin' and admin_role is null;

-- Sabit listeler: aktif / pasif
alter table public.districts add column is_active boolean not null default true;
alter table public.categories add column is_active boolean not null default true;
alter table public.report_reasons add column is_active boolean not null default true;

-- Uygulama ayarları
alter table public.app_config
  add column maintenance_mode boolean not null default false,
  add column maintenance_message text check (char_length(maintenance_message) <= 300),
  add column require_campaign_approval boolean not null default false,
  add column banned_words text[] not null default '{}',
  add column store_url_android text,
  add column store_url_ios text;

-- İşletme doğrulama rozeti
alter table public.shops
  add column is_verified boolean not null default false,
  add column verified_at timestamptz;

-- Kampanya moderasyonu + vitrin
alter table public.campaigns
  add column moderation_status text not null default 'approved' check (moderation_status in ('pending', 'approved', 'rejected')),
  add column moderation_note text check (char_length(moderation_note) <= 300),
  add column moderated_at timestamptz,
  add column moderated_by uuid references public.profiles (id) on delete set null,
  add column featured_kind text check (featured_kind in ('featured', 'sponsored')),
  add column featured_until timestamptz,
  add column featured_rank smallint not null default 0;
create index campaigns_moderation_idx on public.campaigns (moderation_status, created_at desc) where moderation_status <> 'approved';
create index campaigns_featured_idx on public.campaigns (featured_rank) where featured_kind is not null;

-- Müşteri cihazında seçili kategori (kategoriye göre hedefli bildirim için)
alter table public.device_tokens add column category text references public.categories (key) on delete set null;

-- Bildirim geçmişi → push / e-posta / SMS, zamanlanmış gönderim
alter table public.push_notifications drop constraint if exists push_notifications_audience_check;
alter table public.push_notifications drop constraint if exists push_notifications_body_check;
alter table public.push_notifications drop constraint if exists push_notifications_title_check;
alter table public.push_notifications
  add constraint push_notifications_audience_check
    check (audience in ('customers', 'merchants', 'all', 'merchants_active', 'merchants_expiring', 'merchants_expired')),
  add constraint push_notifications_title_check check (char_length(title) <= 120),
  add constraint push_notifications_body_check check (char_length(body) <= 4000),
  add column channel text not null default 'push' check (channel in ('push', 'email', 'sms')),
  add column status text not null default 'sent' check (status in ('scheduled', 'sending', 'sent', 'failed', 'cancelled')),
  add column category text references public.categories (key) on delete set null,
  add column scheduled_at timestamptz,
  add column sent_at timestamptz,
  add column error text check (char_length(error) <= 500),
  add column updated_at timestamptz not null default now();
update public.push_notifications set sent_at = created_at where sent_at is null;
create index push_notifications_due_idx on public.push_notifications (scheduled_at) where status = 'scheduled';
create trigger push_notifications_touch before update on public.push_notifications
  for each row execute function private.touch_updated_at();

-- İşlem kaydı
create table public.audit_log (
  id bigint generated always as identity primary key,
  actor_id uuid references public.profiles (id) on delete set null,
  actor_name text,
  action text not null,
  target_type text,
  target_id text,
  target_label text,
  details jsonb,
  created_at timestamptz not null default now()
);
create index audit_log_created_idx on public.audit_log (created_at desc);
create index audit_log_target_idx on public.audit_log (target_type, target_id, created_at desc);
create index audit_log_actor_idx on public.audit_log (actor_id, created_at desc);

-- Ana sayfa bannerları
create table public.banners (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(title) between 2 and 80),
  subtitle text check (char_length(subtitle) <= 160),
  image_url text,
  image_path text,
  bg_color text check (bg_color ~ '^#[0-9A-Fa-f]{6}$'),
  link_type text not null default 'none' check (link_type in ('none', 'campaign', 'shop', 'url', 'route')),
  link_value text check (char_length(link_value) <= 500),
  district text references public.districts (key) on delete set null,
  starts_at timestamptz,
  ends_at timestamptz,
  is_active boolean not null default true,
  sort int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create trigger banners_touch before update on public.banners for each row execute function private.touch_updated_at();

-- Uygulama içi duyurular (müşteri ana sayfası / esnaf paneli)
create table public.announcements (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(title) between 2 and 80),
  body text not null check (char_length(body) between 2 and 600),
  kind text not null default 'info' check (kind in ('info', 'success', 'warning', 'promo')),
  audience text not null default 'all' check (audience in ('all', 'customers', 'merchants')),
  district text references public.districts (key) on delete set null,
  link_type text not null default 'none' check (link_type in ('none', 'campaign', 'shop', 'url', 'route')),
  link_value text check (char_length(link_value) <= 500),
  starts_at timestamptz,
  ends_at timestamptz,
  is_active boolean not null default true,
  dismissible boolean not null default true,
  sort int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create trigger announcements_touch before update on public.announcements for each row execute function private.touch_updated_at();

-- Yasal metinler (uygulama içinde gösterilir; boşsa web sayfası açılır)
create table public.legal_docs (
  key text primary key check (key ~ '^[a-z0-9-]{2,40}$'),
  title text not null check (char_length(title) between 2 and 80),
  body text check (char_length(body) <= 60000),
  sort int not null default 0,
  version text,
  updated_by uuid references public.profiles (id) on delete set null,
  updated_at timestamptz not null default now()
);

-- Sık sorulan sorular
create table public.faqs (
  id uuid primary key default gen_random_uuid(),
  question text not null check (char_length(question) between 5 and 200),
  answer text not null check (char_length(answer) between 2 and 3000),
  audience text not null default 'all' check (audience in ('all', 'customers', 'merchants')),
  sort int not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create trigger faqs_touch before update on public.faqs for each row execute function private.touch_updated_at();

-- Özellik anahtarları
create table public.feature_flags (
  key text primary key check (key ~ '^[a-z0-9_]{2,40}$'),
  label text not null check (char_length(label) between 2 and 80),
  description text check (char_length(description) <= 300),
  enabled boolean not null default true,
  audience text not null default 'all' check (audience in ('all', 'customers', 'merchants')),
  updated_by uuid references public.profiles (id) on delete set null,
  updated_at timestamptz not null default now()
);

-- Bildirim şablonları
create table public.push_templates (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 2 and 60),
  channel text not null default 'push' check (channel in ('push', 'email', 'sms')),
  title text not null check (char_length(title) between 2 and 120),
  body text not null check (char_length(body) between 2 and 4000),
  route text check (char_length(route) <= 200),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create trigger push_templates_touch before update on public.push_templates for each row execute function private.touch_updated_at();

-- KVKK başvuruları (md. 11 hakları; 30 gün içinde yanıt zorunlu)
create table public.privacy_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.profiles (id) on delete set null,
  name text not null check (char_length(name) between 2 and 80),
  email text not null check (char_length(email) between 5 and 200),
  phone text check (char_length(phone) <= 20),
  kind text not null check (kind in ('access', 'export', 'deletion', 'correction', 'objection', 'other')),
  message text check (char_length(message) <= 2000),
  status text not null default 'open' check (status in ('open', 'in_progress', 'completed', 'rejected')),
  response text check (char_length(response) <= 2000),
  admin_note text check (char_length(admin_note) <= 1000),
  due_at timestamptz not null default now() + interval '30 days',
  handled_by uuid references public.profiles (id) on delete set null,
  completed_at timestamptz,
  reporter_key text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index privacy_requests_status_idx on public.privacy_requests (status, created_at desc);
create index privacy_requests_user_idx on public.privacy_requests (user_id) where user_id is not null;
create trigger privacy_requests_touch before update on public.privacy_requests for each row execute function private.touch_updated_at();

alter table public.audit_log enable row level security;
alter table public.banners enable row level security;
alter table public.announcements enable row level security;
alter table public.legal_docs enable row level security;
alter table public.faqs enable row level security;
alter table public.feature_flags enable row level security;
alter table public.push_templates enable row level security;
alter table public.privacy_requests enable row level security;
revoke all on all tables in schema public from anon, authenticated;

-- Zamanlanmış gönderim için sunucu ayarları (pg_cron → push Edge Function)
insert into private.settings (key, value) values
  ('cron_secret', encode(extensions.gen_random_bytes(24), 'hex')),
  ('functions_url', 'https://tzxvbftxepcrqqejhwnq.supabase.co/functions/v1')
on conflict (key) do nothing;

-- -------------------------------------------------------------------------------------
-- 2. Yardımcılar: yetki, işlem kaydı, yasaklı kelime, bağlantı doğrulama
-- -------------------------------------------------------------------------------------

-- Yetki tablosu:
--   any        → tüm yöneticiler (genel bakış, esnaf/kampanya görüntüleme, analiz)
--   moderation → süper admin + moderatör (kampanyalar, şikayetler, kampanya onayı)
--   finance    → süper admin + muhasebe (ödemeler, abonelik, gelir raporu)
--   super      → yalnızca süper admin (diğer her şey)
create function private.has_perm(p_role text, p_perm text) returns boolean
language sql immutable as $$
  select case p_perm
    when 'any' then p_role is not null
    when 'moderation' then p_role in ('super', 'moderator')
    when 'finance' then p_role in ('super', 'accountant')
    else p_role = 'super'
  end
$$;

create function private.require_perm(p_perm text) returns public.profiles
language plpgsql stable security definer set search_path = '' as $$
declare
  v public.profiles := private.require_admin();
begin
  if not private.has_perm(coalesce(v.admin_role, 'super'), p_perm) then
    perform private.err(403, 'FORBIDDEN', 'Bu işlem için yetkiniz yok');
  end if;
  return v;
end $$;

create function private.audit(p_action text, p_type text, p_id text, p_label text, p_details jsonb default null) returns void
language sql security definer set search_path = '' as $$
  insert into public.audit_log (actor_id, actor_name, action, target_type, target_id, target_label, details)
  select auth.uid(), (select name from public.profiles where id = auth.uid()), p_action, p_type, p_id, left(p_label, 200),
         nullif(jsonb_strip_nulls(coalesce(p_details, '{}'::jsonb)), '{}'::jsonb)
$$;

-- Metinde yasaklı kelime/ifade varsa ilkini döndürür (Türkçe harf ve büyük/küçük harf duyarsız, tam kelime)
create function private.banned_hit(p text) returns text
language sql stable security definer set search_path = '' as $$
  select w from unnest((select banned_words from public.app_config where id)) w
  where nullif(btrim(w), '') is not null and coalesce(p, '') <> ''
    and private.tr_fold(p) ~ ('(^|[^a-z0-9])' || regexp_replace(private.tr_fold(btrim(w)), '([.^$*+?()\[\]{}|\\-])', '\\\1', 'g') || '($|[^a-z0-9])')
  limit 1
$$;

create function private.assert_clean(p_text text, p_field text) returns void
language plpgsql stable security definer set search_path = '' as $$
declare
  v text := private.banned_hit(p_text);
begin
  if v is not null then perform private.verr(p_field, 'Metinde izin verilmeyen bir ifade var: "' || v || '"'); end if;
end $$;

-- Bağlantı (banner / duyuru): uygulama içi sayfa, kampanya, işletme veya web adresi
create function private.v_link(p_type text, p_value text) returns text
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
  elsif p_type = 'route' and v !~ '^/(shops|account|faq|merchant/(campaigns|stats|shop|subscription))?$' then
    perform private.verr('linkValue', 'Geçersiz uygulama sayfası');
  end if;
  return v;
end $$;

create function private.jbool(p jsonb, k text, p_default boolean) returns boolean
language plpgsql immutable as $$
begin
  if not (p ? k) or jsonb_typeof(p -> k) = 'null' then return p_default; end if;
  if jsonb_typeof(p -> k) <> 'boolean' then perform private.verr(k, 'Geçersiz değer'); end if;
  return (p ->> k)::boolean;
end $$;

create function private.jint(p jsonb, k text, p_min int, p_max int, p_message text) returns int
language plpgsql immutable as $$
declare
  v numeric;
begin
  if jsonb_typeof(p -> k) is distinct from 'number' then perform private.verr(k, p_message); end if;
  v := (p ->> k)::numeric;
  if v <> trunc(v) or v < p_min or v > p_max then perform private.verr(k, p_message); end if;
  return v::int;
end $$;

-- Görsel artık hiçbir kayıtta kullanılmıyorsa yolunu döndürür (istemci depodan siler) — bannerlar da dahil
create or replace function private.orphan_path(p_path text) returns text
language sql stable security definer set search_path = '' as $$
  select p_path where p_path is not null
    and not exists (select 1 from public.campaigns where image_path = p_path)
    and not exists (select 1 from public.shops where logo_path = p_path or cover_path = p_path)
    and not exists (select 1 from public.banners where image_path = p_path)
$$;

-- auth.users → profiles: admin rolü app_metadata.admin_role'den (yoksa süper admin)
create or replace function private.on_auth_user_created() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_role public.user_role := 'customer';
  v_admin text;
begin
  if new.raw_app_meta_data ->> 'role' in ('customer', 'merchant', 'admin') then
    v_role := (new.raw_app_meta_data ->> 'role')::public.user_role;
  end if;
  if v_role = 'admin' then
    v_admin := coalesce(nullif(new.raw_app_meta_data ->> 'admin_role', ''), 'super');
    if v_admin not in ('super', 'moderator', 'accountant') then v_admin := 'super'; end if;
  end if;
  insert into public.profiles (id, name, email, phone, role, admin_role, must_change_password)
  values (
    new.id,
    left(coalesce(nullif(trim(new.raw_user_meta_data ->> 'name'), ''), split_part(new.email, '@', 1)), 80),
    lower(coalesce(new.email, '')),
    nullif(trim(new.raw_user_meta_data ->> 'phone'), ''),
    v_role,
    v_admin,
    coalesce((new.raw_app_meta_data ->> 'must_change_password')::boolean, false)
  );
  return new;
end $$;

-- Rolü admin yapılan profile varsayılan admin rolü
create function private.profiles_admin_role() returns trigger
language plpgsql as $$
begin
  if new.role = 'admin' and new.admin_role is null then new.admin_role := 'super'; end if;
  if new.role <> 'admin' then new.admin_role := null; end if;
  return new;
end $$;
create trigger profiles_admin_role before insert or update of role, admin_role on public.profiles
  for each row execute function private.profiles_admin_role();

-- -------------------------------------------------------------------------------------
-- 3. Görünürlük ve JSON şekilleri (moderasyon, rozet, vitrin)
-- -------------------------------------------------------------------------------------

create or replace function private.campaign_is_public(c public.campaigns, s public.shops) returns boolean
language sql stable as $$
  select c.is_published and not c.is_hidden_by_admin and c.moderation_status = 'approved'
    and c.starts_at <= now() and c.ends_at > now()
    and private.shop_is_public(s)
$$;

create or replace function private.campaign_status(c public.campaigns) returns text
language sql stable as $$
  select case
    when c.is_hidden_by_admin then 'hidden'
    when c.ends_at <= now() then 'expired'
    when c.moderation_status = 'rejected' then 'rejected'
    when c.moderation_status = 'pending' then 'pending_review'
    when not c.is_published then 'unpublished'
    when c.starts_at > now() then 'scheduled'
    else 'active'
  end
$$;

create function private.j_featured(c public.campaigns) returns jsonb
language sql stable as $$
  select case when c.featured_kind is not null and (c.featured_until is null or c.featured_until > now())
    then jsonb_build_object('kind', c.featured_kind, 'until', c.featured_until, 'rank', c.featured_rank) end
$$;

create or replace function private.j_public_shop(s public.shops) returns jsonb
language sql stable as $$
  select jsonb_build_object(
    'id', s.id, 'name', s.name, 'slug', s.slug, 'description', s.description,
    'category', s.category, 'district', s.district, 'neighborhood', s.neighborhood,
    'address', s.address, 'phone', s.phone, 'whatsapp', s.whatsapp,
    'logoUrl', s.logo_url, 'coverUrl', s.cover_url, 'isVerified', s.is_verified
  )
$$;

create or replace function private.j_managed_shop(s public.shops) returns jsonb
language sql stable security definer set search_path = '' as $$
  select private.j_public_shop(s) || jsonb_build_object(
    'logo', private.j_image(s.logo_url, s.logo_path),
    'cover', private.j_image(s.cover_url, s.cover_path),
    'status', s.status,
    'statusReason', s.status_reason,
    'reviewedAt', s.reviewed_at,
    'verifiedAt', s.verified_at,
    'subscription', private.j_sub(s.subscription_ends_at),
    'owner', (
      select jsonb_build_object('id', p.id, 'name', p.name, 'email', p.email, 'phone', p.phone, 'isActive', p.is_active)
      from public.profiles p where p.id = s.owner_id
    ),
    'createdAt', s.created_at,
    'updatedAt', s.updated_at
  )
$$;

create or replace function private.j_shop_summary(s public.shops) returns jsonb
language sql stable as $$
  select case when s.id is null then null else jsonb_build_object(
    'id', s.id, 'name', s.name, 'slug', s.slug, 'category', s.category, 'district', s.district,
    'logoUrl', s.logo_url, 'status', s.status, 'statusReason', s.status_reason, 'isVerified', s.is_verified,
    'subscription', private.j_sub(s.subscription_ends_at)
  ) end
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
    'viewCount', c.view_count, 'callCount', c.call_count, 'whatsappCount', c.whatsapp_count,
    'createdAt', c.created_at,
    'shop', jsonb_build_object('id', s.id, 'name', s.name, 'slug', s.slug, 'logoUrl', s.logo_url, 'district', s.district,
                               'category', s.category, 'isVerified', s.is_verified)
  )
$$;

create or replace function private.j_user(u public.profiles) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', u.id, 'name', u.name, 'email', u.email, 'phone', u.phone, 'role', u.role, 'isActive', u.is_active,
    'adminRole', u.admin_role,
    'mustChangePassword', u.must_change_password,
    -- Yöneticilere onay ekranı gösterilmez
    'termsAccepted', u.role = 'admin' or u.terms_version = (select legal_version from public.app_config where id),
    'lastLoginAt', u.last_login_at, 'createdAt', u.created_at
  )
$$;

-- -------------------------------------------------------------------------------------
-- 4. Girdi doğrulama: yasaklı kelime kontrolü eklendi
-- -------------------------------------------------------------------------------------

create or replace function private.shop_input(p jsonb, p_partial boolean) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  o jsonb := '{}'::jsonb;
  v text;
begin
  p := coalesce(p, '{}'::jsonb);
  if jsonb_typeof(p) <> 'object' then perform private.verr(null, 'Gönderilen bilgiler geçersiz'); end if;

  if not p_partial or p ? 'name' then
    o := o || jsonb_build_object('name', private.v_text(private.jtext(p, 'name'), 'name', 2, 80, 'İşletme adı en az 2 karakter olmalı'));
    perform private.assert_clean(o ->> 'name', 'name');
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
    perform private.assert_clean(o ->> 'description', 'description');
  end if;

  if p_partial and o = '{}'::jsonb then perform private.verr(null, 'Güncellenecek en az bir alan gönderin'); end if;
  return o;
end $$;

create or replace function private.apply_campaign_input(c public.campaigns, p jsonb, p_create boolean) returns public.campaigns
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
  perform private.assert_clean(c.title, 'title');
  perform private.assert_clean(c.description, 'description');
  perform private.assert_clean(c.unit, 'unit');
  return c;
end $$;

-- Yeni / içeriği değişen kampanyanın moderasyon durumu
create function private.initial_moderation() returns text
language sql stable security definer set search_path = '' as $$
  select case when (select require_campaign_approval from public.app_config where id) then 'pending' else 'approved' end
$$;

-- -------------------------------------------------------------------------------------
-- 5. Herkese açık RPC'ler (güncellenen + yeni)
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
    'flags', coalesce((select jsonb_object_agg(f.key, jsonb_build_object('enabled', f.enabled, 'audience', f.audience)) from public.feature_flags f), '{}'::jsonb)
  )
  from public.app_config c where c.id
$$;

-- Ana sayfa / esnaf paneli içerikleri: bannerlar, duyurular, öne çıkan kampanyalar
create function public.get_home(p_district text default null, p_audience text default 'customers') returns jsonb
language sql stable security definer set search_path = '' as $$
  with params as (
    select nullif(btrim(coalesce(p_district, '')), '') as d,
           case when p_audience = 'merchants' then 'merchants' else 'customers' end as aud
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
        select c, s, row_number() over (order by (c.featured_kind = 'sponsored') desc, c.featured_rank, c.created_at desc) as ord
        from public.campaigns c join public.shops s on s.id = c.shop_id, params
        where c.featured_kind is not null and (c.featured_until is null or c.featured_until > now())
          and private.campaign_is_public(c, s)
          and (params.d is null or s.district = params.d)
        order by ord
        limit 12
      ) x
    ), '[]'::jsonb) end
  )
$$;

create function public.get_legal(p_key text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  d public.legal_docs;
begin
  select * into d from public.legal_docs where key = p_key;
  if not found then perform private.err(404, 'NOT_FOUND', 'Metin bulunamadı'); end if;
  return jsonb_build_object('key', d.key, 'title', d.title, 'body', d.body, 'version', d.version, 'updatedAt', d.updated_at);
end $$;

create function public.get_faqs(p_audience text default 'customers') returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'question', f.question, 'answer', f.answer) order by f.sort, f.created_at), '[]'::jsonb)
  from public.faqs f
  where f.is_active and f.audience in ('all', case when p_audience = 'merchants' then 'merchants' else 'customers' end)
$$;

-- Ana sayfa akışı: moderasyondan geçmemiş kampanyalar gösterilmez
create or replace function public.list_campaigns(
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
    where c.is_published and not c.is_hidden_by_admin and c.moderation_status = 'approved'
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

create or replace function public.get_shop(p_id_or_slug text, p_client text default null) returns jsonb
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
        where x.shop_id = s.id and x.is_published and not x.is_hidden_by_admin and x.moderation_status = 'approved'
          and x.starts_at <= now() and x.ends_at > now()
        order by x.created_at desc limit 50
      )
    ), '[]'::jsonb)
  );
end $$;

-- Cihaz kaydı: müşteride seçili kategori de tutulur (kategoriye göre hedefli bildirim)
drop function public.register_device(text, text, text);
create function public.register_device(p_token text, p_platform text, p_district text default null, p_category text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_token text := btrim(coalesce(p_token, ''));
  v_audience text := 'customer';
  v_district text := nullif(btrim(coalesce(p_district, '')), '');
  v_category text := nullif(btrim(coalesce(p_category, '')), '');
  v_user uuid := auth.uid();
  v_role public.user_role;
begin
  if char_length(v_token) not between 20 and 4096 then perform private.verr('token', 'Geçersiz token'); end if;
  if p_platform not in ('android', 'ios') then perform private.verr('platform', 'Geçersiz platform'); end if;
  if v_district is not null and not exists (select 1 from public.districts where key = v_district) then v_district := null; end if;
  if v_category is not null and not exists (select 1 from public.categories where key = v_category) then v_category := null; end if;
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

  insert into public.device_tokens (token, platform, user_id, audience, district, category, last_seen_at)
  values (v_token, p_platform, v_user, v_audience, v_district, v_category, now())
  on conflict (token) do update set
    platform = excluded.platform, user_id = excluded.user_id, audience = excluded.audience,
    district = excluded.district, category = excluded.category, last_seen_at = now();
  return jsonb_build_object('ok', true);
end $$;

-- KVKK başvurusu (misafir veya giriş yapmış kullanıcı)
create function public.create_privacy_request(
  p_kind text,
  p_name text default null,
  p_email text default null,
  p_phone text default null,
  p_message text default null,
  p_client text default null
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_key text := private.client_key(p_client);
  u public.profiles;
  v_name text;
  v_email text;
  v_msg text := private.v_text(p_message, 'message', 0, 2000);
begin
  if p_kind is null or p_kind not in ('access', 'export', 'deletion', 'correction', 'objection', 'other') then
    perform private.verr('kind', 'Başvuru türünü seçin');
  end if;
  perform private.rate_limit('pr:' || coalesce(v_key, 'anon'), 5, interval '1 day', 'Bugün çok fazla başvuru gönderdiniz, lütfen yarın tekrar deneyin');
  if auth.uid() is not null then
    select * into u from public.profiles where id = auth.uid();
  end if;
  v_name := coalesce(private.v_text(p_name, 'name', 0, 80), u.name);
  v_email := lower(coalesce(private.v_text(p_email, 'email', 0, 200), u.email));
  if v_name is null or char_length(v_name) < 2 then perform private.verr('name', 'Ad soyad girin'); end if;
  if v_email is null or v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then perform private.verr('email', 'Geçerli bir e-posta girin'); end if;
  if p_kind in ('correction', 'objection', 'other') and coalesce(char_length(v_msg), 0) < 5 then
    perform private.verr('message', 'Talebinizi kısaca açıklayın');
  end if;

  insert into public.privacy_requests (user_id, name, email, phone, kind, message, reporter_key)
  values (u.id, v_name, v_email, private.v_phone(p_phone, 'phone', false, false), p_kind, v_msg, v_key);
  return jsonb_build_object('received', true);
end $$;

create function private.j_privacy(r public.privacy_requests) returns jsonb
language sql stable as $$
  select jsonb_build_object(
    'id', r.id, 'kind', r.kind, 'name', r.name, 'email', r.email, 'phone', r.phone, 'message', r.message,
    'status', r.status, 'response', r.response, 'dueAt', r.due_at, 'completedAt', r.completed_at, 'createdAt', r.created_at
  )
$$;

create function public.my_privacy_requests() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  u public.profiles := private.me();
begin
  return coalesce((
    select jsonb_agg(private.j_privacy(r) order by r.created_at desc)
    from (select * from public.privacy_requests where user_id = u.id order by created_at desc limit 20) r
  ), '[]'::jsonb);
end $$;

-- -------------------------------------------------------------------------------------
-- 6. Esnaf RPC'leri: moderasyon akışı
-- -------------------------------------------------------------------------------------

create or replace function public.merchant_list_campaigns(p_status text default 'active') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops := private.my_shop();
  v_status text := coalesce(p_status, 'active');
begin
  if v_status not in ('active', 'review', 'scheduled', 'expired', 'unpublished', 'all') then perform private.verr('status', 'Geçersiz durum'); end if;
  return coalesce((
    select jsonb_agg(private.j_campaign(c, s) order by c.created_at desc)
    from public.campaigns c
    where c.id in (
      select x.id from public.campaigns x
      where x.shop_id = s.id and case v_status
        when 'active' then x.is_published and x.starts_at <= now() and x.ends_at > now() and x.moderation_status = 'approved'
        when 'review' then x.moderation_status <> 'approved' and x.ends_at > now()
        when 'scheduled' then x.is_published and x.starts_at > now() and x.moderation_status = 'approved'
        when 'expired' then x.ends_at <= now()
        when 'unpublished' then not x.is_published and x.ends_at > now() and x.moderation_status = 'approved'
        else true
      end
      order by x.created_at desc limit 100
    )
  ), '[]'::jsonb);
end $$;

create or replace function public.merchant_create_campaign(p_body jsonb) returns jsonb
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

  insert into public.campaigns (shop_id, title, description, old_price, new_price, unit, image_url, image_path, starts_at, ends_at,
                                is_published, moderation_status)
  values (c.shop_id, c.title, c.description, c.old_price, c.new_price, c.unit, c.image_url, c.image_path, c.starts_at, c.ends_at,
          c.is_published, private.initial_moderation())
  returning * into c;
  return private.j_campaign(c, s);
end $$;

create or replace function public.merchant_update_campaign(p_id uuid, p_body jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops := private.my_shop(true);
  c public.campaigns;
  o public.campaigns;
begin
  perform private.require_approved(s);
  select * into c from public.campaigns where id = p_id and shop_id = s.id for update;
  if not found then perform private.err(404, 'CAMPAIGN_NOT_FOUND', 'Kampanya bulunamadı'); end if;
  o := c;

  c := private.apply_campaign_input(c, p_body, false);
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
    moderation_status = c.moderation_status, moderation_note = c.moderation_note
  where id = c.id returning * into c;

  return jsonb_build_object(
    'campaign', private.j_campaign(c, s),
    'orphanedImage', case when o.image_path is distinct from c.image_path then private.orphan_path(o.image_path) end
  );
end $$;

create or replace function public.merchant_duplicate_campaign(p_id uuid, p_starts_at timestamptz default null, p_ends_at timestamptz default null)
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
  perform private.assert_clean(c.title, 'title');
  perform private.assert_clean(c.description, 'description');

  insert into public.campaigns (shop_id, title, description, old_price, new_price, unit, image_url, image_path, starts_at, ends_at,
                                is_published, moderation_status)
  values (s.id, c.title, c.description, c.old_price, c.new_price, c.unit, c.image_url, c.image_path, c.starts_at, c.ends_at,
          true, private.initial_moderation())
  returning * into c;
  return private.j_campaign(c, s);
end $$;

-- -------------------------------------------------------------------------------------
-- 7. Yönetim paneli — mevcut RPC'ler: yetki + işlem kaydı
-- -------------------------------------------------------------------------------------

create or replace function public.admin_dashboard() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  a public.profiles := private.require_perm('any');
  v_role text := coalesce(a.admin_role, 'super');
  v_month_start timestamptz := date_trunc('month', now() at time zone 'Europe/Istanbul') at time zone 'Europe/Istanbul';
  v_today date := (now() at time zone 'Europe/Istanbul')::date;
begin
  return jsonb_build_object(
    'adminRole', v_role,
    'pendingShops', (select count(*) from public.shops where status = 'pending'),
    'activeShops', (select count(*) from public.shops where status = 'approved' and owner_active and subscription_ends_at > now()),
    'verifiedShops', (select count(*) from public.shops where is_verified),
    'expiringSoonShops', (select count(*) from public.shops where status = 'approved'
                          and subscription_ends_at > now() and subscription_ends_at <= now() + interval '7 days'),
    'expiredShops', (select count(*) from public.shops where status = 'approved'
                     and (subscription_ends_at is null or subscription_ends_at <= now())),
    'activeCampaigns', (select count(*) from public.campaigns c join public.shops s on s.id = c.shop_id
                        where private.campaign_is_public(c, s)),
    'pendingCampaigns', (select count(*) from public.campaigns where moderation_status = 'pending' and ends_at > now()),
    'featuredCampaigns', (select count(*) from public.campaigns where featured_kind is not null and (featured_until is null or featured_until > now()) and ends_at > now()),
    'customers', (select count(*) from public.profiles where role = 'customer'),
    'newCustomers7d', (select count(*) from public.profiles where role = 'customer' and created_at > now() - interval '7 days'),
    'newShops7d', (select count(*) from public.shops where created_at > now() - interval '7 days'),
    'monthRevenueTry', case when private.has_perm(v_role, 'finance')
      then (select coalesce(sum(amount), 0) from public.payments where status = 'paid' and paid_at >= v_month_start) end,
    'openReports', (select count(*) from public.reports where status = 'open'),
    'openErrors', (select count(*) from public.client_errors where not resolved),
    'openPrivacyRequests', (select count(*) from public.privacy_requests where status in ('open', 'in_progress')),
    'overduePrivacyRequests', (select count(*) from public.privacy_requests where status in ('open', 'in_progress') and due_at < now()),
    'scheduledMessages', (select count(*) from public.push_notifications where status = 'scheduled'),
    'maintenance', (select maintenance_mode from public.app_config where id),
    'campaignApproval', (select require_campaign_approval from public.app_config where id),
    'daily', (
      select jsonb_agg(jsonb_build_object(
        'day', to_char(g.d, 'YYYY-MM-DD'),
        'views', coalesce(x.v, 0), 'contacts', coalesce(x.c, 0)
      ) order by g.d)
      from (select v_today - 13 + i as d from generate_series(0, 13) i) g
      left join (
        select day, sum(campaign_views + shop_views) as v, sum(calls + whatsapps) as c
        from public.daily_stats where day >= v_today - 13 group by day
      ) x on x.day = g.d
    ),
    'recentActivity', case when v_role = 'super' then coalesce((
      select jsonb_agg(jsonb_build_object('id', l.id, 'actorName', l.actor_name, 'action', l.action, 'targetType', l.target_type,
                                          'targetId', l.target_id, 'targetLabel', l.target_label, 'createdAt', l.created_at)
                       order by l.created_at desc)
      from (select * from public.audit_log order by created_at desc limit 8) l
    ), '[]'::jsonb) end
  );
end $$;

create or replace function public.admin_list_shops(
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
  perform private.require_perm('any');
  if v_status is not null and v_status not in ('pending', 'approved', 'rejected', 'suspended') then perform private.verr('status', 'Geçersiz durum'); end if;
  if v_sub is not null and v_sub not in ('active', 'expired', 'expiring', 'none', 'verified') then perform private.verr('subscription', 'Geçersiz filtre'); end if;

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
        when 'verified' then s.is_verified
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

create or replace function public.admin_get_shop(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  a public.profiles := private.require_perm('any');
  s public.shops;
  v_today date := (now() at time zone 'Europe/Istanbul')::date;
begin
  select * into s from public.shops where id = p_id;
  if not found then perform private.err(404, 'SHOP_NOT_FOUND', 'İşletme bulunamadı'); end if;
  return jsonb_build_object(
    'shop', private.j_managed_shop(s),
    'payments', case when private.has_perm(coalesce(a.admin_role, 'super'), 'finance') then coalesce((
      select jsonb_agg(private.j_payment(p) order by p.created_at desc)
      from public.payments p
      where p.id in (select x.id from public.payments x where x.shop_id = s.id order by x.created_at desc limit 50)
    ), '[]'::jsonb) else '[]'::jsonb end,
    'stats', jsonb_build_object(
      'totalCampaigns', (select count(*) from public.campaigns where shop_id = s.id),
      'activeCampaigns', (select count(*) from public.campaigns c where c.shop_id = s.id and private.campaign_is_public(c, s)),
      'last30', (select jsonb_build_object('views', coalesce(sum(campaign_views + shop_views), 0), 'calls', coalesce(sum(calls), 0),
                                           'whatsapps', coalesce(sum(whatsapps), 0))
                 from public.daily_stats where shop_id = s.id and day >= v_today - 29)
    ),
    'history', case when coalesce(a.admin_role, 'super') = 'super' then coalesce((
      select jsonb_agg(jsonb_build_object('action', l.action, 'actorName', l.actor_name, 'details', l.details, 'createdAt', l.created_at)
                       order by l.created_at desc)
      from (select * from public.audit_log where target_type = 'shop' and target_id = s.id::text order by created_at desc limit 30) l
    ), '[]'::jsonb) else '[]'::jsonb end
  );
end $$;

create or replace function public.admin_update_shop(p_id uuid, p_body jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops;
  o jsonb;
begin
  perform private.require_perm('super');
  s := private.admin_shop_for_update(p_id);
  o := private.shop_input(p_body, true);
  s := private.apply_shop_input(s, o);
  s := private.save_shop_fields(s);
  perform private.audit('shop.update', 'shop', s.id::text, s.name, jsonb_build_object('fields', (select jsonb_agg(k) from jsonb_object_keys(o) k)));
  return private.j_managed_shop(s);
end $$;

create or replace function public.admin_approve_shop(p_id uuid, p_trial_days int default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  a public.profiles := private.require_perm('super');
  s public.shops := private.admin_shop_for_update(p_id);
  v_trial int := coalesce(p_trial_days, (private.cfg()).trial_days);
  r record;
begin
  if v_trial not between 0 and 90 then perform private.verr('trialDays', 'Deneme süresi 0-90 gün olmalı'); end if;
  if s.status not in ('pending', 'rejected') then
    perform private.err(409, 'INVALID_STATUS', 'Sadece bekleyen veya reddedilmiş işletmeler onaylanabilir');
  end if;
  update public.shops set status = 'approved', status_reason = null, reviewed_at = now(), reviewed_by = a.id where id = s.id;
  if v_trial > 0 and not coalesce(s.subscription_ends_at > now(), false) then
    select * into r from private.extend_subscription(s.id, v_trial, null, a.id);
    -- Deneme süresi de abonelik geçmişine yazılır (yenileme oranı hesabında kullanılır)
    insert into public.payments (shop_id, shop_name, amount, period_days, provider, status, covered_from, covered_to, paid_at, created_by, note)
    values (s.id, s.name, 0, v_trial, 'manual', 'paid', r.covered_from, r.covered_to, now(), a.id, 'Ücretsiz deneme süresi');
  end if;
  perform private.audit('shop.approve', 'shop', s.id::text, s.name, jsonb_build_object('trialDays', v_trial));
  select * into s from public.shops where id = p_id;
  return private.j_managed_shop(s);
end $$;

create or replace function private.admin_set_status(p_id uuid, p_status public.shop_status, p_reason text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  a public.profiles := private.require_perm('super');
  s public.shops := private.admin_shop_for_update(p_id);
begin
  update public.shops set status = p_status, status_reason = p_reason, reviewed_at = now(), reviewed_by = a.id
  where id = s.id returning * into s;
  perform private.audit(case p_status when 'rejected' then 'shop.reject' when 'suspended' then 'shop.suspend' else 'shop.reactivate' end,
                        'shop', s.id::text, s.name, jsonb_build_object('reason', p_reason));
  return private.j_managed_shop(s);
end $$;

create or replace function public.admin_update_subscription(
  p_id uuid,
  p_extend_days int default null,
  p_ends_at timestamptz default null,
  p_amount numeric default null,
  p_note text default null
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  a public.profiles := private.require_perm('finance');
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
  perform private.audit('shop.subscription', 'shop', s.id::text, s.name,
    jsonb_build_object('extendDays', p_extend_days, 'endsAt', r.covered_to, 'amount', p_amount, 'note', v_note));
  select * into s from public.shops where id = p_id;
  return private.j_managed_shop(s);
end $$;

create function public.admin_set_shop_verified(p_id uuid, p_verified boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.shops;
begin
  perform private.require_perm('super');
  s := private.admin_shop_for_update(p_id);
  update public.shops set is_verified = coalesce(p_verified, false),
    verified_at = case when coalesce(p_verified, false) then coalesce(verified_at, now()) end
  where id = s.id returning * into s;
  perform private.audit(case when s.is_verified then 'shop.verify' else 'shop.unverify' end, 'shop', s.id::text, s.name);
  return private.j_managed_shop(s);
end $$;

drop function public.admin_list_campaigns(uuid, text, boolean, text, text, int, int);
create function public.admin_list_campaigns(
  p_shop_id uuid default null,
  p_district text default null,
  p_hidden boolean default null,
  p_status text default null,
  p_q text default null,
  p_page int default 1,
  p_limit int default 20,
  p_moderation text default null,
  p_featured boolean default null
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_page int := private.clamp_page(p_page);
  v_limit int := private.clamp_limit(p_limit);
  v_words text[] := private.search_words(left(p_q, 60));
  v_mod text := nullif(p_moderation, '');
  v_total bigint;
  v_items jsonb;
begin
  perform private.require_perm('moderation');
  if v_mod is not null and v_mod not in ('pending', 'approved', 'rejected') then perform private.verr('moderation', 'Geçersiz filtre'); end if;
  with base as (
    select c.id as cid, s.id as sid, c.created_at
    from public.campaigns c join public.shops s on s.id = c.shop_id
    where (p_shop_id is null or c.shop_id = p_shop_id)
      and (nullif(p_district, '') is null or s.district = p_district)
      and (p_hidden is null or c.is_hidden_by_admin = p_hidden)
      and (v_mod is null or c.moderation_status = v_mod)
      and (p_featured is null or (c.featured_kind is not null and (c.featured_until is null or c.featured_until > now())) = p_featured)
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

create or replace function public.admin_hide_campaign(p_id uuid, p_hidden boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  c public.campaigns;
  s public.shops;
begin
  perform private.require_perm('moderation');
  update public.campaigns set is_hidden_by_admin = coalesce(p_hidden, false) where id = p_id returning * into c;
  if not found then perform private.err(404, 'CAMPAIGN_NOT_FOUND', 'Kampanya bulunamadı'); end if;
  select * into s from public.shops where id = c.shop_id;
  perform private.audit(case when c.is_hidden_by_admin then 'campaign.hide' else 'campaign.unhide' end, 'campaign', c.id::text, c.title,
                        jsonb_build_object('shop', s.name));
  return private.j_campaign(c, s);
end $$;

create or replace function public.admin_delete_campaign(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  c public.campaigns;
begin
  perform private.require_perm('moderation');
  delete from public.campaigns where id = p_id returning * into c;
  if not found then perform private.err(404, 'CAMPAIGN_NOT_FOUND', 'Kampanya bulunamadı'); end if;
  perform private.audit('campaign.delete', 'campaign', c.id::text, c.title,
                        jsonb_build_object('shop', (select name from public.shops where id = c.shop_id)));
  return jsonb_build_object('deleted', true, 'orphanedImage', private.orphan_path(c.image_path));
end $$;

-- Kampanya onayı / reddi
create function public.admin_moderate_campaign(p_id uuid, p_approve boolean, p_note text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  a public.profiles := private.require_perm('moderation');
  v_note text := private.v_text(p_note, 'note', 0, 300);
  c public.campaigns;
  s public.shops;
begin
  if not coalesce(p_approve, false) and v_note is null then perform private.verr('note', 'Red sebebini yazın (esnafa gösterilir)'); end if;
  update public.campaigns set
    moderation_status = case when p_approve then 'approved' else 'rejected' end,
    moderation_note = case when p_approve then null else v_note end,
    moderated_at = now(), moderated_by = a.id
  where id = p_id returning * into c;
  if not found then perform private.err(404, 'CAMPAIGN_NOT_FOUND', 'Kampanya bulunamadı'); end if;
  select * into s from public.shops where id = c.shop_id;
  perform private.audit(case when p_approve then 'campaign.approve' else 'campaign.reject' end, 'campaign', c.id::text, c.title,
                        jsonb_build_object('shop', s.name, 'note', v_note));
  return private.j_campaign(c, s);
end $$;

-- Toplu onay (onay kuyruğundaki seçili kampanyalar)
create function public.admin_approve_campaigns(p_ids uuid[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  a public.profiles := private.require_perm('moderation');
  n int;
begin
  update public.campaigns set moderation_status = 'approved', moderation_note = null, moderated_at = now(), moderated_by = a.id
  where id = any (coalesce(p_ids, '{}')) and moderation_status <> 'approved';
  get diagnostics n = row_count;
  perform private.audit('campaign.approve_bulk', 'campaign', null, n || ' kampanya', jsonb_build_object('count', n));
  return jsonb_build_object('approved', n);
end $$;

-- Öne çıkar / sponsorlu yap (kind = null → vitrinden kaldır)
create function public.admin_feature_campaign(p_id uuid, p_kind text default null, p_until timestamptz default null, p_rank int default 0)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  c public.campaigns;
  s public.shops;
  v_kind text := nullif(p_kind, '');
begin
  perform private.require_perm('super');
  if v_kind is not null and v_kind not in ('featured', 'sponsored') then perform private.verr('kind', 'Geçersiz tür'); end if;
  if v_kind is not null and p_until is not null and p_until <= now() then perform private.verr('until', 'Bitiş tarihi gelecekte olmalı'); end if;
  if coalesce(p_rank, 0) not between 0 and 999 then perform private.verr('rank', 'Sıra 0-999 arasında olmalı'); end if;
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

create or replace function public.admin_list_reports(p_status text default null, p_page int default 1, p_limit int default 20) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_page int := private.clamp_page(p_page);
  v_limit int := private.clamp_limit(p_limit);
  v_status text := nullif(p_status, '');
begin
  perform private.require_perm('moderation');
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

create or replace function public.admin_update_report(p_id uuid, p_status text, p_admin_note text default null, p_hide_campaign boolean default false)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  a public.profiles := private.require_perm('moderation');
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

  if v_closed then
    update public.reports set status = r.status, resolved_at = r.resolved_at, resolved_by = a.id, admin_note = r.admin_note
    where id <> r.id and shop_id is not distinct from r.shop_id and campaign_id is not distinct from r.campaign_id and status = 'open';
  end if;
  perform private.audit('report.' || p_status, 'report', r.id::text, coalesce(r.campaign_title, r.shop_name),
                        jsonb_build_object('note', v_note, 'hideCampaign', nullif(coalesce(p_hide_campaign, false), false)));
  return private.j_report(r);
end $$;

create or replace function public.admin_list_client_errors(p_resolved boolean default null, p_page int default 1, p_limit int default 20) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_page int := private.clamp_page(p_page);
  v_limit int := private.clamp_limit(p_limit);
begin
  perform private.require_perm('super');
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

create or replace function public.admin_set_client_error_resolved(p_id uuid, p_resolved boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_perm('super');
  update public.client_errors set resolved = coalesce(p_resolved, false) where id = p_id;
  if not found then perform private.err(404, 'NOT_FOUND', 'Kayıt bulunamadı'); end if;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.admin_delete_resolved_client_errors() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  n int;
begin
  perform private.require_perm('super');
  delete from public.client_errors where resolved;
  get diagnostics n = row_count;
  return jsonb_build_object('deleted', n);
end $$;

create or replace function public.admin_list_users(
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
  perform private.require_perm('super');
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

create function public.admin_set_admin_role(p_user uuid, p_role text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  a public.profiles := private.require_perm('super');
  u public.profiles;
begin
  if p_role not in ('super', 'moderator', 'accountant') then perform private.verr('role', 'Geçersiz rol'); end if;
  if p_user = a.id then perform private.err(400, 'SELF_ACTION', 'Kendi rolünüzü değiştiremezsiniz'); end if;
  update public.profiles set admin_role = p_role where id = p_user and role = 'admin' returning * into u;
  if not found then perform private.err(404, 'USER_NOT_FOUND', 'Yönetici bulunamadı'); end if;
  perform private.audit('user.role', 'user', u.id::text, u.name, jsonb_build_object('adminRole', p_role));
  return private.j_user(u);
end $$;

create or replace function public.admin_list_payments(p_shop_id uuid default null, p_page int default 1, p_limit int default 20) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_page int := private.clamp_page(p_page);
  v_limit int := private.clamp_limit(p_limit);
begin
  perform private.require_perm('finance');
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

-- -------------------------------------------------------------------------------------
-- 8. Bildirim ve iletişim
-- -------------------------------------------------------------------------------------

-- Hedef kitle: cihaz token'ları (push)
create function private.push_tokens(p_audience text, p_district text, p_category text) returns text[]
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
      else false
    end
    and (nullif(p_district, '') is null or t.district = p_district)
    and (nullif(p_category, '') is null or t.category = p_category)
$$;

-- Hedef kitle: e-posta / SMS alıcıları (yalnızca kayıtlı hesaplar; ilçe/kategori esnafta işletmeden)
create function private.contacts(p_channel text, p_audience text, p_district text, p_category text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(distinct jsonb_build_object('name', x.name, 'to', x.addr)), '[]'::jsonb)
  from (
    select u.name,
           case when p_channel = 'email' then u.email
                else regexp_replace(coalesce(u.phone, case when s.phone ~ '^(\+90|0)?5' then s.phone end, ''), '\D', '', 'g') end as addr
    from public.profiles u
    left join public.shops s on s.owner_id = u.id
    where u.is_active and u.role <> 'admin'
      and case p_audience
        when 'all' then true
        when 'customers' then u.role = 'customer'
        when 'merchants' then u.role = 'merchant'
        when 'merchants_active' then u.role = 'merchant' and s.subscription_ends_at > now()
        when 'merchants_expiring' then u.role = 'merchant' and s.subscription_ends_at > now() and s.subscription_ends_at <= now() + interval '7 days'
        when 'merchants_expired' then u.role = 'merchant' and s.status = 'approved' and (s.subscription_ends_at is null or s.subscription_ends_at <= now())
        else false
      end
      and (nullif(p_district, '') is null or s.district = p_district)
      and (nullif(p_category, '') is null or s.category = p_category)
  ) x
  where case when p_channel = 'email' then x.addr ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' else x.addr ~ '^(90|0)?5\d{9}$' end
$$;

drop function public.admin_push_audience(text);
create function public.admin_push_audience(p_district text default null, p_category text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  o jsonb := '{}'::jsonb;
  seg text;
begin
  perform private.require_perm('super');
  foreach seg in array array['customers', 'merchants', 'all', 'merchants_active', 'merchants_expiring', 'merchants_expired'] loop
    o := o || jsonb_build_object(seg, jsonb_build_object(
      'push', cardinality(private.push_tokens(seg, p_district, p_category)),
      'email', jsonb_array_length(private.contacts('email', seg, p_district, p_category)),
      'sms', jsonb_array_length(private.contacts('sms', seg, p_district, p_category))
    ));
  end loop;
  return o;
end $$;

drop function public.admin_list_push(int, int);
create function public.admin_list_push(p_page int default 1, p_limit int default 20, p_status text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_page int := private.clamp_page(p_page);
  v_limit int := private.clamp_limit(p_limit);
  v_status text := nullif(p_status, '');
begin
  perform private.require_perm('super');
  return jsonb_build_object(
    'data', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', n.id, 'channel', n.channel, 'status', n.status, 'title', n.title, 'body', n.body, 'audience', n.audience,
        'district', n.district, 'category', n.category, 'route', n.route,
        'targetCount', n.target_count, 'successCount', n.success_count, 'failureCount', n.failure_count, 'error', n.error,
        'scheduledAt', n.scheduled_at, 'sentAt', n.sent_at,
        'sentByName', (select name from public.profiles where id = n.sent_by), 'createdAt', n.created_at
      ) order by coalesce(n.scheduled_at, n.created_at) desc)
      from (select * from public.push_notifications where v_status is null or status = v_status
            order by coalesce(scheduled_at, created_at) desc limit v_limit offset (v_page - 1) * v_limit) n
    ), '[]'::jsonb),
    'meta', private.page_meta(v_page, v_limit, (select count(*) from public.push_notifications where v_status is null or status = v_status))
  );
end $$;

create function public.admin_cancel_scheduled(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  n public.push_notifications;
begin
  perform private.require_perm('super');
  update public.push_notifications set status = 'cancelled' where id = p_id and status = 'scheduled' returning * into n;
  if not found then perform private.err(409, 'INVALID_STATUS', 'Yalnızca zamanlanmış (henüz gönderilmemiş) mesajlar iptal edilebilir'); end if;
  perform private.audit('message.cancel', 'message', n.id::text, n.title, jsonb_build_object('channel', n.channel));
  return jsonb_build_object('ok', true);
end $$;

-- Şablonlar
create function public.admin_list_templates() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_perm('super');
  return coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'channel', t.channel, 'title', t.title, 'body', t.body,
                                                       'route', t.route, 'updatedAt', t.updated_at) order by t.name)
                   from public.push_templates t), '[]'::jsonb);
end $$;

create function public.admin_save_template(p_id uuid, p_body jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  t public.push_templates;
  v_channel text := coalesce(private.jtext(p_body, 'channel'), 'push');
  v_title text;
  v_body text;
begin
  perform private.require_perm('super');
  if v_channel not in ('push', 'email', 'sms') then perform private.verr('channel', 'Geçersiz kanal'); end if;
  v_title := private.v_text(private.jtext(p_body, 'title'), 'title', 2, case v_channel when 'push' then 65 else 120 end, 'Başlık girin');
  v_body := private.v_text(private.jtext(p_body, 'body'), 'body', 2, case v_channel when 'push' then 240 when 'sms' then 600 else 4000 end, 'Mesaj girin');
  if p_id is null then
    insert into public.push_templates (name, channel, title, body, route)
    values (private.v_text(private.jtext(p_body, 'name'), 'name', 2, 60, 'Şablon adı girin'), v_channel, v_title, v_body,
            private.v_text(private.jtext(p_body, 'route'), 'route', 0, 200))
    returning * into t;
  else
    update public.push_templates set
      name = private.v_text(private.jtext(p_body, 'name'), 'name', 2, 60, 'Şablon adı girin'), channel = v_channel, title = v_title, body = v_body,
      route = private.v_text(private.jtext(p_body, 'route'), 'route', 0, 200)
    where id = p_id returning * into t;
    if not found then perform private.err(404, 'NOT_FOUND', 'Şablon bulunamadı'); end if;
  end if;
  perform private.audit('template.save', 'template', t.id::text, t.name);
  return jsonb_build_object('id', t.id);
end $$;

create function public.admin_delete_template(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  t public.push_templates;
begin
  perform private.require_perm('super');
  delete from public.push_templates where id = p_id returning * into t;
  if found then perform private.audit('template.delete', 'template', t.id::text, t.name); end if;
  return jsonb_build_object('deleted', found);
end $$;

-- -------------------------------------------------------------------------------------
-- 9. Uygulama ayarları
-- -------------------------------------------------------------------------------------

create function private.j_config(c public.app_config) returns jsonb
language sql stable as $$
  select jsonb_build_object(
    'subscriptionPriceTry', c.subscription_price_try, 'subscriptionPeriodDays', c.subscription_period_days,
    'trialDays', c.trial_days, 'maxCampaignDays', c.max_campaign_days, 'maxActiveCampaigns', c.max_active_campaigns,
    'supportPhone', c.support_phone, 'supportWhatsapp', c.support_whatsapp, 'supportEmail', c.support_email,
    'legalVersion', c.legal_version, 'legalBaseUrl', c.legal_base_url, 'minAppVersion', c.min_app_version,
    'storeUrlAndroid', c.store_url_android, 'storeUrlIos', c.store_url_ios,
    'maintenanceMode', c.maintenance_mode, 'maintenanceMessage', c.maintenance_message,
    'requireCampaignApproval', c.require_campaign_approval, 'bannedWords', to_jsonb(c.banned_words),
    'updatedAt', c.updated_at
  )
$$;

create function public.admin_get_config() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_perm('any');
  return private.j_config(private.cfg());
end $$;

create function public.admin_update_config(p_body jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  c public.app_config;
  p jsonb := coalesce(p_body, '{}'::jsonb);
  v text;
  w text[];
  v_keys jsonb;
begin
  perform private.require_perm('super');
  select * into c from public.app_config where id for update;

  if p ? 'subscriptionPriceTry' then
    if jsonb_typeof(p -> 'subscriptionPriceTry') <> 'number' or (p ->> 'subscriptionPriceTry')::numeric not between 0 and 1000000 then
      perform private.verr('subscriptionPriceTry', 'Geçerli bir ücret girin');
    end if;
    c.subscription_price_try := round((p ->> 'subscriptionPriceTry')::numeric, 2);
  end if;
  if p ? 'subscriptionPeriodDays' then c.subscription_period_days := private.jint(p, 'subscriptionPeriodDays', 1, 366, 'Abonelik süresi 1-366 gün olmalı'); end if;
  if p ? 'trialDays' then c.trial_days := private.jint(p, 'trialDays', 0, 90, 'Deneme süresi 0-90 gün olmalı'); end if;
  if p ? 'maxCampaignDays' then c.max_campaign_days := private.jint(p, 'maxCampaignDays', 1, 365, 'Kampanya süresi 1-365 gün olmalı'); end if;
  if p ? 'maxActiveCampaigns' then c.max_active_campaigns := private.jint(p, 'maxActiveCampaigns', 1, 200, 'Kampanya sınırı 1-200 olmalı'); end if;
  if p ? 'supportPhone' then c.support_phone := private.v_phone(private.jtext(p, 'supportPhone'), 'supportPhone', false, false); end if;
  if p ? 'supportWhatsapp' then
    v := regexp_replace(coalesce(private.jtext(p, 'supportWhatsapp'), ''), '\D', '', 'g');
    if v <> '' and v !~ '^(90|0)?5\d{9}$' then perform private.verr('supportWhatsapp', 'Geçerli bir cep numarası girin'); end if;
    c.support_whatsapp := case when v = '' then null when v ~ '^0' then '9' || v when v ~ '^5' then '90' || v else v end;
  end if;
  if p ? 'supportEmail' then
    v := private.v_text(private.jtext(p, 'supportEmail'), 'supportEmail', 0, 200);
    if v is not null and v !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then perform private.verr('supportEmail', 'Geçerli bir e-posta girin'); end if;
    c.support_email := lower(v);
  end if;
  if p ? 'legalBaseUrl' then
    v := private.v_text(private.jtext(p, 'legalBaseUrl'), 'legalBaseUrl', 0, 300);
    if v is not null and v !~* '^https?://' then perform private.verr('legalBaseUrl', 'Adres https:// ile başlamalı'); end if;
    c.legal_base_url := v;
  end if;
  if p ? 'minAppVersion' then
    v := private.v_text(private.jtext(p, 'minAppVersion'), 'minAppVersion', 1, 20);
    if v !~ '^\d+\.\d+\.\d+$' then perform private.verr('minAppVersion', 'Sürüm 1.2.3 biçiminde olmalı'); end if;
    c.min_app_version := v;
  end if;
  if p ? 'storeUrlAndroid' then
    v := private.v_text(private.jtext(p, 'storeUrlAndroid'), 'storeUrlAndroid', 0, 300);
    if v is not null and v !~* '^https://' then perform private.verr('storeUrlAndroid', 'Adres https:// ile başlamalı'); end if;
    c.store_url_android := v;
  end if;
  if p ? 'storeUrlIos' then
    v := private.v_text(private.jtext(p, 'storeUrlIos'), 'storeUrlIos', 0, 300);
    if v is not null and v !~* '^https://' then perform private.verr('storeUrlIos', 'Adres https:// ile başlamalı'); end if;
    c.store_url_ios := v;
  end if;
  if p ? 'maintenanceMode' then c.maintenance_mode := private.jbool(p, 'maintenanceMode', false); end if;
  if p ? 'maintenanceMessage' then c.maintenance_message := private.v_text(private.jtext(p, 'maintenanceMessage'), 'maintenanceMessage', 0, 300); end if;
  if p ? 'requireCampaignApproval' then c.require_campaign_approval := private.jbool(p, 'requireCampaignApproval', false); end if;
  if p ? 'bannedWords' then
    if jsonb_typeof(p -> 'bannedWords') <> 'array' then perform private.verr('bannedWords', 'Geçersiz liste'); end if;
    select coalesce(array_agg(distinct x), '{}') into w
    from (select lower(btrim(e)) as x from jsonb_array_elements_text(p -> 'bannedWords') e) t
    where x <> '';
    if cardinality(w) > 500 then perform private.verr('bannedWords', 'En fazla 500 ifade eklenebilir'); end if;
    if exists (select 1 from unnest(w) x where char_length(x) > 60) then perform private.verr('bannedWords', 'Her ifade en fazla 60 karakter olabilir'); end if;
    c.banned_words := w;
  end if;

  update public.app_config set
    subscription_price_try = c.subscription_price_try, subscription_period_days = c.subscription_period_days,
    trial_days = c.trial_days, max_campaign_days = c.max_campaign_days, max_active_campaigns = c.max_active_campaigns,
    support_phone = c.support_phone, support_whatsapp = c.support_whatsapp, support_email = c.support_email,
    legal_base_url = c.legal_base_url, min_app_version = c.min_app_version,
    store_url_android = c.store_url_android, store_url_ios = c.store_url_ios,
    maintenance_mode = c.maintenance_mode, maintenance_message = c.maintenance_message,
    require_campaign_approval = c.require_campaign_approval, banned_words = c.banned_words,
    updated_at = now()
  where id returning * into c;

  select jsonb_agg(k) into v_keys from jsonb_object_keys(p) k;
  perform private.audit(
    case when p ? 'maintenanceMode' and (select count(*) from jsonb_object_keys(p)) <= 2 then
      case when c.maintenance_mode then 'maintenance.on' else 'maintenance.off' end
    else 'config.update' end,
    'config', null, 'Uygulama ayarları', jsonb_build_object('fields', v_keys));
  return private.j_config(c);
end $$;

-- -------------------------------------------------------------------------------------
-- 10. İlçe / kategori / şikayet sebebi yönetimi
-- -------------------------------------------------------------------------------------

create function public.admin_list_lookups() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_perm('any');
  return jsonb_build_object(
    'districts', coalesce((select jsonb_agg(jsonb_build_object('key', d.key, 'label', d.label, 'sort', d.sort, 'active', d.is_active,
                                                               'usage', (select count(*) from public.shops s where s.district = d.key))
                                            order by d.sort, d.label) from public.districts d), '[]'::jsonb),
    'categories', coalesce((select jsonb_agg(jsonb_build_object('key', c.key, 'label', c.label, 'icon', c.icon, 'sort', c.sort, 'active', c.is_active,
                                                                'usage', (select count(*) from public.shops s where s.category = c.key))
                                             order by c.sort, c.label) from public.categories c), '[]'::jsonb),
    'reportReasons', coalesce((select jsonb_agg(jsonb_build_object('key', r.key, 'label', r.label, 'sort', r.sort, 'active', r.is_active,
                                                                   'usage', (select count(*) from public.reports x where x.reason = r.key))
                                                order by r.sort, r.label) from public.report_reasons r), '[]'::jsonb)
  );
end $$;

create function private.lookup_table(p_kind text) returns text
language plpgsql immutable as $$
begin
  return case p_kind
    when 'districts' then 'districts'
    when 'categories' then 'categories'
    when 'reportReasons' then 'report_reasons'
    else null
  end;
end $$;

create function private.lookup_label(p_kind text) returns text
language sql immutable as $$
  select case p_kind when 'districts' then 'district' when 'categories' then 'category' else 'reason' end
$$;

-- p_key null → yeni kayıt (anahtar etiketten üretilir)
create function public.admin_save_lookup(p_kind text, p_key text, p_body jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_table text := private.lookup_table(p_kind);
  v_label text;
  v_icon text;
  v_active boolean;
  v_key text := nullif(btrim(coalesce(p_key, '')), '');
  v_new boolean := false;
  v_sort int;
begin
  perform private.require_perm('super');
  if v_table is null then perform private.verr('kind', 'Geçersiz liste'); end if;
  p_body := coalesce(p_body, '{}'::jsonb);
  v_label := private.v_text(private.jtext(p_body, 'label'), 'label', 2, 60, 'Ad en az 2 karakter olmalı');
  v_active := private.jbool(p_body, 'active', true);
  if p_kind = 'categories' then
    v_icon := coalesce(private.jtext(p_body, 'icon'), 'storefront');
    if v_icon !~ '^[a-z0-9_]{2,40}$' then perform private.verr('icon', 'Geçersiz simge'); end if;
  end if;

  if v_key is null then
    v_new := true;
    v_key := nullif(private.tr_slug(coalesce(private.jtext(p_body, 'key'), v_label)), '');
    if p_kind = 'reportReasons' then v_key := replace(v_key, '-', '_'); end if;
    if v_key is null or char_length(v_key) > 40 then perform private.verr('label', 'Bu addan anahtar üretilemedi'); end if;
    execute format('select exists (select 1 from public.%I where key = $1)', v_table) using v_key into v_new;
    if v_new then perform private.err(409, 'DUPLICATE', 'Bu anahtarla bir kayıt zaten var: ' || v_key); end if;
    execute format('select coalesce(max(sort), 0) + 1 from public.%I', v_table) into v_sort;
    if p_kind = 'categories' then
      insert into public.categories (key, label, icon, sort, is_active) values (v_key, v_label, v_icon, v_sort, v_active);
    else
      execute format('insert into public.%I (key, label, sort, is_active) values ($1, $2, $3, $4)', v_table) using v_key, v_label, v_sort, v_active;
    end if;
  else
    if p_kind = 'categories' then
      update public.categories set label = v_label, icon = v_icon, is_active = v_active where key = v_key;
    else
      execute format('update public.%I set label = $2, is_active = $3 where key = $1', v_table) using v_key, v_label, v_active;
    end if;
    get diagnostics v_sort = row_count;
    if v_sort = 0 then perform private.err(404, 'NOT_FOUND', 'Kayıt bulunamadı'); end if;
  end if;
  perform private.audit('lookup.save', private.lookup_label(p_kind), v_key, v_label, jsonb_build_object('active', v_active));
  return jsonb_build_object('key', v_key);
end $$;

create function public.admin_delete_lookup(p_kind text, p_key text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_table text := private.lookup_table(p_kind);
  v_used bigint;
  v_label text;
begin
  perform private.require_perm('super');
  if v_table is null then perform private.verr('kind', 'Geçersiz liste'); end if;
  v_used := case p_kind
    when 'districts' then (select count(*) from public.shops where district = p_key)
    when 'categories' then (select count(*) from public.shops where category = p_key)
    else (select count(*) from public.reports where reason = p_key)
  end;
  if v_used > 0 then
    perform private.err(409, 'IN_USE', 'Bu kayıt ' || v_used || ' yerde kullanılıyor. Silmek yerine pasif yapabilirsiniz.');
  end if;
  if p_kind = 'reportReasons' and p_key = 'other' then
    perform private.err(409, 'IN_USE', '"Diğer" sebebi silinemez; pasif yapabilirsiniz.');
  end if;
  execute format('delete from public.%I where key = $1 returning label', v_table) using p_key into v_label;
  if v_label is null then perform private.err(404, 'NOT_FOUND', 'Kayıt bulunamadı'); end if;
  perform private.audit('lookup.delete', private.lookup_label(p_kind), p_key, v_label);
  return jsonb_build_object('deleted', true);
end $$;

create function public.admin_reorder_lookup(p_kind text, p_keys text[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_table text := private.lookup_table(p_kind);
begin
  perform private.require_perm('super');
  if v_table is null then perform private.verr('kind', 'Geçersiz liste'); end if;
  execute format(
    'update public.%I t set sort = x.i from unnest($1) with ordinality as x(k, i) where t.key = x.k', v_table
  ) using p_keys;
  perform private.audit('lookup.reorder', private.lookup_label(p_kind), null, null);
  return jsonb_build_object('ok', true);
end $$;

-- -------------------------------------------------------------------------------------
-- 11. Vitrin: bannerlar, duyurular, öne çıkanlar
-- -------------------------------------------------------------------------------------

create function private.j_banner(b public.banners) returns jsonb
language sql stable as $$
  select jsonb_build_object(
    'id', b.id, 'title', b.title, 'subtitle', b.subtitle, 'image', private.j_image(b.image_url, b.image_path),
    'bgColor', b.bg_color, 'linkType', b.link_type, 'linkValue', b.link_value, 'district', b.district,
    'startsAt', b.starts_at, 'endsAt', b.ends_at, 'isActive', b.is_active, 'sort', b.sort,
    'isLive', b.is_active and (b.starts_at is null or b.starts_at <= now()) and (b.ends_at is null or b.ends_at > now()),
    'createdAt', b.created_at, 'updatedAt', b.updated_at
  )
$$;

create function public.admin_list_banners() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_perm('super');
  return coalesce((select jsonb_agg(private.j_banner(b) order by b.sort, b.created_at desc) from public.banners b), '[]'::jsonb);
end $$;

create function public.admin_save_banner(p_id uuid, p_body jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  p jsonb := coalesce(p_body, '{}'::jsonb);
  b public.banners;
  v_old text;
  v_img jsonb := p -> 'image';
  v_url text;
  v_path text;
  v_type text := coalesce(private.jtext(p, 'linkType'), 'none');
  v_district text := nullif(private.jtext(p, 'district'), '');
  v_s timestamptz := private.jtime(p, 'startsAt', 'Geçerli bir başlangıç tarihi girin');
  v_e timestamptz := private.jtime(p, 'endsAt', 'Geçerli bir bitiş tarihi girin');
  v_color text := nullif(private.jtext(p, 'bgColor'), '');
begin
  perform private.require_perm('super');
  if v_s is not null and v_e is not null and v_e <= v_s then perform private.verr('endsAt', 'Bitiş tarihi başlangıçtan sonra olmalıdır'); end if;
  if v_district is not null and not exists (select 1 from public.districts where key = v_district) then perform private.verr('district', 'Geçerli bir ilçe seçin'); end if;
  if v_color is not null and v_color !~ '^#[0-9A-Fa-f]{6}$' then perform private.verr('bgColor', 'Renk #RRGGBB biçiminde olmalı'); end if;
  if v_img is not null and jsonb_typeof(v_img) = 'object' then
    v_url := private.v_text(private.jtext(v_img, 'url'), 'image', 1, 500, 'Geçersiz görsel');
    v_path := private.v_text(private.jtext(v_img, 'publicId'), 'image', 0, 300);
    if v_path is not null and v_path not like 'content/%' then perform private.verr('image', 'Geçersiz görsel'); end if;
  end if;

  if p_id is not null then
    select * into b from public.banners where id = p_id for update;
    if not found then perform private.err(404, 'NOT_FOUND', 'Banner bulunamadı'); end if;
    v_old := b.image_path;
  end if;
  b.title := private.v_text(private.jtext(p, 'title'), 'title', 2, 80, 'Başlık en az 2 karakter olmalı');
  b.subtitle := private.v_text(private.jtext(p, 'subtitle'), 'subtitle', 0, 160);
  if p ? 'image' then b.image_url := v_url; b.image_path := v_path; end if;
  b.bg_color := v_color;
  b.link_type := v_type;
  b.link_value := private.v_link(v_type, private.jtext(p, 'linkValue'));
  b.district := v_district;
  b.starts_at := v_s;
  b.ends_at := v_e;
  b.is_active := private.jbool(p, 'isActive', true);
  if b.image_url is null and b.bg_color is null then b.bg_color := '#C9481C'; end if;

  if p_id is null then
    insert into public.banners (title, subtitle, image_url, image_path, bg_color, link_type, link_value, district, starts_at, ends_at, is_active, sort)
    values (b.title, b.subtitle, b.image_url, b.image_path, b.bg_color, b.link_type, b.link_value, b.district, b.starts_at, b.ends_at, b.is_active,
            (select coalesce(max(sort), 0) + 1 from public.banners))
    returning * into b;
  else
    update public.banners set title = b.title, subtitle = b.subtitle, image_url = b.image_url, image_path = b.image_path, bg_color = b.bg_color,
      link_type = b.link_type, link_value = b.link_value, district = b.district, starts_at = b.starts_at, ends_at = b.ends_at, is_active = b.is_active
    where id = p_id returning * into b;
  end if;
  perform private.audit('banner.save', 'banner', b.id::text, b.title);
  return jsonb_build_object('banner', private.j_banner(b),
                            'orphanedImage', case when v_old is distinct from b.image_path then private.orphan_path(v_old) end);
end $$;

create function public.admin_delete_banner(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  b public.banners;
begin
  perform private.require_perm('super');
  delete from public.banners where id = p_id returning * into b;
  if not found then perform private.err(404, 'NOT_FOUND', 'Banner bulunamadı'); end if;
  perform private.audit('banner.delete', 'banner', b.id::text, b.title);
  return jsonb_build_object('deleted', true, 'orphanedImage', private.orphan_path(b.image_path));
end $$;

-- Ortak: sıralama (bannerlar, duyurular, SSS, yasal metinler)
create function public.admin_reorder(p_kind text, p_ids text[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_perm('super');
  case p_kind
    when 'banners' then update public.banners t set sort = x.i from unnest(p_ids) with ordinality x(k, i) where t.id::text = x.k;
    when 'announcements' then update public.announcements t set sort = x.i from unnest(p_ids) with ordinality x(k, i) where t.id::text = x.k;
    when 'faqs' then update public.faqs t set sort = x.i from unnest(p_ids) with ordinality x(k, i) where t.id::text = x.k;
    when 'legal' then update public.legal_docs t set sort = x.i from unnest(p_ids) with ordinality x(k, i) where t.key = x.k;
    else perform private.verr('kind', 'Geçersiz liste');
  end case;
  perform private.audit('content.reorder', p_kind, null, null);
  return jsonb_build_object('ok', true);
end $$;

create function private.j_announcement(a public.announcements) returns jsonb
language sql stable as $$
  select jsonb_build_object(
    'id', a.id, 'title', a.title, 'body', a.body, 'kind', a.kind, 'audience', a.audience, 'district', a.district,
    'linkType', a.link_type, 'linkValue', a.link_value, 'startsAt', a.starts_at, 'endsAt', a.ends_at,
    'isActive', a.is_active, 'dismissible', a.dismissible, 'sort', a.sort,
    'isLive', a.is_active and (a.starts_at is null or a.starts_at <= now()) and (a.ends_at is null or a.ends_at > now()),
    'createdAt', a.created_at, 'updatedAt', a.updated_at
  )
$$;

create function public.admin_list_announcements() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_perm('super');
  return coalesce((select jsonb_agg(private.j_announcement(a) order by a.sort, a.created_at desc) from public.announcements a), '[]'::jsonb);
end $$;

create function public.admin_save_announcement(p_id uuid, p_body jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  p jsonb := coalesce(p_body, '{}'::jsonb);
  a public.announcements;
  v_type text := coalesce(private.jtext(p, 'linkType'), 'none');
  v_district text := nullif(private.jtext(p, 'district'), '');
  v_kind text := coalesce(private.jtext(p, 'kind'), 'info');
  v_aud text := coalesce(private.jtext(p, 'audience'), 'all');
  v_s timestamptz := private.jtime(p, 'startsAt', 'Geçerli bir başlangıç tarihi girin');
  v_e timestamptz := private.jtime(p, 'endsAt', 'Geçerli bir bitiş tarihi girin');
begin
  perform private.require_perm('super');
  if v_kind not in ('info', 'success', 'warning', 'promo') then perform private.verr('kind', 'Geçersiz tür'); end if;
  if v_aud not in ('all', 'customers', 'merchants') then perform private.verr('audience', 'Geçersiz hedef kitle'); end if;
  if v_s is not null and v_e is not null and v_e <= v_s then perform private.verr('endsAt', 'Bitiş tarihi başlangıçtan sonra olmalıdır'); end if;
  if v_district is not null and not exists (select 1 from public.districts where key = v_district) then perform private.verr('district', 'Geçerli bir ilçe seçin'); end if;

  a.title := private.v_text(private.jtext(p, 'title'), 'title', 2, 80, 'Başlık en az 2 karakter olmalı');
  a.body := private.v_text(private.jtext(p, 'body'), 'body', 2, 600, 'Metin girin');
  a.link_value := private.v_link(v_type, private.jtext(p, 'linkValue'));
  if p_id is null then
    insert into public.announcements (title, body, kind, audience, district, link_type, link_value, starts_at, ends_at, is_active, dismissible, sort)
    values (a.title, a.body, v_kind, v_aud, v_district, v_type, a.link_value, v_s, v_e, private.jbool(p, 'isActive', true),
            private.jbool(p, 'dismissible', true), (select coalesce(max(sort), 0) + 1 from public.announcements))
    returning * into a;
  else
    update public.announcements set title = a.title, body = a.body, kind = v_kind, audience = v_aud, district = v_district,
      link_type = v_type, link_value = a.link_value, starts_at = v_s, ends_at = v_e,
      is_active = private.jbool(p, 'isActive', true), dismissible = private.jbool(p, 'dismissible', true)
    where id = p_id returning * into a;
    if not found then perform private.err(404, 'NOT_FOUND', 'Duyuru bulunamadı'); end if;
  end if;
  perform private.audit('announcement.save', 'announcement', a.id::text, a.title);
  return private.j_announcement(a);
end $$;

create function public.admin_delete_announcement(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  a public.announcements;
begin
  perform private.require_perm('super');
  delete from public.announcements where id = p_id returning * into a;
  if found then perform private.audit('announcement.delete', 'announcement', a.id::text, a.title); end if;
  return jsonb_build_object('deleted', found);
end $$;

create function public.admin_list_featured() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_perm('super');
  return coalesce((
    select jsonb_agg(private.j_campaign(c, s) || jsonb_build_object('isPublic', private.campaign_is_public(c, s))
                     order by (c.featured_kind = 'sponsored') desc, c.featured_rank, c.created_at desc)
    from public.campaigns c join public.shops s on s.id = c.shop_id
    where c.featured_kind is not null
  ), '[]'::jsonb);
end $$;

-- -------------------------------------------------------------------------------------
-- 12. Yasal metinler ve SSS
-- -------------------------------------------------------------------------------------

create function public.admin_list_legal() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_perm('super');
  return jsonb_build_object(
    'legalVersion', (select legal_version from public.app_config where id),
    'docs', coalesce((select jsonb_agg(jsonb_build_object(
        'key', d.key, 'title', d.title, 'body', d.body, 'version', d.version, 'updatedAt', d.updated_at,
        'updatedByName', (select name from public.profiles where id = d.updated_by)
      ) order by d.sort, d.key) from public.legal_docs d), '[]'::jsonb),
    'acceptedCurrent', (select count(*) from public.profiles where role <> 'admin' and terms_version = (select legal_version from public.app_config where id)),
    'totalUsers', (select count(*) from public.profiles where role <> 'admin')
  );
end $$;

-- p_require_reaccept: Kullanım Koşulları sürümü yükseltilir → tüm kullanıcılar bir sonraki girişte yeniden onaylar
create function public.admin_save_legal(p_key text, p_title text, p_body text, p_require_reaccept boolean default false) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  a public.profiles := private.require_perm('super');
  v_key text := lower(btrim(coalesce(p_key, '')));
  v_version text;
  d public.legal_docs;
begin
  if v_key !~ '^[a-z0-9-]{2,40}$' then perform private.verr('key', 'Anahtar yalnızca küçük harf, rakam ve tire içerebilir'); end if;
  if coalesce(p_require_reaccept, false) then
    v_version := to_char(now() at time zone 'Europe/Istanbul', 'YYYY-MM-DD-HH24MI');
    update public.app_config set legal_version = v_version, updated_at = now() where id;
  end if;
  insert into public.legal_docs (key, title, body, version, updated_by, updated_at, sort)
  values (v_key, private.v_text(p_title, 'title', 2, 80, 'Başlık girin'), private.v_text(p_body, 'body', 0, 60000),
          coalesce(v_version, (select legal_version from public.app_config where id)), a.id, now(),
          (select coalesce(max(sort), 0) + 1 from public.legal_docs))
  on conflict (key) do update set title = excluded.title, body = excluded.body, version = excluded.version,
    updated_by = excluded.updated_by, updated_at = now()
  returning * into d;
  perform private.audit(case when v_version is not null then 'legal.publish' else 'legal.save' end, 'legal', d.key, d.title,
                        jsonb_build_object('version', v_version));
  return jsonb_build_object('key', d.key, 'version', d.version);
end $$;

create function public.admin_delete_legal(p_key text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  d public.legal_docs;
begin
  perform private.require_perm('super');
  if p_key in ('kvkk', 'gizlilik', 'kosullar', 'hesap-silme') then
    perform private.err(409, 'IN_USE', 'Zorunlu yasal metinler silinemez');
  end if;
  delete from public.legal_docs where key = p_key returning * into d;
  if found then perform private.audit('legal.delete', 'legal', d.key, d.title); end if;
  return jsonb_build_object('deleted', found);
end $$;

create function public.admin_list_faqs() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_perm('super');
  return coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'question', f.question, 'answer', f.answer, 'audience', f.audience,
                                                       'sort', f.sort, 'isActive', f.is_active, 'updatedAt', f.updated_at)
                                    order by f.sort, f.created_at) from public.faqs f), '[]'::jsonb);
end $$;

create function public.admin_save_faq(p_id uuid, p_body jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  p jsonb := coalesce(p_body, '{}'::jsonb);
  f public.faqs;
  v_q text := private.v_text(private.jtext(p, 'question'), 'question', 5, 200, 'Soru en az 5 karakter olmalı');
  v_a text := private.v_text(private.jtext(p, 'answer'), 'answer', 2, 3000, 'Cevap girin');
  v_aud text := coalesce(private.jtext(p, 'audience'), 'all');
begin
  perform private.require_perm('super');
  if v_aud not in ('all', 'customers', 'merchants') then perform private.verr('audience', 'Geçersiz hedef kitle'); end if;
  if p_id is null then
    insert into public.faqs (question, answer, audience, is_active, sort)
    values (v_q, v_a, v_aud, private.jbool(p, 'isActive', true), (select coalesce(max(sort), 0) + 1 from public.faqs))
    returning * into f;
  else
    update public.faqs set question = v_q, answer = v_a, audience = v_aud, is_active = private.jbool(p, 'isActive', true)
    where id = p_id returning * into f;
    if not found then perform private.err(404, 'NOT_FOUND', 'Soru bulunamadı'); end if;
  end if;
  perform private.audit('faq.save', 'faq', f.id::text, f.question);
  return jsonb_build_object('id', f.id);
end $$;

create function public.admin_delete_faq(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  f public.faqs;
begin
  perform private.require_perm('super');
  delete from public.faqs where id = p_id returning * into f;
  if found then perform private.audit('faq.delete', 'faq', f.id::text, f.question); end if;
  return jsonb_build_object('deleted', found);
end $$;

-- -------------------------------------------------------------------------------------
-- 13. Özellik anahtarları
-- -------------------------------------------------------------------------------------

create function public.admin_list_flags() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_perm('super');
  return coalesce((select jsonb_agg(jsonb_build_object('key', f.key, 'label', f.label, 'description', f.description, 'enabled', f.enabled,
                                                       'audience', f.audience, 'updatedAt', f.updated_at,
                                                       'updatedByName', (select name from public.profiles where id = f.updated_by))
                                    order by f.key) from public.feature_flags f), '[]'::jsonb);
end $$;

create function public.admin_save_flag(p_key text, p_body jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  a public.profiles := private.require_perm('super');
  p jsonb := coalesce(p_body, '{}'::jsonb);
  v_key text := lower(btrim(coalesce(p_key, '')));
  v_aud text := coalesce(private.jtext(p, 'audience'), 'all');
  f public.feature_flags;
begin
  if v_key !~ '^[a-z0-9_]{2,40}$' then perform private.verr('key', 'Anahtar yalnızca küçük harf, rakam ve _ içerebilir (2-40)'); end if;
  if v_aud not in ('all', 'customers', 'merchants') then perform private.verr('audience', 'Geçersiz hedef kitle'); end if;
  insert into public.feature_flags (key, label, description, enabled, audience, updated_by, updated_at)
  values (v_key, private.v_text(private.jtext(p, 'label'), 'label', 2, 80, 'Ad girin'), private.v_text(private.jtext(p, 'description'), 'description', 0, 300),
          private.jbool(p, 'enabled', true), v_aud, a.id, now())
  on conflict (key) do update set label = excluded.label, description = excluded.description, enabled = excluded.enabled,
    audience = excluded.audience, updated_by = excluded.updated_by, updated_at = now()
  returning * into f;
  perform private.audit(case when f.enabled then 'flag.on' else 'flag.off' end, 'flag', f.key, f.label, jsonb_build_object('audience', f.audience));
  return jsonb_build_object('key', f.key, 'enabled', f.enabled);
end $$;

create function public.admin_delete_flag(p_key text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  f public.feature_flags;
begin
  perform private.require_perm('super');
  delete from public.feature_flags where key = p_key returning * into f;
  if found then perform private.audit('flag.delete', 'flag', f.key, f.label); end if;
  return jsonb_build_object('deleted', found);
end $$;

-- -------------------------------------------------------------------------------------
-- 14. İşlem kaydı ve KVKK başvuruları
-- -------------------------------------------------------------------------------------

create function public.admin_list_audit(
  p_q text default null,
  p_action text default null,
  p_actor uuid default null,
  p_page int default 1,
  p_limit int default 30
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_page int := private.clamp_page(p_page);
  v_limit int := private.clamp_limit(p_limit);
  v_words text[] := private.search_words(left(p_q, 60));
  v_action text := nullif(p_action, '');
begin
  perform private.require_perm('super');
  return jsonb_build_object(
    'data', coalesce((
      select jsonb_agg(jsonb_build_object('id', l.id, 'actorId', l.actor_id, 'actorName', l.actor_name, 'action', l.action,
                                          'targetType', l.target_type, 'targetId', l.target_id, 'targetLabel', l.target_label,
                                          'details', l.details, 'createdAt', l.created_at) order by l.created_at desc, l.id desc)
      from (
        select * from public.audit_log x
        where (v_action is null or x.action like v_action || '%')
          and (p_actor is null or x.actor_id = p_actor)
          and private.matches_all(v_words, array[private.tr_fold(coalesce(x.target_label, '') || ' ' || coalesce(x.actor_name, ''))])
        order by x.created_at desc, x.id desc limit v_limit offset (v_page - 1) * v_limit
      ) l
    ), '[]'::jsonb),
    'meta', private.page_meta(v_page, v_limit, (
      select count(*) from public.audit_log x
      where (v_action is null or x.action like v_action || '%')
        and (p_actor is null or x.actor_id = p_actor)
        and private.matches_all(v_words, array[private.tr_fold(coalesce(x.target_label, '') || ' ' || coalesce(x.actor_name, ''))])
    ))
  );
end $$;

create function public.admin_list_privacy_requests(p_status text default null, p_page int default 1, p_limit int default 20) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_page int := private.clamp_page(p_page);
  v_limit int := private.clamp_limit(p_limit);
  v_status text := nullif(p_status, '');
begin
  perform private.require_perm('super');
  if v_status is not null and v_status not in ('open', 'in_progress', 'completed', 'rejected', 'pending') then
    perform private.verr('status', 'Geçersiz durum');
  end if;
  return jsonb_build_object(
    'data', coalesce((
      select jsonb_agg(private.j_privacy(r) || jsonb_build_object(
        'adminNote', r.admin_note,
        'handledByName', (select name from public.profiles where id = r.handled_by),
        'user', (select jsonb_build_object('id', u.id, 'name', u.name, 'email', u.email, 'role', u.role, 'isActive', u.is_active)
                 from public.profiles u where u.id = coalesce(r.user_id, (select id from public.profiles where email = r.email limit 1)))
      ) order by r.created_at desc)
      from (select * from public.privacy_requests x
            where v_status is null or (v_status = 'pending' and x.status in ('open', 'in_progress')) or x.status = v_status
            order by x.created_at desc limit v_limit offset (v_page - 1) * v_limit) r
    ), '[]'::jsonb),
    'meta', private.page_meta(v_page, v_limit, (select count(*) from public.privacy_requests x
            where v_status is null or (v_status = 'pending' and x.status in ('open', 'in_progress')) or x.status = v_status))
  );
end $$;

create function public.admin_update_privacy_request(p_id uuid, p_status text, p_response text default null, p_admin_note text default null)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  a public.profiles := private.require_perm('super');
  r public.privacy_requests;
begin
  if p_status not in ('open', 'in_progress', 'completed', 'rejected') then perform private.verr('status', 'Geçersiz durum'); end if;
  if p_status = 'rejected' and nullif(btrim(coalesce(p_response, '')), '') is null then
    perform private.verr('response', 'Ret gerekçesini yazın (başvuru sahibine gösterilir)');
  end if;
  update public.privacy_requests set
    status = p_status,
    response = coalesce(private.v_text(p_response, 'response', 0, 2000), response),
    admin_note = coalesce(private.v_text(p_admin_note, 'adminNote', 0, 1000), admin_note),
    handled_by = a.id,
    completed_at = case when p_status in ('completed', 'rejected') then now() end
  where id = p_id returning * into r;
  if not found then perform private.err(404, 'NOT_FOUND', 'Başvuru bulunamadı'); end if;
  perform private.audit('privacy.' || p_status, 'privacy', r.id::text, r.name || ' (' || r.kind || ')');
  return private.j_privacy(r);
end $$;

-- KVKK md. 11: kişinin tüm verileri (JSON)
create function public.admin_export_user_data(p_user uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  u public.profiles;
  s public.shops;
begin
  perform private.require_perm('super');
  select * into u from public.profiles where id = p_user;
  if not found then perform private.err(404, 'USER_NOT_FOUND', 'Kullanıcı bulunamadı'); end if;
  select * into s from public.shops where owner_id = u.id;
  perform private.audit('privacy.export', 'user', u.id::text, u.name);
  return jsonb_build_object(
    'exportedAt', now(),
    'profile', jsonb_build_object('id', u.id, 'name', u.name, 'email', u.email, 'phone', u.phone, 'role', u.role, 'isActive', u.is_active,
                                  'termsVersion', u.terms_version, 'termsAcceptedAt', u.terms_accepted_at, 'lastLoginAt', u.last_login_at,
                                  'createdAt', u.created_at),
    'shop', case when s.id is null then null else private.j_managed_shop(s) end,
    'campaigns', coalesce((select jsonb_agg(private.j_campaign(c, s) order by c.created_at desc) from public.campaigns c where c.shop_id = s.id), '[]'::jsonb),
    'payments', coalesce((select jsonb_agg(private.j_payment(p) order by p.created_at desc) from public.payments p where p.shop_id = s.id), '[]'::jsonb),
    'reportsSubmitted', coalesce((select jsonb_agg(jsonb_build_object('targetType', r.target_type, 'campaignTitle', r.campaign_title, 'shopName', r.shop_name,
                                                                      'reason', r.reason, 'note', r.note, 'status', r.status, 'createdAt', r.created_at))
                                  from public.reports r where r.reporter_id = u.id), '[]'::jsonb),
    'devices', coalesce((select jsonb_agg(jsonb_build_object('platform', d.platform, 'district', d.district, 'category', d.category,
                                                             'lastSeenAt', d.last_seen_at, 'createdAt', d.created_at))
                         from public.device_tokens d where d.user_id = u.id), '[]'::jsonb),
    'privacyRequests', coalesce((select jsonb_agg(private.j_privacy(r)) from public.privacy_requests r where r.user_id = u.id or r.email = u.email), '[]'::jsonb)
  );
end $$;

-- -------------------------------------------------------------------------------------
-- 15. Raporlama ve analiz
-- -------------------------------------------------------------------------------------

create function public.admin_analytics(p_from date default null, p_to date default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_today date := (now() at time zone 'Europe/Istanbul')::date;
  v_from date := coalesce(p_from, v_today - 29);
  v_to date := coalesce(p_to, v_today);
begin
  perform private.require_perm('any');
  if v_to < v_from then perform private.verr('to', 'Bitiş tarihi başlangıçtan önce olamaz'); end if;
  if v_to - v_from > 731 then perform private.verr('from', 'En fazla 2 yıllık aralık seçilebilir'); end if;

  return jsonb_build_object(
    'from', v_from, 'to', v_to,
    'totals', (
      select jsonb_build_object('campaignViews', coalesce(sum(campaign_views), 0), 'shopViews', coalesce(sum(shop_views), 0),
                                'calls', coalesce(sum(calls), 0), 'whatsapps', coalesce(sum(whatsapps), 0))
      from public.daily_stats where day between v_from and v_to
    ),
    'previousTotals', (
      select jsonb_build_object('campaignViews', coalesce(sum(campaign_views), 0), 'shopViews', coalesce(sum(shop_views), 0),
                                'calls', coalesce(sum(calls), 0), 'whatsapps', coalesce(sum(whatsapps), 0))
      from public.daily_stats where day between v_from - (v_to - v_from + 1) and v_from - 1
    ),
    'daily', (
      select jsonb_agg(jsonb_build_object('day', to_char(g.d, 'YYYY-MM-DD'), 'views', coalesce(x.v, 0),
                                          'calls', coalesce(x.c, 0), 'whatsapps', coalesce(x.w, 0)) order by g.d)
      from (select v_from + i as d from generate_series(0, v_to - v_from) i) g
      left join (select day, sum(campaign_views + shop_views) v, sum(calls) c, sum(whatsapps) w
                 from public.daily_stats where day between v_from and v_to group by day) x on x.day = g.d
    ),
    'byDistrict', coalesce((
      select jsonb_agg(to_jsonb(t) order by t.views + t.contacts desc, t.label)
      from (
        select d.key, d.label,
               coalesce(sum(ds.campaign_views), 0)::bigint as "campaignViews", coalesce(sum(ds.shop_views), 0)::bigint as "shopViews",
               coalesce(sum(ds.calls), 0)::bigint as calls, coalesce(sum(ds.whatsapps), 0)::bigint as whatsapps,
               coalesce(sum(ds.campaign_views + ds.shop_views), 0)::bigint as views, coalesce(sum(ds.calls + ds.whatsapps), 0)::bigint as contacts,
               (select count(*) from public.shops s2 where s2.district = d.key and s2.status = 'approved') as shops,
               (select count(*) from public.campaigns c2 join public.shops s3 on s3.id = c2.shop_id
                 where s3.district = d.key and private.campaign_is_public(c2, s3)) as "activeCampaigns"
        from public.districts d
        left join public.shops s on s.district = d.key
        left join public.daily_stats ds on ds.shop_id = s.id and ds.day between v_from and v_to
        group by d.key, d.label
      ) t
    ), '[]'::jsonb),
    'byCategory', coalesce((
      select jsonb_agg(to_jsonb(t) order by t.views + t.contacts desc, t.label)
      from (
        select c.key, c.label,
               coalesce(sum(ds.campaign_views), 0)::bigint as "campaignViews", coalesce(sum(ds.shop_views), 0)::bigint as "shopViews",
               coalesce(sum(ds.calls), 0)::bigint as calls, coalesce(sum(ds.whatsapps), 0)::bigint as whatsapps,
               coalesce(sum(ds.campaign_views + ds.shop_views), 0)::bigint as views, coalesce(sum(ds.calls + ds.whatsapps), 0)::bigint as contacts,
               (select count(*) from public.shops s2 where s2.category = c.key and s2.status = 'approved') as shops,
               (select count(*) from public.campaigns c2 join public.shops s3 on s3.id = c2.shop_id
                 where s3.category = c.key and private.campaign_is_public(c2, s3)) as "activeCampaigns"
        from public.categories c
        left join public.shops s on s.category = c.key
        left join public.daily_stats ds on ds.shop_id = s.id and ds.day between v_from and v_to
        group by c.key, c.label
      ) t
    ), '[]'::jsonb),
    'topShops', coalesce((
      select jsonb_agg(to_jsonb(t) order by t.views + t.contacts desc)
      from (
        select s.id, s.name, s.district, s.category, s.logo_url as "logoUrl", s.is_verified as "isVerified",
               sum(ds.campaign_views + ds.shop_views)::bigint as views, sum(ds.calls)::bigint as calls, sum(ds.whatsapps)::bigint as whatsapps,
               sum(ds.calls + ds.whatsapps)::bigint as contacts
        from public.daily_stats ds join public.shops s on s.id = ds.shop_id
        where ds.day between v_from and v_to
        group by s.id
        order by sum(ds.campaign_views + ds.shop_views + ds.calls + ds.whatsapps) desc
        limit 10
      ) t
    ), '[]'::jsonb),
    'topCampaigns', coalesce((
      select jsonb_agg(to_jsonb(t) order by t."viewCount" desc)
      from (
        select c.id, c.title, c.image_url as "imageUrl", s.id as "shopId", s.name as "shopName", s.district,
               c.view_count as "viewCount", c.call_count as "callCount", c.whatsapp_count as "whatsappCount",
               c.starts_at as "startsAt", c.ends_at as "endsAt"
        from public.campaigns c join public.shops s on s.id = c.shop_id
        where c.starts_at::date <= v_to and c.ends_at::date >= v_from
        order by c.view_count desc limit 10
      ) t
    ), '[]'::jsonb)
  );
end $$;

-- Aylık gelir + abonelik yenileme oranı.
-- Bir abonelik dönemi (ödeme kaydı: covered_from → covered_to) sona erdiğinde,
-- bitişten en geç 14 gün sonra başlayan yeni bir dönem varsa "yenilendi", yoksa "ayrıldı" (churn) sayılır.
create function public.admin_revenue_report(p_months int default 12) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_months int := least(greatest(coalesce(p_months, 12), 1), 36);
  v_start date := (date_trunc('month', now() at time zone 'Europe/Istanbul') - make_interval(months => v_months - 1))::date;
  c public.app_config := private.cfg();
begin
  perform private.require_perm('finance');
  return jsonb_build_object(
    'months', (
      select jsonb_agg(to_jsonb(t) order by t.month)
      from (
        select to_char(m.ms, 'YYYY-MM') as month,
          (select coalesce(sum(p.amount), 0) from public.payments p
            where p.status = 'paid' and p.paid_at >= m.ts and p.paid_at < m.te) as revenue,
          (select count(*) from public.payments p
            where p.status = 'paid' and p.amount > 0 and p.paid_at >= m.ts and p.paid_at < m.te) as "paidCount",
          (select count(*) from public.shops s where s.created_at >= m.ts and s.created_at < m.te) as "newShops",
          (select count(distinct p.shop_id) from public.payments p
            where p.status = 'paid' and p.covered_from <= m.te and p.covered_to > m.te) as "activeAtEnd",
          (select count(*) from (select distinct p.shop_id, p.covered_to from public.payments p
             where p.status = 'paid' and p.shop_id is not null and p.covered_to >= m.ts and p.covered_to < m.te and p.covered_to <= now()) e) as due,
          (select count(*) from (select distinct p.shop_id, p.covered_to from public.payments p
             where p.status = 'paid' and p.shop_id is not null and p.covered_to >= m.ts and p.covered_to < m.te and p.covered_to <= now()
               and exists (select 1 from public.payments q where q.shop_id = p.shop_id and q.status = 'paid'
                             and q.covered_to > p.covered_to and q.covered_from <= p.covered_to + interval '14 days')) e) as renewed
        from (
          select ms, (ms::timestamp at time zone 'Europe/Istanbul') as ts,
                 ((ms + interval '1 month')::timestamp at time zone 'Europe/Istanbul') as te
          from generate_series(v_start::timestamp, date_trunc('month', now() at time zone 'Europe/Istanbul'), interval '1 month') ms
        ) m
      ) t
    ),
    'activeSubscriptions', (select count(*) from public.shops where status = 'approved' and owner_active and subscription_ends_at > now()),
    'priceTry', c.subscription_price_try,
    'periodDays', c.subscription_period_days,
    'totalRevenue', (select coalesce(sum(amount), 0) from public.payments where status = 'paid' and paid_at >= (v_start::timestamp at time zone 'Europe/Istanbul'))
  );
end $$;

-- CSV dışa aktarma: { columns: [...], rows: [[...], ...] } (en fazla 20.000 satır)
create function public.admin_export(p_kind text, p_from date default null, p_to date default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_from timestamptz := case when p_from is null then '-infinity'::timestamptz else (p_from::timestamp at time zone 'Europe/Istanbul') end;
  v_to timestamptz := case when p_to is null then 'infinity'::timestamptz else ((p_to + 1)::timestamp at time zone 'Europe/Istanbul') end;
  o jsonb;
begin
  case p_kind
    when 'shops' then
      perform private.require_perm('any');
      o := jsonb_build_object(
        'columns', jsonb_build_array('İşletme', 'Kategori', 'İlçe', 'Mahalle', 'Adres', 'Telefon', 'WhatsApp', 'Durum', 'Doğrulanmış',
                                     'Abonelik bitişi', 'Sahibi', 'Sahip e-posta', 'Sahip telefon', 'Kayıt tarihi'),
        'rows', coalesce((select jsonb_agg(jsonb_build_array(
            s.name, (select label from public.categories where key = s.category), (select label from public.districts where key = s.district),
            s.neighborhood, s.address, s.phone, s.whatsapp, s.status, case when s.is_verified then 'Evet' else 'Hayır' end,
            to_char(s.subscription_ends_at at time zone 'Europe/Istanbul', 'YYYY-MM-DD HH24:MI'), u.name, u.email, u.phone,
            to_char(s.created_at at time zone 'Europe/Istanbul', 'YYYY-MM-DD HH24:MI')) order by s.created_at desc)
          from (select * from public.shops where created_at >= v_from and created_at < v_to order by created_at desc limit 20000) s
          left join public.profiles u on u.id = s.owner_id), '[]'::jsonb));
    when 'campaigns' then
      perform private.require_perm('moderation');
      o := jsonb_build_object(
        'columns', jsonb_build_array('Kampanya', 'İşletme', 'İlçe', 'Eski fiyat', 'Yeni fiyat', 'İndirim %', 'Başlangıç', 'Bitiş', 'Durum',
                                     'Onay', 'Vitrin', 'Görüntülenme', 'Arama', 'WhatsApp', 'Oluşturma'),
        'rows', coalesce((select jsonb_agg(jsonb_build_array(
            c.title, s.name, (select label from public.districts where key = s.district), c.old_price, c.new_price, c.discount_percent,
            to_char(c.starts_at at time zone 'Europe/Istanbul', 'YYYY-MM-DD HH24:MI'), to_char(c.ends_at at time zone 'Europe/Istanbul', 'YYYY-MM-DD HH24:MI'),
            private.campaign_status(c), c.moderation_status, c.featured_kind, c.view_count, c.call_count, c.whatsapp_count,
            to_char(c.created_at at time zone 'Europe/Istanbul', 'YYYY-MM-DD HH24:MI')) order by c.created_at desc)
          from (select * from public.campaigns where created_at >= v_from and created_at < v_to order by created_at desc limit 20000) c
          join public.shops s on s.id = c.shop_id), '[]'::jsonb));
    when 'payments' then
      perform private.require_perm('finance');
      o := jsonb_build_object(
        'columns', jsonb_build_array('Tarih', 'İşletme', 'Tutar', 'Para birimi', 'Gün', 'Dönem başı', 'Dönem sonu', 'Yöntem', 'Durum', 'Not', 'İşlemi yapan'),
        'rows', coalesce((select jsonb_agg(jsonb_build_array(
            to_char(coalesce(p.paid_at, p.created_at) at time zone 'Europe/Istanbul', 'YYYY-MM-DD HH24:MI'),
            coalesce((select name from public.shops where id = p.shop_id), p.shop_name), p.amount, p.currency, p.period_days,
            to_char(p.covered_from at time zone 'Europe/Istanbul', 'YYYY-MM-DD'), to_char(p.covered_to at time zone 'Europe/Istanbul', 'YYYY-MM-DD'),
            p.provider, p.status, p.note, (select name from public.profiles where id = p.created_by)) order by p.created_at desc)
          from (select * from public.payments where created_at >= v_from and created_at < v_to order by created_at desc limit 20000) p), '[]'::jsonb));
    when 'users' then
      perform private.require_perm('super');
      o := jsonb_build_object(
        'columns', jsonb_build_array('Ad soyad', 'E-posta', 'Telefon', 'Rol', 'Admin rolü', 'Aktif', 'Kayıt', 'Son giriş'),
        'rows', coalesce((select jsonb_agg(jsonb_build_array(
            u.name, u.email, u.phone, u.role, u.admin_role, case when u.is_active then 'Evet' else 'Hayır' end,
            to_char(u.created_at at time zone 'Europe/Istanbul', 'YYYY-MM-DD HH24:MI'),
            to_char(u.last_login_at at time zone 'Europe/Istanbul', 'YYYY-MM-DD HH24:MI')) order by u.created_at desc)
          from (select * from public.profiles where created_at >= v_from and created_at < v_to order by created_at desc limit 20000) u), '[]'::jsonb));
    when 'reports' then
      perform private.require_perm('moderation');
      o := jsonb_build_object(
        'columns', jsonb_build_array('Tarih', 'Tür', 'Kampanya', 'İşletme', 'Sebep', 'Not', 'Durum', 'Yönetici notu'),
        'rows', coalesce((select jsonb_agg(jsonb_build_array(
            to_char(r.created_at at time zone 'Europe/Istanbul', 'YYYY-MM-DD HH24:MI'), r.target_type, r.campaign_title, r.shop_name,
            coalesce((select label from public.report_reasons where key = r.reason), r.reason), r.note, r.status, r.admin_note) order by r.created_at desc)
          from (select * from public.reports where created_at >= v_from and created_at < v_to order by created_at desc limit 20000) r), '[]'::jsonb));
    when 'audit' then
      perform private.require_perm('super');
      o := jsonb_build_object(
        'columns', jsonb_build_array('Tarih', 'Yönetici', 'İşlem', 'Hedef türü', 'Hedef', 'Ayrıntı'),
        'rows', coalesce((select jsonb_agg(jsonb_build_array(
            to_char(l.created_at at time zone 'Europe/Istanbul', 'YYYY-MM-DD HH24:MI:SS'), l.actor_name, l.action, l.target_type, l.target_label,
            l.details::text) order by l.created_at desc)
          from (select * from public.audit_log where created_at >= v_from and created_at < v_to order by created_at desc limit 20000) l), '[]'::jsonb));
    when 'privacy' then
      perform private.require_perm('super');
      o := jsonb_build_object(
        'columns', jsonb_build_array('Tarih', 'Ad soyad', 'E-posta', 'Telefon', 'Tür', 'Mesaj', 'Durum', 'Son tarih', 'Tamamlanma', 'Yanıt'),
        'rows', coalesce((select jsonb_agg(jsonb_build_array(
            to_char(r.created_at at time zone 'Europe/Istanbul', 'YYYY-MM-DD HH24:MI'), r.name, r.email, r.phone, r.kind, r.message, r.status,
            to_char(r.due_at at time zone 'Europe/Istanbul', 'YYYY-MM-DD'), to_char(r.completed_at at time zone 'Europe/Istanbul', 'YYYY-MM-DD'),
            r.response) order by r.created_at desc)
          from (select * from public.privacy_requests where created_at >= v_from and created_at < v_to order by created_at desc limit 20000) r), '[]'::jsonb));
    when 'shop_stats' then
      perform private.require_perm('any');
      o := jsonb_build_object(
        'columns', jsonb_build_array('İşletme', 'İlçe', 'Kategori', 'Kampanya görüntülenme', 'Profil görüntülenme', 'Arama', 'WhatsApp'),
        'rows', coalesce((select jsonb_agg(jsonb_build_array(s.name, (select label from public.districts where key = s.district),
                                                             (select label from public.categories where key = s.category),
                                                             x.cv, x.sv, x.c, x.w) order by x.cv + x.sv desc)
          from (select shop_id, sum(campaign_views) cv, sum(shop_views) sv, sum(calls) c, sum(whatsapps) w
                from public.daily_stats
                where day >= coalesce(p_from, '-infinity'::date) and day <= coalesce(p_to, 'infinity'::date)
                group by shop_id) x
          join public.shops s on s.id = x.shop_id), '[]'::jsonb));
    else
      perform private.verr('kind', 'Geçersiz dışa aktarma türü');
  end case;
  perform private.audit('export.' || p_kind, 'export', null, p_kind, jsonb_build_object('from', p_from, 'to', p_to));
  return o;
end $$;

-- -------------------------------------------------------------------------------------
-- 16. Yalnızca Edge Function'lar (service_role)
-- -------------------------------------------------------------------------------------

create or replace function public.svc_get_profile(p_user uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', id, 'role', role, 'adminRole', admin_role, 'isActive', is_active, 'email', email, 'name', name)
  from public.profiles where id = p_user
$$;

create function public.svc_has_perm(p_user uuid, p_perm text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.profiles where id = p_user and role = 'admin' and is_active
                 and private.has_perm(coalesce(admin_role, 'super'), p_perm))
$$;

create function public.svc_audit(p_actor uuid, p_action text, p_type text, p_id text, p_label text, p_details jsonb default null) returns void
language sql security definer set search_path = '' as $$
  insert into public.audit_log (actor_id, actor_name, action, target_type, target_id, target_label, details)
  select p_actor, (select name from public.profiles where id = p_actor), p_action, p_type, p_id, left(p_label, 200),
         nullif(jsonb_strip_nulls(coalesce(p_details, '{}'::jsonb)), '{}'::jsonb)
$$;

drop function public.svc_push_tokens(text, text);
create function public.svc_push_targets(p_audience text, p_district text default null, p_category text default null) returns text[]
language sql stable security definer set search_path = '' as $$
  select private.push_tokens(p_audience, p_district, p_category)
$$;

create function public.svc_shop_tokens(p_shop uuid) returns text[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(t.token), '{}') from public.device_tokens t join public.shops s on s.owner_id = t.user_id where s.id = p_shop
$$;

create function public.svc_contacts(p_channel text, p_audience text, p_district text default null, p_category text default null) returns jsonb
language sql stable security definer set search_path = '' as $$
  select private.contacts(p_channel, p_audience, p_district, p_category)
$$;

-- Zamanı gelen mesajları "gönderiliyor" olarak işaretleyip döndürür (aynı mesaj iki kez gönderilmez)
create function public.svc_claim_due_messages(p_limit int default 20) returns jsonb
language sql security definer set search_path = '' as $$
  with due as (
    select id from public.push_notifications
    where status = 'scheduled' and scheduled_at <= now()
    order by scheduled_at limit least(greatest(coalesce(p_limit, 20), 1), 100)
    for update skip locked
  ),
  claimed as (
    update public.push_notifications n set status = 'sending'
    from due where n.id = due.id
    returning n.*
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'channel', channel, 'title', title, 'body', body, 'audience', audience,
                                               'district', district, 'category', category, 'route', route, 'sentBy', sent_by)), '[]'::jsonb)
  from claimed
$$;

create function public.svc_finish_message(p_id uuid, p_status text, p_target int, p_success int, p_failure int, p_error text default null) returns void
language sql security definer set search_path = '' as $$
  update public.push_notifications set status = p_status, target_count = coalesce(p_target, 0), success_count = coalesce(p_success, 0),
    failure_count = coalesce(p_failure, 0), error = left(p_error, 500), sent_at = case when p_status = 'sent' then now() else sent_at end
  where id = p_id
$$;

create function public.svc_cron_secret() returns text
language sql stable security definer set search_path = '' as $$
  select value from private.settings where key = 'cron_secret'
$$;

-- -------------------------------------------------------------------------------------
-- 17. Zamanlanmış gönderim: pg_cron her dakika push fonksiyonunu tetikler
-- -------------------------------------------------------------------------------------

create function private.dispatch_scheduled_messages() returns void
language plpgsql security definer set search_path = '' as $$
begin
  -- Yarıda kalan gönderimler (fonksiyon zaman aşımı) tekrar gönderilmez, hatalı işaretlenir
  update public.push_notifications set status = 'failed', error = 'Gönderim yarıda kaldı (zaman aşımı)'
  where status = 'sending' and updated_at < now() - interval '15 minutes';

  if exists (select 1 from public.push_notifications where status = 'scheduled' and scheduled_at <= now()) then
    perform net.http_post(
      url := (select value from private.settings where key = 'functions_url') || '/push',
      body := jsonb_build_object('action', 'run_scheduled'),
      headers := jsonb_build_object('Content-Type', 'application/json',
                                    'x-cron-secret', (select value from private.settings where key = 'cron_secret')),
      timeout_milliseconds := 60000
    );
  end if;
end $$;

do $$
begin
  begin
    create extension if not exists pg_net;
  exception when others then
    raise notice 'pg_net etkinleştirilemedi: % — zamanlanmış gönderim için Dashboard → Database → Extensions → pg_net açın', sqlerrm;
  end;
  begin
    create extension if not exists pg_cron;
    perform cron.schedule('dispatch-scheduled-messages', '* * * * *', 'select private.dispatch_scheduled_messages()');
  exception when others then
    raise notice 'pg_cron etkinleştirilemedi: % — zamanlanmış gönderim için Dashboard → Database → Extensions → pg_cron açın', sqlerrm;
  end;
end $$;

-- -------------------------------------------------------------------------------------
-- 18. Storage: admin içerik görselleri (content/...)
-- -------------------------------------------------------------------------------------
create policy "images: admin içerik görseli yükler" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'images' and (storage.foldername(name))[1] = 'content' and private.is_admin());

-- -------------------------------------------------------------------------------------
-- 19. Başlangıç verileri
-- -------------------------------------------------------------------------------------
insert into public.feature_flags (key, label, description, enabled, audience) values
  ('home_banners', 'Ana sayfa bannerları', 'Müşteri ana sayfasının üstündeki kayan banner alanı', true, 'customers'),
  ('featured_campaigns', 'Öne çıkan kampanyalar', 'Ana sayfadaki "Öne çıkanlar" şeridi (öne çıkan ve sponsorlu kampanyalar)', true, 'customers'),
  ('ending_soon_strip', '"Bitmek üzere" şeridi', 'Ana sayfada 3 gün içinde bitecek kampanyalar şeridi', true, 'customers'),
  ('announcements', 'Uygulama içi duyurular', 'Ana sayfada ve esnaf panelinde duyuru kartları', true, 'all'),
  ('whatsapp_contact', 'WhatsApp ile iletişim', 'Kampanya ve işletme sayfalarındaki WhatsApp butonu', true, 'customers'),
  ('content_reports', 'Şikayet et butonu', 'Kampanya ve işletme sayfalarındaki "Şikayet et" butonu', true, 'customers'),
  ('campaign_duplicate', 'Kampanya kopyalama', 'Esnafın eski kampanyasını yeni dönem için kopyalaması', true, 'merchants'),
  ('faq', 'Sık sorulan sorular', 'Hesabım ve esnaf panelinde SSS sayfası', true, 'all'),
  ('privacy_requests', 'KVKK başvuru formu', 'Hesabım sayfasındaki KVKK başvuru formu', true, 'all')
on conflict (key) do nothing;

insert into public.faqs (question, answer, audience, sort) values
  ('Kampanyaları görmek için üye olmam gerekiyor mu?', 'Hayır. Tüm kampanyaları üye olmadan görebilir, esnafı doğrudan arayabilir veya WhatsApp''tan yazabilirsiniz.', 'customers', 1),
  ('Kampanyadaki fiyat mağazada farklı çıkarsa ne yapmalıyım?', 'Kampanya sayfasındaki "Şikayet et" butonuyla bize bildirin. Ekibimiz inceleyip gerekli işlemi yapar.', 'customers', 2),
  ('Esnaf olarak nasıl kayıt olurum?', 'Hesabım sekmesindeki "Esnaf mısın?" kartından işletmenizi kaydedin. Başvurunuz onaylandığında ücretsiz deneme süreniz başlar.', 'all', 3),
  ('Aynı anda kaç kampanya yayınlayabilirim?', 'Yayındaki kampanya sınırı uygulama ayarlarında belirlenir. Sınıra ulaştığınızda eski bir kampanyayı yayından kaldırarak yenisini ekleyebilirsiniz.', 'merchants', 4),
  ('Aboneliğimi nasıl uzatırım?', 'Abonelik sekmesindeki iletişim bilgilerinden bize ulaşın; ödemeniz alındıktan sonra süreniz hemen uzatılır.', 'merchants', 5),
  ('Kampanyam neden "İncelemede" görünüyor?', 'Kampanya onayı açıkken yeni eklenen veya içeriği değiştirilen kampanyalar yayına çıkmadan önce kısa bir incelemeden geçer.', 'merchants', 6)
on conflict do nothing;

insert into public.push_templates (name, channel, title, body, route) values
  ('Hafta sonu fırsatları', 'push', 'Hafta sonu fırsatları başladı! 🎉', 'Mahallendeki esnafın en yeni indirimlerini kaçırma.', null),
  ('Abonelik hatırlatma', 'push', 'Aboneliğiniz bitmek üzere', 'Kampanyalarınızın yayında kalması için aboneliğinizi uzatın.', '/merchant/subscription'),
  ('Yeni esnaflar', 'push', 'Yeni esnaflar aramıza katıldı', 'Bölgendeki yeni işletmeleri keşfet.', '/shops'),
  ('Abonelik hatırlatma (SMS)', 'sms', 'Abonelik hatırlatma', 'Hatay Mobil Esnafım aboneliğiniz bitmek üzere. Kampanyalarınızın yayında kalması için bizimle iletişime geçin.', null)
on conflict do nothing;

-- -------------------------------------------------------------------------------------
-- 20. Yetkiler
-- -------------------------------------------------------------------------------------
revoke execute on all functions in schema public from public, anon, authenticated;

grant execute on function
  public.get_meta(),
  public.get_home(text, text),
  public.get_legal(text),
  public.get_faqs(text),
  public.list_campaigns(text[], text[], text, text, int, int),
  public.get_campaign(uuid, text),
  public.list_shops(text[], text[], text, int, int),
  public.get_shop(text, text),
  public.track_event(text, uuid, uuid, text),
  public.create_report(uuid, uuid, text, text, text),
  public.create_privacy_request(text, text, text, text, text, text),
  public.log_client_error(text, text, text, boolean, text, text),
  public.register_device(text, text, text, text),
  public.unregister_device(text)
to anon, authenticated;

grant execute on function
  public.get_me(boolean),
  public.update_me(jsonb),
  public.accept_terms(),
  public.my_privacy_requests(),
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
  public.admin_set_shop_verified(uuid, boolean),
  public.admin_list_campaigns(uuid, text, boolean, text, text, int, int, text, boolean),
  public.admin_hide_campaign(uuid, boolean),
  public.admin_delete_campaign(uuid),
  public.admin_moderate_campaign(uuid, boolean, text),
  public.admin_approve_campaigns(uuid[]),
  public.admin_feature_campaign(uuid, text, timestamptz, int),
  public.admin_list_featured(),
  public.admin_list_reports(text, int, int),
  public.admin_update_report(uuid, text, text, boolean),
  public.admin_list_client_errors(boolean, int, int),
  public.admin_set_client_error_resolved(uuid, boolean),
  public.admin_delete_resolved_client_errors(),
  public.admin_list_users(text, boolean, text, int, int),
  public.admin_set_admin_role(uuid, text),
  public.admin_list_payments(uuid, int, int),
  public.admin_push_audience(text, text),
  public.admin_list_push(int, int, text),
  public.admin_cancel_scheduled(uuid),
  public.admin_list_templates(),
  public.admin_save_template(uuid, jsonb),
  public.admin_delete_template(uuid),
  public.admin_get_config(),
  public.admin_update_config(jsonb),
  public.admin_list_lookups(),
  public.admin_save_lookup(text, text, jsonb),
  public.admin_delete_lookup(text, text),
  public.admin_reorder_lookup(text, text[]),
  public.admin_list_banners(),
  public.admin_save_banner(uuid, jsonb),
  public.admin_delete_banner(uuid),
  public.admin_reorder(text, text[]),
  public.admin_list_announcements(),
  public.admin_save_announcement(uuid, jsonb),
  public.admin_delete_announcement(uuid),
  public.admin_list_legal(),
  public.admin_save_legal(text, text, text, boolean),
  public.admin_delete_legal(text),
  public.admin_list_faqs(),
  public.admin_save_faq(uuid, jsonb),
  public.admin_delete_faq(uuid),
  public.admin_list_flags(),
  public.admin_save_flag(text, jsonb),
  public.admin_delete_flag(text),
  public.admin_list_audit(text, text, uuid, int, int),
  public.admin_list_privacy_requests(text, int, int),
  public.admin_update_privacy_request(uuid, text, text, text),
  public.admin_export_user_data(uuid),
  public.admin_analytics(date, date),
  public.admin_revenue_report(int),
  public.admin_export(text, date, date)
to authenticated;

grant execute on all functions in schema public to service_role;

-- Yasal metinler (supabase/legal şablonlarından dönüştürüldü; panelden düzenlenir)
insert into public.legal_docs (key, title, body, sort, version) values
  ('kvkk', 'KVKK Aydınlatma Metni', $legal$Hatay Mobil Esnafım (“Uygulama”) olarak kişisel verilerinizin güvenliğine önem veriyoruz. Bu metin, 6698 sayılı Kişisel Verilerin Korunması Kanunu’nun (“KVKK”) 10. maddesi ve Aydınlatma Yükümlülüğünün Yerine Getirilmesinde Uyulacak Usul ve Esaslar Hakkında Tebliğ uyarınca, kişisel verilerinizin hangi amaçlarla ve hangi hukuki sebeplere dayanılarak işlendiği hakkında sizi bilgilendirmek için hazırlanmıştır.

> Bu metin bir **bilgilendirme** metnidir; onayınıza bağlı değildir. Uygulamadaki temel veri işleme faaliyetleri açık rızanıza değil, aşağıda belirtilen diğer hukuki sebeplere dayanmaktadır.

## 1. Veri Sorumlusu

| Veri sorumlusu | Abdullah KABLAN (KablanTech) |
| Adres | Çiğdede Mah. Cuma Halbutoğulları Sok. No: 16, Samandağ / Hatay |
| E-posta | [İLETİŞİM E-POSTASI] |
| Telefon | 0535 857 77 89 |

## 2. Kimlerin Verilerini İşliyoruz?

- **Ziyaretçiler:** Hesap oluşturmadan kampanyaları görüntüleyen kişiler. Bu kişilerden ad, telefon veya e-posta gibi kimlik bilgileri **toplanmaz**; yalnızca hizmetin teknik olarak sunulması için gerekli bağlantı bilgileri (IP adresi, istek zamanı) sunucu kayıtlarında kısa süreli tutulabilir.
- **Üye kullanıcılar (müşteri hesabı):** Uygulamaya kayıt olan kişiler.
- **Esnaf (işletme) hesabı sahipleri:** İşletmesini kaydeden ve kampanya yayınlayan kişiler.

## 3. İşlenen Kişisel Veriler, Amaçlar ve Hukuki Sebepler

| Veri kategorisi | Örnek veriler | İşleme amacı | Hukuki sebep (KVKK md. 5/2) |
| Kimlik | Ad, soyad | Hesabın oluşturulması ve yönetilmesi | (c) Sözleşmenin kurulması ve ifası |
| İletişim | E-posta adresi, cep telefonu | Hesaba giriş, hesapla ilgili bildirimler, destek taleplerinin yanıtlanması | (c) Sözleşmenin ifası |
| İşletme ve iletişim bilgileri (esnaf) | İşletme adı, kategori, ilçe, mahalle, açık adres, işletme telefonu, WhatsApp numarası, tanıtım metni, logo ve kapak fotoğrafı | İşletmenin ve kampanyalarının Uygulama kullanıcılarına **herkese açık olarak** gösterilmesi (hizmetin esası budur) | (c) Sözleşmenin ifası |
| Kampanya içerikleri (esnaf) | Kampanya başlığı, açıklaması, fiyatlar, görseller, tarihler | Kampanyaların yayınlanması | (c) Sözleşmenin ifası |
| Müşteri işlem / finans (esnaf) | Abonelik başlangıç-bitiş tarihleri, ödeme tutarı, ödeme tarihi ve notu | Abonelik takibi, ticari kayıtların tutulması | (c) Sözleşmenin ifası; (ç) Hukuki yükümlülük (vergi ve ticaret mevzuatı) |
| İşlem güvenliği | Şifrelenmiş (geri döndürülemez biçimde saklanan) parola, oturum bilgileri, son giriş zamanı, IP adresi, hata kayıtları | Hesap güvenliği, yetkisiz erişim ve kötüye kullanımın önlenmesi, hizmetin sürekliliği | (f) Meşru menfaat; (ç) Hukuki yükümlülük |
| Şifre sıfırlama | E-posta adresi; gönderilen tek kullanımlık kodun geri döndürülemez özeti, kodun geçerlilik süresi ve deneme sayısı | “Şifremi unuttum” talebinde hesabın sahibine ait olduğunun doğrulanması | (c) Sözleşmenin ifası; (f) Meşru menfaat (hesap güvenliği) |
| Şikâyet bildirimleri | Şikâyet edilen kampanya/işletme, seçilen sebep, yazdığınız açıklama; giriş yaptıysanız hesabınız, giriş yapmadıysanız IP adresinizin geri döndürülemez özeti (IP adresinin kendisi saklanmaz) | Uygunsuz içeriklerin incelenmesi ve kaldırılması, aynı içeriğin art arda şikâyet edilmesinin ve kötüye kullanımın önlenmesi. Kimliğiniz şikâyet edilen esnafla paylaşılmaz. | (f) Meşru menfaat; (e) Bir hakkın tesisi, kullanılması veya korunması |
| Hukuki işlem | Kullanım Koşulları’nın kabul tarihi ve sürümü, şikâyet ve yazışmalar | Uyuşmazlıklarda ispat, yasal taleplerin yerine getirilmesi | (e) Bir hakkın tesisi, kullanılması veya korunması; (ç) Hukuki yükümlülük |

Uygulama; özel nitelikli kişisel veri (sağlık, din, biyometrik veri vb.) **talep etmez ve işlemez**. Esnafların yüklediği görsellerde kişilerin yer almaması önerilir; bu tür görsellerin yüklenmesinin sorumluluğu yükleyen esnafa aittir.

Konum bilginiz cihazınızdan **alınmaz**. Seçtiğiniz ilçe ve görünüm tercihleri yalnızca kendi cihazınızda saklanır.

## 4. Kişisel Verilerin Toplanma Yöntemi

Kişisel verileriniz; Uygulama ve yönetim paneli üzerindeki kayıt, profil ve kampanya formları aracılığıyla **elektronik ortamda**, doğrudan sizin tarafınızdan iletilerek; işlem güvenliği verileri ise Uygulama’yı kullanımınız sırasında otomatik yollarla toplanır. Esnaf hesabının, esnafın talebi üzerine yönetici tarafından açılması halinde bilgiler esnafın kendisinden alınır.

## 5. Kişisel Verilerin Aktarılması

| Alıcı grubu | Aktarılan veriler | Amaç |
| Uygulama kullanıcıları (herkese açık) | Yalnızca esnafın işletme bilgileri ve kampanyaları (işletme adı, adres, işletme telefonu, WhatsApp, görseller) | Hizmetin esası olan kampanya ve işletme tanıtımı |
| Hizmet sağlayıcılar (veri işleyenler) | Hizmetin teknik olarak sunulması için gerekli veriler | Sunucu barındırma, veritabanı, görsel depolama ve e-posta gönderim (şifre sıfırlama kodu) hizmetleri |
| Yetkili kamu kurum ve kuruluşları, yargı mercileri | Talep edilen veriler | Kanuni yükümlülüklerin yerine getirilmesi |

Uygulama, kişisel verilerinizi **satmaz**, reklam amacıyla üçüncü kişilerle paylaşmaz.

### Yurt dışına aktarım

Uygulamanın kullandığı hizmet sağlayıcılar: Supabase (veritabanı, kimlik doğrulama ve görsel depolama), Google Firebase (bildirim gönderimi), e-posta gönderim hizmeti sağlayıcısı. Bu hizmet sağlayıcıların sunucularının yurt dışında bulunması halinde kişisel verileriniz yurt dışına aktarılmış sayılır. Bu durumda aktarım, KVKK’nın 9. maddesi ve Kişisel Verilerin Yurt Dışına Aktarılmasına İlişkin Usul ve Esaslar Hakkında Yönetmelik kapsamında; yeterlilik kararı bulunmuyorsa Kişisel Verileri Koruma Kurulu’nca ilan edilen **standart sözleşme** gibi uygun güvencelerden biri sağlanarak gerçekleştirilir.

## 6. Saklama Süresi

- Hesap bilgileri ve içerikler: Hesabınız açık olduğu sürece. Hesabınızı sildiğinizde bu veriler sistemimizden silinir.
- Şifre sıfırlama kodu: 15 dakika geçerlidir; şifreniz yenilendiğinde veya süre dolduktan sonraki ilk talepte silinir.
- Şikâyet bildirimleri: Moderasyon geçmişi için saklanır. Hesabınızı sildiğinizde şikâyetin sizinle bağlantısı (hesap bilgisi ve özet anahtar) kaldırılır; bildirimin içeriği kişiyle ilişkilendirilemeyecek biçimde kalır.
- Abonelik ödeme kayıtları: Vergi ve ticaret mevzuatının öngördüğü süreler boyunca (ticari defter ve belgeler için genel olarak 10 yıl).
- İşlem güvenliği kayıtları: İlgili mevzuatın öngördüğü süre ve meşru amaç için gerekli olan süre boyunca; sonrasında silinir, yok edilir veya anonim hâle getirilir.

## 7. KVKK’nın 11. Maddesi Kapsamındaki Haklarınız

Veri sorumlusuna başvurarak;

1. kişisel verilerinizin işlenip işlenmediğini öğrenme,
2. işlenmişse buna ilişkin bilgi talep etme,
3. işlenme amacını ve bunların amacına uygun kullanılıp kullanılmadığını öğrenme,
4. yurt içinde veya yurt dışında aktarıldığı üçüncü kişileri bilme,
5. eksik veya yanlış işlenmiş olması hâlinde düzeltilmesini isteme,
6. KVKK’nın 7. maddesinde öngörülen şartlar çerçevesinde silinmesini veya yok edilmesini isteme,
7. (e) ve (f) bentleri uyarınca yapılan işlemlerin, verilerin aktarıldığı üçüncü kişilere bildirilmesini isteme,
8. işlenen verilerin münhasıran otomatik sistemler vasıtasıyla analiz edilmesi suretiyle aleyhinize bir sonucun ortaya çıkmasına itiraz etme,
9. kanuna aykırı olarak işlenmesi sebebiyle zarara uğramanız hâlinde zararın giderilmesini talep etme

haklarına sahipsiniz.

## 8. Başvuru Yöntemi

Taleplerinizi, Veri Sorumlusuna Başvuru Usul ve Esasları Hakkında Tebliğ’e uygun olarak; kimliğinizi tespit edici bilgilerle birlikte

- yukarıdaki adrese yazılı olarak,
- kayıtlı elektronik posta (KEP) adresi, güvenli elektronik imza veya mobil imza ile,
- Uygulama’ya kayıtlı e-posta adresinizden **[İLETİŞİM E-POSTASI]** adresine e-posta ile

iletebilirsiniz. Başvurularınız en geç **30 gün** içinde ücretsiz olarak sonuçlandırılır. İşlemin ayrıca bir maliyet gerektirmesi hâlinde, Kişisel Verileri Koruma Kurulu’nca belirlenen tarifedeki ücret alınabilir.

Hesabınızı ve verilerinizi silmek için ayrıca Hesap ve Veri Silme sayfasına bakabilirsiniz.$legal$, 1, (select legal_version from public.app_config where id)),
  ('gizlilik', 'Gizlilik Politikası', $legal$Bu Gizlilik Politikası, Hatay Mobil Esnafım mobil uygulamasının ve yönetim panelinin (“Uygulama”) kişisel verileri nasıl topladığını, kullandığını, sakladığını ve koruduğunu özetler. Kişisel verilerinizin işlenmesine ilişkin yasal bilgilendirmenin tamamı KVKK Aydınlatma Metni’nde yer alır; iki metin birlikte değerlendirilmelidir.

## 1. Kısaca

- Kampanyaları görmek için **hesap açmanız gerekmez**.
- Konumunuzu, rehberinizi, fotoğraf galerinizi izniniz olmadan **okumayız**. Galeriye yalnızca esnaf olarak bir görsel seçtiğinizde, seçtiğiniz görsel için erişilir.
- Verilerinizi **satmayız**, reklam ağlarıyla paylaşmayız; Uygulama’da üçüncü taraf reklam veya izleme (tracking) aracı bulunmaz.
- Esnaf olarak girdiğiniz işletme bilgileri (işletme adı, adres, işletme telefonu, WhatsApp, görseller) ve kampanyalarınız, hizmetin doğası gereği **herkese açık** olarak gösterilir.
- Hesabınızı istediğiniz zaman **Uygulama içinden silebilirsiniz**.

## 2. Topladığımız Bilgiler

| Bilgi | Ne zaman | Neden |
| Ad soyad, e-posta, cep telefonu, parola (şifrelenmiş) | Hesap oluşturduğunuzda | Hesabınızı oluşturmak ve güvenli girişi sağlamak |
| İşletme bilgileri, logo, kapak, kampanya içerikleri | Esnaf olarak kaydolduğunuzda / içerik eklediğinizde | İşletmenizi ve kampanyalarınızı yayınlamak |
| Abonelik ve ödeme kayıtları | Esnaf aboneliğiniz başlatıldığında / uzatıldığında | Abonelik takibi, yasal kayıt yükümlülükleri |
| IP adresi, istek zamanı, hata kayıtları, son giriş zamanı | Uygulamayı kullanırken otomatik olarak | Güvenlik, kötüye kullanımın önlenmesi, hata giderme |
| Görüntülenme ve “Ara / WhatsApp” butonuna basılma sayıları | Bir kampanya veya işletme profili açıldığında, iletişim butonuna basıldığında | Esnafa yalnızca toplam sayıları (kişiyi tanımlamayan istatistik) göstermek. Kimin baktığı veya aradığı kaydedilmez. |
| Şikâyet bildirimi (sebep, açıklama; giriş yaptıysanız hesabınız) | Bir kampanyayı veya işletmeyi şikâyet ettiğinizde | Uygunsuz içeriği incelemek ve kaldırmak. Kimliğiniz esnafla paylaşılmaz. |
| Uygulama hata kayıtları (hata metni, cihaz türü: Android/iOS/web, uygulama sürümü) | Uygulamada beklenmeyen bir hata oluştuğunda | Hataları tespit edip düzeltmek. Kim olduğunuz, IP adresiniz veya cihaz kimliğiniz kaydedilmez; kayıtlar kendi sunucumuzda tutulur, üçüncü bir hizmete gönderilmez. |
| Şifre sıfırlama kodu (geri döndürülemez özeti) | “Şifremi unuttum” dediğinizde | Hesabın size ait olduğunu doğrulamak; kod 15 dakika geçerlidir |

Seçtiğiniz ilçe, kategori ve kart/liste görünüm tercihi yalnızca **kendi cihazınızda** saklanır. Oturum anahtarlarınız cihazınızın güvenli depolama alanında tutulur.

## 3. Paylaşım ve Hizmet Sağlayıcılar

Kişisel verileriniz yalnızca hizmetin sunulması için gerekli olan hizmet sağlayıcılarla (sunucu barındırma, veritabanı, görsel depolama, şifre sıfırlama e-postalarının gönderimi) ve kanunen yetkili kamu kurumlarıyla paylaşılır. Mevcut hizmet sağlayıcılar: Supabase (veritabanı, kimlik doğrulama ve görsel depolama), Google Firebase (bildirim gönderimi), e-posta gönderim hizmeti sağlayıcısı. Ayrıntılar ve yurt dışına aktarım hakkında bilgi için KVKK Aydınlatma Metni’ne bakınız.

Bir kampanyadaki “Ara” veya “WhatsApp” butonuna dokunduğunuzda cihazınızın telefon veya WhatsApp uygulaması açılır; bu iletişim Uygulama dışında, ilgili uygulamanın kendi gizlilik koşullarına tabi olarak gerçekleşir.

## 4. Güvenlik

- Parolalar geri döndürülemez biçimde (bcrypt ile) şifrelenerek saklanır; kimse parolanızı göremez.
- Canlı ortamda Uygulama ile sunucu arasındaki tüm iletişim şifreli (HTTPS) bağlantı üzerinden yapılır.
- Oturumlar süreli anahtarlarla yönetilir; parola değişikliği veya hesabın devre dışı bırakılması tüm oturumları kapatır.
- Yönetim paneline yalnızca yetkili yöneticiler erişebilir.

Hiçbir sistem tamamen risksiz değildir. Bir veri ihlali tespit edilmesi hâlinde KVKK’nın 12. maddesi uyarınca ilgili kişilere ve Kişisel Verileri Koruma Kurulu’na bildirim yapılır.

## 5. Saklama ve Silme

Verileriniz hesabınız açık olduğu sürece saklanır. Hesabınızı sildiğinizde hesap bilgileriniz; esnafsanız işletme bilgileriniz, kampanyalarınız ve görselleriniz silinir. Yasal saklama yükümlülüğü bulunan abonelik ödeme kayıtları mevzuatın öngördüğü süre boyunca saklanır. Ayrıntılar: Hesap ve Veri Silme.

## 6. Çocuklar

Hesap oluşturmak için 18 yaşını doldurmuş olmak gerekir. 18 yaşından küçüklere ait olduğunu öğrendiğimiz hesaplar silinir.

## 7. Haklarınız

KVKK’nın 11. maddesinden doğan haklarınızı (bilgi talep etme, düzeltme, silme, itiraz vb.) **[İLETİŞİM E-POSTASI]** adresine yazarak kullanabilirsiniz. Başvuru yöntemi ve hakların tam listesi KVKK Aydınlatma Metni’nde yer alır.

## 8. Değişiklikler

Bu politika güncellenebilir. Önemli değişikliklerde Uygulama içinde bilgilendirme yapılır; güncel sürüm her zaman bu sayfada yayınlanır.

## 9. İletişim

Abdullah KABLAN (KablanTech) · Çiğdede Mah. Cuma Halbutoğulları Sok. No: 16, Samandağ / Hatay E-posta: [İLETİŞİM E-POSTASI] · Telefon: 0535 857 77 89$legal$, 2, (select legal_version from public.app_config where id)),
  ('kosullar', 'Kullanım Koşulları', $legal$Bu Kullanım Koşulları (“Koşullar”), Hatay Mobil Esnafım mobil uygulamasının ve ilgili hizmetlerin (“Uygulama”) kullanımına ilişkin kuralları belirler. Hesap oluşturarak bu Koşulları kabul etmiş olursunuz. Kişisel verilerinizin işlenmesi hakkında bilgi için KVKK Aydınlatma Metni’ni inceleyiniz.

## 1. Hizmet Sağlayıcı

| Unvan / Ad Soyad | Abdullah KABLAN (KablanTech) |
| Adres | Çiğdede Mah. Cuma Halbutoğulları Sok. No: 16, Samandağ / Hatay |
| İletişim | [İLETİŞİM E-POSTASI] · 0535 857 77 89 |

## 2. Hizmetin Niteliği

1. Uygulama, Hatay ilindeki yerel işletmelerin (“Esnaf”) kampanya ve indirim duyurularını yayınlayabildiği, kullanıcıların bu duyuruları ilçe ve kategoriye göre görüntüleyebildiği bir **ilan ve tanıtım platformudur**.
2. Uygulama üzerinden **satış yapılmaz, ödeme alınmaz, sipariş verilmez**. Kampanyadaki ürün veya hizmetin satışı, doğrudan Esnaf ile kullanıcı arasında, Uygulama dışında gerçekleşir. Abdullah KABLAN (KablanTech) bu satış ilişkisinin tarafı değildir.
3. Kampanya içerikleri Esnaf tarafından oluşturulur. İçeriklerin doğruluğundan, güncelliğinden, stok durumundan ve ilgili mevzuata uygunluğundan **içeriği yayınlayan Esnaf sorumludur**.

## 3. Hesap

1. Kampanyaları görüntülemek için hesap gerekmez. Hesap oluşturmak için 18 yaşını doldurmuş olmanız gerekir.
2. Kayıt sırasında doğru ve güncel bilgi vermekle yükümlüsünüz. Hesabınızın ve parolanızın güvenliğinden siz sorumlusunuz; parolanızı başkalarıyla paylaşmayınız.
3. Hesabınızı istediğiniz zaman Uygulama içinden (Hesabım → Hesabımı sil) silebilirsiniz.

## 4. Kullanıcı Kuralları

Uygulamayı kullanırken;

- yürürlükteki mevzuata, genel ahlaka ve üçüncü kişilerin haklarına aykırı davranmamayı,
- Uygulamanın işleyişini bozacak, güvenliğini tehlikeye atacak, aşırı yük oluşturacak girişimlerde (otomatik veri toplama, tersine mühendislik, yetkisiz erişim denemesi vb.) bulunmamayı,
- başka bir kişinin veya işletmenin kimliğine bürünmemeyi

kabul edersiniz.

## 5. Esnaf (İşletme) Üyeliği

### 5.1 Başvuru ve onay

Esnaf başvuruları yönetici incelemesinden sonra onaylanır. Abdullah KABLAN (KablanTech), gerekçesini bildirerek başvuruyu reddetme, işletme bilgilerinin düzeltilmesini isteme veya bilgilerin doğrulanması için belge talep etme hakkına sahiptir.

### 5.2 Abonelik

- Onaylanan işletmeye yönetici tarafından belirlenen süre kadar **ücretsiz deneme** süresi tanınabilir.
- Deneme süresinden sonra yayına devam etmek için aylık abonelik gerekir. Güncel abonelik ücreti ve ödeme yöntemi destek hattından öğrenilebilir; ödeme Uygulama dışında (elden veya havale/EFT ile) yapılır.
- Abonelik süresi dolduğunda işletmenin kampanyaları müşterilere **gösterilmez**; işletme bilgileri ve kampanyalar silinmez, abonelik yenilendiğinde tekrar yayına alınır.
- Erken yenilemede kalan süre korunur; yeni süre mevcut bitiş tarihinin üzerine eklenir.
- Ödenen abonelik ücretinin iadesine ilişkin talepler, kullanılmamış süre ve mevzuat dikkate alınarak değerlendirilir.

### 5.3 Kampanya ve içerik kuralları

Esnaf, yayınladığı tüm içeriklerin (metin, fiyat, görsel) doğru olduğunu ve mevzuata uygun olduğunu kabul eder. Özellikle:

- **İndirimli fiyat kuralı:** Ticari Reklam ve Haksız Ticari Uygulamalar Yönetmeliği uyarınca, kampanyada “eski fiyat” olarak gösterilen fiyat; mal satışlarında indirimin başlangıç tarihinden önceki **son 10 gün içinde uygulanan en düşük fiyat** olmalıdır. Meyve ve sebze gibi çabuk bozulabilen mallar ile hizmetlerde ise indirimden hemen önceki fiyat esas alınır. Gerçeğe aykırı indirim oranı veya eski fiyat gösterilemez.
- Kampanya süresi, stok sınırı, “2 al 1 öde” gibi koşullar açık ve anlaşılır biçimde belirtilmelidir.
- Yasa dışı, satışı yasak veya izne tabi ürünler (ör. ruhsatsız ürünler), yanıltıcı sağlık beyanları, müstehcen, nefret içeren, ayrımcı veya şiddet içeren içerikler yayınlanamaz.
- Başkasına ait marka, logo veya fotoğraflar, hak sahibinin izni olmadan kullanılamaz. Görsellerde, rızası alınmamış kişilerin tanınabilir görüntüleri yer almamalıdır.
- İşletme adresi, telefon ve WhatsApp bilgileri işletmeye ait ve güncel olmalıdır.

Esnaf, içeriklerinden doğan her türlü idari para cezası, tüketici şikâyeti ve üçüncü kişi talebinden kendisi sorumludur ve bu nedenle Abdullah KABLAN (KablanTech)’ın uğrayabileceği zararları karşılamayı kabul eder.

### 5.4 İçerik lisansı

Esnaf, yüklediği içeriklerin Uygulama içinde ve Uygulama’nın tanıtımı amacıyla gösterilmesi, çoğaltılması ve boyutlandırılması için Abdullah KABLAN (KablanTech)’a, içerik yayında kaldığı süreyle sınırlı, münhasır olmayan ve ücretsiz bir kullanım izni verir. İçeriklerin mülkiyeti Esnaf’ta kalır.

## 6. İçeriklerin Kaldırılması, Askıya Alma ve Fesih

1. Abdullah KABLAN (KablanTech), bu Koşullara veya mevzuata aykırı olduğunu değerlendirdiği içerikleri önceden bildirim yapmaksızın gizleyebilir veya kaldırabilir; ihlalin niteliğine göre işletmeyi askıya alabilir ya da hesabı kapatabilir.
2. Hukuka aykırı veya yanıltıcı olduğunu düşündüğünüz bir kampanyayı ya da işletmeyi, ilgili sayfadaki **“Şikâyet et”** (bayrak) butonuyla veya **[İLETİŞİM E-POSTASI]** adresine e-posta göndererek bildirebilirsiniz. Bildirimler makul süre içinde incelenir; bildirimde bulunanın kimliği esnafla paylaşılmaz. Şikâyet butonunun kötüye kullanılması (ör. rakip işletmeyi asılsız bildirimlerle hedef alma) hesabın kısıtlanmasına neden olabilir.
3. Kullanıcı ve Esnaf, hesabını dilediği zaman silerek bu ilişkiyi sona erdirebilir.

## 7. Sorumluluğun Sınırlandırılması

1. Uygulama “olduğu gibi” sunulur. Kesintisiz veya hatasız çalışacağı garanti edilmez; bakım ve güncellemeler nedeniyle geçici kesintiler olabilir.
2. Abdullah KABLAN (KablanTech); Esnaf tarafından yayınlanan kampanyaların doğruluğundan, kampanyaya konu mal veya hizmetin ayıplı olmasından ve Esnaf ile kullanıcı arasındaki satış ilişkisinden doğan uyuşmazlıklardan, kendi kusuru bulunmadığı ölçüde sorumlu değildir. Bu hüküm, tüketicinin 6502 sayılı Tüketicinin Korunması Hakkında Kanun’dan doğan haklarını sınırlamaz.

## 8. Fikri Mülkiyet

Uygulamanın tasarımı, yazılımı, logosu ve “Hatay Mobil Esnafım” adı Abdullah KABLAN (KablanTech)’a aittir ve izinsiz kullanılamaz. Uygulama KablanTech tarafından geliştirilmiştir.

## 9. Değişiklikler

Bu Koşullar güncellenebilir. Önemli değişikliklerde Uygulama içinde yeni metni onaylamanız istenir; onaylamamanız hâlinde hesabınızı silebilirsiniz.

## 10. Uygulanacak Hukuk ve Uyuşmazlıklar

Bu Koşullar Türkiye Cumhuriyeti hukukuna tabidir. Uyuşmazlıklarda, tüketici sıfatına sahip kullanıcılar için 6502 sayılı Kanun uyarınca yetkili Tüketici Hakem Heyetleri ve Tüketici Mahkemeleri; diğer uyuşmazlıklarda Hatay (Antakya) Mahkemeleri ve İcra Daireleri yetkilidir.$legal$, 3, (select legal_version from public.app_config where id)),
  ('hesap-silme', 'Hesap ve Veri Silme', $legal$Hatay Mobil Esnafım hesabınızı ve hesabınızla ilişkili verilerinizi istediğiniz zaman silebilirsiniz. Aşağıdaki iki yoldan birini kullanabilirsiniz.

## Yol 1 · Uygulama içinden (hemen)

1. Hatay Mobil Esnafım uygulamasını açın ve hesabınıza giriş yapın.
2. **Hesabım** sekmesine gidin. Esnafsanız panelin sağ üstündeki **⋮** menüsünü de kullanabilirsiniz.
3. **Hesabımı sil**’e dokunun ve onaylamak için parolanızı girin.

Hesabınız **anında** silinir.

## Yol 2 · Uygulamaya erişemiyorsanız (talep ile)

Uygulamaya kayıtlı e-posta adresinizden aşağıdaki adrese “Hesap silme talebi” konulu bir e-posta gönderin. Kimliğinizi doğrulamak için hesabınıza kayıtlı ad soyad ve telefon numaranızı da belirtin.

> **E-posta:** [İLETİŞİM E-POSTASI] **Telefon / WhatsApp:** 0535 857 77 89

Talebiniz kimlik doğrulamasının ardından en geç **30 gün** içinde yerine getirilir ve size bilgi verilir.

## Neler silinir?

| Veri | Durum |
| Ad soyad, e-posta, telefon, parola | Silinir |
| Esnafsanız: işletme bilgileri, adres, işletme telefonu, logo ve kapak fotoğrafı | Silinir |
| Esnafsanız: tüm kampanyalar ve kampanya görselleri | Silinir |
| Abonelik ödeme kayıtları (tutar, tarih) | Vergi ve ticaret mevzuatı gereği yasal saklama süresi boyunca saklanır (genel olarak 10 yıl), ardından silinir |
| Güvenlik ve sunucu kayıtları (IP, istek zamanı) | Mevzuatın öngördüğü süre sonunda silinir |

Silme işlemi geri alınamaz. Aynı e-posta adresiyle daha sonra yeniden kayıt olabilirsiniz; ancak silinen veriler geri getirilemez.

Kişisel verilerinize ilişkin diğer haklarınız için KVKK Aydınlatma Metni’ne bakınız.$legal$, 4, (select legal_version from public.app_config where id))
on conflict (key) do nothing;

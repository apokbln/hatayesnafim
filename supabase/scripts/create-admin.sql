-- =====================================================================================
-- Admin kullanıcı oluşturma / mevcut kullanıcıyı admin yapma
-- Supabase Dashboard → SQL Editor'de çalıştırın. Önce aşağıdaki 3 değeri doldurun.
--   * E-posta yoksa: onaylı bir Auth kullanıcısı + e-posta kimliği oluşturulur (profil tetikleyiciyle "admin" rolünde açılır)
--   * E-posta varsa: şifresi güncellenir, hesap açılır ve rolü "admin" yapılır
-- Not: Bu dosyayı şifre yazılı hâlde git'e eklemeyin.
-- =====================================================================================
do $$
declare
  v_email    text := lower(trim('admin@hatayesnafim.com'));   -- ← e-posta
  v_password text := 'BURAYA-GUCLU-BIR-SIFRE-YAZIN';         -- ← şifre (en az 8 karakter) — çalıştırdıktan sonra geri silin
  v_name     text := 'Sistem Yöneticisi';                     -- ← ad soyad
  v_id       uuid;
begin
  -- Yalnızca uzunluk kontrolü (şifreyi bul-değiştir ile girerken bu satır bozulmasın diye yer tutucu karşılaştırması yok)
  if length(v_password) < 8 then
    raise exception 'Şifre en az 8 karakter olmalı';
  end if;

  select id into v_id from auth.users where lower(email) = v_email;

  if v_id is null then
    v_id := gen_random_uuid();

    insert into auth.users (
      instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
      raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
      confirmation_token, recovery_token, email_change, email_change_token_new, email_change_token_current,
      phone_change, phone_change_token, reauthentication_token
    ) values (
      '00000000-0000-0000-0000-000000000000', v_id, 'authenticated', 'authenticated', v_email,
      extensions.crypt(v_password, extensions.gen_salt('bf')), now(),
      jsonb_build_object('provider', 'email', 'providers', jsonb_build_array('email'), 'role', 'admin'),
      jsonb_build_object('name', v_name),
      now(), now(),
      '', '', '', '', '', '', '', ''
    );

    insert into auth.identities (id, user_id, provider_id, provider, identity_data, last_sign_in_at, created_at, updated_at)
    values (
      gen_random_uuid(), v_id, v_id::text, 'email',
      jsonb_build_object('sub', v_id::text, 'email', v_email, 'email_verified', true, 'phone_verified', false),
      now(), now(), now()
    );

    raise notice 'Admin oluşturuldu: % (%)', v_email, v_id;
  else
    update auth.users set
      encrypted_password = extensions.crypt(v_password, extensions.gen_salt('bf')),
      email_confirmed_at = coalesce(email_confirmed_at, now()),
      banned_until = null,
      raw_app_meta_data = coalesce(raw_app_meta_data, '{}'::jsonb) || '{"role":"admin"}'::jsonb,
      updated_at = now()
    where id = v_id;

    raise notice 'Mevcut kullanıcı admin yapıldı: % (%)', v_email, v_id;
  end if;

  -- Profil (tetikleyici oluşturmuş olmalı; yoksa ekle) → süper admin, aktif, geçici şifre bayrağı yok
  insert into public.profiles (id, name, email, role, admin_role)
  values (v_id, v_name, v_email, 'admin', 'super')
  on conflict (id) do update set
    role = 'admin', admin_role = 'super', is_active = true, must_change_password = false, name = excluded.name;
end $$;

-- Kontrol
select p.id, p.email, p.name, p.role, p.admin_role, p.is_active, u.email_confirmed_at
from public.profiles p join auth.users u on u.id = p.id
where p.role = 'admin';

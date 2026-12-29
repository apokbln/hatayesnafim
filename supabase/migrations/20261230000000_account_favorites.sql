-- ============================================================================
-- Hatay Esnafım: kaydedilen kampanyalar ve takip edilen işletmeler üyelik hesabında saklanır
--   * Yeni telefonda / yeniden kurulumda giriş yapınca geri gelir.
--   * Misafir kullanımı değişmez (takip cihaz bazında, kaydetme telefonda).
--   * Mevcut tablo ve işlevlere dokunmaz; yalnızca ekleme yapar. Hesap silinince kayıtlar da silinir.
-- ============================================================================
begin;

create table public.user_saved_campaigns (
  user_id uuid not null references auth.users (id) on delete cascade,
  campaign_id uuid not null references public.campaigns (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, campaign_id)
);
create index user_saved_campaigns_campaign_idx on public.user_saved_campaigns (campaign_id);

create table public.user_followed_shops (
  user_id uuid not null references auth.users (id) on delete cascade,
  shop_id uuid not null references public.shops (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, shop_id)
);
create index user_followed_shops_shop_idx on public.user_followed_shops (shop_id);

-- Tablolara doğrudan erişim yok; yalnızca aşağıdaki işlevler üzerinden
alter table public.user_saved_campaigns enable row level security;
alter table public.user_followed_shops enable row level security;
revoke all on public.user_saved_campaigns, public.user_followed_shops from anon, authenticated;

-- Telefondaki listeyi hesapla eşitler.
--   p_merge = true  → bu telefonda ilk giriş: telefondakiler hesaba eklenir (birleşim)
--   p_merge = false → hesaptaki liste esas alınır (başka telefonda kaldırılan geri gelmez)
create function public.sync_favorites(p_saved uuid[], p_merge boolean, p_client text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_user uuid := auth.uid();
  v_key text := private.device_key(p_client);
begin
  if v_user is null then perform private.err(401, 'UNAUTHORIZED', 'Giriş yapmalısınız'); end if;
  perform private.rate_limit('fs:' || v_user, 60, interval '15 minutes', 'Çok fazla istek gönderildi');

  if coalesce(p_merge, false) then
    insert into public.user_saved_campaigns (user_id, campaign_id, created_at)
    select v_user, c.id, now() - x.ord * interval '1 millisecond'
    from unnest(coalesce(p_saved, '{}')) with ordinality x (id, ord)
    join public.campaigns c on c.id = x.id
    where x.ord <= 100
    on conflict do nothing;

    insert into public.user_followed_shops (user_id, shop_id, created_at)
    select v_user, f.shop_id, f.created_at from public.shop_follows f where f.client_key = v_key
    on conflict do nothing;
  else
    delete from public.shop_follows f
    where f.client_key = v_key
      and not exists (select 1 from public.user_followed_shops u where u.user_id = v_user and u.shop_id = f.shop_id);
  end if;

  -- Hesaptaki takipler bu telefona da işlenir: yeni kampanya bildirimleri cihaz üzerinden gider
  insert into public.shop_follows (client_key, shop_id, created_at)
  select v_key, u.shop_id, u.created_at from public.user_followed_shops u
  where u.user_id = v_user
  order by u.created_at desc limit 200
  on conflict do nothing;
  if exists (select 1 from public.shop_follows where client_key = v_key)
     and not exists (select 1 from public.deal_alerts where client_key = v_key and kind = 'follows') then
    insert into public.deal_alerts (client_key, kind) values (v_key, 'follows');
  end if;

  return jsonb_build_object('saved', coalesce((
    select jsonb_agg(t.campaign_id order by t.created_at desc)
    from (
      select u.campaign_id, u.created_at
      from public.user_saved_campaigns u
      join public.campaigns c on c.id = u.campaign_id
      join public.shops s on s.id = c.shop_id
      where u.user_id = v_user and private.campaign_is_public(c, s)
      order by u.created_at desc limit 100
    ) t
  ), '[]'::jsonb));
end $$;

-- Giriş yapmış kullanıcının tek bir kaydetme / takip değişikliği
create function public.set_favorite(p_kind text, p_id uuid, p_on boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_user uuid := auth.uid();
begin
  if v_user is null then perform private.err(401, 'UNAUTHORIZED', 'Giriş yapmalısınız'); end if;
  perform private.rate_limit('fv:' || v_user, 120, interval '15 minutes', 'Çok fazla istek gönderildi');
  if p_kind = 'campaign' then
    if coalesce(p_on, false) then
      insert into public.user_saved_campaigns (user_id, campaign_id)
      select v_user, c.id from public.campaigns c where c.id = p_id
      on conflict do nothing;
    else
      delete from public.user_saved_campaigns where user_id = v_user and campaign_id = p_id;
    end if;
  elsif p_kind = 'shop' then
    if coalesce(p_on, false) then
      insert into public.user_followed_shops (user_id, shop_id)
      select v_user, s.id from public.shops s where s.id = p_id
      on conflict do nothing;
    else
      delete from public.user_followed_shops where user_id = v_user and shop_id = p_id;
    end if;
  else
    perform private.err(400, 'VALIDATION_ERROR', 'Geçersiz tür');
  end if;
  return jsonb_build_object('ok', true);
end $$;

revoke execute on function public.sync_favorites(uuid[], boolean, text), public.set_favorite(text, uuid, boolean)
  from public, anon, authenticated;
grant execute on function public.sync_favorites(uuid[], boolean, text), public.set_favorite(text, uuid, boolean)
  to authenticated, service_role;

commit;

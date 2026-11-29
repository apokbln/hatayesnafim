-- =====================================================================================
-- Hatay Mobil Esnafım — Müşteri hesabından esnaf başvurusu
--
-- Daha önce müşteri olarak kayıt olan biri işletme açmak isterse yeni e-postayla ikinci hesap açması
-- gerekiyordu (giriş yapmışken "İşletmeni ekle" sayfası açılmıyordu). Artık aynı hesapla başvurabilir:
-- rol "merchant" olur, işletme "onay bekliyor" olarak oluşturulur ve panelde onay kuyruğuna düşer.
-- =====================================================================================

create or replace function public.customer_become_merchant(p_shop jsonb, p_phone text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_me public.profiles := private.me();
  v_phone text;
  o jsonb;
  s public.shops;
begin
  if v_me.role <> 'customer' then
    perform private.err(409, 'ALREADY_MERCHANT', 'Bu hesap zaten bir işletme hesabı');
  end if;
  if exists (select 1 from public.shops where owner_id = v_me.id) then
    perform private.err(409, 'SHOP_EXISTS', 'Bu hesaba bağlı bir işletme zaten var');
  end if;

  -- Esnafa ulaşılabilmesi için cep telefonu zorunlu (yeni esnaf kaydıyla aynı kural)
  v_phone := private.v_phone(coalesce(nullif(btrim(p_phone), ''), v_me.phone), 'phone', true, true);
  o := private.shop_input(p_shop, false);

  update public.profiles set role = 'merchant', phone = v_phone where id = v_me.id;
  -- Auth tarafındaki rol de güncellenir (profil ile tutarlı kalsın)
  update auth.users set raw_app_meta_data = coalesce(raw_app_meta_data, '{}'::jsonb) || '{"role":"merchant"}'::jsonb
  where id = v_me.id;

  insert into public.shops (owner_id, name, category, district, neighborhood, address, phone, whatsapp, description)
  values (v_me.id, o ->> 'name', o ->> 'category', o ->> 'district', o ->> 'neighborhood', o ->> 'address',
          o ->> 'phone', o ->> 'whatsapp', o ->> 'description')
  returning * into s;

  -- Müşteri cihaz kaydı esnaf bildirimlerine geçsin (uygulama yeniden kaydedene kadar)
  update public.device_tokens set audience = 'merchant', district = s.district, category = s.category
  where user_id = v_me.id;

  return jsonb_build_object('shop', private.j_managed_shop(s));
end $$;

revoke execute on function public.customer_become_merchant(jsonb, text) from public, anon;
grant execute on function public.customer_become_merchant(jsonb, text) to authenticated;

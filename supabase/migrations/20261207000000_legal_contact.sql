-- ============================================================================
-- Hatay Esnafım — Yasal metin ve iletişim düzeltmeleri (Play Store yayını öncesi)
--  1. İletişim e-postası: info.hatayesnafim@gmail.com (yasal metinler + destek e-postası)
--  2. Yasal metinler uygulamanın güncel davranışıyla uyumlu hale getirilir:
--     isteğe bağlı konum, bildirim jetonu, takip/alarm, kullanım istatistikleri, hizmet sağlayıcılar
--     (web sitesindeki supabase/legal/*.html ile aynı içerik)
--  3. Yasal metin adresi (app_config.legal_base_url) boşsa doldurulur
--  4. Hesap silme: takip edilen işletmeler ve fırsat alarmları da silinir
-- ============================================================================

-- 1) İletişim e-postası
update public.legal_docs
   set body = replace(body, '[İLETİŞİM E-POSTASI]', 'info.hatayesnafim@gmail.com'), updated_at = now()
 where strpos(body, '[İLETİŞİM E-POSTASI]') > 0;

update public.app_config set support_email = 'info.hatayesnafim@gmail.com'
 where support_email is null or support_email = 'destek@hatayesnafim.com';

-- 2) Metin düzeltmeleri (eşleşmezse — ör. panelden elle değiştirildiyse — dokunulmaz)
update public.legal_docs set body = replace(body, $md$| Hukuki işlem | Kullanım Koşulları’nın kabul tarihi ve sürümü, şikâyet ve yazışmalar | Uyuşmazlıklarda ispat, yasal taleplerin yerine getirilmesi | (e) Bir hakkın tesisi, kullanılması veya korunması; (ç) Hukuki yükümlülük |$md$, $md$| Konum (isteğe bağlı) | Yalnızca izin verirseniz cihazınızın yaklaşık veya hassas konumu; esnaf için haritada seçilen işletme konumu | Size yakın kampanya ve işletmelerin gösterilmesi; işletmenin haritada **herkese açık** gösterilmesi. Cihaz konumunuz yalnızca istek anında kullanılır, **sunucuda saklanmaz**; arka planda konum alınmaz. | (c) Sözleşmenin ifası |
| Bildirim ve tercihler | Bildirim jetonu (Firebase), cihaz türü (Android/iOS), seçili ilçe ve kategori, takip ettiğiniz işletmeler, fırsat alarmı tercihleri; giriş yapmadıysanız cihazınızda rastgele üretilen anahtarın geri döndürülemez özeti | Kampanya, fırsat alarmı ve hesap bildirimlerinin gönderilmesi; takip ve alarm özelliklerinin çalışması | (c) Sözleşmenin ifası |
| Kullanım istatistikleri | Kampanya ve işletme görüntülenme sayıları, “Ara / WhatsApp” gibi iletişim butonlarına basılma sayıları; aynı kişinin tekrar sayılmaması için hesap kimliğinin veya cihaz anahtarının kısa süreli özeti | Esnafa yalnızca toplam (kişiyi tanımlamayan) istatistik sunulması, hizmetin geliştirilmesi | (f) Meşru menfaat |
| Hukuki işlem | Kullanım Koşulları’nın kabul tarihi ve sürümü, şikâyet ve yazışmalar | Uyuşmazlıklarda ispat, yasal taleplerin yerine getirilmesi | (e) Bir hakkın tesisi, kullanılması veya korunması; (ç) Hukuki yükümlülük |$md$), updated_at = now() where key = 'kvkk' and strpos(body, $md$| Hukuki işlem | Kullanım Koşulları’nın kabul tarihi ve sürümü, şikâyet ve yazışmalar | Uyuşmazlıklarda ispat, yasal taleplerin yerine getirilmesi | (e) Bir hakkın tesisi, kullanılması veya korunması; (ç) Hukuki yükümlülük |$md$) > 0;

update public.legal_docs set body = replace(body, $md$Konum bilginiz cihazınızdan **alınmaz**. Seçtiğiniz ilçe ve görünüm tercihleri yalnızca kendi cihazınızda saklanır.$md$, $md$Konum izni **isteğe bağlıdır**: yalnızca “Yakınımdakiler”, harita “Konumum” gibi bir özelliği kullandığınızda ve izin verdiğinizde cihazınızın konumu alınır; anlık olarak kullanılır, sunucuda saklanmaz ve arka planda konum alınmaz. İzin vermezseniz Uygulama’yı ilçe seçerek kullanmaya devam edebilirsiniz. Seçtiğiniz ilçe, kaydettiğiniz kampanyalar ve görünüm tercihleri yalnızca kendi cihazınızda saklanır.$md$), updated_at = now() where key = 'kvkk' and strpos(body, $md$Konum bilginiz cihazınızdan **alınmaz**. Seçtiğiniz ilçe ve görünüm tercihleri yalnızca kendi cihazınızda saklanır.$md$) > 0;

update public.legal_docs set body = replace(body, $md$Yalnızca esnafın işletme bilgileri ve kampanyaları (işletme adı, adres, işletme telefonu, WhatsApp, görseller)$md$, $md$Yalnızca esnafın işletme bilgileri ve kampanyaları (işletme adı, adres, haritadaki işletme konumu, işletme telefonu, WhatsApp, görseller)$md$), updated_at = now() where key = 'kvkk' and strpos(body, $md$Yalnızca esnafın işletme bilgileri ve kampanyaları (işletme adı, adres, işletme telefonu, WhatsApp, görseller)$md$) > 0;

update public.legal_docs set body = replace(body, $md$Sunucu barındırma, veritabanı, görsel depolama ve e-posta gönderim (şifre sıfırlama kodu) hizmetleri$md$, $md$Sunucu barındırma, veritabanı, görsel depolama, bildirim, e-posta (ör. şifre sıfırlama kodu) ve SMS gönderim hizmetleri$md$), updated_at = now() where key = 'kvkk' and strpos(body, $md$Sunucu barındırma, veritabanı, görsel depolama ve e-posta gönderim (şifre sıfırlama kodu) hizmetleri$md$) > 0;

update public.legal_docs set body = replace(body, $md$- İşlem güvenliği kayıtları: İlgili mevzuatın öngördüğü süre ve meşru amaç için gerekli olan süre boyunca; sonrasında silinir, yok edilir veya anonim hâle getirilir.$md$, $md$- İşlem güvenliği kayıtları: İlgili mevzuatın öngördüğü süre ve meşru amaç için gerekli olan süre boyunca; sonrasında silinir, yok edilir veya anonim hâle getirilir.
- Konum: Saklanmaz; yalnızca istek anında kullanılır.
- Takip ettiğiniz işletmeler ve fırsat alarmları: Siz kaldırana veya hesabınızı silene kadar.
- Bildirim jetonu: Uygulamayı kaldırdığınızda veya jeton geçersiz hâle geldiğinde silinir; hesabınızı sildiğinizde hesabınızla bağı koparılır.
- Tekrar sayımı önleyen özet anahtarlar: En fazla 1 gün.$md$), updated_at = now() where key = 'kvkk' and strpos(body, $md$- İşlem güvenliği kayıtları: İlgili mevzuatın öngördüğü süre ve meşru amaç için gerekli olan süre boyunca; sonrasında silinir, yok edilir veya anonim hâle getirilir.$md$) > 0;

update public.legal_docs set body = replace(body, $md$| Şifre sıfırlama kodu (geri döndürülemez özeti) | “Şifremi unuttum” dediğinizde | Hesabın size ait olduğunu doğrulamak; kod 15 dakika geçerlidir |$md$, $md$| Şifre sıfırlama kodu (geri döndürülemez özeti) | “Şifremi unuttum” dediğinizde | Hesabın size ait olduğunu doğrulamak; kod 15 dakika geçerlidir |
| Konum (yalnızca izin verirseniz) | “Yakınımdakiler” veya harita “Konumum” özelliğini kullandığınızda; esnaf olarak işletme konumunu seçtiğinizde | Size yakın kampanyaları göstermek. Cihaz konumunuz anlık kullanılır, **sunucuda saklanmaz**; arka planda konum alınmaz. Esnafın seçtiği işletme konumu haritada herkese açık gösterilir. |
| Bildirim jetonu, cihaz türü, seçili ilçe ve kategori | Bildirimlere izin verdiğinizde | Kampanya, fırsat alarmı ve hesap bildirimlerini göndermek. Bildirimleri cihaz ayarlarından istediğiniz zaman kapatabilirsiniz. |
| Takip ettiğiniz işletmeler ve fırsat alarmlarınız | Bir işletmeyi takip ettiğinizde veya alarm kurduğunuzda | Takip ettiğiniz işletmelerin yeni kampanyalarından ve fırsatlardan haberdar etmek. Giriş yapmadıysanız cihazınızda rastgele üretilen bir anahtarın özetiyle ilişkilendirilir. |$md$), updated_at = now() where key = 'gizlilik' and strpos(body, $md$| Şifre sıfırlama kodu (geri döndürülemez özeti) | “Şifremi unuttum” dediğinizde | Hesabın size ait olduğunu doğrulamak; kod 15 dakika geçerlidir |$md$) > 0;

update public.legal_docs set body = replace(body, $md$Kimin baktığı veya aradığı kaydedilmez.$md$, $md$Kimin baktığı veya aradığı kalıcı olarak kaydedilmez; aynı kişinin tekrar sayılmaması için en fazla 1 gün tutulan özet anahtar kullanılır.$md$), updated_at = now() where key = 'gizlilik' and strpos(body, $md$Kimin baktığı veya aradığı kaydedilmez.$md$) > 0;

update public.legal_docs set body = replace(body, $md$| Güvenlik ve sunucu kayıtları (IP, istek zamanı) | Mevzuatın öngördüğü süre sonunda silinir |$md$, $md$| Takip ettiğiniz işletmeler ve fırsat alarmlarınız | Silinir |
| Bildirim jetonu | Hesabınızla bağı koparılır; cihaz misafir olarak genel bildirim almaya devam edebilir (cihaz ayarlarından kapatılabilir) |
| Gönderdiğiniz şikâyetler | Moderasyon geçmişi için kalır; sizinle bağı (hesap bilgisi ve özet anahtar) koparılır |
| Güvenlik ve sunucu kayıtları (IP, istek zamanı) | Mevzuatın öngördüğü süre sonunda silinir |$md$), updated_at = now() where key = 'hesap-silme' and strpos(body, $md$| Güvenlik ve sunucu kayıtları (IP, istek zamanı) | Mevzuatın öngördüğü süre sonunda silinir |$md$) > 0;

update public.legal_docs set body = replace(body, $md$Supabase (veritabanı, kimlik doğrulama ve görsel depolama), Google Firebase (bildirim gönderimi), e-posta gönderim hizmeti sağlayıcısı$md$, $md$Supabase (veritabanı ve kimlik doğrulama), Cloudflare (görsel depolama ve dağıtımı), Google Firebase (bildirim gönderimi), Resend (e-posta gönderimi), Netgsm (SMS gönderimi), Vercel (web sitesi barındırma)$md$), updated_at = now() where key in ('kvkk', 'gizlilik');

-- 3) Yasal metin adresi
update public.app_config set legal_base_url = 'https://www.hatayesnafim.com'
 where legal_base_url is null or btrim(legal_base_url) = '';

-- 4) Hesap silme: takip/alarm kayıtları silinir, cihaz jetonunun hesapla tüm bağı koparılır
create or replace function public.svc_prepare_account_deletion(p_user uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  u public.profiles;
  v_shop uuid;
  v_key text := 'u:' || p_user;
begin
  select * into u from public.profiles where id = p_user;
  if not found then perform private.err(404, 'USER_NOT_FOUND', 'Hesap bulunamadı'); end if;
  if u.role = 'admin' then perform private.err(403, 'ADMIN_DELETE_FORBIDDEN', 'Yönetici hesapları uygulamadan silinemez'); end if;
  select id into v_shop from public.shops where owner_id = p_user;
  -- Kullanıcının gönderdiği şikayetler moderasyon geçmişi için kalır ama kişiyle bağı koparılır
  update public.reports set reporter_id = null, reporter_key = null where reporter_id = p_user or reporter_key = v_key;
  -- Takip edilen işletmeler ve fırsat alarmları silinir
  delete from public.shop_follows where client_key = v_key;
  delete from public.deal_alerts where client_key = v_key;
  -- Cihaz uygulamayı kullanmaya devam edebilir: misafir müşteri cihazına çevrilir
  update public.device_tokens set user_id = null, client_key = null, audience = 'customer', district = null
   where user_id = p_user or client_key = v_key;
  -- Ödeme kayıtları muhasebe için kalır (işletme adı kopyası ile)
  update public.payments p set shop_name = s.name from public.shops s where s.id = p.shop_id and s.id = v_shop;
  return jsonb_build_object('shopId', v_shop, 'role', u.role);
end $$;

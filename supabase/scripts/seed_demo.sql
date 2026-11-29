-- =====================================================================================
-- Hatay Esnafım — DEMO verisi (Hatay'ın 15 ilçesinin tamamı)
--
-- Tekrar çalıştırılabilir (idempotent): her çalıştırmada önceki demo verisi silinir ve tarihler "şimdi"ye göre yeniden üretilir
-- (anlık fırsatlar birkaç saat içinde biter; tazelemek için betiği yeniden çalıştırın).
--
-- İçerik
--   * 15 ilçede 67 işletme (59'u yayında; onay bekleyen, reddedilen, askıya alınan,
--     aboneliği bitmiş ve bitmek üzere olan örnekler admin ekranları için)
--   * ~220 kampanya: aktif, yaklaşan, bitmiş, anlık fırsat (stoklu), sponsorlu/öne çıkan,
--     onay bekleyen, reddedilen, gizlenen ve taslak
--   * 41 müşteri + 67 esnaf hesabı (demo hesaplar dahil), son 60 günün günlük istatistikleri (Performans / aylık rapor),
--     ilçe gösterimleri, takipler, fırsat alarmları, şikayetler, ödemeler, banner, duyuru,
--     bildirim geçmişi ve KVKK başvuruları
--   * Görsel alanları boş bırakılır (uygulama yer tutucu gösterir)
--
-- Demo girişleri (tüm demo hesaplarının şifresi aynı: Demo.12345)
--   Esnaf  : demo.esnaf@hatayesnafim.test    → Kurtuluş Künefe & Tatlı (Antakya)
--   Müşteri: demo.musteri@hatayesnafim.test
--   Diğer esnaflar: esnaf.<ilçe>-<sıra>@hatayesnafim.test (ör. esnaf.iskenderun-1@hatayesnafim.test)
--
-- Çalıştırma
--   psql "$DATABASE_URL" -f supabase/scripts/seed_demo.sql
--   veya Supabase Dashboard → SQL Editor'e dosyanın tamamını yapıştırıp çalıştırın.
--   (Tüm migration'lar uygulanmış olmalı; pgcrypto "extensions" şemasında olmalı — Supabase'de varsayılan.)
--
-- Kaldırma (tüm demo verisi) — aşağıdaki bloğu SQL Editor'de çalıştırın:
--
--   create or replace function pg_temp.did(k text) returns uuid language sql immutable as $$ select md5('hatayesnafim-demo:' || k)::uuid $$;
--   create or replace function pg_temp.dev(i int) returns text language sql immutable as $$
--     select 'd:' || left(encode(extensions.digest('hatayesnafim-demo-device-' || lpad(i::text, 2, '0'), 'sha256'), 'hex'), 32) $$;
--   delete from public.reports            where id in (select pg_temp.did('report:' || i) from generate_series(1, 500) i);
--   delete from public.payments           where id in (select pg_temp.did('payment:' || i) from generate_series(1, 2000) i);
--   delete from public.banners            where id in (select pg_temp.did('banner:' || i) from generate_series(1, 50) i);
--   delete from public.announcements      where id in (select pg_temp.did('announcement:' || i) from generate_series(1, 50) i);
--   delete from public.push_notifications where id in (select pg_temp.did('push:' || i) from generate_series(1, 50) i);
--   delete from public.privacy_requests   where id in (select pg_temp.did('privacy:' || i) from generate_series(1, 50) i);
--   delete from public.deal_alerts        where client_key in (select pg_temp.dev(i) from generate_series(1, 99) i);
--   delete from public.shop_follows       where client_key in (select pg_temp.dev(i) from generate_series(1, 99) i);
--   delete from auth.users where email like '%@hatayesnafim.test';   -- profiller, işletmeler, kampanyalar, istatistikler cascade
--
-- UYARI: Canlı (production) projede çalıştırmayın — demo işletmeler, banner'lar ve duyurular gerçek
-- kullanıcılara da görünür ve tüm demo hesaplarının şifresi bu dosyada yazılıdır.
-- Fırsat alarmı bildirimi tetiklenmez (kampanyalar "bildirildi" olarak işaretlenir), planlanmış
-- bildirim ve cihaz token'ı eklenmez.
-- =====================================================================================


begin;

-- Deterministik kimlikler: aynı anahtar her çalıştırmada aynı UUID'yi üretir
create or replace function pg_temp.did(k text) returns uuid language sql immutable as $$ select md5('hatayesnafim-demo:' || k)::uuid $$;
-- Tekrarlanabilir rastgele sayı [0, 1)
create or replace function pg_temp.rnd(k text) returns double precision language sql immutable as $$
  select ('x' || substr(md5('hatayesnafim-demo-rnd:' || k), 1, 8))::bit(32)::bigint::double precision / 4294967296.0 $$;
-- Sentetik müşteri cihazı anahtarı (uygulamanın private.device_key() biçimiyle aynı: 'd:' + sha256 ilk 32 hane)
create or replace function pg_temp.dev(i int) returns text language sql immutable as $$
  select 'd:' || left(encode(extensions.digest('hatayesnafim-demo-device-' || lpad(i::text, 2, '0'), 'sha256'), 'hex'), 32) $$;

-- -------------------------------------------------------------------------------------
-- 0. Temizlik (önceki demo verisi)
-- -------------------------------------------------------------------------------------
delete from public.reports            where id in (select pg_temp.did('report:' || i) from generate_series(1, 500) i);
delete from public.payments           where id in (select pg_temp.did('payment:' || i) from generate_series(1, 2000) i);
delete from public.banners            where id in (select pg_temp.did('banner:' || i) from generate_series(1, 50) i);
delete from public.announcements      where id in (select pg_temp.did('announcement:' || i) from generate_series(1, 50) i);
delete from public.push_notifications where id in (select pg_temp.did('push:' || i) from generate_series(1, 50) i);
delete from public.privacy_requests   where id in (select pg_temp.did('privacy:' || i) from generate_series(1, 50) i);
delete from public.deal_alerts        where client_key in (select pg_temp.dev(i) from generate_series(1, 99) i);
delete from public.shop_follows       where client_key in (select pg_temp.dev(i) from generate_series(1, 99) i);
-- Kullanıcıları silmek profilleri → işletmeleri → kampanya, istatistik, gösterim, takip kayıtlarını da siler (cascade)
delete from auth.users where email like '%@hatayesnafim.test';

-- -------------------------------------------------------------------------------------
-- 1. Kullanıcılar (auth.users + auth.identities → profil tetikleyiciyle açılır)
-- -------------------------------------------------------------------------------------
create temp table demo_users (key text primary key, email text, name text, phone text, role text, created_days int, login_days int) on commit drop;
insert into demo_users values
  ('demo-musteri', 'demo.musteri@hatayesnafim.test', 'Demo Müşteri', '05320000002', 'customer', 120, 0),
  ('demo-esnaf', 'demo.esnaf@hatayesnafim.test', 'Demo Esnaf (Kurtuluş Künefe)', '05320000001', 'merchant', 220, 0),
  ('cust-01', 'ahmet.sahin@hatayesnafim.test', 'Ahmet Şahin', '05306420642', 'customer', 52, 20),
  ('cust-02', 'mehmet.kilic@hatayesnafim.test', 'Mehmet Kılıç', '05301720368', 'customer', 134, 2),
  ('cust-03', 'mustafa.polat@hatayesnafim.test', 'Mustafa Polat', '05526909990', 'customer', 64, 19),
  ('cust-04', 'ali.sari@hatayesnafim.test', 'Ali Sarı', '05430376009', 'customer', 114, 26),
  ('cust-05', 'huseyin.kaya@hatayesnafim.test', 'Hüseyin Kaya', '05440784909', 'customer', 58, 25),
  ('cust-06', 'hasan.arslan@hatayesnafim.test', 'Hasan Arslan', '05539057639', 'customer', 156, 1),
  ('cust-07', 'ibrahim.kurt@hatayesnafim.test', 'İbrahim Kurt', '05308265916', 'customer', 190, 8),
  ('cust-08', 'yusuf.nasrallah@hatayesnafim.test', 'Yusuf Nasrallah', '05364004592', 'customer', 58, 0),
  ('cust-09', 'omer.ekinci@hatayesnafim.test', 'Ömer Ekinci', '05447572637', 'customer', 60, 6),
  ('cust-10', 'murat.aydin@hatayesnafim.test', 'Murat Aydın', '05361643025', 'customer', 163, 7),
  ('cust-11', 'emre.kara@hatayesnafim.test', 'Emre Kara', '05533807589', 'customer', 157, 10),
  ('cust-12', 'burak.hatipoglu@hatayesnafim.test', 'Burak Hatipoğlu', '05334057868', 'customer', 84, 24),
  ('cust-13', 'serkan.akin@hatayesnafim.test', 'Serkan Akın', '05333596422', 'customer', 71, 21),
  ('cust-14', 'kemal.celik@hatayesnafim.test', 'Kemal Çelik', '05076267612', 'customer', 189, 22),
  ('cust-15', 'halil.aslan@hatayesnafim.test', 'Halil Aslan', '05304649799', 'customer', 90, 8),
  ('cust-16', 'abdullah.erdogan@hatayesnafim.test', 'Abdullah Erdoğan', '05369449474', 'customer', 159, 10),
  ('cust-17', 'cem.bozkurt@hatayesnafim.test', 'Cem Bozkurt', '05056920022', 'customer', 119, 10),
  ('cust-18', 'okan.demir@hatayesnafim.test', 'Okan Demir', '05432446256', 'customer', 161, 20),
  ('cust-19', 'tarik.dogan@hatayesnafim.test', 'Tarık Doğan', '05426796209', 'customer', 44, 24),
  ('cust-20', 'firat.ozdemir@hatayesnafim.test', 'Fırat Özdemir', '05354073907', 'customer', 129, 29),
  ('cust-21', 'ayse.haddad@hatayesnafim.test', 'Ayşe Haddad', '05076927069', 'customer', 146, 1),
  ('cust-22', 'fatma.yilmaz@hatayesnafim.test', 'Fatma Yılmaz', '05387314338', 'customer', 4, 7),
  ('cust-23', 'zeynep.ozturk@hatayesnafim.test', 'Zeynep Öztürk', '05538627293', 'customer', 103, 12),
  ('cust-24', 'elif.koc@hatayesnafim.test', 'Elif Koç', '05059038684', 'customer', 124, 29),
  ('cust-25', 'emine.altintas@hatayesnafim.test', 'Emine Altıntaş', '05337189001', 'customer', 17, 3),
  ('cust-26', 'hatice.ucar@hatayesnafim.test', 'Hatice Uçar', '05368918691', 'customer', 103, 4),
  ('cust-27', 'meryem.yildiz@hatayesnafim.test', 'Meryem Yıldız', '05525550076', 'customer', 83, 19),
  ('cust-28', 'zehra.cetin@hatayesnafim.test', 'Zehra Çetin', '05076535937', 'customer', 57, 0),
  ('cust-29', 'esra.gunes@hatayesnafim.test', 'Esra Güneş', '05357721113', 'customer', 112, 21),
  ('cust-30', 'busra.tekin@hatayesnafim.test', 'Büşra Tekin', '05073084115', 'customer', 50, 14),
  ('cust-31', 'selin.sahin@hatayesnafim.test', 'Selin Şahin', '05070871997', 'customer', 60, 12),
  ('cust-32', 'derya.kilic@hatayesnafim.test', 'Derya Kılıç', '05367920301', 'customer', 91, 5),
  ('cust-33', 'gul.polat@hatayesnafim.test', 'Gül Polat', '05363899585', 'customer', 77, 17),
  ('cust-34', 'nur.sari@hatayesnafim.test', 'Nur Sarı', '05531907743', 'customer', 121, 26),
  ('cust-35', 'seda.kaya@hatayesnafim.test', 'Seda Kaya', '05075464065', 'customer', 96, 1),
  ('cust-36', 'melek.arslan@hatayesnafim.test', 'Melek Arslan', '05426910679', 'customer', 28, 10),
  ('cust-37', 'leyla.kurt@hatayesnafim.test', 'Leyla Kurt', '05058842358', 'customer', 85, 9),
  ('cust-38', 'sevgi.nasrallah@hatayesnafim.test', 'Sevgi Nasrallah', '05072274725', 'customer', 164, 5),
  ('cust-39', 'canan.ekinci@hatayesnafim.test', 'Canan Ekinci', '05447480123', 'customer', 10, 24),
  ('cust-40', 'dilek.aydin@hatayesnafim.test', 'Dilek Aydın', '05427032586', 'customer', 47, 8),
  ('esnaf-antakya-2', 'esnaf.antakya-2@hatayesnafim.test', 'Halil Aslan', '05368386200', 'merchant', 93, 0),
  ('esnaf-antakya-3', 'esnaf.antakya-3@hatayesnafim.test', 'Okan Demir', '05438815261', 'merchant', 42, 10),
  ('esnaf-antakya-4', 'esnaf.antakya-4@hatayesnafim.test', 'Ayşe Haddad', '05364399643', 'merchant', 50, 6),
  ('esnaf-antakya-5', 'esnaf.antakya-5@hatayesnafim.test', 'Elif Koç', '05350186592', 'merchant', 3, 0),
  ('esnaf-antakya-6', 'esnaf.antakya-6@hatayesnafim.test', 'Meryem Yıldız', '05465889427', 'merchant', 111, 2),
  ('esnaf-iskenderun-1', 'esnaf.iskenderun-1@hatayesnafim.test', 'Büşra Tekin', '05324456325', 'merchant', 133, 9),
  ('esnaf-iskenderun-2', 'esnaf.iskenderun-2@hatayesnafim.test', 'Gül Polat', '05332080274', 'merchant', 228, 0),
  ('esnaf-iskenderun-3', 'esnaf.iskenderun-3@hatayesnafim.test', 'Melek Arslan', '05524678513', 'merchant', 3, 10),
  ('esnaf-iskenderun-4', 'esnaf.iskenderun-4@hatayesnafim.test', 'Canan Ekinci', '05427928547', 'merchant', 103, 1),
  ('esnaf-iskenderun-5', 'esnaf.iskenderun-5@hatayesnafim.test', 'Mehmet Hatipoğlu', '05442848422', 'merchant', 226, 4),
  ('esnaf-iskenderun-6', 'esnaf.iskenderun-6@hatayesnafim.test', 'Hüseyin Aslan', '05303420532', 'merchant', 89, 3),
  ('esnaf-defne-1', 'esnaf.defne-1@hatayesnafim.test', 'Yusuf Demir', '05339561601', 'merchant', 97, 1),
  ('esnaf-defne-2', 'esnaf.defne-2@hatayesnafim.test', 'Emre Haddad', '05351013600', 'merchant', 202, 7),
  ('esnaf-defne-3', 'esnaf.defne-3@hatayesnafim.test', 'Kemal Koç', '05050929450', 'merchant', 211, 8),
  ('esnaf-defne-4', 'esnaf.defne-4@hatayesnafim.test', 'Cem Yıldız', '05539838563', 'merchant', 142, 5),
  ('esnaf-defne-5', 'esnaf.defne-5@hatayesnafim.test', 'Fırat Tekin', '05520789486', 'merchant', 22, 8),
  ('esnaf-dortyol-1', 'esnaf.dortyol-1@hatayesnafim.test', 'Zeynep Polat', '05466416162', 'merchant', 320, 0),
  ('esnaf-dortyol-2', 'esnaf.dortyol-2@hatayesnafim.test', 'Hatice Arslan', '05526602497', 'merchant', 83, 0),
  ('esnaf-dortyol-3', 'esnaf.dortyol-3@hatayesnafim.test', 'Esra Ekinci', '05449874577', 'merchant', 99, 10),
  ('esnaf-dortyol-4', 'esnaf.dortyol-4@hatayesnafim.test', 'Derya Hatipoğlu', '05437487881', 'merchant', 192, 5),
  ('esnaf-dortyol-5', 'esnaf.dortyol-5@hatayesnafim.test', 'Seda Aslan', '05320235146', 'merchant', 1, 10),
  ('esnaf-kirikhan-1', 'esnaf.kirikhan-1@hatayesnafim.test', 'Sevgi Demir', '05051278897', 'merchant', 158, 9),
  ('esnaf-kirikhan-2', 'esnaf.kirikhan-2@hatayesnafim.test', 'Ahmet Haddad', '05539519797', 'merchant', 284, 0),
  ('esnaf-kirikhan-3', 'esnaf.kirikhan-3@hatayesnafim.test', 'Ali Koç', '05469635274', 'merchant', 169, 6),
  ('esnaf-kirikhan-4', 'esnaf.kirikhan-4@hatayesnafim.test', 'İbrahim Yıldız', '05436150814', 'merchant', 210, 2),
  ('esnaf-kirikhan-5', 'esnaf.kirikhan-5@hatayesnafim.test', 'Murat Tekin', '05072575168', 'merchant', 29, 9),
  ('esnaf-reyhanli-1', 'esnaf.reyhanli-1@hatayesnafim.test', 'Serkan Polat', '05323259033', 'merchant', 50, 3),
  ('esnaf-reyhanli-2', 'esnaf.reyhanli-2@hatayesnafim.test', 'Abdullah Arslan', '05355661296', 'merchant', 67, 10),
  ('esnaf-reyhanli-3', 'esnaf.reyhanli-3@hatayesnafim.test', 'Tarık Ekinci', '05354755426', 'merchant', 111, 7),
  ('esnaf-reyhanli-4', 'esnaf.reyhanli-4@hatayesnafim.test', 'Fatma Hatipoğlu', '05338776099', 'merchant', 144, 5),
  ('esnaf-reyhanli-5', 'esnaf.reyhanli-5@hatayesnafim.test', 'Emine Aslan', '05324382748', 'merchant', 268, 1),
  ('esnaf-samandag-1', 'esnaf.samandag-1@hatayesnafim.test', 'Zehra Demir', '05441074077', 'merchant', 82, 3),
  ('esnaf-samandag-2', 'esnaf.samandag-2@hatayesnafim.test', 'Selin Haddad', '05337642352', 'merchant', 3, 1),
  ('esnaf-samandag-3', 'esnaf.samandag-3@hatayesnafim.test', 'Nur Koç', '05523411175', 'merchant', 210, 3),
  ('esnaf-samandag-4', 'esnaf.samandag-4@hatayesnafim.test', 'Leyla Yıldız', '05380627015', 'merchant', 124, 3),
  ('esnaf-samandag-5', 'esnaf.samandag-5@hatayesnafim.test', 'Dilek Tekin', '05387332973', 'merchant', 316, 7),
  ('esnaf-arsuz-1', 'esnaf.arsuz-1@hatayesnafim.test', 'Mustafa Polat', '05525230235', 'merchant', 129, 6),
  ('esnaf-arsuz-2', 'esnaf.arsuz-2@hatayesnafim.test', 'Hasan Arslan', '05056177785', 'merchant', 277, 6),
  ('esnaf-arsuz-3', 'esnaf.arsuz-3@hatayesnafim.test', 'Ömer Ekinci', '05382402492', 'merchant', 120, 8),
  ('esnaf-arsuz-4', 'esnaf.arsuz-4@hatayesnafim.test', 'Burak Hatipoğlu', '05466086313', 'merchant', 275, 6),
  ('esnaf-arsuz-5', 'esnaf.arsuz-5@hatayesnafim.test', 'Halil Aslan', '05460684665', 'merchant', 285, 7),
  ('esnaf-payas-1', 'esnaf.payas-1@hatayesnafim.test', 'Okan Demir', '05354357757', 'merchant', 218, 1),
  ('esnaf-payas-2', 'esnaf.payas-2@hatayesnafim.test', 'Ayşe Haddad', '05320257708', 'merchant', 169, 7),
  ('esnaf-payas-3', 'esnaf.payas-3@hatayesnafim.test', 'Elif Koç', '05432225647', 'merchant', 288, 2),
  ('esnaf-payas-4', 'esnaf.payas-4@hatayesnafim.test', 'Meryem Yıldız', '05520030583', 'merchant', 3, 2),
  ('esnaf-altinozu-1', 'esnaf.altinozu-1@hatayesnafim.test', 'Büşra Tekin', '05535577375', 'merchant', 81, 9),
  ('esnaf-altinozu-2', 'esnaf.altinozu-2@hatayesnafim.test', 'Gül Polat', '05520317867', 'merchant', 103, 7),
  ('esnaf-altinozu-3', 'esnaf.altinozu-3@hatayesnafim.test', 'Melek Arslan', '05327898109', 'merchant', 303, 0),
  ('esnaf-altinozu-4', 'esnaf.altinozu-4@hatayesnafim.test', 'Canan Ekinci', '05422608629', 'merchant', 22, 5),
  ('esnaf-belen-1', 'esnaf.belen-1@hatayesnafim.test', 'Mehmet Hatipoğlu', '05367051422', 'merchant', 169, 2),
  ('esnaf-belen-2', 'esnaf.belen-2@hatayesnafim.test', 'Hüseyin Aslan', '05523090863', 'merchant', 204, 8),
  ('esnaf-belen-3', 'esnaf.belen-3@hatayesnafim.test', 'Yusuf Demir', '05329799764', 'merchant', 209, 3),
  ('esnaf-belen-4', 'esnaf.belen-4@hatayesnafim.test', 'Emre Haddad', '05362163472', 'merchant', 262, 6),
  ('esnaf-erzin-1', 'esnaf.erzin-1@hatayesnafim.test', 'Kemal Koç', '05326459595', 'merchant', 193, 10),
  ('esnaf-erzin-2', 'esnaf.erzin-2@hatayesnafim.test', 'Cem Yıldız', '05057699932', 'merchant', 89, 8),
  ('esnaf-erzin-3', 'esnaf.erzin-3@hatayesnafim.test', 'Fırat Tekin', '05380136685', 'merchant', 30, 9),
  ('esnaf-erzin-4', 'esnaf.erzin-4@hatayesnafim.test', 'Zeynep Polat', '05445967058', 'merchant', 285, 10),
  ('esnaf-hassa-1', 'esnaf.hassa-1@hatayesnafim.test', 'Hatice Arslan', '05052025059', 'merchant', 254, 8),
  ('esnaf-hassa-2', 'esnaf.hassa-2@hatayesnafim.test', 'Esra Ekinci', '05384929452', 'merchant', 199, 3),
  ('esnaf-hassa-3', 'esnaf.hassa-3@hatayesnafim.test', 'Derya Hatipoğlu', '05054616037', 'merchant', 70, 6),
  ('esnaf-kumlu-1', 'esnaf.kumlu-1@hatayesnafim.test', 'Seda Aslan', '05075921620', 'merchant', 70, 4),
  ('esnaf-kumlu-2', 'esnaf.kumlu-2@hatayesnafim.test', 'Sevgi Demir', '05058306288', 'merchant', 177, 4),
  ('esnaf-kumlu-3', 'esnaf.kumlu-3@hatayesnafim.test', 'Ahmet Haddad', '05446747322', 'merchant', 116, 4),
  ('esnaf-yayladagi-1', 'esnaf.yayladagi-1@hatayesnafim.test', 'Ali Koç', '05386193911', 'merchant', 205, 1),
  ('esnaf-yayladagi-2', 'esnaf.yayladagi-2@hatayesnafim.test', 'İbrahim Yıldız', '05380549127', 'merchant', 174, 8),
  ('esnaf-yayladagi-3', 'esnaf.yayladagi-3@hatayesnafim.test', 'Murat Tekin', '05432835155', 'merchant', 245, 1);

do $$
declare
  v_hash text := extensions.crypt('Demo.12345', extensions.gen_salt('bf'));
begin
  insert into auth.users (
    instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, last_sign_in_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
    confirmation_token, recovery_token, email_change, email_change_token_new, email_change_token_current,
    phone_change, phone_change_token, reauthentication_token
  )
  select '00000000-0000-0000-0000-000000000000', pg_temp.did('user:' || u.key), 'authenticated', 'authenticated', u.email, v_hash,
         now() - make_interval(days => u.created_days), now() - make_interval(days => u.login_days, hours => (pg_temp.rnd(u.key) * 10)::int),
         jsonb_build_object('provider', 'email', 'providers', jsonb_build_array('email'), 'role', u.role, 'demo', true),
         jsonb_build_object('name', u.name, 'phone', u.phone),
         now() - make_interval(days => u.created_days), now(),
         '', '', '', '', '', '', '', ''
  from demo_users u;

  insert into auth.identities (id, user_id, provider_id, provider, identity_data, last_sign_in_at, created_at, updated_at)
  select pg_temp.did('identity:' || u.key), pg_temp.did('user:' || u.key), pg_temp.did('user:' || u.key)::text, 'email',
         jsonb_build_object('sub', pg_temp.did('user:' || u.key)::text, 'email', u.email, 'email_verified', true, 'phone_verified', false),
         now() - make_interval(days => u.login_days), now() - make_interval(days => u.created_days), now()
  from demo_users u;
end $$;

-- Profiller tetikleyiciyle açıldı; sözleşme onayı, giriş ve kayıt tarihlerini işle
update public.profiles p set
  terms_version = (select legal_version from public.app_config where id),
  terms_accepted_at = now() - make_interval(days => u.created_days),
  last_login_at = now() - make_interval(days => u.login_days),
  created_at = now() - make_interval(days => u.created_days)
from demo_users u where p.id = pg_temp.did('user:' || u.key);

-- -------------------------------------------------------------------------------------
-- 2. İşletmeler (15 ilçe; görseller boş — uygulama yer tutucu gösterir)
-- -------------------------------------------------------------------------------------
create temp table demo_shops (key text primary key, owner text, name text, category text, district text, neighborhood text,
  address text, phone text, whatsapp text, description text, status text, sub_days int, reason text, created_days int,
  verified boolean, lat double precision, lng double precision, pop int, live_note text) on commit drop;
insert into demo_shops values
  ('antakya-1', 'demo-esnaf', 'Kurtuluş Künefe & Tatlı', 'firin-tatli', 'antakya', 'Kurtuluş Mah.', 'Kurtuluş Mah. Kurtuluş Cad. No:112, Antakya / Hatay', '03265227406', '05355959437', 'Hatay peyniriyle odun ateşinde künefe, kaytaz böreği ve kömbe. 1987''den beri aynı tezgâhta.', 'approved', 18, null, 220, true, 36.209344, 36.164746, 224, 'Taze künefe çıktı, sıcak sıcak!'),
  ('antakya-2', 'esnaf-antakya-2', 'Saray Caddesi Kebap Evi', 'kafe-restoran', 'antakya', 'Cumhuriyet Mah.', 'Cumhuriyet Mah. Saray Cad. No:41, Antakya / Hatay', '05363534527', '05363534527', 'Tepsi kebabı, oruk ve Antakya usulü mezeler. Paket servis vardır.', 'approved', 12, null, 93, true, 36.201748, 36.163479, 82, null),
  ('antakya-3', 'esnaf-antakya-3', 'Uzun Çarşı Baharat & Şarküteri', 'gida-market', 'antakya', 'Haraparası Mah.', 'Haraparası Mah. Uzun Çarşı İçi No:18, Antakya / Hatay', '05364293328', '05364293328', 'Nar ekşisi, zahter, biber salçası, sürk ve yöresel kahvaltılıklar.', 'approved', 11, null, 42, false, 36.199158, 36.155413, 117, null),
  ('antakya-4', 'esnaf-antakya-4', 'Asi Moda Butik', 'giyim', 'antakya', 'Ürgen Paşa Mah.', 'Ürgen Paşa Mah. Atatürk Cad. No:77, Antakya / Hatay', '05300965050', '05300965050', 'Kadın giyim, abiye ve günlük kombinler. Yeni sezon her hafta.', 'approved', 23, null, 50, true, 36.201129, 36.163851, 78, null),
  ('antakya-5', 'esnaf-antakya-5', 'Teknoloji Durağı Antakya', 'elektronik', 'antakya', 'Odabaşı Mah.', 'Odabaşı Mah. İstiklal Cad. No:9, Antakya / Hatay', '03262091104', '05362417538', 'Telefon, aksesuar ve teknik servis.', 'pending', null, null, 3, false, 36.204736, 36.155217, 72, null),
  ('antakya-6', 'esnaf-antakya-6', 'Habib-i Neccar Berber Salonu', 'kozmetik', 'antakya', 'Kuyulu Mah.', 'Kuyulu Mah. Kurtuluş Cad. Hürriyet Sok. No:3, Antakya / Hatay', '03262167643', null, 'Saç, sakal, cilt bakımı. Randevusuz gelebilirsiniz.', 'approved', 21, null, 111, true, 36.208792, 36.155446, 114, null),
  ('iskenderun-1', 'esnaf-iskenderun-1', 'Liman Balık Restoran', 'kafe-restoran', 'iskenderun', 'Çay Mah.', 'Çay Mah. Mareşal Çakmak Cad. No:24, İskenderun / Hatay', '03265134115', '05358763387', 'Günlük taze balık, sahil manzarası ve ev yapımı mezeler.', 'approved', 15, null, 133, false, 36.59194, 36.172289, 78, null),
  ('iskenderun-2', 'esnaf-iskenderun-2', 'Çay Mahallesi Kasabı', 'kasap-manav', 'iskenderun', 'Çay Mah.', 'Çay Mah. 5. Sok. No:8, İskenderun / Hatay', '03267517244', '05443410678', 'Yerli dana ve kuzu eti, günlük kıyma, kasap köfte.', 'approved', 18, null, 228, false, 36.581392, 36.173695, 128, null),
  ('iskenderun-3', 'esnaf-iskenderun-3', 'Savaş Taş Fırın', 'firin-tatli', 'iskenderun', 'Savaş Mah.', 'Savaş Mah. Ulucami Cad. No:56, İskenderun / Hatay', '05529354902', '05529354902', 'Odun ateşinde ekmek, simit ve kahvaltılık poğaça.', 'approved', 9, null, 3, true, 36.588834, 36.16785, 149, 'Sabah ekmeği çıktı'),
  ('iskenderun-4', 'esnaf-iskenderun-4', 'İskenderun Teknik Servis', 'elektronik', 'iskenderun', 'Pirireis Mah.', 'Pirireis Mah. Şehit Pamir Cad. No:31, İskenderun / Hatay', '03266158482', '05522994758', 'Telefon ekran değişimi, batarya, aksesuar ve küçük ev aletleri.', 'approved', 19, null, 103, false, 36.59329, 36.170482, 161, null),
  ('iskenderun-5', 'esnaf-iskenderun-5', 'Pirireis Giyim Mağazası', 'giyim', 'iskenderun', 'Pirireis Mah.', 'Pirireis Mah. Atatürk Bulvarı No:140, İskenderun / Hatay', '03263385234', '05359263264', 'Erkek, kadın ve çocuk giyim. Okul kıyafetleri.', 'approved', 15, null, 226, false, 36.581271, 36.174273, 89, null),
  ('iskenderun-6', 'esnaf-iskenderun-6', 'Sahil Kuaför Nur', 'kozmetik', 'iskenderun', 'Modernevler Mah.', 'Modernevler Mah. Muammer Aksoy Cad. No:12, İskenderun / Hatay', '03267686661', '05332383244', 'Kadın kuaförü: fön, boya, manikür ve gelin başı.', 'approved', -5, null, 89, false, 36.593033, 36.16772, 117, null),
  ('defne-1', 'esnaf-defne-1', 'Harbiye Şelale Kafe', 'kafe-restoran', 'defne', 'Harbiye Mah.', 'Harbiye Mah. Şelale Yolu No:4, Defne / Hatay', '03263987305', null, 'Şelale kenarında kahvaltı, gözleme ve taze sıkma nar suyu.', 'approved', 17, null, 97, false, 36.182798, 36.138604, 53, 'Bugün 23:00''e kadar açığız'),
  ('defne-2', 'esnaf-defne-2', 'Defne Halk Market', 'gida-market', 'defne', 'Sümerler Mah.', 'Sümerler Mah. Ana Cad. No:12, Defne / Hatay', '05057339464', '05057339464', 'Mahallenin marketi: temel gıda, temizlik ve günlük ekmek.', 'approved', 17, null, 202, true, 36.189213, 36.149426, 88, null),
  ('defne-3', 'esnaf-defne-3', 'Sümerler Fırını', 'firin-tatli', 'defne', 'Sümerler Mah.', 'Sümerler Mah. Hatay Cad. No:88, Defne / Hatay', '05303245638', '05303245638', 'Kaytaz böreği, kömbe ve tahinli çörek.', 'approved', 22, null, 211, false, 36.193787, 36.144616, 80, null),
  ('defne-4', 'esnaf-defne-4', 'Armutlu Manav', 'kasap-manav', 'defne', 'Armutlu Mah.', 'Armutlu Mah. Pazar Yeri Sok. No:2, Defne / Hatay', '03264139763', '05072817645', 'Amik Ovası''ndan günlük sebze ve meyve.', 'approved', 5, null, 142, false, 36.189691, 36.14075, 122, null),
  ('defne-5', 'esnaf-defne-5', 'Defne Halı Yıkama', 'hizmet', 'defne', 'Çekmece Mah.', 'Çekmece Mah. Sanayi Sitesi 3. Blok No:5, Defne / Hatay', '05054092946', '05054092946', 'Halı, koltuk ve yorgan yıkama. Ücretsiz servis.', 'rejected', null, 'Adres bilgisi doğrulanamadı; lütfen açık adresinizi ve vergi levhanızı güncelleyin.', 22, false, 36.193937, 36.149056, 129, null),
  ('dortyol-1', 'esnaf-dortyol-1', 'Portakal Bahçesi Manav', 'kasap-manav', 'dortyol', 'Kuzuculu Mah.', 'Kuzuculu Mah. Hal Yolu No:19, Dörtyol / Hatay', '05441451184', '05441451184', 'Bahçeden portakal, mandalina ve mevsim sebzeleri.', 'approved', 26, null, 320, false, 36.839293, 36.228312, 119, null),
  ('dortyol-2', 'esnaf-dortyol-2', 'Kuzuculu Pide Salonu', 'kafe-restoran', 'dortyol', 'Kuzuculu Mah.', 'Kuzuculu Mah. Cumhuriyet Cad. No:63, Dörtyol / Hatay', '05468796908', '05468796908', 'Kıymalı, kaşarlı ve karışık pide; lahmacun ve ayran.', 'approved', 12, null, 83, true, 36.837329, 36.235816, 68, null),
  ('dortyol-3', 'esnaf-dortyol-3', 'Yeşilköy Market', 'gida-market', 'dortyol', 'Yeşilköy Mah.', 'Yeşilköy Mah. Okul Cad. No:7, Dörtyol / Hatay', '03265686110', null, 'Taze ekmek, şarküteri ve temel gıda.', 'approved', 24, null, 99, false, 36.83777, 36.224894, 103, null),
  ('dortyol-4', 'esnaf-dortyol-4', 'Dörtyol Ayakkabı Dünyası', 'giyim', 'dortyol', 'Karakese Mah.', 'Karakese Mah. Atatürk Cad. No:102, Dörtyol / Hatay', '05441862839', '05441862839', 'Kadın, erkek ve çocuk ayakkabı; bot ve spor modeller.', 'approved', 29, null, 192, false, 36.837128, 36.229685, 62, null),
  ('dortyol-5', 'esnaf-dortyol-5', 'Sanayi Oto Yıkama', 'hizmet', 'dortyol', 'Sanayi Mah.', 'Sanayi Mah. Küçük Sanayi Sitesi No:44, Dörtyol / Hatay', '03266347348', null, 'İç-dış yıkama, pasta-cila ve motor temizliği.', 'pending', null, null, 1, false, 36.844711, 36.233098, 111, null),
  ('kirikhan-1', 'esnaf-kirikhan-1', 'Kırıkhan Fırını', 'firin-tatli', 'kirikhan', 'Cumhuriyet Mah.', 'Cumhuriyet Mah. Fırın Sok. No:3, Kırıkhan / Hatay', '05057895625', '05057895625', 'Tandır ekmeği, simit ve peynirli kömbe.', 'approved', 28, null, 158, true, 36.5042, 36.363393, 51, null),
  ('kirikhan-2', 'esnaf-kirikhan-2', 'Amik Ovası Kasabı', 'kasap-manav', 'kirikhan', 'Kurtuluş Mah.', 'Kurtuluş Mah. Hükümet Cad. No:27, Kırıkhan / Hatay', '03262827555', null, 'Kebaplık zırh kıyma, kuzu ve dana eti.', 'approved', 20, null, 284, false, 36.505542, 36.359077, 116, 'Kış ürünleri rafta'),
  ('kirikhan-3', 'esnaf-kirikhan-3', 'Ceylanlı Kafe & Nargile', 'kafe-restoran', 'kirikhan', 'Ceylanlı Mah.', 'Ceylanlı Mah. Park Cad. No:15, Kırıkhan / Hatay', '05422569060', '05422569060', 'Kahve çeşitleri, tost ve tatlılar. Maç yayını vardır.', 'approved', 26, null, 169, false, 36.494149, 36.360295, 49, null),
  ('kirikhan-4', 'esnaf-kirikhan-4', 'Kırıkhan Elektronik', 'elektronik', 'kirikhan', 'Kodallı Mah.', 'Kodallı Mah. İnönü Cad. No:48, Kırıkhan / Hatay', '03263585202', '05526264484', 'Telefon, tablet ve küçük ev aletleri satış-servis.', 'approved', 19, null, 210, false, 36.505458, 36.357055, 91, null),
  ('kirikhan-5', 'esnaf-kirikhan-5', 'Güzellik Merkezi Selin', 'kozmetik', 'kirikhan', 'Cumhuriyet Mah.', 'Cumhuriyet Mah. Atatürk Cad. No:5 Kat:1, Kırıkhan / Hatay', '05538588220', '05538588220', 'Cilt bakımı, kaş-kirpik ve lazer epilasyon.', 'suspended', 10, 'Yanıltıcı fiyat şikayetleri nedeniyle inceleme süresince askıya alındı.', 29, false, 36.498519, 36.353693, 38, null),
  ('reyhanli-1', 'esnaf-reyhanli-1', 'Reyhanlı Baklava Sarayı', 'firin-tatli', 'reyhanli', 'Cumhuriyet Mah.', 'Cumhuriyet Mah. Hürriyet Cad. No:21, Reyhanlı / Hatay', '05445853914', '05445853914', 'Fıstıklı baklava, şöbiyet ve künefe.', 'approved', 21, null, 50, false, 36.265832, 36.569317, 66, null),
  ('reyhanli-2', 'esnaf-reyhanli-2', 'Cumhuriyet Market', 'gida-market', 'reyhanli', 'Cumhuriyet Mah.', 'Cumhuriyet Mah. Cumhuriyet Cad. No:90, Reyhanlı / Hatay', '05333874015', '05333874015', 'Temel gıda, deterjan ve kasap reyonu.', 'approved', 9, null, 67, false, 36.261994, 36.566223, 133, null),
  ('reyhanli-3', 'esnaf-reyhanli-3', 'Reyhanlı Çeyiz Evi', 'ev-yasam', 'reyhanli', 'Yenişehir Mah.', 'Yenişehir Mah. Çarşı Cad. No:33, Reyhanlı / Hatay', '05469495828', '05469495828', 'Nevresim, havlu, perde ve çeyiz paketleri.', 'approved', 24, null, 111, true, 36.270683, 36.570366, 44, null),
  ('reyhanli-4', 'esnaf-reyhanli-4', 'Yenişehir Lokantası', 'kafe-restoran', 'reyhanli', 'Yenişehir Mah.', 'Yenişehir Mah. Cami Sok. No:6, Reyhanlı / Hatay', '03262091000', '05051378796', 'Ev yemekleri, çorba ve günlük tencere yemekleri.', 'approved', 13, null, 144, true, 36.273548, 36.570183, 73, 'Taze balık geldi'),
  ('reyhanli-5', 'esnaf-reyhanli-5', 'Atatürk Caddesi Giyim', 'giyim', 'reyhanli', 'Atatürk Mah.', 'Atatürk Mah. Atatürk Cad. No:118, Reyhanlı / Hatay', '03262434105', '05537914505', 'Erkek giyim, takım elbise ve gömlek.', 'approved', -12, null, 268, false, 36.272387, 36.568604, 58, null),
  ('samandag-1', 'esnaf-samandag-1', 'Çevlik Balık Evi', 'kafe-restoran', 'samandag', 'Çevlik Mah.', 'Çevlik Mah. Sahil Yolu No:3, Samandağ / Hatay', '03265887310', '05444923860', 'Deniz kenarında balık, kalamar ve meze tabakları.', 'approved', 4, null, 82, false, 36.082164, 35.982497, 122, null),
  ('samandag-2', 'esnaf-samandag-2', 'Samandağ Moda', 'giyim', 'samandag', 'Atatürk Mah.', 'Atatürk Mah. Atatürk Bulvarı No:101, Samandağ / Hatay', '05336815553', '05336815553', 'Kadın ve erkek giyim, mont ve triko.', 'approved', 15, null, 3, false, 36.083081, 35.978763, 107, null),
  ('samandag-3', 'esnaf-samandag-3', 'Mızraklı Manav', 'kasap-manav', 'samandag', 'Mızraklı Mah.', 'Mızraklı Mah. Pazar Sok. No:11, Samandağ / Hatay', '03266597670', null, 'Samandağ''ın tatlı domatesi, yeşillik ve narenciye.', 'approved', 22, null, 210, false, 36.082197, 35.980776, 77, null),
  ('samandag-4', 'esnaf-samandag-4', 'Defne Sabunu Atölyesi', 'kozmetik', 'samandag', 'Sutaşı Mah.', 'Sutaşı Mah. Çarşı İçi No:7, Samandağ / Hatay', '03265436439', '05058229063', 'El yapımı defne ve zeytinyağlı sabunlar, doğal bakım ürünleri.', 'approved', 16, null, 124, false, 36.089738, 35.976513, 49, null),
  ('samandag-5', 'esnaf-samandag-5', 'Sutaşı Fırını', 'firin-tatli', 'samandag', 'Sutaşı Mah.', 'Sutaşı Mah. Dikmece Cad. No:29, Samandağ / Hatay', '05538150033', '05538150033', 'Ekmek, kaytaz ve haytalı.', 'approved', 11, null, 316, false, 36.085214, 35.978021, 82, null),
  ('arsuz-1', 'esnaf-arsuz-1', 'Uluçınar Sahil Kafe', 'kafe-restoran', 'arsuz', 'Karaağaç Mah.', 'Karaağaç Mah. Sahil Cad. No:52, Arsuz / Hatay', '05050113267', '05050113267', 'Deniz manzaralı kahvaltı ve akşam yemekleri.', 'approved', 7, null, 129, false, 36.414256, 35.888995, 92, null),
  ('arsuz-2', 'esnaf-arsuz-2', 'Arsuz Market', 'gida-market', 'arsuz', 'Gözcüler Mah.', 'Gözcüler Mah. Arsuz Cad. No:17, Arsuz / Hatay', '05460947239', '05460947239', 'Taze ekmek, manav ve şarküteri.', 'approved', 7, null, 277, true, 36.416582, 35.893093, 103, 'Bugün canlı müzik var'),
  ('arsuz-3', 'esnaf-arsuz-3', 'Konacık Kasabı', 'kasap-manav', 'arsuz', 'Konacık Mah.', 'Konacık Mah. Merkez Sok. No:4, Arsuz / Hatay', '05442482886', '05442482886', 'Köy tavuğu, kuzu ve dana eti.', 'approved', 18, null, 120, false, 36.407749, 35.883661, 52, null),
  ('arsuz-4', 'esnaf-arsuz-4', 'Gözcüler Elektronik', 'elektronik', 'arsuz', 'Gözcüler Mah.', 'Gözcüler Mah. Cumhuriyet Cad. No:61, Arsuz / Hatay', '03265835561', '05385768595', 'Beyaz eşya, televizyon ve telefon aksesuarları.', 'approved', 11, null, 275, false, 36.410988, 35.89293, 120, null),
  ('arsuz-5', 'esnaf-arsuz-5', 'Arsuz Klima Servisi', 'hizmet', 'arsuz', 'Karaağaç Mah.', 'Karaağaç Mah. Bahar Sok. No:9, Arsuz / Hatay', '03264554889', '05077286775', 'Klima montaj, bakım ve gaz dolumu.', 'approved', 16, null, 285, true, 36.412727, 35.893484, 68, null),
  ('payas-1', 'esnaf-payas-1', 'Payas Kale Pide', 'kafe-restoran', 'payas', 'Yeşilöz Mah.', 'Yeşilöz Mah. Kale Yolu No:8, Payas / Hatay', '05360166896', '05360166896', 'Kalenin dibinde pide ve lahmacun.', 'approved', 24, null, 218, true, 36.751994, 36.212253, 90, null),
  ('payas-2', 'esnaf-payas-2', 'Yeşilöz Market', 'gida-market', 'payas', 'Yeşilöz Mah.', 'Yeşilöz Mah. İstasyon Cad. No:22, Payas / Hatay', '05078323594', '05078323594', 'Temel gıda, içecek ve temizlik ürünleri.', 'approved', 23, null, 169, true, 36.75007, 36.210722, 126, 'Yeni sezon ürünler geldi'),
  ('payas-3', 'esnaf-payas-3', 'Kalekent Giyim', 'giyim', 'payas', 'Kalekent Mah.', 'Kalekent Mah. Çarşı Cad. No:40, Payas / Hatay', '03262503848', '05350204130', 'Çocuk ve genç giyim, eşofman ve okul ürünleri.', 'approved', 16, null, 288, false, 36.754271, 36.214377, 106, null),
  ('payas-4', 'esnaf-payas-4', 'Payas Kırtasiye', 'diger', 'payas', 'Ayas Mah.', 'Ayas Mah. Okul Sok. No:2, Payas / Hatay', '05527217009', '05527217009', 'Okul malzemeleri, fotokopi ve oyuncak.', 'pending', null, null, 3, false, 36.758265, 36.209846, 118, null),
  ('altinozu-1', 'esnaf-altinozu-1', 'Altınözü Köy Ürünleri', 'gida-market', 'altinozu', 'Yeni Mah.', 'Yeni Mah. Hükümet Cad. No:14, Altınözü / Hatay', '05531337043', '05531337043', 'Sızma zeytinyağı, kırma zeytin, bal ve defne sabunu.', 'approved', 24, null, 81, true, 36.109317, 36.240463, 130, null),
  ('altinozu-2', 'esnaf-altinozu-2', 'Hacıpaşa Fırını', 'firin-tatli', 'altinozu', 'Cumhuriyet Mah.', 'Cumhuriyet Mah. Fırın Sok. No:6, Altınözü / Hatay', '03264280186', '05432218552', 'Tandır ekmeği ve köy usulü çörek.', 'approved', 17, null, 103, true, 36.105712, 36.250125, 128, 'Sabah ekmeği çıktı'),
  ('altinozu-3', 'esnaf-altinozu-3', 'Berber Mustafa', 'kozmetik', 'altinozu', 'Yeni Mah.', 'Yeni Mah. Cami Cad. No:3, Altınözü / Hatay', '05076400969', '05076400969', 'Erkek saç ve sakal tıraşı.', 'approved', 17, null, 303, false, 36.10877, 36.238694, 116, null),
  ('altinozu-4', 'esnaf-altinozu-4', 'Yeni Mahalle Ev Tekstili', 'ev-yasam', 'altinozu', 'Yeni Mah.', 'Yeni Mah. Çarşı Sok. No:19, Altınözü / Hatay', '05421559685', '05421559685', 'Perde, nevresim ve halı.', 'rejected', null, 'İşletme Hatay sınırları dışında görünüyor; konum bilgisini kontrol edin.', 22, false, 36.110697, 36.247227, 90, null),
  ('belen-1', 'esnaf-belen-1', 'Belen Yayla Kahvaltı Evi', 'kafe-restoran', 'belen', 'Kıcı Mah.', 'Kıcı Mah. Yayla Yolu No:12, Belen / Hatay', '05306949772', '05306949772', 'Serpme köy kahvaltısı, sac böreği ve tavşan kanı çay.', 'approved', 16, null, 169, true, 36.485691, 36.188104, 140, null),
  ('belen-2', 'esnaf-belen-2', 'Bakras Kasabı', 'kasap-manav', 'belen', 'Bakras Mah.', 'Bakras Mah. Kale Cad. No:5, Belen / Hatay', '03266499171', '05428953267', 'Yayla kuzusu ve dana eti.', 'approved', 9, null, 204, true, 36.489896, 36.197168, 57, null),
  ('belen-3', 'esnaf-belen-3', 'Belen Çiçekçilik', 'diger', 'belen', 'Atik Mah.', 'Atik Mah. Hükümet Konağı Karşısı No:2, Belen / Hatay', '05303348160', '05303348160', 'Buket, saksı çiçeği ve organizasyon süsleme.', 'approved', 12, null, 209, false, 36.492091, 36.19204, 93, null),
  ('belen-4', 'esnaf-belen-4', 'Kıcı Hırdavat & Ev', 'ev-yasam', 'belen', 'Kıcı Mah.', 'Kıcı Mah. Ana Cad. No:30, Belen / Hatay', '05525256104', '05525256104', 'Hırdavat, mutfak eşyası ve bahçe malzemeleri.', 'approved', 2, null, 262, true, 36.494989, 36.187192, 70, null),
  ('erzin-1', 'esnaf-erzin-1', 'Erzin Kaplıca Kafe', 'kafe-restoran', 'erzin', 'Yeşilkent Mah.', 'Yeşilkent Mah. Kaplıca Yolu No:6, Erzin / Hatay', '05523706966', '05523706966', 'Tost, gözleme, çay ve taze sıkma portakal suyu.', 'approved', 4, null, 193, false, 36.958682, 36.19632, 118, 'Bahçeden taze portakal geldi'),
  ('erzin-2', 'esnaf-erzin-2', 'Turunçlu Market', 'gida-market', 'erzin', 'Turunçlu Mah.', 'Turunçlu Mah. Mektep Cad. No:15, Erzin / Hatay', '03267987935', '05364452181', 'Temel gıda ve günlük ekmek.', 'approved', 11, null, 89, false, 36.949932, 36.19792, 88, null),
  ('erzin-3', 'esnaf-erzin-3', 'Erzin Narenciye Manav', 'kasap-manav', 'erzin', 'Başlamış Mah.', 'Başlamış Mah. Hal Cad. No:3, Erzin / Hatay', '05389210745', '05389210745', 'Bahçeden narenciye, nar ve sebze.', 'approved', 23, null, 30, true, 36.960959, 36.206831, 42, null),
  ('erzin-4', 'esnaf-erzin-4', 'Erzin Teknik Elektronik', 'elektronik', 'erzin', 'Cumhuriyet Mah.', 'Cumhuriyet Mah. Atatürk Cad. No:24, Erzin / Hatay', '03262804804', '05387542684', 'Telefon tamiri, uydu ve kamera sistemleri.', 'approved', 29, null, 285, false, 36.949646, 36.198811, 124, null),
  ('hassa-1', 'esnaf-hassa-1', 'Hassa Köy Fırını', 'firin-tatli', 'hassa', 'Aktepe Mah.', 'Aktepe Mah. Fırın Sok. No:1, Hassa / Hatay', '03267934566', '05433591817', 'Köy ekmeği, bazlama ve kete.', 'approved', 20, null, 254, true, 36.792056, 36.51411, 70, null),
  ('hassa-2', 'esnaf-hassa-2', 'Aktepe Market', 'gida-market', 'hassa', 'Aktepe Mah.', 'Aktepe Mah. Hükümet Cad. No:20, Hassa / Hatay', '03266823626', null, 'Temel gıda, bakliyat ve temizlik ürünleri.', 'approved', 21, null, 199, false, 36.800085, 36.511721, 107, null),
  ('hassa-3', 'esnaf-hassa-3', 'Kuaför Elif', 'kozmetik', 'hassa', 'Cumhuriyet Mah.', 'Cumhuriyet Mah. Pazar Cad. No:8, Hassa / Hatay', '05307805644', '05307805644', 'Kadın kuaförü, boya ve bakım.', 'approved', 7, null, 70, true, 36.80334, 36.51835, 68, null),
  ('kumlu-1', 'esnaf-kumlu-1', 'Kumlu Ova Market', 'gida-market', 'kumlu', 'Atatürk Mah.', 'Atatürk Mah. Belediye Cad. No:10, Kumlu / Hatay', '05353845448', '05353845448', 'Temel gıda, manav ve şarküteri.', 'approved', 28, null, 70, false, 36.369163, 36.453669, 93, null),
  ('kumlu-2', 'esnaf-kumlu-2', 'Hamam Köyü Kasabı', 'kasap-manav', 'kumlu', 'Hamam Mah.', 'Hamam Mah. Köy İçi Sok. No:2, Kumlu / Hatay', '05303288541', '05303288541', 'Köy kuzusu, dana eti ve sucuk.', 'approved', 29, null, 177, false, 36.375454, 36.463676, 42, null),
  ('kumlu-3', 'esnaf-kumlu-3', 'Kumlu Durak Kafe', 'kafe-restoran', 'kumlu', 'Atatürk Mah.', 'Atatürk Mah. Otogar Yanı No:1, Kumlu / Hatay', '03266894226', '05446918268', 'Çay, tost, lahmacun ve dürüm.', 'approved', 19, null, 116, false, 36.367193, 36.456333, 90, 'Boş koltuk var, beklemeden gelin'),
  ('yayladagi-1', 'esnaf-yayladagi-1', 'Yayladağı Köy Ürünleri', 'gida-market', 'yayladagi', 'Yeni Mah.', 'Yeni Mah. Çarşı Cad. No:9, Yayladağı / Hatay', '03262349204', '05446748922', 'Kekik, bal, pekmez ve dağ zeytini.', 'approved', 6, null, 205, true, 35.905887, 36.063956, 95, null),
  ('yayladagi-2', 'esnaf-yayladagi-2', 'Yayladağı Fırını', 'firin-tatli', 'yayladagi', 'Cumhuriyet Mah.', 'Cumhuriyet Mah. Fırın Sok. No:4, Yayladağı / Hatay', '03266576126', '05527693971', 'Taş fırın ekmek ve peynirli çörek.', 'approved', 16, null, 174, false, 35.898062, 36.059878, 77, null),
  ('yayladagi-3', 'esnaf-yayladagi-3', 'Ürgüdül Çay Bahçesi', 'kafe-restoran', 'yayladagi', 'Yeni Mah.', 'Yeni Mah. Park İçi No:1, Yayladağı / Hatay', '03267390310', '05070128393', 'Çay bahçesi, gözleme ve tost.', 'approved', 2, null, 245, false, 35.900917, 36.067341, 87, null);

insert into public.shops (id, owner_id, name, slug, category, district, neighborhood, address, phone, whatsapp, description,
  status, status_reason, reviewed_at, owner_active, subscription_ends_at, subscription_extended_at,
  is_verified, verified_at, lat, lng, live_note, live_note_until, created_at, updated_at)
select pg_temp.did('shop:' || d.key), pg_temp.did('user:' || d.owner), d.name, 'x' /* tetikleyici üretir */, d.category, d.district,
       d.neighborhood, d.address, d.phone, d.whatsapp, d.description,
       d.status::public.shop_status, d.reason,
       case when d.status <> 'pending' then now() - make_interval(days => greatest(d.created_days - 1, 0)) end,
       true,
       case when d.sub_days is not null then now() + make_interval(days => d.sub_days) end,
       case when d.sub_days is not null then now() + make_interval(days => d.sub_days - 30) end,
       d.verified, case when d.verified then now() - make_interval(days => greatest(d.created_days - 3, 0)) end,
       d.lat, d.lng,
       d.live_note, case when d.live_note is not null then (private.today() + 1)::timestamp at time zone 'Europe/Istanbul' end,
       now() - make_interval(days => d.created_days), now()
from demo_shops d;

-- -------------------------------------------------------------------------------------
-- 3. Kampanyalar (aktif / yaklaşan / bitmiş / anlık fırsat / moderasyon / vitrin)
--    notified_at dolu: demo kampanyaları gerçek kullanıcılara fırsat alarmı bildirimi tetiklemez
-- -------------------------------------------------------------------------------------
create temp table demo_campaigns (shop text, n int, title text, description text, old_price numeric, new_price numeric, unit text,
  start_h int, end_h int, published boolean, hidden boolean, moderation text, moderation_note text, featured_kind text, featured_rank int,
  is_flash boolean, stock_total int, stock_left int, views int, calls int, whatsapps int) on commit drop;
insert into demo_campaigns values
  ('antakya-1', 1, 'Künefe haftası: porsiyon 179 TL', 'Hatay peyniriyle odun ateşinde künefe. Masaya servis ve paket geçerli.', 220, 179, 'porsiyon', -96, 240, true, false, 'approved', null, 'sponsored', 1, false, null, null, 183, 8, 6),
  ('antakya-1', 2, 'Kaytaz böreği 10''lu', 'Sabah 8''e kadar sıcak.', 200, 160, 'paket', -48, 288, true, false, 'approved', null, null, 0, false, null, null, 91, 4, 3),
  ('antakya-1', 3, 'Fırından yeni çıktı: künefe %25', 'İlk 30 porsiyonla sınırlı.', 220, 165, 'porsiyon', -1, 4, true, false, 'approved', null, null, 0, true, 30, 12, 8, 0, 0),
  ('antakya-1', 4, 'Kerebiç', 'Köpüğüyle birlikte, kutu fiyatıdır.', 650, 549, 'kg', 48, 384, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('antakya-1', 5, 'Haytalı 2 al 1 öde', 'Gül suyu ve dondurmalı.', null, null, null, -720, -216, true, false, 'approved', null, null, 0, false, null, null, 755, 27, 22),
  ('antakya-1', 6, 'Peynirli kömbe', 'Antakya usulü, kutusu.', 240, 199, 'kutu', -480, -48, true, false, 'approved', null, null, 0, false, null, null, 844, 19, 38),
  ('antakya-1', 7, 'Yılbaşı tatlı kutusu ön siparişi', 'Karışık baklava, kömbe ve kerebiç; 31 Aralık teslim.', 950, 799, 'kutu', 24, 720, false, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('antakya-2', 1, 'Oruk + humus menüsü', 'Yanında acılı ezme ve içecek.', 380, 320, 'menü', -177, 456, true, false, 'approved', null, null, 0, false, null, null, 72, 3, 3),
  ('antakya-2', 2, 'Serpme kahvaltı 4 kişilik', 'Hatay usulü serpme kahvaltı, sınırsız çay.', 1600, 1350, 'masa', -744, -480, true, false, 'approved', null, null, 0, false, null, null, 174, 11, 8),
  ('antakya-2', 3, 'Paket serviste %15 indirim', 'Telefonla verilen siparişlerde geçerlidir.', null, null, null, 120, 384, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('antakya-3', 1, 'Ayçiçek yağı 5 L', 'Kişi başı 2 adet ile sınırlıdır.', 420, 359, 'adet', -128, 197, true, false, 'approved', null, null, 0, false, null, null, 75, 2, 1),
  ('antakya-3', 2, 'Nar ekşisi 2 al 1 öde', 'Yerel üretim, katkısız nar ekşisi. Stoklarla sınırlı.', null, null, null, -102, 317, true, false, 'approved', null, null, 0, false, null, null, 63, 1, 1),
  ('antakya-3', 3, 'Toz deterjan 6 kg', 'Tüm markalarda geçerli.', 520, 429, 'adet', -50, 249, true, false, 'approved', null, null, 0, false, null, null, 54, 1, 1),
  ('antakya-4', 1, 'Kot pantolon', 'Tüm bedenler mevcut.', 1200, 899, 'adet', -77, 448, true, false, 'approved', null, null, 0, false, null, null, 43, 1, 1),
  ('antakya-4', 2, 'Spor ayakkabı', 'Yürüyüş ve koşu modelleri.', 2400, 1890, 'çift', -274, 253, true, false, 'approved', null, null, 0, false, null, null, 177, 7, 4),
  ('antakya-4', 3, 'Triko kazak', 'Yün karışımlı, 5 renk.', 890, 690, 'adet', -209, 397, true, false, 'approved', null, null, 0, false, null, null, 125, 3, 2),
  ('antakya-4', 4, 'Kadın bot', 'Hakiki deri, su geçirmez taban.', 1900, 1490, 'çift', 24, 408, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('antakya-4', 5, 'Gömleklerde 2. ürün %50', 'Ucuz olan üründe geçerlidir.', null, null, null, 96, 384, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('antakya-6', 1, 'Defne sabunu 6''lı', 'Hatay defne sabunu, el yapımı.', 360, 280, 'paket', -248, 250, true, false, 'approved', null, 'sponsored', 1, false, null, null, 184, 7, 7),
  ('antakya-6', 2, 'Saç + sakal', 'Hafta içi 10:00-16:00 arası.', 400, 320, 'hizmet', -145, 451, true, false, 'approved', null, null, 0, false, null, null, 108, 4, 2),
  ('antakya-6', 3, 'Parfümde 2. ürün %40', 'Tüm parfüm ve deodorantlarda.', null, null, null, -888, -456, true, false, 'approved', null, null, 0, false, null, null, 257, 17, 5),
  ('antakya-6', 4, 'Fön + bakım', 'Keratin bakım dahil.', 500, 400, 'hizmet', -624, -288, true, false, 'approved', null, null, 0, false, null, null, 266, 15, 13),
  ('antakya-6', 5, 'Cilt bakım seti', 'Temizleyici, tonik ve nemlendirici.', 1300, 990, 'set', -912, -576, true, false, 'approved', null, null, 0, false, null, null, 243, 5, 6),
  ('iskenderun-1', 1, 'Serpme kahvaltı 4 kişilik', 'Hatay usulü serpme kahvaltı, sınırsız çay.', 1600, 1350, 'masa', -208, 374, true, false, 'approved', null, null, 0, false, null, null, 97, 2, 3),
  ('iskenderun-1', 2, 'Öğle menüsü', 'Çorba + ana yemek + ayran. 11:30-15:00 arası.', 320, 260, 'menü', -624, -288, true, false, 'approved', null, null, 0, false, null, null, 130, 4, 3),
  ('iskenderun-1', 3, 'Paket serviste %15 indirim', 'Telefonla verilen siparişlerde geçerlidir.', null, null, null, -202, 63, true, false, 'approved', null, null, 0, false, null, null, 83, 4, 3),
  ('iskenderun-2', 1, 'Narenciye kasası 5 kg', 'Portakal ve mandalina karışık kasa.', 180, 140, 'kasa', -226, 415, true, false, 'approved', null, null, 0, false, null, null, 242, 16, 9),
  ('iskenderun-2', 2, 'Kebaplık zırh kıyma', 'Zırhla çekilmiş, Antakya kebabına uygun.', 850, 760, 'kg', -73, 308, true, false, 'approved', null, null, 0, false, null, null, 47, 2, 1),
  ('iskenderun-3', 1, 'Künefe porsiyon', 'Hatay peyniriyle, sıcak servis.', 220, 179, 'porsiyon', -155, 447, true, false, 'approved', null, 'sponsored', 0, false, null, null, 129, 4, 3),
  ('iskenderun-3', 2, 'Haytalı 2 al 1 öde', 'Gül suyu ve dondurmalı.', null, null, null, 120, 288, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('iskenderun-3', 3, 'Kaytaz böreği 10''lu', 'Sabah 8''e kadar sıcak.', 200, 160, 'paket', -552, -432, true, false, 'approved', null, null, 0, false, null, null, 113, 2, 2),
  ('iskenderun-3', 4, 'Simit 5 al 4 öde', 'Susamlı Antakya simidi.', null, null, null, -648, -528, true, false, 'approved', null, null, 0, false, null, null, 138, 2, 6),
  ('iskenderun-4', 1, 'Bluetooth kulaklık', 'Gürültü engelleme, 24 saat pil.', 1800, 1399, 'adet', -33, 460, true, false, 'approved', null, null, 0, false, null, null, 44, 1, 2),
  ('iskenderun-4', 2, 'Powerbank 10.000 mAh', 'Çift çıkışlı.', 1100, 849, 'adet', -41, 137, true, false, 'approved', null, null, 0, false, null, null, 51, 2, 2),
  ('iskenderun-4', 3, 'Hızlı şarj adaptörü 20W', 'Garantili.', 650, 499, 'adet', -720, -576, true, false, 'approved', null, null, 0, false, null, null, 100, 3, 4),
  ('iskenderun-5', 1, 'Sezon sonu montlarda %30', 'Tüm kadın ve erkek montlarda geçerli.', null, null, null, -68, 163, true, false, 'approved', null, null, 0, false, null, null, 36, 1, 1),
  ('iskenderun-5', 2, 'Kadın bot', 'Hakiki deri, su geçirmez taban.', 1900, 1490, 'çift', -145, 471, true, false, 'approved', null, null, 0, false, null, null, 68, 2, 2),
  ('iskenderun-5', 3, 'Triko kazak', 'Yün karışımlı, 5 renk.', 890, 690, 'adet', -233, 414, true, false, 'approved', null, null, 0, false, null, null, 111, 5, 3),
  ('iskenderun-5', 4, 'Çocuk eşofman takımı', '4-14 yaş.', 650, 499, 'takım', -936, -816, true, false, 'approved', null, null, 0, false, null, null, 95, 4, 2),
  ('iskenderun-5', 5, 'Gömleklerde 2. ürün %50', 'Ucuz olan üründe geçerlidir.', null, null, null, -504, -288, true, false, 'approved', null, null, 0, false, null, null, 144, 5, 8),
  ('iskenderun-6', 1, 'Cilt bakım seti', 'Temizleyici, tonik ve nemlendirici.', 1300, 990, 'set', -648, -48, true, false, 'approved', null, null, 0, false, null, null, 314, 17, 12),
  ('iskenderun-6', 2, 'Saç + sakal', 'Hafta içi 10:00-16:00 arası.', 400, 320, 'hizmet', -456, 24, true, false, 'approved', null, null, 0, false, null, null, 265, 9, 14),
  ('iskenderun-6', 3, 'Defne sabunu 6''lı', 'Hatay defne sabunu, el yapımı.', 360, 280, 'paket', -672, 144, true, false, 'approved', null, null, 0, false, null, null, 551, 35, 32),
  ('defne-1', 1, 'Öğle menüsü', 'Çorba + ana yemek + ayran. 11:30-15:00 arası.', 320, 260, 'menü', -30, 504, true, false, 'approved', null, null, 0, false, null, null, 17, 1, 0),
  ('defne-1', 2, 'Dürüm döner', 'Lavaş veya tombik ekmek.', 220, 180, 'adet', -696, -288, true, false, 'approved', null, null, 0, false, null, null, 140, 7, 6),
  ('defne-2', 1, 'Nar ekşisi 2 al 1 öde', 'Yerel üretim, katkısız nar ekşisi. Stoklarla sınırlı.', null, null, null, -152, 463, true, false, 'approved', null, null, 0, false, null, null, 73, 2, 4),
  ('defne-2', 2, 'Toz şeker 5 kg', 'Hafta boyunca geçerli.', 210, 179, 'paket', 144, 384, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('defne-2', 3, 'Hatay sızma zeytinyağı 2 L', 'Soğuk sıkım, bu sezon hasadı.', 780, 659, 'şişe', -648, -360, true, false, 'approved', null, null, 0, false, null, null, 162, 8, 5),
  ('defne-2', 4, 'Bakliyat haftası: bulgur ve mercimekte %20', 'Pilavlık bulgur, köftelik bulgur ve kırmızı mercimek.', null, null, null, -672, -336, true, false, 'approved', null, null, 0, false, null, null, 245, 14, 6),
  ('defne-2', 5, 'Ayçiçek yağı 5 L', 'Kişi başı 2 adet ile sınırlıdır.', 420, 359, 'adet', -696, -552, true, false, 'approved', null, null, 0, false, null, null, 70, 1, 2),
  ('defne-3', 1, 'Doğum günü pastalarında %20', 'En az 1 gün önceden sipariş verilmelidir.', null, null, null, -277, 160, true, false, 'approved', null, null, 0, false, null, null, 147, 7, 7),
  ('defne-3', 2, 'Taş fırın ekmek', 'Odun ateşinde, sabah 7''de çıkıyor.', 15, 12, 'adet', 48, 408, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('defne-3', 3, 'Peynirli kömbe', 'Antakya usulü, kutusu.', 240, 199, 'kutu', -53, 295, true, false, 'approved', null, null, 0, false, null, null, 39, 2, 0),
  ('defne-3', 4, 'Kaytaz böreği 10''lu', 'Sabah 8''e kadar sıcak.', 200, 160, 'paket', 120, 480, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('defne-3', 5, 'Simit 5 al 4 öde', 'Susamlı Antakya simidi.', null, null, null, -552, -288, true, false, 'approved', null, null, 0, false, null, null, 146, 4, 3),
  ('defne-4', 1, 'Narenciye kasası 5 kg', 'Portakal ve mandalina karışık kasa.', 180, 140, 'kasa', -130, 61, true, false, 'approved', null, null, 0, false, null, null, 132, 4, 4),
  ('defne-4', 2, 'Kebaplık zırh kıyma', 'Zırhla çekilmiş, Antakya kebabına uygun.', 850, 760, 'kg', 120, 288, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('dortyol-1', 1, 'Kuzu pirzola', 'Yerli kuzu, porsiyonluk kesim.', 1150, 990, 'kg', -196, 338, true, false, 'approved', null, null, 0, false, null, null, 200, 11, 9),
  ('dortyol-1', 2, 'Narenciye kasası 5 kg', 'Portakal ve mandalina karışık kasa.', 180, 140, 'kasa', -264, 440, true, false, 'approved', null, null, 0, false, null, null, 264, 6, 11),
  ('dortyol-1', 3, 'Kebaplık zırh kıyma', 'Zırhla çekilmiş, Antakya kebabına uygun.', 850, 760, 'kg', 120, 360, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('dortyol-2', 1, 'Paket serviste %15 indirim', 'Telefonla verilen siparişlerde geçerlidir.', null, null, null, -145, 420, true, false, 'approved', null, null, 0, false, null, null, 94, 5, 5),
  ('dortyol-2', 2, 'Öğle menüsü', 'Çorba + ana yemek + ayran. 11:30-15:00 arası.', 320, 260, 'menü', -254, 306, true, false, 'approved', null, null, 0, false, null, null, 141, 4, 3),
  ('dortyol-2', 3, 'Oruk + humus menüsü', 'Yanında acılı ezme ve içecek.', 380, 320, 'menü', -192, 127, true, false, 'approved', null, null, 0, false, null, null, 83, 5, 3),
  ('dortyol-2', 4, 'Dürüm döner', 'Lavaş veya tombik ekmek.', 220, 180, 'adet', -720, -360, true, false, 'approved', null, null, 0, false, null, null, 131, 4, 6),
  ('dortyol-2', 5, 'Öğle saati fırsatı: lahmacun + ayran', 'Sadece bugün öğle saatlerinde.', 200, 139, 'menü', -2, 4, true, false, 'approved', null, null, 0, true, 40, 18, 9, 0, 0),
  ('dortyol-3', 1, 'Rize çayı 1 kg', 'Siyah çay, 1 kg paket.', 360, 299, 'paket', -77, 410, true, false, 'approved', null, 'featured', 3, false, null, null, 43, 1, 2),
  ('dortyol-3', 2, 'Bakliyat haftası: bulgur ve mercimekte %20', 'Pilavlık bulgur, köftelik bulgur ve kırmızı mercimek.', null, null, null, -293, 474, true, false, 'approved', null, null, 0, false, null, null, 245, 6, 8),
  ('dortyol-4', 1, 'Gömleklerde 2. ürün %50', 'Ucuz olan üründe geçerlidir.', null, null, null, -176, 150, true, false, 'approved', null, null, 0, false, null, null, 101, 2, 4),
  ('dortyol-4', 2, 'Kot pantolon', 'Tüm bedenler mevcut.', 1200, 899, 'adet', -129, 345, true, false, 'approved', null, null, 0, false, null, null, 78, 2, 2),
  ('kirikhan-1', 1, 'Haytalı 2 al 1 öde', 'Gül suyu ve dondurmalı.', null, null, null, -197, 293, true, false, 'approved', null, null, 0, false, null, null, 63, 3, 2),
  ('kirikhan-1', 2, 'Doğum günü pastalarında %20', 'En az 1 gün önceden sipariş verilmelidir.', null, null, null, -163, 412, true, false, 'approved', null, null, 0, false, null, null, 36, 1, 1),
  ('kirikhan-1', 3, 'Fırından yeni çıktı: künefe %25', 'İlk 30 porsiyonla sınırlı.', 220, 165, 'porsiyon', -1, 4, true, false, 'approved', null, null, 0, true, 25, 6, 3, 0, 0),
  ('kirikhan-2', 1, 'Yeşillik demeti 3 al 2 öde', 'Maydanoz, nane, roka ve tere.', null, null, null, -203, 346, true, false, 'approved', null, null, 0, false, null, null, 207, 11, 6),
  ('kirikhan-2', 2, 'Narenciye kasası 5 kg', 'Portakal ve mandalina karışık kasa.', 180, 140, 'kasa', -172, 411, true, false, 'approved', null, null, 0, false, null, null, 83, 5, 4),
  ('kirikhan-2', 3, 'Kuzu pirzola', 'Yerli kuzu, porsiyonluk kesim.', 1150, 990, 'kg', -816, -456, true, false, 'approved', null, null, 0, false, null, null, 250, 6, 6),
  ('kirikhan-3', 1, 'Öğle menüsü', 'Çorba + ana yemek + ayran. 11:30-15:00 arası.', 320, 260, 'menü', -86, 414, true, false, 'approved', null, 'featured', 6, false, null, null, 28, 1, 1),
  ('kirikhan-3', 2, 'Serpme kahvaltı 4 kişilik', 'Hatay usulü serpme kahvaltı, sınırsız çay.', 1600, 1350, 'masa', -176, 223, true, false, 'approved', null, null, 0, false, null, null, 55, 2, 2),
  ('kirikhan-3', 3, 'Künefe + çay', 'Masaya servis, hafta içi geçerli.', 240, 199, 'porsiyon', -233, 420, true, false, 'approved', null, null, 0, false, null, null, 98, 2, 3),
  ('kirikhan-3', 4, 'Tepsi kebabı 2 kişilik', 'Közlenmiş domates ve biberle.', 900, 749, 'tepsi', -672, -384, true, false, 'approved', null, null, 0, false, null, null, 98, 6, 3),
  ('kirikhan-3', 5, 'Öğle saati fırsatı: lahmacun + ayran', 'Sadece bugün öğle saatlerinde.', 200, 139, 'menü', -1, 2, true, false, 'approved', null, null, 0, true, 30, 13, 12, 0, 0),
  ('kirikhan-4', 1, 'Ekran değişimi işçiliğinde %25', 'Tüm marka telefonlarda, aynı gün teslim.', null, null, null, -40, 293, true, false, 'approved', null, null, 0, false, null, null, 25, 0, 1),
  ('kirikhan-4', 2, 'Akıllı saat', 'Nabız ve uyku takibi.', 3200, 2599, 'adet', -35, 212, true, false, 'approved', null, null, 0, false, null, null, 32, 1, 1),
  ('kirikhan-5', 1, 'Manikür & pedikür', 'Kalıcı oje hariç.', 700, 550, 'hizmet', -456, 72, true, false, 'approved', null, null, 0, false, null, null, 148, 3, 4),
  ('kirikhan-5', 2, 'Defne sabunu 6''lı', 'Hatay defne sabunu, el yapımı.', 360, 280, 'paket', -696, 216, true, false, 'approved', null, null, 0, false, null, null, 205, 5, 6),
  ('kirikhan-5', 3, 'Saç + sakal', 'Hafta içi 10:00-16:00 arası.', 400, 320, 'hizmet', -408, 144, true, false, 'approved', null, null, 0, false, null, null, 139, 9, 6),
  ('reyhanli-1', 1, 'Simit 5 al 4 öde', 'Susamlı Antakya simidi.', null, null, null, -127, 391, true, false, 'approved', null, null, 0, false, null, null, 55, 2, 2),
  ('reyhanli-1', 2, 'Kaytaz böreği 10''lu', 'Sabah 8''e kadar sıcak.', 200, 160, 'paket', -816, -600, true, false, 'approved', null, null, 0, false, null, null, 115, 2, 4),
  ('reyhanli-1', 3, 'Taş fırın ekmek', 'Odun ateşinde, sabah 7''de çıkıyor.', 15, 12, 'adet', 96, 336, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('reyhanli-2', 1, 'Ayçiçek yağı 5 L', 'Kişi başı 2 adet ile sınırlıdır.', 420, 359, 'adet', -25, 254, true, false, 'approved', null, 'featured', 4, false, null, null, 29, 1, 0),
  ('reyhanli-2', 2, 'Rize çayı 1 kg', 'Siyah çay, 1 kg paket.', 360, 299, 'paket', -249, 385, true, false, 'approved', null, null, 0, false, null, null, 163, 6, 8),
  ('reyhanli-2', 3, 'Nar ekşisi 2 al 1 öde', 'Yerel üretim, katkısız nar ekşisi. Stoklarla sınırlı.', null, null, null, -84, 339, true, false, 'approved', null, null, 0, false, null, null, 47, 1, 1),
  ('reyhanli-2', 4, 'Bakliyat haftası: bulgur ve mercimekte %20', 'Pilavlık bulgur, köftelik bulgur ve kırmızı mercimek.', null, null, null, 120, 408, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('reyhanli-2', 5, 'Son 2 saat: sıcak ekmek 3 al 2 öde', 'Raftaki ekmekler bitene kadar.', null, null, null, -1, 2, true, false, 'approved', null, null, 0, true, null, null, 14, 0, 0),
  ('reyhanli-3', 1, 'Çeyiz paketlerinde %15', 'Paket içeriği mağazada belirlenir.', null, null, null, -81, 67, true, false, 'approved', null, null, 0, false, null, null, 25, 1, 0),
  ('reyhanli-3', 2, 'Banyo paspas seti', 'Kaymaz taban, 3 parça.', 450, 349, 'set', -170, 322, true, false, 'approved', null, null, 0, false, null, null, 43, 2, 2),
  ('reyhanli-3', 3, 'Tencere seti 7 parça', 'Granit kaplama.', 3200, 2590, 'set', 48, 240, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('reyhanli-3', 4, 'Bakır cezve', 'Hatay işi dövme bakır.', 750, 590, 'adet', 120, 432, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('reyhanli-3', 5, 'Nevresim takımı çift kişilik', '%100 pamuk ranforce.', 1400, 1090, 'takım', 144, 456, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('reyhanli-4', 1, 'Dürüm döner', 'Lavaş veya tombik ekmek.', 220, 180, 'adet', -226, 198, true, false, 'approved', null, null, 0, false, null, null, 87, 5, 3),
  ('reyhanli-4', 2, 'Oruk + humus menüsü', 'Yanında acılı ezme ve içecek.', 380, 320, 'menü', -84, 354, true, false, 'approved', null, null, 0, false, null, null, 38, 2, 2),
  ('reyhanli-4', 3, 'Serpme kahvaltı 4 kişilik', 'Hatay usulü serpme kahvaltı, sınırsız çay.', 1600, 1350, 'masa', -144, 104, true, false, 'approved', null, null, 0, false, null, null, 59, 1, 1),
  ('reyhanli-5', 1, 'Çocuk eşofman takımı', '4-14 yaş.', 650, 499, 'takım', -576, 192, true, false, 'approved', null, null, 0, false, null, null, 233, 9, 6),
  ('reyhanli-5', 2, 'Triko kazak', 'Yün karışımlı, 5 renk.', 890, 690, 'adet', -456, -48, true, false, 'approved', null, null, 0, false, null, null, 177, 8, 5),
  ('reyhanli-5', 3, 'Kot pantolon', 'Tüm bedenler mevcut.', 1200, 899, 'adet', -720, 96, true, false, 'approved', null, null, 0, false, null, null, 326, 10, 14),
  ('reyhanli-5', 4, 'Gömleklerde 2. ürün %50', 'Ucuz olan üründe geçerlidir.', null, null, null, -576, 48, true, false, 'approved', null, null, 0, false, null, null, 261, 10, 15),
  ('reyhanli-5', 5, 'Kadın bot', 'Hakiki deri, su geçirmez taban.', 1900, 1490, 'çift', -432, 168, true, false, 'approved', null, null, 0, false, null, null, 131, 3, 5),
  ('samandag-1', 1, 'Öğle menüsü', 'Çorba + ana yemek + ayran. 11:30-15:00 arası.', 320, 260, 'menü', -307, 491, true, false, 'approved', null, null, 0, false, null, null, 299, 8, 9),
  ('samandag-1', 2, 'Türk kahvesi yanına tatlı ikramı', 'Her Türk kahvesi siparişinde.', null, null, null, 72, 240, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('samandag-1', 3, 'Paket serviste %15 indirim', 'Telefonla verilen siparişlerde geçerlidir.', null, null, null, -56, 80, true, false, 'approved', null, null, 0, false, null, null, 69, 2, 2),
  ('samandag-2', 1, 'Gömleklerde 2. ürün %50', 'Ucuz olan üründe geçerlidir.', null, null, null, -203, 516, true, false, 'approved', null, null, 0, false, null, null, 133, 6, 3),
  ('samandag-2', 2, 'Çocuk eşofman takımı', '4-14 yaş.', 650, 499, 'takım', -92, 232, true, false, 'approved', null, null, 0, false, null, null, 92, 2, 2),
  ('samandag-2', 3, 'Kadın bot', 'Hakiki deri, su geçirmez taban.', 1900, 1490, 'çift', -504, -384, true, false, 'approved', null, null, 0, false, null, null, 99, 3, 3),
  ('samandag-2', 4, 'Spor ayakkabı', 'Yürüyüş ve koşu modelleri.', 2400, 1890, 'çift', -816, -576, true, false, 'approved', null, null, 0, false, null, null, 121, 6, 3),
  ('samandag-3', 1, 'Salçalık biber', 'Kış hazırlığı için çuval fiyatı da sorunuz.', 45, 32, 'kg', -235, 312, true, false, 'approved', null, 'sponsored', 2, false, null, null, 158, 4, 7),
  ('samandag-3', 2, 'Kebaplık zırh kıyma', 'Zırhla çekilmiş, Antakya kebabına uygun.', 850, 760, 'kg', -145, 443, true, false, 'approved', null, null, 0, false, null, null, 78, 5, 2),
  ('samandag-3', 3, 'Tavuk but', 'Günlük taze.', 175, 139, 'kg', -552, -216, true, false, 'approved', null, null, 0, false, null, null, 179, 5, 8),
  ('samandag-3', 4, 'Yeşillik demeti 3 al 2 öde', 'Maydanoz, nane, roka ve tere.', null, null, null, -792, -480, true, false, 'approved', null, null, 0, false, null, null, 135, 5, 5),
  ('samandag-3', 5, 'Dana kıyma', 'Günlük çekilir, yağ oranı %15.', 790, 690, 'kg', -648, -216, true, false, 'approved', null, null, 0, false, null, null, 196, 6, 11),
  ('samandag-4', 1, 'Manikür & pedikür', 'Kalıcı oje hariç.', 700, 550, 'hizmet', -132, 396, false, false, 'approved', null, null, 0, false, null, null, 49, 1, 2),
  ('samandag-4', 2, 'Cilt bakım seti', 'Temizleyici, tonik ve nemlendirici.', 1300, 990, 'set', -552, -288, true, false, 'approved', null, null, 0, false, null, null, 76, 4, 3),
  ('samandag-4', 3, 'Saç + sakal', 'Hafta içi 10:00-16:00 arası.', 400, 320, 'hizmet', -576, -264, true, false, 'approved', null, null, 0, false, null, null, 115, 8, 6),
  ('samandag-4', 4, 'Defne sabunu 6''lı', 'Hatay defne sabunu, el yapımı.', 360, 280, 'paket', 144, 336, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('samandag-4', 5, 'Parfümde 2. ürün %40', 'Tüm parfüm ve deodorantlarda.', null, null, null, 120, 504, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('samandag-5', 1, 'Simit 5 al 4 öde', 'Susamlı Antakya simidi.', null, null, null, -289, 258, true, false, 'approved', null, null, 0, false, null, null, 116, 7, 3),
  ('samandag-5', 2, 'Kaytaz böreği 10''lu', 'Sabah 8''e kadar sıcak.', 200, 160, 'paket', -230, 248, true, false, 'approved', null, null, 0, false, null, null, 100, 4, 2),
  ('samandag-5', 3, 'Haytalı 2 al 1 öde', 'Gül suyu ve dondurmalı.', null, null, null, -504, -360, true, false, 'approved', null, null, 0, false, null, null, 63, 1, 3),
  ('samandag-5', 4, 'Künefe porsiyon', 'Hatay peyniriyle, sıcak servis.', 220, 179, 'porsiyon', -600, -312, true, false, 'approved', null, null, 0, false, null, null, 189, 7, 5),
  ('samandag-5', 5, 'Taş fırın ekmek', 'Odun ateşinde, sabah 7''de çıkıyor.', 15, 12, 'adet', -600, -480, true, false, 'approved', null, null, 0, false, null, null, 56, 1, 2),
  ('arsuz-1', 1, 'Türk kahvesi yanına tatlı ikramı', 'Her Türk kahvesi siparişinde.', null, null, null, -204, 255, true, false, 'approved', null, null, 0, false, null, null, 148, 3, 7),
  ('arsuz-1', 2, 'Tepsi kebabı 2 kişilik', 'Közlenmiş domates ve biberle.', 900, 749, 'tepsi', -960, -528, true, false, 'approved', null, null, 0, false, null, null, 181, 10, 4),
  ('arsuz-1', 3, 'Künefe + çay', 'Masaya servis, hafta içi geçerli.', 240, 199, 'porsiyon', -299, 64, true, false, 'approved', null, null, 0, false, null, null, 194, 12, 8),
  ('arsuz-2', 1, 'Bakliyat haftası: bulgur ve mercimekte %20', 'Pilavlık bulgur, köftelik bulgur ve kırmızı mercimek.', null, null, null, -279, 432, true, false, 'approved', null, null, 0, false, null, null, 254, 7, 7),
  ('arsuz-2', 2, 'Toz deterjan 6 kg', 'Tüm markalarda geçerli.', 520, 429, 'adet', -247, 180, true, false, 'approved', null, null, 0, false, null, null, 154, 4, 6),
  ('arsuz-2', 3, 'Toz şeker 5 kg', 'Hafta boyunca geçerli.', 210, 179, 'paket', -135, 233, true, false, 'approved', null, null, 0, false, null, null, 79, 2, 1),
  ('arsuz-2', 4, 'Kahvaltılık peynir', 'Sürk, çökelek ve tel peynir dahil.', 420, 360, 'kg', 120, 552, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('arsuz-2', 5, 'Ayçiçek yağı 5 L', 'Kişi başı 2 adet ile sınırlıdır.', 420, 359, 'adet', 24, 504, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('arsuz-2', 6, 'Son 2 saat: sıcak ekmek 3 al 2 öde', 'Raftaki ekmekler bitene kadar.', null, null, null, -2, 4, true, false, 'approved', null, null, 0, true, null, null, 14, 0, 0),
  ('arsuz-3', 1, 'Tavuk but', 'Günlük taze.', 175, 139, 'kg', -76, 66, true, false, 'approved', null, null, 0, false, null, null, 29, 0, 1),
  ('arsuz-3', 2, 'Kebaplık zırh kıyma', 'Zırhla çekilmiş, Antakya kebabına uygun.', 850, 760, 'kg', -305, 98, true, false, 'approved', null, null, 0, false, null, null, 130, 7, 7),
  ('arsuz-4', 1, 'Akıllı saat', 'Nabız ve uyku takibi.', 3200, 2599, 'adet', -130, 295, true, false, 'approved', null, null, 0, false, null, null, 79, 4, 4),
  ('arsuz-4', 2, 'Hızlı şarj adaptörü 20W', 'Garantili.', 650, 499, 'adet', 48, 288, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('arsuz-4', 3, 'Bluetooth kulaklık', 'Gürültü engelleme, 24 saat pil.', 1800, 1399, 'adet', 72, 288, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('arsuz-5', 1, 'Oto yıkama iç-dış', 'Hafta içi geçerli.', 450, 350, 'araç', -256, 62, true, false, 'approved', null, null, 0, false, null, null, 85, 2, 2),
  ('arsuz-5', 2, 'Halı yıkama', 'Ücretsiz alım ve teslim.', 60, 45, 'm²', -85, 86, true, false, 'approved', null, 'featured', 5, false, null, null, 51, 2, 1),
  ('arsuz-5', 3, 'Klima bakımı', 'İç ve dış ünite temizliği.', 900, 700, 'cihaz', -49, 55, true, false, 'approved', null, null, 0, false, null, null, 32, 1, 1),
  ('payas-1', 1, 'Tepsi kebabı 2 kişilik', 'Közlenmiş domates ve biberle.', 900, 749, 'tepsi', -171, 493, true, false, 'approved', null, null, 0, false, null, null, 92, 5, 5),
  ('payas-1', 2, 'Oruk + humus menüsü', 'Yanında acılı ezme ve içecek.', 380, 320, 'menü', -34, 49, true, false, 'approved', null, null, 0, false, null, null, 27, 1, 0),
  ('payas-2', 1, 'Bakliyat haftası: bulgur ve mercimekte %20', 'Pilavlık bulgur, köftelik bulgur ve kırmızı mercimek.', null, null, null, -171, 412, true, false, 'approved', null, null, 0, false, null, null, 142, 4, 4),
  ('payas-2', 2, 'Ayçiçek yağı 5 L', 'Kişi başı 2 adet ile sınırlıdır.', 420, 359, 'adet', -171, 423, true, false, 'approved', null, null, 0, false, null, null, 106, 3, 4),
  ('payas-3', 1, 'Sezon sonu montlarda %30', 'Tüm kadın ve erkek montlarda geçerli.', null, null, null, -66, 52, true, false, 'approved', null, null, 0, false, null, null, 56, 1, 1),
  ('payas-3', 2, 'Çocuk eşofman takımı', '4-14 yaş.', 650, 499, 'takım', -696, -432, true, false, 'approved', null, null, 0, false, null, null, 251, 11, 9),
  ('payas-3', 3, 'Kadın bot', 'Hakiki deri, su geçirmez taban.', 1900, 1490, 'çift', -102, 218, true, false, 'approved', null, null, 0, false, null, null, 45, 2, 1),
  ('payas-3', 4, 'Triko kazak', 'Yün karışımlı, 5 renk.', 890, 690, 'adet', -696, -408, true, false, 'approved', null, null, 0, false, null, null, 195, 8, 10),
  ('altinozu-1', 1, 'Toz şeker 5 kg', 'Hafta boyunca geçerli.', 210, 179, 'paket', -293, 258, true, false, 'pending', null, null, 0, false, null, null, 280, 12, 13),
  ('altinozu-1', 2, 'Bakliyat haftası: bulgur ve mercimekte %20', 'Pilavlık bulgur, köftelik bulgur ve kırmızı mercimek.', null, null, null, -253, 125, true, false, 'approved', null, null, 0, false, null, null, 227, 12, 12),
  ('altinozu-1', 3, 'Hatay sızma zeytinyağı 2 L', 'Soğuk sıkım, bu sezon hasadı.', 780, 659, 'şişe', 120, 504, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('altinozu-2', 1, 'Kerebiç', 'Köpüğüyle birlikte, kutu fiyatıdır.', 650, 549, 'kg', -181, 245, true, false, 'approved', null, null, 0, false, null, null, 215, 12, 6),
  ('altinozu-2', 2, 'Taş fırın ekmek', 'Odun ateşinde, sabah 7''de çıkıyor.', 15, 12, 'adet', 48, 264, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('altinozu-2', 3, 'Fırından yeni çıktı: künefe %25', 'İlk 30 porsiyonla sınırlı.', 220, 165, 'porsiyon', -2, 4, true, false, 'approved', null, null, 0, true, 25, 10, 16, 0, 0),
  ('altinozu-3', 1, 'Cilt bakım seti', 'Temizleyici, tonik ve nemlendirici.', 1300, 990, 'set', -226, 229, true, false, 'approved', null, null, 0, false, null, null, 130, 3, 3),
  ('altinozu-3', 2, 'Saç + sakal', 'Hafta içi 10:00-16:00 arası.', 400, 320, 'hizmet', -96, 227, true, false, 'approved', null, null, 0, false, null, null, 74, 3, 2),
  ('altinozu-3', 3, 'Parfümde 2. ürün %40', 'Tüm parfüm ve deodorantlarda.', null, null, null, -246, 53, true, false, 'approved', null, null, 0, false, null, null, 115, 2, 5),
  ('belen-1', 1, 'Türk kahvesi yanına tatlı ikramı', 'Her Türk kahvesi siparişinde.', null, null, null, -289, 156, true, false, 'approved', null, null, 0, false, null, null, 159, 9, 6),
  ('belen-1', 2, 'Öğle menüsü', 'Çorba + ana yemek + ayran. 11:30-15:00 arası.', 320, 260, 'menü', -200, 278, true, false, 'approved', null, null, 0, false, null, null, 213, 9, 9),
  ('belen-2', 1, 'Salçalık biber', 'Kış hazırlığı için çuval fiyatı da sorunuz.', 45, 32, 'kg', -63, 489, true, false, 'approved', null, null, 0, false, null, null, 19, 1, 1),
  ('belen-2', 2, 'Yeşillik demeti 3 al 2 öde', 'Maydanoz, nane, roka ve tere.', null, null, null, -106, 487, true, false, 'approved', null, null, 0, false, null, null, 54, 3, 1),
  ('belen-2', 3, 'Kuzu pirzola', 'Yerli kuzu, porsiyonluk kesim.', 1150, 990, 'kg', -85, 320, true, false, 'approved', null, null, 0, false, null, null, 50, 2, 1),
  ('belen-3', 1, 'Saksı orkide', 'Çift dallı.', 650, 520, 'adet', -248, 496, true, false, 'approved', null, null, 0, false, null, null, 193, 7, 6),
  ('belen-3', 2, 'Buketlerde %20', 'Aynı gün teslim.', null, null, null, -222, 409, true, false, 'approved', null, null, 0, false, null, null, 146, 7, 4),
  ('belen-4', 1, 'Tencere seti 7 parça', 'Granit kaplama.', 3200, 2590, 'set', -202, 151, true, false, 'approved', null, null, 0, false, null, null, 86, 2, 3),
  ('belen-4', 2, 'Çeyiz paketlerinde %15', 'Paket içeriği mağazada belirlenir.', null, null, null, -146, 97, true, false, 'approved', null, null, 0, false, null, null, 91, 2, 4),
  ('belen-4', 3, 'Nevresim takımı çift kişilik', '%100 pamuk ranforce.', 1400, 1090, 'takım', 120, 360, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('erzin-1', 1, 'Künefe + çay', 'Masaya servis, hafta içi geçerli.', 240, 199, 'porsiyon', -28, 148, true, false, 'approved', null, null, 0, false, null, null, 31, 1, 1),
  ('erzin-1', 2, 'Öğle menüsü', 'Çorba + ana yemek + ayran. 11:30-15:00 arası.', 320, 260, 'menü', -77, 340, true, false, 'approved', null, null, 0, false, null, null, 51, 3, 1),
  ('erzin-1', 3, 'Tepsi kebabı 2 kişilik', 'Közlenmiş domates ve biberle.', 900, 749, 'tepsi', -936, -576, true, false, 'approved', null, null, 0, false, null, null, 298, 17, 15),
  ('erzin-2', 1, 'Nar ekşisi 2 al 1 öde', 'Yerel üretim, katkısız nar ekşisi. Stoklarla sınırlı.', null, null, null, -135, 128, true, false, 'approved', null, null, 0, false, null, null, 73, 4, 2),
  ('erzin-2', 2, 'Toz deterjan 6 kg', 'Tüm markalarda geçerli.', 520, 429, 'adet', -194, 147, true, false, 'approved', null, null, 0, false, null, null, 156, 9, 4),
  ('erzin-2', 3, 'Toz şeker 5 kg', 'Hafta boyunca geçerli.', 210, 179, 'paket', -126, 445, true, false, 'approved', null, null, 0, false, null, null, 78, 2, 2),
  ('erzin-2', 4, 'Bakliyat haftası: bulgur ve mercimekte %20', 'Pilavlık bulgur, köftelik bulgur ve kırmızı mercimek.', null, null, null, 144, 576, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('erzin-3', 1, 'Narenciye kasası 5 kg', 'Portakal ve mandalina karışık kasa.', 180, 140, 'kasa', -193, 152, true, false, 'approved', null, null, 0, false, null, null, 43, 2, 1),
  ('erzin-3', 2, 'Kuzu pirzola', 'Yerli kuzu, porsiyonluk kesim.', 1150, 990, 'kg', -50, 207, true, false, 'approved', null, null, 0, false, null, null, 24, 1, 1),
  ('erzin-3', 3, 'Tavuk but', 'Günlük taze.', 175, 139, 'kg', 24, 264, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('erzin-3', 4, 'Anlık fırsat: domates kasası', 'Tezgâhta kalan son kasalar.', 160, 99, 'kasa', -2, 3, true, false, 'approved', null, null, 0, true, 20, 0, 13, 0, 0),
  ('erzin-4', 1, 'Powerbank 10.000 mAh', 'Çift çıkışlı.', 1100, 849, 'adet', -255, 351, true, false, 'approved', null, null, 0, false, null, null, 131, 2, 3),
  ('erzin-4', 2, 'Hızlı şarj adaptörü 20W', 'Garantili.', 650, 499, 'adet', -864, -456, true, false, 'approved', null, null, 0, false, null, null, 208, 12, 5),
  ('erzin-4', 3, 'Telefon kılıfı + ekran koruyucu', 'Montaj ücretsiz.', 450, 299, 'set', -504, -384, true, false, 'approved', null, null, 0, false, null, null, 105, 2, 4),
  ('erzin-4', 4, 'Ekran değişimi işçiliğinde %25', 'Tüm marka telefonlarda, aynı gün teslim.', null, null, null, -936, -576, true, false, 'approved', null, null, 0, false, null, null, 302, 12, 15),
  ('hassa-1', 1, 'Peynirli kömbe', 'Antakya usulü, kutusu.', 240, 199, 'kutu', -129, 188, true, false, 'approved', null, null, 0, false, null, null, 74, 3, 2),
  ('hassa-1', 2, 'Kerebiç', 'Köpüğüyle birlikte, kutu fiyatıdır.', 650, 549, 'kg', -60, 173, true, false, 'approved', null, null, 0, false, null, null, 38, 1, 1),
  ('hassa-1', 3, 'Taş fırın ekmek', 'Odun ateşinde, sabah 7''de çıkıyor.', 15, 12, 'adet', -624, -384, true, false, 'approved', null, null, 0, false, null, null, 130, 3, 4),
  ('hassa-1', 4, 'Doğum günü pastalarında %20', 'En az 1 gün önceden sipariş verilmelidir.', null, null, null, 48, 504, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('hassa-2', 1, 'Toz şeker 5 kg', 'Hafta boyunca geçerli.', 210, 179, 'paket', -306, 315, true, false, 'pending', null, null, 0, false, null, null, 180, 9, 6),
  ('hassa-2', 2, 'Rize çayı 1 kg', 'Siyah çay, 1 kg paket.', 360, 299, 'paket', -90, 206, true, false, 'approved', null, null, 0, false, null, null, 46, 3, 1),
  ('hassa-2', 3, 'Bakliyat haftası: bulgur ve mercimekte %20', 'Pilavlık bulgur, köftelik bulgur ve kırmızı mercimek.', null, null, null, -116, 350, true, false, 'approved', null, null, 0, false, null, null, 107, 3, 2),
  ('hassa-2', 4, 'Nar ekşisi 2 al 1 öde', 'Yerel üretim, katkısız nar ekşisi. Stoklarla sınırlı.', null, null, null, -480, -192, true, false, 'approved', null, null, 0, false, null, null, 171, 7, 3),
  ('hassa-2', 5, 'Toz deterjan 6 kg', 'Tüm markalarda geçerli.', 520, 429, 'adet', 48, 384, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('hassa-3', 1, 'Parfümde 2. ürün %40', 'Tüm parfüm ve deodorantlarda.', null, null, null, -243, 391, true, false, 'approved', null, null, 0, false, null, null, 137, 5, 6),
  ('hassa-3', 2, 'Fön + bakım', 'Keratin bakım dahil.', 500, 400, 'hizmet', -83, 133, true, false, 'approved', null, null, 0, false, null, null, 51, 2, 1),
  ('hassa-3', 3, 'Saç + sakal', 'Hafta içi 10:00-16:00 arası.', 400, 320, 'hizmet', -197, 303, true, false, 'approved', null, null, 0, false, null, null, 113, 5, 2),
  ('hassa-3', 4, 'Defne sabunu 6''lı', 'Hatay defne sabunu, el yapımı.', 360, 280, 'paket', -888, -768, true, false, 'approved', null, null, 0, false, null, null, 44, 2, 2),
  ('kumlu-1', 1, 'Toz deterjan 6 kg', 'Tüm markalarda geçerli.', 520, 429, 'adet', -205, 324, true, false, 'approved', null, null, 0, false, null, null, 87, 3, 2),
  ('kumlu-1', 2, 'Ayçiçek yağı 5 L', 'Kişi başı 2 adet ile sınırlıdır.', 420, 359, 'adet', -74, 428, true, false, 'rejected', 'İndirim oranı önceki fiyatla doğrulanamadı; lütfen etiket fotoğrafı ekleyin.', null, 0, false, null, null, 39, 2, 1),
  ('kumlu-1', 3, 'Toz şeker 5 kg', 'Hafta boyunca geçerli.', 210, 179, 'paket', -97, 302, true, false, 'approved', null, null, 0, false, null, null, 82, 4, 3),
  ('kumlu-1', 4, 'Son 2 saat: sıcak ekmek 3 al 2 öde', 'Raftaki ekmekler bitene kadar.', null, null, null, -2, 2, true, false, 'approved', null, null, 0, true, null, null, 9, 0, 0),
  ('kumlu-2', 1, 'Yeşillik demeti 3 al 2 öde', 'Maydanoz, nane, roka ve tere.', null, null, null, -245, 129, true, false, 'approved', null, null, 0, false, null, null, 91, 3, 3),
  ('kumlu-2', 2, 'Narenciye kasası 5 kg', 'Portakal ve mandalina karışık kasa.', 180, 140, 'kasa', -258, 509, true, true, 'approved', null, null, 0, false, null, null, 100, 6, 4),
  ('kumlu-2', 3, 'Salçalık biber', 'Kış hazırlığı için çuval fiyatı da sorunuz.', 45, 32, 'kg', 96, 480, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('kumlu-2', 4, 'Kebaplık zırh kıyma', 'Zırhla çekilmiş, Antakya kebabına uygun.', 850, 760, 'kg', -552, -120, true, false, 'approved', null, null, 0, false, null, null, 170, 10, 10),
  ('kumlu-2', 5, 'Dana kıyma', 'Günlük çekilir, yağ oranı %15.', 790, 690, 'kg', -576, -168, true, false, 'approved', null, null, 0, false, null, null, 146, 4, 5),
  ('kumlu-3', 1, 'Oruk + humus menüsü', 'Yanında acılı ezme ve içecek.', 380, 320, 'menü', -24, 101, true, false, 'approved', null, null, 0, false, null, null, 22, 1, 1),
  ('kumlu-3', 2, 'Paket serviste %15 indirim', 'Telefonla verilen siparişlerde geçerlidir.', null, null, null, -74, 370, true, false, 'approved', null, null, 0, false, null, null, 42, 2, 0),
  ('kumlu-3', 3, 'Dürüm döner', 'Lavaş veya tombik ekmek.', 220, 180, 'adet', -96, 433, true, false, 'approved', null, null, 0, false, null, null, 83, 5, 3),
  ('kumlu-3', 4, 'Serpme kahvaltı 4 kişilik', 'Hatay usulü serpme kahvaltı, sınırsız çay.', 1600, 1350, 'masa', -792, -504, true, false, 'approved', null, null, 0, false, null, null, 217, 12, 7),
  ('yayladagi-1', 1, 'Toz deterjan 6 kg', 'Tüm markalarda geçerli.', 520, 429, 'adet', -257, 374, true, false, 'approved', null, null, 0, false, null, null, 195, 7, 5),
  ('yayladagi-1', 2, 'Kahvaltılık peynir', 'Sürk, çökelek ve tel peynir dahil.', 420, 360, 'kg', 96, 408, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('yayladagi-1', 3, 'Bakliyat haftası: bulgur ve mercimekte %20', 'Pilavlık bulgur, köftelik bulgur ve kırmızı mercimek.', null, null, null, 96, 552, true, false, 'approved', null, null, 0, false, null, null, 0, 0, 0),
  ('yayladagi-2', 1, 'Doğum günü pastalarında %20', 'En az 1 gün önceden sipariş verilmelidir.', null, null, null, -50, 469, true, false, 'approved', null, null, 0, false, null, null, 35, 2, 1),
  ('yayladagi-2', 2, 'Peynirli kömbe', 'Antakya usulü, kutusu.', 240, 199, 'kutu', -75, 125, true, false, 'approved', null, null, 0, false, null, null, 44, 2, 1),
  ('yayladagi-2', 3, 'Simit 5 al 4 öde', 'Susamlı Antakya simidi.', null, null, null, -301, 400, true, false, 'approved', null, null, 0, false, null, null, 181, 6, 7),
  ('yayladagi-2', 4, 'Fırından yeni çıktı: künefe %25', 'İlk 30 porsiyonla sınırlı.', 220, 165, 'porsiyon', -2, 3, true, false, 'approved', null, null, 0, true, 25, 0, 11, 0, 0),
  ('yayladagi-3', 1, 'Dürüm döner', 'Lavaş veya tombik ekmek.', 220, 180, 'adet', -64, 209, true, false, 'approved', null, null, 0, false, null, null, 57, 3, 3),
  ('yayladagi-3', 2, 'Serpme kahvaltı 4 kişilik', 'Hatay usulü serpme kahvaltı, sınırsız çay.', 1600, 1350, 'masa', -29, 121, true, false, 'approved', null, null, 0, false, null, null, 21, 0, 0);

insert into public.campaigns (id, shop_id, title, description, old_price, new_price, unit, starts_at, ends_at,
  is_published, is_hidden_by_admin, moderation_status, moderation_note, moderated_at,
  featured_kind, featured_until, featured_rank, is_flash, stock_total, stock_left,
  view_count, call_count, whatsapp_count, notified_at, created_at, updated_at)
select pg_temp.did('campaign:' || c.shop || ':' || c.n), pg_temp.did('shop:' || c.shop), c.title, c.description, c.old_price, c.new_price, c.unit,
       now() + make_interval(hours => c.start_h), now() + make_interval(hours => c.end_h),
       c.published, c.hidden, c.moderation, c.moderation_note, case when c.moderation <> 'pending' then now() - make_interval(hours => greatest(-c.start_h, 1)) end,
       c.featured_kind, case when c.featured_kind is not null then now() + make_interval(hours => c.end_h) end, c.featured_rank,
       c.is_flash, c.stock_total, c.stock_left, c.views, c.calls, c.whatsapps,
       now(),
       -- Oluşturma: başlangıçtan biraz önce (yaklaşan kampanyalar 1 gün önce hazırlanmış)
       case when c.start_h > 0 then now() - interval '1 day' else now() + make_interval(hours => c.start_h) - interval '15 minutes' end,
       now() + make_interval(hours => least(c.start_h, 0))
from demo_campaigns c;

-- Anlık fırsat geçmişi kaydı (alert_log): bazı flash kampanyalar için gönderilmiş gibi
insert into public.alert_log (campaign_id, shop_id, target_count, success_count, sent_at)
select pg_temp.did('campaign:' || c.shop || ':' || c.n), pg_temp.did('shop:' || c.shop),
       10 + (pg_temp.rnd('al' || c.shop) * 40)::int, 8 + (pg_temp.rnd('al' || c.shop) * 35)::int, now() + make_interval(hours => c.start_h)
from demo_campaigns c where c.is_flash;

-- -------------------------------------------------------------------------------------
-- 4. Günlük istatistikler (son 60 gün: geçen ay + bu ay) ve ilçe bazlı gösterimler (son 14 gün)
--    Esnaf "Performans" grafikleri ve aylık rapor bu tablolardan beslenir
-- -------------------------------------------------------------------------------------
insert into public.daily_stats (shop_id, day, feed_impressions, campaign_views, shop_views, calls, whatsapps, directions)
select x.shop_id, x.day, x.imp,
       round(x.imp * (0.12 + 0.08 * pg_temp.rnd(x.k || 'cv')))::int as cv,
       round(x.imp * (0.04 + 0.05 * pg_temp.rnd(x.k || 'sv')))::int as sv,
       round(x.imp * (0.006 + 0.012 * pg_temp.rnd(x.k || 'ca')))::int,
       round(x.imp * (0.004 + 0.010 * pg_temp.rnd(x.k || 'wa')))::int,
       round(x.imp * (0.003 + 0.009 * pg_temp.rnd(x.k || 'di')))::int
from (
  select pg_temp.did('shop:' || d.key) as shop_id, g.day::date as day, d.key || g.day::date as k,
         round(d.pop
           * case when extract(isodow from g.day) in (6, 7) then 1.3 else 1.0 end          -- hafta sonu daha yoğun
           * (0.7 + 0.6 * pg_temp.rnd(d.key || g.day::date))                                -- günlük dalgalanma
           * (0.8 + 0.4 * (g.day::date - (private.today() - 59)) / 59.0)                     -- yavaş büyüme eğilimi
           * case when d.key = 'antakya-1' and g.day::date > private.today() - 7 then 1.25 else 1.0 end  -- demo esnaf: bu hafta yükselişte
           * case when g.day::date = private.today() then 0.5 else 1.0 end                  -- bugün yarım gün
         )::int as imp
  from demo_shops d
  cross join lateral generate_series(
    greatest(private.today() - 59, (now() - make_interval(days => d.created_days))::date),
    -- aboneliği bitmiş / askıdaki işletmelerin verisi bitiş tarihinde durur
    case when d.status = 'approved' and d.sub_days > 0 then private.today()
         when d.status = 'approved' then (now() + make_interval(days => d.sub_days))::date
         when d.status = 'suspended' then private.today() - 6
         else private.today() - 1000 end,
    interval '1 day') g(day)
  where d.status in ('approved', 'suspended')
) x;

insert into public.shop_exposure (shop_id, scope, day, impressions)
select ds.shop_id, sc.scope, ds.day, greatest(1, round(ds.feed_impressions * sc.share))::int
from public.daily_stats ds
join demo_shops d on pg_temp.did('shop:' || d.key) = ds.shop_id
cross join lateral (values (d.district, 0.6), ('*', 0.4)) sc(scope, share)
where ds.day >= private.today() - 14 and ds.feed_impressions > 0;

-- -------------------------------------------------------------------------------------
-- 5. Takipler ve fırsat alarmları (cihaz bazlı; 60 sentetik müşteri cihazı)
--    Cihaz kimlikleri: 'hatayesnafim-demo-device-01' … '60' (uygulamadaki p_client değeri)
-- -------------------------------------------------------------------------------------
with dev as (
  select i, pg_temp.dev(i) as ck, (array['antakya','defne','iskenderun','antakya','samandag','arsuz','dortyol','kirikhan',
         'reyhanli','payas','altinozu','belen','erzin','hassa','kumlu','yayladagi','iskenderun','defne'])[1 + i % 18] as home
  from generate_series(1, 60) i
)
insert into public.shop_follows (client_key, shop_id, created_at)
select dev.ck, s.id, now() - make_interval(days => (pg_temp.rnd('fd' || dev.i || s.id) * 60)::int, hours => (pg_temp.rnd('fh' || dev.i || s.id) * 23)::int)
from dev
join public.shops s on s.id in (select pg_temp.did('shop:' || key) from demo_shops where status = 'approved')
where (s.district = dev.home and pg_temp.rnd('f' || dev.i || s.id) < 0.45)
   or (s.district <> dev.home and pg_temp.rnd('f' || dev.i || s.id) < 0.025)
   or (s.id = pg_temp.did('shop:antakya-1') and pg_temp.rnd('fdemo' || dev.i) < 0.4);

-- Takip edenler için "takip ettiklerim" alarmı (uygulama ilk takipte otomatik açar)
insert into public.deal_alerts (id, client_key, kind, created_at)
select pg_temp.did('alert-follows:' || f.client_key), f.client_key, 'follows', min(f.created_at)
from public.shop_follows f where f.client_key in (select pg_temp.dev(i) from generate_series(1, 60) i)
group by f.client_key;

-- İlçe anlık fırsat ve kategori alarmları
insert into public.deal_alerts (id, client_key, kind, district, category, min_discount, created_at)
select pg_temp.did('alert-flash:' || i), pg_temp.dev(i), 'flash',
       (array['antakya','iskenderun','defne','samandag','dortyol','kirikhan','reyhanli','arsuz'])[1 + i % 8], null, null,
       now() - make_interval(days => i)
from generate_series(1, 60, 3) i
union all
select pg_temp.did('alert-cat:' || i), pg_temp.dev(i), 'category',
       (array['antakya','iskenderun','defne', null])[1 + i % 4],
       (array['firin-tatli','kafe-restoran','giyim','gida-market','elektronik','kasap-manav'])[1 + i % 6],
       (array[20, 30, 10, 25])[1 + i % 4]::smallint,
       now() - make_interval(days => i * 2)
from generate_series(2, 60, 5) i;

-- -------------------------------------------------------------------------------------
-- 6. Şikayetler (admin moderasyon ekranı: açık / çözülen / reddedilen)
-- -------------------------------------------------------------------------------------
insert into public.reports (id, target_type, campaign_id, shop_id, campaign_title, shop_name, reason, note, reporter_id, reporter_key,
  status, admin_note, resolved_at, created_at, updated_at) values
  (pg_temp.did('report:1'), 'campaign', pg_temp.did('campaign:kirikhan-5:1'), pg_temp.did('shop:kirikhan-5'), 'Manikür & pedikür', 'Güzellik Merkezi Selin', 'misleading', 'Kasada etiketteki fiyattan farklı fiyat söylendi.', pg_temp.did('user:cust-01'), 'u:' || pg_temp.did('user:cust-01'), 'open', null, null, now() - interval '7 days', now() - interval '7 days'),
  (pg_temp.did('report:2'), 'campaign', pg_temp.did('campaign:antakya-1:3'), pg_temp.did('shop:antakya-1'), 'Fırından yeni çıktı: künefe %25', 'Kurtuluş Künefe & Tatlı', 'misleading', 'Kampanyadaki ürün mağazada yoktu.', pg_temp.did('user:cust-06'), 'u:' || pg_temp.did('user:cust-06'), 'open', null, null, now() - interval '14 days', now() - interval '14 days'),
  (pg_temp.did('report:3'), 'shop', null, pg_temp.did('shop:antakya-6'), null, 'Habib-i Neccar Berber Salonu', 'wrong_info', 'Telefon numarası yanlış, ulaşılamıyor.', pg_temp.did('user:cust-11'), 'u:' || pg_temp.did('user:cust-11'), 'open', null, null, now() + interval '0 days', now() + interval '0 days'),
  (pg_temp.did('report:4'), 'campaign', pg_temp.did('campaign:kirikhan-3:2'), pg_temp.did('shop:kirikhan-3'), 'Serpme kahvaltı 4 kişilik', 'Ceylanlı Kafe & Nargile', 'closed', 'Dükkan birkaç haftadır kapalı.', pg_temp.did('user:cust-16'), 'u:' || pg_temp.did('user:cust-16'), 'open', null, null, now() - interval '1 days', now() - interval '1 days'),
  (pg_temp.did('report:5'), 'campaign', pg_temp.did('campaign:erzin-1:1'), pg_temp.did('shop:erzin-1'), 'Künefe + çay', 'Erzin Kaplıca Kafe', 'inappropriate', 'Görsel ürünle alakasız.', pg_temp.did('user:cust-21'), 'u:' || pg_temp.did('user:cust-21'), 'open', null, null, now() - interval '19 days', now() - interval '19 days'),
  (pg_temp.did('report:6'), 'campaign', pg_temp.did('campaign:kirikhan-5:1'), pg_temp.did('shop:kirikhan-5'), 'Manikür & pedikür', 'Güzellik Merkezi Selin', 'fraud', 'Ödeme alıp ürünü teslim etmedi.', pg_temp.did('user:cust-26'), 'u:' || pg_temp.did('user:cust-26'), 'open', null, null, now() - interval '18 days', now() - interval '18 days'),
  (pg_temp.did('report:7'), 'campaign', pg_temp.did('campaign:altinozu-2:1'), pg_temp.did('shop:altinozu-2'), 'Kerebiç', 'Hacıpaşa Fırını', 'other', null, pg_temp.did('user:cust-31'), 'u:' || pg_temp.did('user:cust-31'), 'open', null, null, now() - interval '16 days', now() - interval '16 days'),
  (pg_temp.did('report:8'), 'campaign', pg_temp.did('campaign:iskenderun-6:2'), pg_temp.did('shop:iskenderun-6'), 'Saç + sakal', 'Sahil Kuaför Nur', 'misleading', 'Eski fiyat yüksek gösterilmiş, indirim gerçek değil.', pg_temp.did('user:cust-36'), 'u:' || pg_temp.did('user:cust-36'), 'resolved', 'Esnafla görüşüldü, bilgi güncellendi.', now() - interval '8 days', now() - interval '10 days', now() - interval '10 days'),
  (pg_temp.did('report:9'), 'shop', null, pg_temp.did('shop:reyhanli-1'), null, 'Reyhanlı Baklava Sarayı', 'wrong_info', 'Haritadaki konum yanlış, başka sokakta.', pg_temp.did('user:cust-01'), 'u:' || pg_temp.did('user:cust-01'), 'resolved', 'Esnafla görüşüldü, bilgi güncellendi.', now() - interval '26 days', now() - interval '28 days', now() - interval '28 days'),
  (pg_temp.did('report:10'), 'campaign', pg_temp.did('campaign:antakya-1:5'), pg_temp.did('shop:antakya-1'), 'Haytalı 2 al 1 öde', 'Kurtuluş Künefe & Tatlı', 'other', 'Kampanya süresi bitmiş ama hâlâ uygulanmıyor dediler.', pg_temp.did('user:cust-06'), 'u:' || pg_temp.did('user:cust-06'), 'resolved', 'Esnafla görüşüldü, bilgi güncellendi.', now() - interval '24 days', now() - interval '26 days', now() - interval '26 days'),
  (pg_temp.did('report:11'), 'campaign', pg_temp.did('campaign:arsuz-5:1'), pg_temp.did('shop:arsuz-5'), 'Oto yıkama iç-dış', 'Arsuz Klima Servisi', 'misleading', 'İndirim sadece kartlı ödemede geçerliymiş, açıklamada yazmıyor.', pg_temp.did('user:cust-11'), 'u:' || pg_temp.did('user:cust-11'), 'dismissed', 'Şikayet doğrulanamadı.', now() - interval '24 days', now() - interval '26 days', now() - interval '26 days'),
  (pg_temp.did('report:12'), 'shop', null, pg_temp.did('shop:erzin-4'), null, 'Erzin Teknik Elektronik', 'fraud', null, pg_temp.did('user:cust-16'), 'u:' || pg_temp.did('user:cust-16'), 'dismissed', 'Şikayet doğrulanamadı.', now() - interval '29 days', now() - interval '31 days', now() - interval '31 days');

-- -------------------------------------------------------------------------------------
-- 7. Ödemeler / abonelik kayıtları (aylık 250 TL; deneme süresi sonrası)
-- -------------------------------------------------------------------------------------
insert into public.payments (id, shop_id, shop_name, amount, currency, period_days, provider, provider_ref, status,
  covered_from, covered_to, paid_at, note, created_at, updated_at) values
  (pg_temp.did('payment:1'), pg_temp.did('shop:antakya-1'), 'Kurtuluş Künefe & Tatlı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0001', 'paid', now() - interval '12 days', now() + interval '18 days', now() - interval '14 days', 'Havale/EFT', now() - interval '14 days', now() - interval '14 days'),
  (pg_temp.did('payment:2'), pg_temp.did('shop:antakya-1'), 'Kurtuluş Künefe & Tatlı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0002', 'paid', now() - interval '42 days', now() - interval '12 days', now() - interval '43 days', 'Havale/EFT', now() - interval '43 days', now() - interval '43 days'),
  (pg_temp.did('payment:3'), pg_temp.did('shop:antakya-1'), 'Kurtuluş Künefe & Tatlı', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0003', 'paid', now() - interval '72 days', now() - interval '42 days', now() - interval '73 days', null, now() - interval '73 days', now() - interval '73 days'),
  (pg_temp.did('payment:4'), pg_temp.did('shop:antakya-1'), 'Kurtuluş Künefe & Tatlı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0004', 'paid', now() - interval '102 days', now() - interval '72 days', now() - interval '104 days', 'Havale/EFT', now() - interval '104 days', now() - interval '104 days'),
  (pg_temp.did('payment:5'), pg_temp.did('shop:antakya-1'), 'Kurtuluş Künefe & Tatlı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0005', 'paid', now() - interval '132 days', now() - interval '102 days', now() - interval '134 days', 'Havale/EFT', now() - interval '134 days', now() - interval '134 days'),
  (pg_temp.did('payment:6'), pg_temp.did('shop:antakya-1'), 'Kurtuluş Künefe & Tatlı', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0006', 'paid', now() - interval '162 days', now() - interval '132 days', now() - interval '162 days', null, now() - interval '162 days', now() - interval '162 days'),
  (pg_temp.did('payment:7'), pg_temp.did('shop:antakya-1'), 'Kurtuluş Künefe & Tatlı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0007', 'paid', now() - interval '192 days', now() - interval '162 days', now() - interval '193 days', 'Havale/EFT', now() - interval '193 days', now() - interval '193 days'),
  (pg_temp.did('payment:8'), pg_temp.did('shop:antakya-2'), 'Saray Caddesi Kebap Evi', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0008', 'paid', now() - interval '18 days', now() + interval '12 days', now() - interval '18 days', 'Havale/EFT', now() - interval '18 days', now() - interval '18 days'),
  (pg_temp.did('payment:9'), pg_temp.did('shop:antakya-2'), 'Saray Caddesi Kebap Evi', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0009', 'paid', now() - interval '48 days', now() - interval '18 days', now() - interval '49 days', null, now() - interval '49 days', now() - interval '49 days'),
  (pg_temp.did('payment:10'), pg_temp.did('shop:antakya-2'), 'Saray Caddesi Kebap Evi', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0010', 'paid', now() - interval '78 days', now() - interval '48 days', now() - interval '79 days', 'Havale/EFT', now() - interval '79 days', now() - interval '79 days'),
  (pg_temp.did('payment:11'), pg_temp.did('shop:antakya-3'), 'Uzun Çarşı Baharat & Şarküteri', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0011', 'paid', now() - interval '19 days', now() + interval '11 days', now() - interval '21 days', 'Havale/EFT', now() - interval '21 days', now() - interval '21 days'),
  (pg_temp.did('payment:12'), pg_temp.did('shop:antakya-4'), 'Asi Moda Butik', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0012', 'paid', now() - interval '7 days', now() + interval '23 days', now() - interval '8 days', null, now() - interval '8 days', now() - interval '8 days'),
  (pg_temp.did('payment:13'), pg_temp.did('shop:antakya-4'), 'Asi Moda Butik', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0013', 'paid', now() - interval '37 days', now() - interval '7 days', now() - interval '37 days', 'Havale/EFT', now() - interval '37 days', now() - interval '37 days'),
  (pg_temp.did('payment:14'), pg_temp.did('shop:antakya-6'), 'Habib-i Neccar Berber Salonu', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0014', 'paid', now() - interval '9 days', now() + interval '21 days', now() - interval '9 days', 'Havale/EFT', now() - interval '9 days', now() - interval '9 days'),
  (pg_temp.did('payment:15'), pg_temp.did('shop:antakya-6'), 'Habib-i Neccar Berber Salonu', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0015', 'paid', now() - interval '39 days', now() - interval '9 days', now() - interval '39 days', null, now() - interval '39 days', now() - interval '39 days'),
  (pg_temp.did('payment:16'), pg_temp.did('shop:antakya-6'), 'Habib-i Neccar Berber Salonu', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0016', 'paid', now() - interval '69 days', now() - interval '39 days', now() - interval '70 days', 'Havale/EFT', now() - interval '70 days', now() - interval '70 days'),
  (pg_temp.did('payment:17'), pg_temp.did('shop:antakya-6'), 'Habib-i Neccar Berber Salonu', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0017', 'paid', now() - interval '99 days', now() - interval '69 days', now() - interval '99 days', 'Havale/EFT', now() - interval '99 days', now() - interval '99 days'),
  (pg_temp.did('payment:18'), pg_temp.did('shop:iskenderun-1'), 'Liman Balık Restoran', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0018', 'paid', now() - interval '15 days', now() + interval '15 days', now() - interval '15 days', null, now() - interval '15 days', now() - interval '15 days'),
  (pg_temp.did('payment:19'), pg_temp.did('shop:iskenderun-1'), 'Liman Balık Restoran', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0019', 'paid', now() - interval '45 days', now() - interval '15 days', now() - interval '45 days', 'Havale/EFT', now() - interval '45 days', now() - interval '45 days'),
  (pg_temp.did('payment:20'), pg_temp.did('shop:iskenderun-1'), 'Liman Balık Restoran', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0020', 'paid', now() - interval '75 days', now() - interval '45 days', now() - interval '75 days', 'Havale/EFT', now() - interval '75 days', now() - interval '75 days'),
  (pg_temp.did('payment:21'), pg_temp.did('shop:iskenderun-1'), 'Liman Balık Restoran', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0021', 'paid', now() - interval '105 days', now() - interval '75 days', now() - interval '106 days', null, now() - interval '106 days', now() - interval '106 days'),
  (pg_temp.did('payment:22'), pg_temp.did('shop:iskenderun-2'), 'Çay Mahallesi Kasabı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0022', 'paid', now() - interval '12 days', now() + interval '18 days', now() - interval '12 days', 'Havale/EFT', now() - interval '12 days', now() - interval '12 days'),
  (pg_temp.did('payment:23'), pg_temp.did('shop:iskenderun-2'), 'Çay Mahallesi Kasabı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0023', 'paid', now() - interval '42 days', now() - interval '12 days', now() - interval '43 days', 'Havale/EFT', now() - interval '43 days', now() - interval '43 days'),
  (pg_temp.did('payment:24'), pg_temp.did('shop:iskenderun-2'), 'Çay Mahallesi Kasabı', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0024', 'paid', now() - interval '72 days', now() - interval '42 days', now() - interval '73 days', null, now() - interval '73 days', now() - interval '73 days'),
  (pg_temp.did('payment:25'), pg_temp.did('shop:iskenderun-2'), 'Çay Mahallesi Kasabı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0025', 'paid', now() - interval '102 days', now() - interval '72 days', now() - interval '104 days', 'Havale/EFT', now() - interval '104 days', now() - interval '104 days'),
  (pg_temp.did('payment:26'), pg_temp.did('shop:iskenderun-2'), 'Çay Mahallesi Kasabı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0026', 'paid', now() - interval '132 days', now() - interval '102 days', now() - interval '133 days', 'Havale/EFT', now() - interval '133 days', now() - interval '133 days'),
  (pg_temp.did('payment:27'), pg_temp.did('shop:iskenderun-2'), 'Çay Mahallesi Kasabı', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0027', 'paid', now() - interval '162 days', now() - interval '132 days', now() - interval '162 days', null, now() - interval '162 days', now() - interval '162 days'),
  (pg_temp.did('payment:28'), pg_temp.did('shop:iskenderun-2'), 'Çay Mahallesi Kasabı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0028', 'paid', now() - interval '192 days', now() - interval '162 days', now() - interval '194 days', 'Havale/EFT', now() - interval '194 days', now() - interval '194 days'),
  (pg_temp.did('payment:29'), pg_temp.did('shop:iskenderun-4'), 'İskenderun Teknik Servis', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0029', 'paid', now() - interval '11 days', now() + interval '19 days', now() - interval '11 days', 'Havale/EFT', now() - interval '11 days', now() - interval '11 days'),
  (pg_temp.did('payment:30'), pg_temp.did('shop:iskenderun-4'), 'İskenderun Teknik Servis', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0030', 'paid', now() - interval '41 days', now() - interval '11 days', now() - interval '41 days', null, now() - interval '41 days', now() - interval '41 days'),
  (pg_temp.did('payment:31'), pg_temp.did('shop:iskenderun-4'), 'İskenderun Teknik Servis', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0031', 'paid', now() - interval '71 days', now() - interval '41 days', now() - interval '71 days', 'Havale/EFT', now() - interval '71 days', now() - interval '71 days'),
  (pg_temp.did('payment:32'), pg_temp.did('shop:iskenderun-5'), 'Pirireis Giyim Mağazası', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0032', 'paid', now() - interval '15 days', now() + interval '15 days', now() - interval '16 days', 'Havale/EFT', now() - interval '16 days', now() - interval '16 days'),
  (pg_temp.did('payment:33'), pg_temp.did('shop:iskenderun-5'), 'Pirireis Giyim Mağazası', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0033', 'paid', now() - interval '45 days', now() - interval '15 days', now() - interval '46 days', null, now() - interval '46 days', now() - interval '46 days'),
  (pg_temp.did('payment:34'), pg_temp.did('shop:iskenderun-5'), 'Pirireis Giyim Mağazası', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0034', 'paid', now() - interval '75 days', now() - interval '45 days', now() - interval '76 days', 'Havale/EFT', now() - interval '76 days', now() - interval '76 days'),
  (pg_temp.did('payment:35'), pg_temp.did('shop:iskenderun-5'), 'Pirireis Giyim Mağazası', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0035', 'paid', now() - interval '105 days', now() - interval '75 days', now() - interval '105 days', 'Havale/EFT', now() - interval '105 days', now() - interval '105 days'),
  (pg_temp.did('payment:36'), pg_temp.did('shop:iskenderun-5'), 'Pirireis Giyim Mağazası', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0036', 'paid', now() - interval '135 days', now() - interval '105 days', now() - interval '136 days', null, now() - interval '136 days', now() - interval '136 days'),
  (pg_temp.did('payment:37'), pg_temp.did('shop:iskenderun-5'), 'Pirireis Giyim Mağazası', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0037', 'paid', now() - interval '165 days', now() - interval '135 days', now() - interval '167 days', 'Havale/EFT', now() - interval '167 days', now() - interval '167 days'),
  (pg_temp.did('payment:38'), pg_temp.did('shop:iskenderun-5'), 'Pirireis Giyim Mağazası', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0038', 'paid', now() - interval '195 days', now() - interval '165 days', now() - interval '197 days', 'Havale/EFT', now() - interval '197 days', now() - interval '197 days'),
  (pg_temp.did('payment:39'), pg_temp.did('shop:iskenderun-6'), 'Sahil Kuaför Nur', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0039', 'paid', now() - interval '35 days', now() - interval '5 days', now() - interval '35 days', null, now() - interval '35 days', now() - interval '35 days'),
  (pg_temp.did('payment:40'), pg_temp.did('shop:iskenderun-6'), 'Sahil Kuaför Nur', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0040', 'paid', now() - interval '65 days', now() - interval '35 days', now() - interval '65 days', 'Havale/EFT', now() - interval '65 days', now() - interval '65 days'),
  (pg_temp.did('payment:41'), pg_temp.did('shop:defne-1'), 'Harbiye Şelale Kafe', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0041', 'paid', now() - interval '13 days', now() + interval '17 days', now() - interval '14 days', 'Havale/EFT', now() - interval '14 days', now() - interval '14 days'),
  (pg_temp.did('payment:42'), pg_temp.did('shop:defne-1'), 'Harbiye Şelale Kafe', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0042', 'paid', now() - interval '43 days', now() - interval '13 days', now() - interval '43 days', null, now() - interval '43 days', now() - interval '43 days'),
  (pg_temp.did('payment:43'), pg_temp.did('shop:defne-1'), 'Harbiye Şelale Kafe', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0043', 'paid', now() - interval '73 days', now() - interval '43 days', now() - interval '73 days', 'Havale/EFT', now() - interval '73 days', now() - interval '73 days'),
  (pg_temp.did('payment:44'), pg_temp.did('shop:defne-2'), 'Defne Halk Market', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0044', 'paid', now() - interval '13 days', now() + interval '17 days', now() - interval '14 days', 'Havale/EFT', now() - interval '14 days', now() - interval '14 days'),
  (pg_temp.did('payment:45'), pg_temp.did('shop:defne-2'), 'Defne Halk Market', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0045', 'paid', now() - interval '43 days', now() - interval '13 days', now() - interval '45 days', null, now() - interval '45 days', now() - interval '45 days'),
  (pg_temp.did('payment:46'), pg_temp.did('shop:defne-2'), 'Defne Halk Market', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0046', 'paid', now() - interval '73 days', now() - interval '43 days', now() - interval '73 days', 'Havale/EFT', now() - interval '73 days', now() - interval '73 days'),
  (pg_temp.did('payment:47'), pg_temp.did('shop:defne-2'), 'Defne Halk Market', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0047', 'paid', now() - interval '103 days', now() - interval '73 days', now() - interval '104 days', 'Havale/EFT', now() - interval '104 days', now() - interval '104 days'),
  (pg_temp.did('payment:48'), pg_temp.did('shop:defne-2'), 'Defne Halk Market', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0048', 'paid', now() - interval '133 days', now() - interval '103 days', now() - interval '133 days', null, now() - interval '133 days', now() - interval '133 days'),
  (pg_temp.did('payment:49'), pg_temp.did('shop:defne-2'), 'Defne Halk Market', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0049', 'paid', now() - interval '163 days', now() - interval '133 days', now() - interval '164 days', 'Havale/EFT', now() - interval '164 days', now() - interval '164 days'),
  (pg_temp.did('payment:50'), pg_temp.did('shop:defne-3'), 'Sümerler Fırını', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0050', 'paid', now() - interval '8 days', now() + interval '22 days', now() - interval '9 days', 'Havale/EFT', now() - interval '9 days', now() - interval '9 days'),
  (pg_temp.did('payment:51'), pg_temp.did('shop:defne-3'), 'Sümerler Fırını', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0051', 'paid', now() - interval '38 days', now() - interval '8 days', now() - interval '39 days', null, now() - interval '39 days', now() - interval '39 days'),
  (pg_temp.did('payment:52'), pg_temp.did('shop:defne-3'), 'Sümerler Fırını', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0052', 'paid', now() - interval '68 days', now() - interval '38 days', now() - interval '68 days', 'Havale/EFT', now() - interval '68 days', now() - interval '68 days'),
  (pg_temp.did('payment:53'), pg_temp.did('shop:defne-3'), 'Sümerler Fırını', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0053', 'paid', now() - interval '98 days', now() - interval '68 days', now() - interval '99 days', 'Havale/EFT', now() - interval '99 days', now() - interval '99 days'),
  (pg_temp.did('payment:54'), pg_temp.did('shop:defne-3'), 'Sümerler Fırını', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0054', 'paid', now() - interval '128 days', now() - interval '98 days', now() - interval '129 days', null, now() - interval '129 days', now() - interval '129 days'),
  (pg_temp.did('payment:55'), pg_temp.did('shop:defne-3'), 'Sümerler Fırını', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0055', 'paid', now() - interval '158 days', now() - interval '128 days', now() - interval '160 days', 'Havale/EFT', now() - interval '160 days', now() - interval '160 days'),
  (pg_temp.did('payment:56'), pg_temp.did('shop:defne-3'), 'Sümerler Fırını', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0056', 'paid', now() - interval '188 days', now() - interval '158 days', now() - interval '190 days', 'Havale/EFT', now() - interval '190 days', now() - interval '190 days'),
  (pg_temp.did('payment:57'), pg_temp.did('shop:defne-4'), 'Armutlu Manav', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0057', 'paid', now() - interval '25 days', now() + interval '5 days', now() - interval '26 days', null, now() - interval '26 days', now() - interval '26 days'),
  (pg_temp.did('payment:58'), pg_temp.did('shop:defne-4'), 'Armutlu Manav', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0058', 'paid', now() - interval '55 days', now() - interval '25 days', now() - interval '56 days', 'Havale/EFT', now() - interval '56 days', now() - interval '56 days'),
  (pg_temp.did('payment:59'), pg_temp.did('shop:defne-4'), 'Armutlu Manav', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0059', 'paid', now() - interval '85 days', now() - interval '55 days', now() - interval '85 days', 'Havale/EFT', now() - interval '85 days', now() - interval '85 days'),
  (pg_temp.did('payment:60'), pg_temp.did('shop:defne-4'), 'Armutlu Manav', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0060', 'paid', now() - interval '115 days', now() - interval '85 days', now() - interval '115 days', null, now() - interval '115 days', now() - interval '115 days'),
  (pg_temp.did('payment:61'), pg_temp.did('shop:dortyol-1'), 'Portakal Bahçesi Manav', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0061', 'paid', now() - interval '4 days', now() + interval '26 days', now() - interval '5 days', 'Havale/EFT', now() - interval '5 days', now() - interval '5 days'),
  (pg_temp.did('payment:62'), pg_temp.did('shop:dortyol-1'), 'Portakal Bahçesi Manav', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0062', 'paid', now() - interval '34 days', now() - interval '4 days', now() - interval '36 days', 'Havale/EFT', now() - interval '36 days', now() - interval '36 days'),
  (pg_temp.did('payment:63'), pg_temp.did('shop:dortyol-1'), 'Portakal Bahçesi Manav', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0063', 'paid', now() - interval '64 days', now() - interval '34 days', now() - interval '66 days', null, now() - interval '66 days', now() - interval '66 days'),
  (pg_temp.did('payment:64'), pg_temp.did('shop:dortyol-1'), 'Portakal Bahçesi Manav', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0064', 'paid', now() - interval '94 days', now() - interval '64 days', now() - interval '94 days', 'Havale/EFT', now() - interval '94 days', now() - interval '94 days'),
  (pg_temp.did('payment:65'), pg_temp.did('shop:dortyol-1'), 'Portakal Bahçesi Manav', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0065', 'paid', now() - interval '124 days', now() - interval '94 days', now() - interval '126 days', 'Havale/EFT', now() - interval '126 days', now() - interval '126 days'),
  (pg_temp.did('payment:66'), pg_temp.did('shop:dortyol-1'), 'Portakal Bahçesi Manav', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0066', 'paid', now() - interval '154 days', now() - interval '124 days', now() - interval '155 days', null, now() - interval '155 days', now() - interval '155 days'),
  (pg_temp.did('payment:67'), pg_temp.did('shop:dortyol-1'), 'Portakal Bahçesi Manav', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0067', 'paid', now() - interval '184 days', now() - interval '154 days', now() - interval '185 days', 'Havale/EFT', now() - interval '185 days', now() - interval '185 days'),
  (pg_temp.did('payment:68'), pg_temp.did('shop:dortyol-1'), 'Portakal Bahçesi Manav', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0068', 'paid', now() - interval '214 days', now() - interval '184 days', now() - interval '214 days', 'Havale/EFT', now() - interval '214 days', now() - interval '214 days'),
  (pg_temp.did('payment:69'), pg_temp.did('shop:dortyol-1'), 'Portakal Bahçesi Manav', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0069', 'paid', now() - interval '244 days', now() - interval '214 days', now() - interval '245 days', null, now() - interval '245 days', now() - interval '245 days'),
  (pg_temp.did('payment:70'), pg_temp.did('shop:dortyol-1'), 'Portakal Bahçesi Manav', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0070', 'paid', now() - interval '274 days', now() - interval '244 days', now() - interval '276 days', 'Havale/EFT', now() - interval '276 days', now() - interval '276 days'),
  (pg_temp.did('payment:71'), pg_temp.did('shop:dortyol-1'), 'Portakal Bahçesi Manav', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0071', 'paid', now() - interval '304 days', now() - interval '274 days', now() - interval '305 days', 'Havale/EFT', now() - interval '305 days', now() - interval '305 days'),
  (pg_temp.did('payment:72'), pg_temp.did('shop:dortyol-2'), 'Kuzuculu Pide Salonu', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0072', 'paid', now() - interval '18 days', now() + interval '12 days', now() - interval '18 days', null, now() - interval '18 days', now() - interval '18 days'),
  (pg_temp.did('payment:73'), pg_temp.did('shop:dortyol-2'), 'Kuzuculu Pide Salonu', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0073', 'paid', now() - interval '48 days', now() - interval '18 days', now() - interval '49 days', 'Havale/EFT', now() - interval '49 days', now() - interval '49 days'),
  (pg_temp.did('payment:74'), pg_temp.did('shop:dortyol-3'), 'Yeşilköy Market', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0074', 'paid', now() - interval '6 days', now() + interval '24 days', now() - interval '8 days', 'Havale/EFT', now() - interval '8 days', now() - interval '8 days'),
  (pg_temp.did('payment:75'), pg_temp.did('shop:dortyol-3'), 'Yeşilköy Market', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0075', 'paid', now() - interval '36 days', now() - interval '6 days', now() - interval '38 days', null, now() - interval '38 days', now() - interval '38 days'),
  (pg_temp.did('payment:76'), pg_temp.did('shop:dortyol-3'), 'Yeşilköy Market', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0076', 'paid', now() - interval '66 days', now() - interval '36 days', now() - interval '67 days', 'Havale/EFT', now() - interval '67 days', now() - interval '67 days'),
  (pg_temp.did('payment:77'), pg_temp.did('shop:dortyol-4'), 'Dörtyol Ayakkabı Dünyası', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0077', 'paid', now() - interval '1 days', now() + interval '29 days', now() - interval '3 days', 'Havale/EFT', now() - interval '3 days', now() - interval '3 days'),
  (pg_temp.did('payment:78'), pg_temp.did('shop:dortyol-4'), 'Dörtyol Ayakkabı Dünyası', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0078', 'paid', now() - interval '31 days', now() - interval '1 days', now() - interval '32 days', null, now() - interval '32 days', now() - interval '32 days'),
  (pg_temp.did('payment:79'), pg_temp.did('shop:dortyol-4'), 'Dörtyol Ayakkabı Dünyası', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0079', 'paid', now() - interval '61 days', now() - interval '31 days', now() - interval '61 days', 'Havale/EFT', now() - interval '61 days', now() - interval '61 days'),
  (pg_temp.did('payment:80'), pg_temp.did('shop:dortyol-4'), 'Dörtyol Ayakkabı Dünyası', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0080', 'paid', now() - interval '91 days', now() - interval '61 days', now() - interval '92 days', 'Havale/EFT', now() - interval '92 days', now() - interval '92 days'),
  (pg_temp.did('payment:81'), pg_temp.did('shop:dortyol-4'), 'Dörtyol Ayakkabı Dünyası', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0081', 'paid', now() - interval '121 days', now() - interval '91 days', now() - interval '123 days', null, now() - interval '123 days', now() - interval '123 days'),
  (pg_temp.did('payment:82'), pg_temp.did('shop:dortyol-4'), 'Dörtyol Ayakkabı Dünyası', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0082', 'paid', now() - interval '151 days', now() - interval '121 days', now() - interval '153 days', 'Havale/EFT', now() - interval '153 days', now() - interval '153 days'),
  (pg_temp.did('payment:83'), pg_temp.did('shop:kirikhan-1'), 'Kırıkhan Fırını', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0083', 'paid', now() - interval '2 days', now() + interval '28 days', now() - interval '3 days', 'Havale/EFT', now() - interval '3 days', now() - interval '3 days'),
  (pg_temp.did('payment:84'), pg_temp.did('shop:kirikhan-1'), 'Kırıkhan Fırını', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0084', 'paid', now() - interval '32 days', now() - interval '2 days', now() - interval '34 days', null, now() - interval '34 days', now() - interval '34 days'),
  (pg_temp.did('payment:85'), pg_temp.did('shop:kirikhan-1'), 'Kırıkhan Fırını', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0085', 'paid', now() - interval '62 days', now() - interval '32 days', now() - interval '63 days', 'Havale/EFT', now() - interval '63 days', now() - interval '63 days'),
  (pg_temp.did('payment:86'), pg_temp.did('shop:kirikhan-1'), 'Kırıkhan Fırını', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0086', 'paid', now() - interval '92 days', now() - interval '62 days', now() - interval '92 days', 'Havale/EFT', now() - interval '92 days', now() - interval '92 days'),
  (pg_temp.did('payment:87'), pg_temp.did('shop:kirikhan-1'), 'Kırıkhan Fırını', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0087', 'paid', now() - interval '122 days', now() - interval '92 days', now() - interval '122 days', null, now() - interval '122 days', now() - interval '122 days'),
  (pg_temp.did('payment:88'), pg_temp.did('shop:kirikhan-2'), 'Amik Ovası Kasabı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0088', 'paid', now() - interval '10 days', now() + interval '20 days', now() - interval '10 days', 'Havale/EFT', now() - interval '10 days', now() - interval '10 days'),
  (pg_temp.did('payment:89'), pg_temp.did('shop:kirikhan-2'), 'Amik Ovası Kasabı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0089', 'paid', now() - interval '40 days', now() - interval '10 days', now() - interval '41 days', 'Havale/EFT', now() - interval '41 days', now() - interval '41 days'),
  (pg_temp.did('payment:90'), pg_temp.did('shop:kirikhan-2'), 'Amik Ovası Kasabı', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0090', 'paid', now() - interval '70 days', now() - interval '40 days', now() - interval '72 days', null, now() - interval '72 days', now() - interval '72 days'),
  (pg_temp.did('payment:91'), pg_temp.did('shop:kirikhan-2'), 'Amik Ovası Kasabı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0091', 'paid', now() - interval '100 days', now() - interval '70 days', now() - interval '102 days', 'Havale/EFT', now() - interval '102 days', now() - interval '102 days'),
  (pg_temp.did('payment:92'), pg_temp.did('shop:kirikhan-2'), 'Amik Ovası Kasabı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0092', 'paid', now() - interval '130 days', now() - interval '100 days', now() - interval '132 days', 'Havale/EFT', now() - interval '132 days', now() - interval '132 days'),
  (pg_temp.did('payment:93'), pg_temp.did('shop:kirikhan-2'), 'Amik Ovası Kasabı', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0093', 'paid', now() - interval '160 days', now() - interval '130 days', now() - interval '162 days', null, now() - interval '162 days', now() - interval '162 days'),
  (pg_temp.did('payment:94'), pg_temp.did('shop:kirikhan-2'), 'Amik Ovası Kasabı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0094', 'paid', now() - interval '190 days', now() - interval '160 days', now() - interval '192 days', 'Havale/EFT', now() - interval '192 days', now() - interval '192 days'),
  (pg_temp.did('payment:95'), pg_temp.did('shop:kirikhan-2'), 'Amik Ovası Kasabı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0095', 'paid', now() - interval '220 days', now() - interval '190 days', now() - interval '222 days', 'Havale/EFT', now() - interval '222 days', now() - interval '222 days'),
  (pg_temp.did('payment:96'), pg_temp.did('shop:kirikhan-2'), 'Amik Ovası Kasabı', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0096', 'paid', now() - interval '250 days', now() - interval '220 days', now() - interval '251 days', null, now() - interval '251 days', now() - interval '251 days'),
  (pg_temp.did('payment:97'), pg_temp.did('shop:kirikhan-3'), 'Ceylanlı Kafe & Nargile', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0097', 'paid', now() - interval '4 days', now() + interval '26 days', now() - interval '4 days', 'Havale/EFT', now() - interval '4 days', now() - interval '4 days'),
  (pg_temp.did('payment:98'), pg_temp.did('shop:kirikhan-3'), 'Ceylanlı Kafe & Nargile', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0098', 'paid', now() - interval '34 days', now() - interval '4 days', now() - interval '36 days', 'Havale/EFT', now() - interval '36 days', now() - interval '36 days'),
  (pg_temp.did('payment:99'), pg_temp.did('shop:kirikhan-3'), 'Ceylanlı Kafe & Nargile', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0099', 'paid', now() - interval '64 days', now() - interval '34 days', now() - interval '66 days', null, now() - interval '66 days', now() - interval '66 days'),
  (pg_temp.did('payment:100'), pg_temp.did('shop:kirikhan-3'), 'Ceylanlı Kafe & Nargile', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0100', 'paid', now() - interval '94 days', now() - interval '64 days', now() - interval '94 days', 'Havale/EFT', now() - interval '94 days', now() - interval '94 days'),
  (pg_temp.did('payment:101'), pg_temp.did('shop:kirikhan-3'), 'Ceylanlı Kafe & Nargile', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0101', 'paid', now() - interval '124 days', now() - interval '94 days', now() - interval '125 days', 'Havale/EFT', now() - interval '125 days', now() - interval '125 days'),
  (pg_temp.did('payment:102'), pg_temp.did('shop:kirikhan-3'), 'Ceylanlı Kafe & Nargile', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0102', 'paid', now() - interval '154 days', now() - interval '124 days', now() - interval '155 days', null, now() - interval '155 days', now() - interval '155 days'),
  (pg_temp.did('payment:103'), pg_temp.did('shop:kirikhan-4'), 'Kırıkhan Elektronik', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0103', 'paid', now() - interval '11 days', now() + interval '19 days', now() - interval '11 days', 'Havale/EFT', now() - interval '11 days', now() - interval '11 days'),
  (pg_temp.did('payment:104'), pg_temp.did('shop:kirikhan-4'), 'Kırıkhan Elektronik', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0104', 'paid', now() - interval '41 days', now() - interval '11 days', now() - interval '41 days', 'Havale/EFT', now() - interval '41 days', now() - interval '41 days'),
  (pg_temp.did('payment:105'), pg_temp.did('shop:kirikhan-4'), 'Kırıkhan Elektronik', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0105', 'paid', now() - interval '71 days', now() - interval '41 days', now() - interval '73 days', null, now() - interval '73 days', now() - interval '73 days'),
  (pg_temp.did('payment:106'), pg_temp.did('shop:kirikhan-4'), 'Kırıkhan Elektronik', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0106', 'paid', now() - interval '101 days', now() - interval '71 days', now() - interval '103 days', 'Havale/EFT', now() - interval '103 days', now() - interval '103 days'),
  (pg_temp.did('payment:107'), pg_temp.did('shop:kirikhan-4'), 'Kırıkhan Elektronik', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0107', 'paid', now() - interval '131 days', now() - interval '101 days', now() - interval '132 days', 'Havale/EFT', now() - interval '132 days', now() - interval '132 days'),
  (pg_temp.did('payment:108'), pg_temp.did('shop:kirikhan-4'), 'Kırıkhan Elektronik', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0108', 'paid', now() - interval '161 days', now() - interval '131 days', now() - interval '163 days', null, now() - interval '163 days', now() - interval '163 days'),
  (pg_temp.did('payment:109'), pg_temp.did('shop:kirikhan-4'), 'Kırıkhan Elektronik', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0109', 'paid', now() - interval '191 days', now() - interval '161 days', now() - interval '192 days', 'Havale/EFT', now() - interval '192 days', now() - interval '192 days'),
  (pg_temp.did('payment:110'), pg_temp.did('shop:reyhanli-1'), 'Reyhanlı Baklava Sarayı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0110', 'paid', now() - interval '9 days', now() + interval '21 days', now() - interval '11 days', 'Havale/EFT', now() - interval '11 days', now() - interval '11 days'),
  (pg_temp.did('payment:111'), pg_temp.did('shop:reyhanli-2'), 'Cumhuriyet Market', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0111', 'paid', now() - interval '21 days', now() + interval '9 days', now() - interval '23 days', null, now() - interval '23 days', now() - interval '23 days'),
  (pg_temp.did('payment:112'), pg_temp.did('shop:reyhanli-2'), 'Cumhuriyet Market', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0112', 'paid', now() - interval '51 days', now() - interval '21 days', now() - interval '53 days', 'Havale/EFT', now() - interval '53 days', now() - interval '53 days'),
  (pg_temp.did('payment:113'), pg_temp.did('shop:reyhanli-3'), 'Reyhanlı Çeyiz Evi', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0113', 'paid', now() - interval '6 days', now() + interval '24 days', now() - interval '8 days', 'Havale/EFT', now() - interval '8 days', now() - interval '8 days'),
  (pg_temp.did('payment:114'), pg_temp.did('shop:reyhanli-3'), 'Reyhanlı Çeyiz Evi', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0114', 'paid', now() - interval '36 days', now() - interval '6 days', now() - interval '38 days', null, now() - interval '38 days', now() - interval '38 days'),
  (pg_temp.did('payment:115'), pg_temp.did('shop:reyhanli-3'), 'Reyhanlı Çeyiz Evi', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0115', 'paid', now() - interval '66 days', now() - interval '36 days', now() - interval '67 days', 'Havale/EFT', now() - interval '67 days', now() - interval '67 days'),
  (pg_temp.did('payment:116'), pg_temp.did('shop:reyhanli-3'), 'Reyhanlı Çeyiz Evi', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0116', 'paid', now() - interval '96 days', now() - interval '66 days', now() - interval '96 days', 'Havale/EFT', now() - interval '96 days', now() - interval '96 days'),
  (pg_temp.did('payment:117'), pg_temp.did('shop:reyhanli-4'), 'Yenişehir Lokantası', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0117', 'paid', now() - interval '17 days', now() + interval '13 days', now() - interval '19 days', null, now() - interval '19 days', now() - interval '19 days'),
  (pg_temp.did('payment:118'), pg_temp.did('shop:reyhanli-4'), 'Yenişehir Lokantası', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0118', 'paid', now() - interval '47 days', now() - interval '17 days', now() - interval '47 days', 'Havale/EFT', now() - interval '47 days', now() - interval '47 days'),
  (pg_temp.did('payment:119'), pg_temp.did('shop:reyhanli-4'), 'Yenişehir Lokantası', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0119', 'paid', now() - interval '77 days', now() - interval '47 days', now() - interval '78 days', 'Havale/EFT', now() - interval '78 days', now() - interval '78 days'),
  (pg_temp.did('payment:120'), pg_temp.did('shop:reyhanli-4'), 'Yenişehir Lokantası', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0120', 'paid', now() - interval '107 days', now() - interval '77 days', now() - interval '107 days', null, now() - interval '107 days', now() - interval '107 days'),
  (pg_temp.did('payment:121'), pg_temp.did('shop:reyhanli-5'), 'Atatürk Caddesi Giyim', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0121', 'paid', now() - interval '42 days', now() - interval '12 days', now() - interval '44 days', 'Havale/EFT', now() - interval '44 days', now() - interval '44 days'),
  (pg_temp.did('payment:122'), pg_temp.did('shop:reyhanli-5'), 'Atatürk Caddesi Giyim', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0122', 'paid', now() - interval '72 days', now() - interval '42 days', now() - interval '73 days', 'Havale/EFT', now() - interval '73 days', now() - interval '73 days'),
  (pg_temp.did('payment:123'), pg_temp.did('shop:reyhanli-5'), 'Atatürk Caddesi Giyim', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0123', 'paid', now() - interval '102 days', now() - interval '72 days', now() - interval '103 days', null, now() - interval '103 days', now() - interval '103 days'),
  (pg_temp.did('payment:124'), pg_temp.did('shop:reyhanli-5'), 'Atatürk Caddesi Giyim', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0124', 'paid', now() - interval '132 days', now() - interval '102 days', now() - interval '133 days', 'Havale/EFT', now() - interval '133 days', now() - interval '133 days'),
  (pg_temp.did('payment:125'), pg_temp.did('shop:reyhanli-5'), 'Atatürk Caddesi Giyim', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0125', 'paid', now() - interval '162 days', now() - interval '132 days', now() - interval '162 days', 'Havale/EFT', now() - interval '162 days', now() - interval '162 days'),
  (pg_temp.did('payment:126'), pg_temp.did('shop:reyhanli-5'), 'Atatürk Caddesi Giyim', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0126', 'paid', now() - interval '192 days', now() - interval '162 days', now() - interval '193 days', null, now() - interval '193 days', now() - interval '193 days'),
  (pg_temp.did('payment:127'), pg_temp.did('shop:reyhanli-5'), 'Atatürk Caddesi Giyim', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0127', 'paid', now() - interval '222 days', now() - interval '192 days', now() - interval '223 days', 'Havale/EFT', now() - interval '223 days', now() - interval '223 days'),
  (pg_temp.did('payment:128'), pg_temp.did('shop:reyhanli-5'), 'Atatürk Caddesi Giyim', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0128', 'paid', now() - interval '252 days', now() - interval '222 days', now() - interval '252 days', 'Havale/EFT', now() - interval '252 days', now() - interval '252 days'),
  (pg_temp.did('payment:129'), pg_temp.did('shop:samandag-1'), 'Çevlik Balık Evi', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0129', 'paid', now() - interval '26 days', now() + interval '4 days', now() - interval '28 days', null, now() - interval '28 days', now() - interval '28 days'),
  (pg_temp.did('payment:130'), pg_temp.did('shop:samandag-1'), 'Çevlik Balık Evi', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0130', 'paid', now() - interval '56 days', now() - interval '26 days', now() - interval '58 days', 'Havale/EFT', now() - interval '58 days', now() - interval '58 days'),
  (pg_temp.did('payment:131'), pg_temp.did('shop:samandag-3'), 'Mızraklı Manav', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0131', 'paid', now() - interval '8 days', now() + interval '22 days', now() - interval '9 days', 'Havale/EFT', now() - interval '9 days', now() - interval '9 days'),
  (pg_temp.did('payment:132'), pg_temp.did('shop:samandag-3'), 'Mızraklı Manav', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0132', 'paid', now() - interval '38 days', now() - interval '8 days', now() - interval '40 days', null, now() - interval '40 days', now() - interval '40 days'),
  (pg_temp.did('payment:133'), pg_temp.did('shop:samandag-3'), 'Mızraklı Manav', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0133', 'paid', now() - interval '68 days', now() - interval '38 days', now() - interval '69 days', 'Havale/EFT', now() - interval '69 days', now() - interval '69 days'),
  (pg_temp.did('payment:134'), pg_temp.did('shop:samandag-3'), 'Mızraklı Manav', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0134', 'paid', now() - interval '98 days', now() - interval '68 days', now() - interval '98 days', 'Havale/EFT', now() - interval '98 days', now() - interval '98 days'),
  (pg_temp.did('payment:135'), pg_temp.did('shop:samandag-3'), 'Mızraklı Manav', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0135', 'paid', now() - interval '128 days', now() - interval '98 days', now() - interval '129 days', null, now() - interval '129 days', now() - interval '129 days'),
  (pg_temp.did('payment:136'), pg_temp.did('shop:samandag-3'), 'Mızraklı Manav', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0136', 'paid', now() - interval '158 days', now() - interval '128 days', now() - interval '159 days', 'Havale/EFT', now() - interval '159 days', now() - interval '159 days'),
  (pg_temp.did('payment:137'), pg_temp.did('shop:samandag-3'), 'Mızraklı Manav', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0137', 'paid', now() - interval '188 days', now() - interval '158 days', now() - interval '190 days', 'Havale/EFT', now() - interval '190 days', now() - interval '190 days'),
  (pg_temp.did('payment:138'), pg_temp.did('shop:samandag-4'), 'Defne Sabunu Atölyesi', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0138', 'paid', now() - interval '14 days', now() + interval '16 days', now() - interval '16 days', null, now() - interval '16 days', now() - interval '16 days'),
  (pg_temp.did('payment:139'), pg_temp.did('shop:samandag-4'), 'Defne Sabunu Atölyesi', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0139', 'paid', now() - interval '44 days', now() - interval '14 days', now() - interval '46 days', 'Havale/EFT', now() - interval '46 days', now() - interval '46 days'),
  (pg_temp.did('payment:140'), pg_temp.did('shop:samandag-4'), 'Defne Sabunu Atölyesi', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0140', 'paid', now() - interval '74 days', now() - interval '44 days', now() - interval '75 days', 'Havale/EFT', now() - interval '75 days', now() - interval '75 days'),
  (pg_temp.did('payment:141'), pg_temp.did('shop:samandag-4'), 'Defne Sabunu Atölyesi', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0141', 'paid', now() - interval '104 days', now() - interval '74 days', now() - interval '104 days', null, now() - interval '104 days', now() - interval '104 days'),
  (pg_temp.did('payment:142'), pg_temp.did('shop:samandag-5'), 'Sutaşı Fırını', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0142', 'paid', now() - interval '19 days', now() + interval '11 days', now() - interval '21 days', 'Havale/EFT', now() - interval '21 days', now() - interval '21 days'),
  (pg_temp.did('payment:143'), pg_temp.did('shop:samandag-5'), 'Sutaşı Fırını', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0143', 'paid', now() - interval '49 days', now() - interval '19 days', now() - interval '50 days', 'Havale/EFT', now() - interval '50 days', now() - interval '50 days'),
  (pg_temp.did('payment:144'), pg_temp.did('shop:samandag-5'), 'Sutaşı Fırını', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0144', 'paid', now() - interval '79 days', now() - interval '49 days', now() - interval '79 days', null, now() - interval '79 days', now() - interval '79 days'),
  (pg_temp.did('payment:145'), pg_temp.did('shop:samandag-5'), 'Sutaşı Fırını', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0145', 'paid', now() - interval '109 days', now() - interval '79 days', now() - interval '109 days', 'Havale/EFT', now() - interval '109 days', now() - interval '109 days'),
  (pg_temp.did('payment:146'), pg_temp.did('shop:samandag-5'), 'Sutaşı Fırını', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0146', 'paid', now() - interval '139 days', now() - interval '109 days', now() - interval '139 days', 'Havale/EFT', now() - interval '139 days', now() - interval '139 days'),
  (pg_temp.did('payment:147'), pg_temp.did('shop:samandag-5'), 'Sutaşı Fırını', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0147', 'paid', now() - interval '169 days', now() - interval '139 days', now() - interval '170 days', null, now() - interval '170 days', now() - interval '170 days'),
  (pg_temp.did('payment:148'), pg_temp.did('shop:samandag-5'), 'Sutaşı Fırını', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0148', 'paid', now() - interval '199 days', now() - interval '169 days', now() - interval '201 days', 'Havale/EFT', now() - interval '201 days', now() - interval '201 days'),
  (pg_temp.did('payment:149'), pg_temp.did('shop:samandag-5'), 'Sutaşı Fırını', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0149', 'paid', now() - interval '229 days', now() - interval '199 days', now() - interval '229 days', 'Havale/EFT', now() - interval '229 days', now() - interval '229 days'),
  (pg_temp.did('payment:150'), pg_temp.did('shop:samandag-5'), 'Sutaşı Fırını', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0150', 'paid', now() - interval '259 days', now() - interval '229 days', now() - interval '261 days', null, now() - interval '261 days', now() - interval '261 days'),
  (pg_temp.did('payment:151'), pg_temp.did('shop:samandag-5'), 'Sutaşı Fırını', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0151', 'paid', now() - interval '289 days', now() - interval '259 days', now() - interval '289 days', 'Havale/EFT', now() - interval '289 days', now() - interval '289 days'),
  (pg_temp.did('payment:152'), pg_temp.did('shop:arsuz-1'), 'Uluçınar Sahil Kafe', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0152', 'paid', now() - interval '23 days', now() + interval '7 days', now() - interval '25 days', 'Havale/EFT', now() - interval '25 days', now() - interval '25 days'),
  (pg_temp.did('payment:153'), pg_temp.did('shop:arsuz-1'), 'Uluçınar Sahil Kafe', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0153', 'paid', now() - interval '53 days', now() - interval '23 days', now() - interval '53 days', null, now() - interval '53 days', now() - interval '53 days'),
  (pg_temp.did('payment:154'), pg_temp.did('shop:arsuz-1'), 'Uluçınar Sahil Kafe', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0154', 'paid', now() - interval '83 days', now() - interval '53 days', now() - interval '83 days', 'Havale/EFT', now() - interval '83 days', now() - interval '83 days'),
  (pg_temp.did('payment:155'), pg_temp.did('shop:arsuz-1'), 'Uluçınar Sahil Kafe', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0155', 'paid', now() - interval '113 days', now() - interval '83 days', now() - interval '115 days', 'Havale/EFT', now() - interval '115 days', now() - interval '115 days'),
  (pg_temp.did('payment:156'), pg_temp.did('shop:arsuz-2'), 'Arsuz Market', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0156', 'paid', now() - interval '23 days', now() + interval '7 days', now() - interval '23 days', null, now() - interval '23 days', now() - interval '23 days'),
  (pg_temp.did('payment:157'), pg_temp.did('shop:arsuz-2'), 'Arsuz Market', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0157', 'paid', now() - interval '53 days', now() - interval '23 days', now() - interval '55 days', 'Havale/EFT', now() - interval '55 days', now() - interval '55 days'),
  (pg_temp.did('payment:158'), pg_temp.did('shop:arsuz-2'), 'Arsuz Market', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0158', 'paid', now() - interval '83 days', now() - interval '53 days', now() - interval '84 days', 'Havale/EFT', now() - interval '84 days', now() - interval '84 days'),
  (pg_temp.did('payment:159'), pg_temp.did('shop:arsuz-2'), 'Arsuz Market', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0159', 'paid', now() - interval '113 days', now() - interval '83 days', now() - interval '114 days', null, now() - interval '114 days', now() - interval '114 days'),
  (pg_temp.did('payment:160'), pg_temp.did('shop:arsuz-2'), 'Arsuz Market', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0160', 'paid', now() - interval '143 days', now() - interval '113 days', now() - interval '145 days', 'Havale/EFT', now() - interval '145 days', now() - interval '145 days'),
  (pg_temp.did('payment:161'), pg_temp.did('shop:arsuz-2'), 'Arsuz Market', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0161', 'paid', now() - interval '173 days', now() - interval '143 days', now() - interval '175 days', 'Havale/EFT', now() - interval '175 days', now() - interval '175 days'),
  (pg_temp.did('payment:162'), pg_temp.did('shop:arsuz-2'), 'Arsuz Market', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0162', 'paid', now() - interval '203 days', now() - interval '173 days', now() - interval '205 days', null, now() - interval '205 days', now() - interval '205 days'),
  (pg_temp.did('payment:163'), pg_temp.did('shop:arsuz-2'), 'Arsuz Market', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0163', 'paid', now() - interval '233 days', now() - interval '203 days', now() - interval '233 days', 'Havale/EFT', now() - interval '233 days', now() - interval '233 days'),
  (pg_temp.did('payment:164'), pg_temp.did('shop:arsuz-2'), 'Arsuz Market', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0164', 'paid', now() - interval '263 days', now() - interval '233 days', now() - interval '264 days', 'Havale/EFT', now() - interval '264 days', now() - interval '264 days'),
  (pg_temp.did('payment:165'), pg_temp.did('shop:arsuz-3'), 'Konacık Kasabı', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0165', 'paid', now() - interval '12 days', now() + interval '18 days', now() - interval '13 days', null, now() - interval '13 days', now() - interval '13 days'),
  (pg_temp.did('payment:166'), pg_temp.did('shop:arsuz-3'), 'Konacık Kasabı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0166', 'paid', now() - interval '42 days', now() - interval '12 days', now() - interval '43 days', 'Havale/EFT', now() - interval '43 days', now() - interval '43 days'),
  (pg_temp.did('payment:167'), pg_temp.did('shop:arsuz-3'), 'Konacık Kasabı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0167', 'paid', now() - interval '72 days', now() - interval '42 days', now() - interval '74 days', 'Havale/EFT', now() - interval '74 days', now() - interval '74 days'),
  (pg_temp.did('payment:168'), pg_temp.did('shop:arsuz-3'), 'Konacık Kasabı', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0168', 'paid', now() - interval '102 days', now() - interval '72 days', now() - interval '103 days', null, now() - interval '103 days', now() - interval '103 days'),
  (pg_temp.did('payment:169'), pg_temp.did('shop:arsuz-4'), 'Gözcüler Elektronik', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0169', 'paid', now() - interval '19 days', now() + interval '11 days', now() - interval '19 days', 'Havale/EFT', now() - interval '19 days', now() - interval '19 days'),
  (pg_temp.did('payment:170'), pg_temp.did('shop:arsuz-4'), 'Gözcüler Elektronik', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0170', 'paid', now() - interval '49 days', now() - interval '19 days', now() - interval '49 days', 'Havale/EFT', now() - interval '49 days', now() - interval '49 days'),
  (pg_temp.did('payment:171'), pg_temp.did('shop:arsuz-4'), 'Gözcüler Elektronik', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0171', 'paid', now() - interval '79 days', now() - interval '49 days', now() - interval '80 days', null, now() - interval '80 days', now() - interval '80 days'),
  (pg_temp.did('payment:172'), pg_temp.did('shop:arsuz-4'), 'Gözcüler Elektronik', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0172', 'paid', now() - interval '109 days', now() - interval '79 days', now() - interval '111 days', 'Havale/EFT', now() - interval '111 days', now() - interval '111 days'),
  (pg_temp.did('payment:173'), pg_temp.did('shop:arsuz-4'), 'Gözcüler Elektronik', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0173', 'paid', now() - interval '139 days', now() - interval '109 days', now() - interval '141 days', 'Havale/EFT', now() - interval '141 days', now() - interval '141 days'),
  (pg_temp.did('payment:174'), pg_temp.did('shop:arsuz-4'), 'Gözcüler Elektronik', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0174', 'paid', now() - interval '169 days', now() - interval '139 days', now() - interval '170 days', null, now() - interval '170 days', now() - interval '170 days'),
  (pg_temp.did('payment:175'), pg_temp.did('shop:arsuz-4'), 'Gözcüler Elektronik', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0175', 'paid', now() - interval '199 days', now() - interval '169 days', now() - interval '199 days', 'Havale/EFT', now() - interval '199 days', now() - interval '199 days'),
  (pg_temp.did('payment:176'), pg_temp.did('shop:arsuz-4'), 'Gözcüler Elektronik', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0176', 'paid', now() - interval '229 days', now() - interval '199 days', now() - interval '231 days', 'Havale/EFT', now() - interval '231 days', now() - interval '231 days'),
  (pg_temp.did('payment:177'), pg_temp.did('shop:arsuz-4'), 'Gözcüler Elektronik', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0177', 'paid', now() - interval '259 days', now() - interval '229 days', now() - interval '261 days', null, now() - interval '261 days', now() - interval '261 days'),
  (pg_temp.did('payment:178'), pg_temp.did('shop:arsuz-5'), 'Arsuz Klima Servisi', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0178', 'paid', now() - interval '14 days', now() + interval '16 days', now() - interval '15 days', 'Havale/EFT', now() - interval '15 days', now() - interval '15 days'),
  (pg_temp.did('payment:179'), pg_temp.did('shop:arsuz-5'), 'Arsuz Klima Servisi', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0179', 'paid', now() - interval '44 days', now() - interval '14 days', now() - interval '46 days', 'Havale/EFT', now() - interval '46 days', now() - interval '46 days'),
  (pg_temp.did('payment:180'), pg_temp.did('shop:arsuz-5'), 'Arsuz Klima Servisi', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0180', 'paid', now() - interval '74 days', now() - interval '44 days', now() - interval '75 days', null, now() - interval '75 days', now() - interval '75 days'),
  (pg_temp.did('payment:181'), pg_temp.did('shop:arsuz-5'), 'Arsuz Klima Servisi', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0181', 'paid', now() - interval '104 days', now() - interval '74 days', now() - interval '106 days', 'Havale/EFT', now() - interval '106 days', now() - interval '106 days'),
  (pg_temp.did('payment:182'), pg_temp.did('shop:arsuz-5'), 'Arsuz Klima Servisi', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0182', 'paid', now() - interval '134 days', now() - interval '104 days', now() - interval '134 days', 'Havale/EFT', now() - interval '134 days', now() - interval '134 days'),
  (pg_temp.did('payment:183'), pg_temp.did('shop:arsuz-5'), 'Arsuz Klima Servisi', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0183', 'paid', now() - interval '164 days', now() - interval '134 days', now() - interval '165 days', null, now() - interval '165 days', now() - interval '165 days'),
  (pg_temp.did('payment:184'), pg_temp.did('shop:arsuz-5'), 'Arsuz Klima Servisi', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0184', 'paid', now() - interval '194 days', now() - interval '164 days', now() - interval '196 days', 'Havale/EFT', now() - interval '196 days', now() - interval '196 days'),
  (pg_temp.did('payment:185'), pg_temp.did('shop:arsuz-5'), 'Arsuz Klima Servisi', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0185', 'paid', now() - interval '224 days', now() - interval '194 days', now() - interval '225 days', 'Havale/EFT', now() - interval '225 days', now() - interval '225 days'),
  (pg_temp.did('payment:186'), pg_temp.did('shop:arsuz-5'), 'Arsuz Klima Servisi', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0186', 'paid', now() - interval '254 days', now() - interval '224 days', now() - interval '255 days', null, now() - interval '255 days', now() - interval '255 days'),
  (pg_temp.did('payment:187'), pg_temp.did('shop:payas-1'), 'Payas Kale Pide', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0187', 'paid', now() - interval '6 days', now() + interval '24 days', now() - interval '7 days', 'Havale/EFT', now() - interval '7 days', now() - interval '7 days'),
  (pg_temp.did('payment:188'), pg_temp.did('shop:payas-1'), 'Payas Kale Pide', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0188', 'paid', now() - interval '36 days', now() - interval '6 days', now() - interval '36 days', 'Havale/EFT', now() - interval '36 days', now() - interval '36 days'),
  (pg_temp.did('payment:189'), pg_temp.did('shop:payas-1'), 'Payas Kale Pide', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0189', 'paid', now() - interval '66 days', now() - interval '36 days', now() - interval '66 days', null, now() - interval '66 days', now() - interval '66 days'),
  (pg_temp.did('payment:190'), pg_temp.did('shop:payas-1'), 'Payas Kale Pide', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0190', 'paid', now() - interval '96 days', now() - interval '66 days', now() - interval '96 days', 'Havale/EFT', now() - interval '96 days', now() - interval '96 days'),
  (pg_temp.did('payment:191'), pg_temp.did('shop:payas-1'), 'Payas Kale Pide', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0191', 'paid', now() - interval '126 days', now() - interval '96 days', now() - interval '127 days', 'Havale/EFT', now() - interval '127 days', now() - interval '127 days'),
  (pg_temp.did('payment:192'), pg_temp.did('shop:payas-1'), 'Payas Kale Pide', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0192', 'paid', now() - interval '156 days', now() - interval '126 days', now() - interval '158 days', null, now() - interval '158 days', now() - interval '158 days'),
  (pg_temp.did('payment:193'), pg_temp.did('shop:payas-1'), 'Payas Kale Pide', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0193', 'paid', now() - interval '186 days', now() - interval '156 days', now() - interval '188 days', 'Havale/EFT', now() - interval '188 days', now() - interval '188 days'),
  (pg_temp.did('payment:194'), pg_temp.did('shop:payas-2'), 'Yeşilöz Market', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0194', 'paid', now() - interval '7 days', now() + interval '23 days', now() - interval '8 days', 'Havale/EFT', now() - interval '8 days', now() - interval '8 days'),
  (pg_temp.did('payment:195'), pg_temp.did('shop:payas-2'), 'Yeşilöz Market', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0195', 'paid', now() - interval '37 days', now() - interval '7 days', now() - interval '38 days', null, now() - interval '38 days', now() - interval '38 days'),
  (pg_temp.did('payment:196'), pg_temp.did('shop:payas-2'), 'Yeşilöz Market', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0196', 'paid', now() - interval '67 days', now() - interval '37 days', now() - interval '69 days', 'Havale/EFT', now() - interval '69 days', now() - interval '69 days'),
  (pg_temp.did('payment:197'), pg_temp.did('shop:payas-2'), 'Yeşilöz Market', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0197', 'paid', now() - interval '97 days', now() - interval '67 days', now() - interval '97 days', 'Havale/EFT', now() - interval '97 days', now() - interval '97 days'),
  (pg_temp.did('payment:198'), pg_temp.did('shop:payas-2'), 'Yeşilöz Market', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0198', 'paid', now() - interval '127 days', now() - interval '97 days', now() - interval '127 days', null, now() - interval '127 days', now() - interval '127 days'),
  (pg_temp.did('payment:199'), pg_temp.did('shop:payas-2'), 'Yeşilöz Market', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0199', 'paid', now() - interval '157 days', now() - interval '127 days', now() - interval '158 days', 'Havale/EFT', now() - interval '158 days', now() - interval '158 days'),
  (pg_temp.did('payment:200'), pg_temp.did('shop:payas-3'), 'Kalekent Giyim', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0200', 'paid', now() - interval '14 days', now() + interval '16 days', now() - interval '16 days', 'Havale/EFT', now() - interval '16 days', now() - interval '16 days'),
  (pg_temp.did('payment:201'), pg_temp.did('shop:payas-3'), 'Kalekent Giyim', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0201', 'paid', now() - interval '44 days', now() - interval '14 days', now() - interval '44 days', null, now() - interval '44 days', now() - interval '44 days'),
  (pg_temp.did('payment:202'), pg_temp.did('shop:payas-3'), 'Kalekent Giyim', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0202', 'paid', now() - interval '74 days', now() - interval '44 days', now() - interval '75 days', 'Havale/EFT', now() - interval '75 days', now() - interval '75 days'),
  (pg_temp.did('payment:203'), pg_temp.did('shop:payas-3'), 'Kalekent Giyim', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0203', 'paid', now() - interval '104 days', now() - interval '74 days', now() - interval '106 days', 'Havale/EFT', now() - interval '106 days', now() - interval '106 days'),
  (pg_temp.did('payment:204'), pg_temp.did('shop:payas-3'), 'Kalekent Giyim', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0204', 'paid', now() - interval '134 days', now() - interval '104 days', now() - interval '136 days', null, now() - interval '136 days', now() - interval '136 days'),
  (pg_temp.did('payment:205'), pg_temp.did('shop:payas-3'), 'Kalekent Giyim', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0205', 'paid', now() - interval '164 days', now() - interval '134 days', now() - interval '164 days', 'Havale/EFT', now() - interval '164 days', now() - interval '164 days'),
  (pg_temp.did('payment:206'), pg_temp.did('shop:payas-3'), 'Kalekent Giyim', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0206', 'paid', now() - interval '194 days', now() - interval '164 days', now() - interval '194 days', 'Havale/EFT', now() - interval '194 days', now() - interval '194 days'),
  (pg_temp.did('payment:207'), pg_temp.did('shop:payas-3'), 'Kalekent Giyim', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0207', 'paid', now() - interval '224 days', now() - interval '194 days', now() - interval '224 days', null, now() - interval '224 days', now() - interval '224 days'),
  (pg_temp.did('payment:208'), pg_temp.did('shop:payas-3'), 'Kalekent Giyim', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0208', 'paid', now() - interval '254 days', now() - interval '224 days', now() - interval '254 days', 'Havale/EFT', now() - interval '254 days', now() - interval '254 days'),
  (pg_temp.did('payment:209'), pg_temp.did('shop:altinozu-1'), 'Altınözü Köy Ürünleri', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0209', 'paid', now() - interval '6 days', now() + interval '24 days', now() - interval '7 days', 'Havale/EFT', now() - interval '7 days', now() - interval '7 days'),
  (pg_temp.did('payment:210'), pg_temp.did('shop:altinozu-1'), 'Altınözü Köy Ürünleri', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0210', 'paid', now() - interval '36 days', now() - interval '6 days', now() - interval '37 days', null, now() - interval '37 days', now() - interval '37 days'),
  (pg_temp.did('payment:211'), pg_temp.did('shop:altinozu-1'), 'Altınözü Köy Ürünleri', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0211', 'paid', now() - interval '66 days', now() - interval '36 days', now() - interval '67 days', 'Havale/EFT', now() - interval '67 days', now() - interval '67 days'),
  (pg_temp.did('payment:212'), pg_temp.did('shop:altinozu-2'), 'Hacıpaşa Fırını', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0212', 'paid', now() - interval '13 days', now() + interval '17 days', now() - interval '13 days', 'Havale/EFT', now() - interval '13 days', now() - interval '13 days'),
  (pg_temp.did('payment:213'), pg_temp.did('shop:altinozu-2'), 'Hacıpaşa Fırını', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0213', 'paid', now() - interval '43 days', now() - interval '13 days', now() - interval '43 days', null, now() - interval '43 days', now() - interval '43 days'),
  (pg_temp.did('payment:214'), pg_temp.did('shop:altinozu-2'), 'Hacıpaşa Fırını', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0214', 'paid', now() - interval '73 days', now() - interval '43 days', now() - interval '73 days', 'Havale/EFT', now() - interval '73 days', now() - interval '73 days'),
  (pg_temp.did('payment:215'), pg_temp.did('shop:altinozu-3'), 'Berber Mustafa', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0215', 'paid', now() - interval '13 days', now() + interval '17 days', now() - interval '14 days', 'Havale/EFT', now() - interval '14 days', now() - interval '14 days'),
  (pg_temp.did('payment:216'), pg_temp.did('shop:altinozu-3'), 'Berber Mustafa', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0216', 'paid', now() - interval '43 days', now() - interval '13 days', now() - interval '43 days', null, now() - interval '43 days', now() - interval '43 days'),
  (pg_temp.did('payment:217'), pg_temp.did('shop:altinozu-3'), 'Berber Mustafa', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0217', 'paid', now() - interval '73 days', now() - interval '43 days', now() - interval '73 days', 'Havale/EFT', now() - interval '73 days', now() - interval '73 days'),
  (pg_temp.did('payment:218'), pg_temp.did('shop:altinozu-3'), 'Berber Mustafa', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0218', 'paid', now() - interval '103 days', now() - interval '73 days', now() - interval '105 days', 'Havale/EFT', now() - interval '105 days', now() - interval '105 days'),
  (pg_temp.did('payment:219'), pg_temp.did('shop:altinozu-3'), 'Berber Mustafa', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0219', 'paid', now() - interval '133 days', now() - interval '103 days', now() - interval '133 days', null, now() - interval '133 days', now() - interval '133 days'),
  (pg_temp.did('payment:220'), pg_temp.did('shop:altinozu-3'), 'Berber Mustafa', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0220', 'paid', now() - interval '163 days', now() - interval '133 days', now() - interval '165 days', 'Havale/EFT', now() - interval '165 days', now() - interval '165 days'),
  (pg_temp.did('payment:221'), pg_temp.did('shop:altinozu-3'), 'Berber Mustafa', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0221', 'paid', now() - interval '193 days', now() - interval '163 days', now() - interval '193 days', 'Havale/EFT', now() - interval '193 days', now() - interval '193 days'),
  (pg_temp.did('payment:222'), pg_temp.did('shop:altinozu-3'), 'Berber Mustafa', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0222', 'paid', now() - interval '223 days', now() - interval '193 days', now() - interval '225 days', null, now() - interval '225 days', now() - interval '225 days'),
  (pg_temp.did('payment:223'), pg_temp.did('shop:altinozu-3'), 'Berber Mustafa', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0223', 'paid', now() - interval '253 days', now() - interval '223 days', now() - interval '253 days', 'Havale/EFT', now() - interval '253 days', now() - interval '253 days'),
  (pg_temp.did('payment:224'), pg_temp.did('shop:altinozu-3'), 'Berber Mustafa', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0224', 'paid', now() - interval '283 days', now() - interval '253 days', now() - interval '283 days', 'Havale/EFT', now() - interval '283 days', now() - interval '283 days'),
  (pg_temp.did('payment:225'), pg_temp.did('shop:belen-1'), 'Belen Yayla Kahvaltı Evi', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0225', 'paid', now() - interval '14 days', now() + interval '16 days', now() - interval '14 days', null, now() - interval '14 days', now() - interval '14 days'),
  (pg_temp.did('payment:226'), pg_temp.did('shop:belen-1'), 'Belen Yayla Kahvaltı Evi', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0226', 'paid', now() - interval '44 days', now() - interval '14 days', now() - interval '44 days', 'Havale/EFT', now() - interval '44 days', now() - interval '44 days'),
  (pg_temp.did('payment:227'), pg_temp.did('shop:belen-1'), 'Belen Yayla Kahvaltı Evi', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0227', 'paid', now() - interval '74 days', now() - interval '44 days', now() - interval '74 days', 'Havale/EFT', now() - interval '74 days', now() - interval '74 days'),
  (pg_temp.did('payment:228'), pg_temp.did('shop:belen-1'), 'Belen Yayla Kahvaltı Evi', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0228', 'paid', now() - interval '104 days', now() - interval '74 days', now() - interval '106 days', null, now() - interval '106 days', now() - interval '106 days'),
  (pg_temp.did('payment:229'), pg_temp.did('shop:belen-1'), 'Belen Yayla Kahvaltı Evi', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0229', 'paid', now() - interval '134 days', now() - interval '104 days', now() - interval '136 days', 'Havale/EFT', now() - interval '136 days', now() - interval '136 days'),
  (pg_temp.did('payment:230'), pg_temp.did('shop:belen-2'), 'Bakras Kasabı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0230', 'paid', now() - interval '21 days', now() + interval '9 days', now() - interval '22 days', 'Havale/EFT', now() - interval '22 days', now() - interval '22 days'),
  (pg_temp.did('payment:231'), pg_temp.did('shop:belen-2'), 'Bakras Kasabı', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0231', 'paid', now() - interval '51 days', now() - interval '21 days', now() - interval '53 days', null, now() - interval '53 days', now() - interval '53 days'),
  (pg_temp.did('payment:232'), pg_temp.did('shop:belen-2'), 'Bakras Kasabı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0232', 'paid', now() - interval '81 days', now() - interval '51 days', now() - interval '83 days', 'Havale/EFT', now() - interval '83 days', now() - interval '83 days'),
  (pg_temp.did('payment:233'), pg_temp.did('shop:belen-2'), 'Bakras Kasabı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0233', 'paid', now() - interval '111 days', now() - interval '81 days', now() - interval '111 days', 'Havale/EFT', now() - interval '111 days', now() - interval '111 days'),
  (pg_temp.did('payment:234'), pg_temp.did('shop:belen-2'), 'Bakras Kasabı', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0234', 'paid', now() - interval '141 days', now() - interval '111 days', now() - interval '141 days', null, now() - interval '141 days', now() - interval '141 days'),
  (pg_temp.did('payment:235'), pg_temp.did('shop:belen-2'), 'Bakras Kasabı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0235', 'paid', now() - interval '171 days', now() - interval '141 days', now() - interval '173 days', 'Havale/EFT', now() - interval '173 days', now() - interval '173 days'),
  (pg_temp.did('payment:236'), pg_temp.did('shop:belen-3'), 'Belen Çiçekçilik', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0236', 'paid', now() - interval '18 days', now() + interval '12 days', now() - interval '18 days', 'Havale/EFT', now() - interval '18 days', now() - interval '18 days'),
  (pg_temp.did('payment:237'), pg_temp.did('shop:belen-3'), 'Belen Çiçekçilik', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0237', 'paid', now() - interval '48 days', now() - interval '18 days', now() - interval '50 days', null, now() - interval '50 days', now() - interval '50 days'),
  (pg_temp.did('payment:238'), pg_temp.did('shop:belen-3'), 'Belen Çiçekçilik', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0238', 'paid', now() - interval '78 days', now() - interval '48 days', now() - interval '80 days', 'Havale/EFT', now() - interval '80 days', now() - interval '80 days'),
  (pg_temp.did('payment:239'), pg_temp.did('shop:belen-3'), 'Belen Çiçekçilik', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0239', 'paid', now() - interval '108 days', now() - interval '78 days', now() - interval '109 days', 'Havale/EFT', now() - interval '109 days', now() - interval '109 days'),
  (pg_temp.did('payment:240'), pg_temp.did('shop:belen-3'), 'Belen Çiçekçilik', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0240', 'paid', now() - interval '138 days', now() - interval '108 days', now() - interval '140 days', null, now() - interval '140 days', now() - interval '140 days'),
  (pg_temp.did('payment:241'), pg_temp.did('shop:belen-3'), 'Belen Çiçekçilik', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0241', 'paid', now() - interval '168 days', now() - interval '138 days', now() - interval '170 days', 'Havale/EFT', now() - interval '170 days', now() - interval '170 days'),
  (pg_temp.did('payment:242'), pg_temp.did('shop:belen-4'), 'Kıcı Hırdavat & Ev', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0242', 'paid', now() - interval '28 days', now() + interval '2 days', now() - interval '28 days', 'Havale/EFT', now() - interval '28 days', now() - interval '28 days'),
  (pg_temp.did('payment:243'), pg_temp.did('shop:belen-4'), 'Kıcı Hırdavat & Ev', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0243', 'paid', now() - interval '58 days', now() - interval '28 days', now() - interval '60 days', null, now() - interval '60 days', now() - interval '60 days'),
  (pg_temp.did('payment:244'), pg_temp.did('shop:belen-4'), 'Kıcı Hırdavat & Ev', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0244', 'paid', now() - interval '88 days', now() - interval '58 days', now() - interval '90 days', 'Havale/EFT', now() - interval '90 days', now() - interval '90 days'),
  (pg_temp.did('payment:245'), pg_temp.did('shop:belen-4'), 'Kıcı Hırdavat & Ev', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0245', 'paid', now() - interval '118 days', now() - interval '88 days', now() - interval '118 days', 'Havale/EFT', now() - interval '118 days', now() - interval '118 days'),
  (pg_temp.did('payment:246'), pg_temp.did('shop:belen-4'), 'Kıcı Hırdavat & Ev', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0246', 'paid', now() - interval '148 days', now() - interval '118 days', now() - interval '148 days', null, now() - interval '148 days', now() - interval '148 days'),
  (pg_temp.did('payment:247'), pg_temp.did('shop:belen-4'), 'Kıcı Hırdavat & Ev', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0247', 'paid', now() - interval '178 days', now() - interval '148 days', now() - interval '179 days', 'Havale/EFT', now() - interval '179 days', now() - interval '179 days'),
  (pg_temp.did('payment:248'), pg_temp.did('shop:belen-4'), 'Kıcı Hırdavat & Ev', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0248', 'paid', now() - interval '208 days', now() - interval '178 days', now() - interval '208 days', 'Havale/EFT', now() - interval '208 days', now() - interval '208 days'),
  (pg_temp.did('payment:249'), pg_temp.did('shop:belen-4'), 'Kıcı Hırdavat & Ev', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0249', 'paid', now() - interval '238 days', now() - interval '208 days', now() - interval '240 days', null, now() - interval '240 days', now() - interval '240 days'),
  (pg_temp.did('payment:250'), pg_temp.did('shop:erzin-1'), 'Erzin Kaplıca Kafe', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0250', 'paid', now() - interval '26 days', now() + interval '4 days', now() - interval '26 days', 'Havale/EFT', now() - interval '26 days', now() - interval '26 days'),
  (pg_temp.did('payment:251'), pg_temp.did('shop:erzin-1'), 'Erzin Kaplıca Kafe', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0251', 'paid', now() - interval '56 days', now() - interval '26 days', now() - interval '58 days', 'Havale/EFT', now() - interval '58 days', now() - interval '58 days'),
  (pg_temp.did('payment:252'), pg_temp.did('shop:erzin-1'), 'Erzin Kaplıca Kafe', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0252', 'paid', now() - interval '86 days', now() - interval '56 days', now() - interval '87 days', null, now() - interval '87 days', now() - interval '87 days'),
  (pg_temp.did('payment:253'), pg_temp.did('shop:erzin-1'), 'Erzin Kaplıca Kafe', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0253', 'paid', now() - interval '116 days', now() - interval '86 days', now() - interval '117 days', 'Havale/EFT', now() - interval '117 days', now() - interval '117 days'),
  (pg_temp.did('payment:254'), pg_temp.did('shop:erzin-1'), 'Erzin Kaplıca Kafe', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0254', 'paid', now() - interval '146 days', now() - interval '116 days', now() - interval '147 days', 'Havale/EFT', now() - interval '147 days', now() - interval '147 days'),
  (pg_temp.did('payment:255'), pg_temp.did('shop:erzin-1'), 'Erzin Kaplıca Kafe', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0255', 'paid', now() - interval '176 days', now() - interval '146 days', now() - interval '176 days', null, now() - interval '176 days', now() - interval '176 days'),
  (pg_temp.did('payment:256'), pg_temp.did('shop:erzin-2'), 'Turunçlu Market', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0256', 'paid', now() - interval '19 days', now() + interval '11 days', now() - interval '19 days', 'Havale/EFT', now() - interval '19 days', now() - interval '19 days'),
  (pg_temp.did('payment:257'), pg_temp.did('shop:erzin-2'), 'Turunçlu Market', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0257', 'paid', now() - interval '49 days', now() - interval '19 days', now() - interval '50 days', 'Havale/EFT', now() - interval '50 days', now() - interval '50 days'),
  (pg_temp.did('payment:258'), pg_temp.did('shop:erzin-3'), 'Erzin Narenciye Manav', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0258', 'paid', now() - interval '7 days', now() + interval '23 days', now() - interval '9 days', null, now() - interval '9 days', now() - interval '9 days'),
  (pg_temp.did('payment:259'), pg_temp.did('shop:erzin-4'), 'Erzin Teknik Elektronik', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0259', 'paid', now() - interval '1 days', now() + interval '29 days', now() - interval '1 days', 'Havale/EFT', now() - interval '1 days', now() - interval '1 days'),
  (pg_temp.did('payment:260'), pg_temp.did('shop:erzin-4'), 'Erzin Teknik Elektronik', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0260', 'paid', now() - interval '31 days', now() - interval '1 days', now() - interval '31 days', 'Havale/EFT', now() - interval '31 days', now() - interval '31 days'),
  (pg_temp.did('payment:261'), pg_temp.did('shop:erzin-4'), 'Erzin Teknik Elektronik', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0261', 'paid', now() - interval '61 days', now() - interval '31 days', now() - interval '63 days', null, now() - interval '63 days', now() - interval '63 days'),
  (pg_temp.did('payment:262'), pg_temp.did('shop:erzin-4'), 'Erzin Teknik Elektronik', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0262', 'paid', now() - interval '91 days', now() - interval '61 days', now() - interval '92 days', 'Havale/EFT', now() - interval '92 days', now() - interval '92 days'),
  (pg_temp.did('payment:263'), pg_temp.did('shop:erzin-4'), 'Erzin Teknik Elektronik', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0263', 'paid', now() - interval '121 days', now() - interval '91 days', now() - interval '121 days', 'Havale/EFT', now() - interval '121 days', now() - interval '121 days'),
  (pg_temp.did('payment:264'), pg_temp.did('shop:erzin-4'), 'Erzin Teknik Elektronik', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0264', 'paid', now() - interval '151 days', now() - interval '121 days', now() - interval '152 days', null, now() - interval '152 days', now() - interval '152 days'),
  (pg_temp.did('payment:265'), pg_temp.did('shop:erzin-4'), 'Erzin Teknik Elektronik', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0265', 'paid', now() - interval '181 days', now() - interval '151 days', now() - interval '181 days', 'Havale/EFT', now() - interval '181 days', now() - interval '181 days'),
  (pg_temp.did('payment:266'), pg_temp.did('shop:erzin-4'), 'Erzin Teknik Elektronik', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0266', 'paid', now() - interval '211 days', now() - interval '181 days', now() - interval '211 days', 'Havale/EFT', now() - interval '211 days', now() - interval '211 days'),
  (pg_temp.did('payment:267'), pg_temp.did('shop:erzin-4'), 'Erzin Teknik Elektronik', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0267', 'paid', now() - interval '241 days', now() - interval '211 days', now() - interval '243 days', null, now() - interval '243 days', now() - interval '243 days'),
  (pg_temp.did('payment:268'), pg_temp.did('shop:erzin-4'), 'Erzin Teknik Elektronik', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0268', 'paid', now() - interval '271 days', now() - interval '241 days', now() - interval '272 days', 'Havale/EFT', now() - interval '272 days', now() - interval '272 days'),
  (pg_temp.did('payment:269'), pg_temp.did('shop:hassa-1'), 'Hassa Köy Fırını', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0269', 'paid', now() - interval '10 days', now() + interval '20 days', now() - interval '11 days', 'Havale/EFT', now() - interval '11 days', now() - interval '11 days'),
  (pg_temp.did('payment:270'), pg_temp.did('shop:hassa-1'), 'Hassa Köy Fırını', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0270', 'paid', now() - interval '40 days', now() - interval '10 days', now() - interval '42 days', null, now() - interval '42 days', now() - interval '42 days'),
  (pg_temp.did('payment:271'), pg_temp.did('shop:hassa-1'), 'Hassa Köy Fırını', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0271', 'paid', now() - interval '70 days', now() - interval '40 days', now() - interval '72 days', 'Havale/EFT', now() - interval '72 days', now() - interval '72 days'),
  (pg_temp.did('payment:272'), pg_temp.did('shop:hassa-1'), 'Hassa Köy Fırını', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0272', 'paid', now() - interval '100 days', now() - interval '70 days', now() - interval '100 days', 'Havale/EFT', now() - interval '100 days', now() - interval '100 days'),
  (pg_temp.did('payment:273'), pg_temp.did('shop:hassa-1'), 'Hassa Köy Fırını', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0273', 'paid', now() - interval '130 days', now() - interval '100 days', now() - interval '130 days', null, now() - interval '130 days', now() - interval '130 days'),
  (pg_temp.did('payment:274'), pg_temp.did('shop:hassa-1'), 'Hassa Köy Fırını', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0274', 'paid', now() - interval '160 days', now() - interval '130 days', now() - interval '161 days', 'Havale/EFT', now() - interval '161 days', now() - interval '161 days'),
  (pg_temp.did('payment:275'), pg_temp.did('shop:hassa-1'), 'Hassa Köy Fırını', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0275', 'paid', now() - interval '190 days', now() - interval '160 days', now() - interval '192 days', 'Havale/EFT', now() - interval '192 days', now() - interval '192 days'),
  (pg_temp.did('payment:276'), pg_temp.did('shop:hassa-1'), 'Hassa Köy Fırını', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0276', 'paid', now() - interval '220 days', now() - interval '190 days', now() - interval '221 days', null, now() - interval '221 days', now() - interval '221 days'),
  (pg_temp.did('payment:277'), pg_temp.did('shop:hassa-2'), 'Aktepe Market', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0277', 'paid', now() - interval '9 days', now() + interval '21 days', now() - interval '9 days', 'Havale/EFT', now() - interval '9 days', now() - interval '9 days'),
  (pg_temp.did('payment:278'), pg_temp.did('shop:hassa-2'), 'Aktepe Market', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0278', 'paid', now() - interval '39 days', now() - interval '9 days', now() - interval '40 days', 'Havale/EFT', now() - interval '40 days', now() - interval '40 days'),
  (pg_temp.did('payment:279'), pg_temp.did('shop:hassa-2'), 'Aktepe Market', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0279', 'paid', now() - interval '69 days', now() - interval '39 days', now() - interval '69 days', null, now() - interval '69 days', now() - interval '69 days'),
  (pg_temp.did('payment:280'), pg_temp.did('shop:hassa-2'), 'Aktepe Market', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0280', 'paid', now() - interval '99 days', now() - interval '69 days', now() - interval '99 days', 'Havale/EFT', now() - interval '99 days', now() - interval '99 days'),
  (pg_temp.did('payment:281'), pg_temp.did('shop:hassa-2'), 'Aktepe Market', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0281', 'paid', now() - interval '129 days', now() - interval '99 days', now() - interval '131 days', 'Havale/EFT', now() - interval '131 days', now() - interval '131 days'),
  (pg_temp.did('payment:282'), pg_temp.did('shop:hassa-2'), 'Aktepe Market', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0282', 'paid', now() - interval '159 days', now() - interval '129 days', now() - interval '160 days', null, now() - interval '160 days', now() - interval '160 days'),
  (pg_temp.did('payment:283'), pg_temp.did('shop:hassa-3'), 'Kuaför Elif', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0283', 'paid', now() - interval '23 days', now() + interval '7 days', now() - interval '24 days', 'Havale/EFT', now() - interval '24 days', now() - interval '24 days'),
  (pg_temp.did('payment:284'), pg_temp.did('shop:hassa-3'), 'Kuaför Elif', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0284', 'paid', now() - interval '53 days', now() - interval '23 days', now() - interval '54 days', 'Havale/EFT', now() - interval '54 days', now() - interval '54 days'),
  (pg_temp.did('payment:285'), pg_temp.did('shop:kumlu-1'), 'Kumlu Ova Market', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0285', 'paid', now() - interval '2 days', now() + interval '28 days', now() - interval '2 days', null, now() - interval '2 days', now() - interval '2 days'),
  (pg_temp.did('payment:286'), pg_temp.did('shop:kumlu-1'), 'Kumlu Ova Market', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0286', 'paid', now() - interval '32 days', now() - interval '2 days', now() - interval '34 days', 'Havale/EFT', now() - interval '34 days', now() - interval '34 days'),
  (pg_temp.did('payment:287'), pg_temp.did('shop:kumlu-2'), 'Hamam Köyü Kasabı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0287', 'paid', now() - interval '1 days', now() + interval '29 days', now() - interval '1 days', 'Havale/EFT', now() - interval '1 days', now() - interval '1 days'),
  (pg_temp.did('payment:288'), pg_temp.did('shop:kumlu-2'), 'Hamam Köyü Kasabı', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0288', 'paid', now() - interval '31 days', now() - interval '1 days', now() - interval '33 days', null, now() - interval '33 days', now() - interval '33 days'),
  (pg_temp.did('payment:289'), pg_temp.did('shop:kumlu-2'), 'Hamam Köyü Kasabı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0289', 'paid', now() - interval '61 days', now() - interval '31 days', now() - interval '61 days', 'Havale/EFT', now() - interval '61 days', now() - interval '61 days'),
  (pg_temp.did('payment:290'), pg_temp.did('shop:kumlu-2'), 'Hamam Köyü Kasabı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0290', 'paid', now() - interval '91 days', now() - interval '61 days', now() - interval '93 days', 'Havale/EFT', now() - interval '93 days', now() - interval '93 days'),
  (pg_temp.did('payment:291'), pg_temp.did('shop:kumlu-2'), 'Hamam Köyü Kasabı', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0291', 'paid', now() - interval '121 days', now() - interval '91 days', now() - interval '123 days', null, now() - interval '123 days', now() - interval '123 days'),
  (pg_temp.did('payment:292'), pg_temp.did('shop:kumlu-2'), 'Hamam Köyü Kasabı', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0292', 'paid', now() - interval '151 days', now() - interval '121 days', now() - interval '152 days', 'Havale/EFT', now() - interval '152 days', now() - interval '152 days'),
  (pg_temp.did('payment:293'), pg_temp.did('shop:kumlu-3'), 'Kumlu Durak Kafe', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0293', 'paid', now() - interval '11 days', now() + interval '19 days', now() - interval '13 days', 'Havale/EFT', now() - interval '13 days', now() - interval '13 days'),
  (pg_temp.did('payment:294'), pg_temp.did('shop:kumlu-3'), 'Kumlu Durak Kafe', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0294', 'paid', now() - interval '41 days', now() - interval '11 days', now() - interval '42 days', null, now() - interval '42 days', now() - interval '42 days'),
  (pg_temp.did('payment:295'), pg_temp.did('shop:kumlu-3'), 'Kumlu Durak Kafe', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0295', 'paid', now() - interval '71 days', now() - interval '41 days', now() - interval '73 days', 'Havale/EFT', now() - interval '73 days', now() - interval '73 days'),
  (pg_temp.did('payment:296'), pg_temp.did('shop:kumlu-3'), 'Kumlu Durak Kafe', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0296', 'paid', now() - interval '101 days', now() - interval '71 days', now() - interval '103 days', 'Havale/EFT', now() - interval '103 days', now() - interval '103 days'),
  (pg_temp.did('payment:297'), pg_temp.did('shop:yayladagi-1'), 'Yayladağı Köy Ürünleri', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0297', 'paid', now() - interval '24 days', now() + interval '6 days', now() - interval '24 days', null, now() - interval '24 days', now() - interval '24 days'),
  (pg_temp.did('payment:298'), pg_temp.did('shop:yayladagi-1'), 'Yayladağı Köy Ürünleri', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0298', 'paid', now() - interval '54 days', now() - interval '24 days', now() - interval '55 days', 'Havale/EFT', now() - interval '55 days', now() - interval '55 days'),
  (pg_temp.did('payment:299'), pg_temp.did('shop:yayladagi-1'), 'Yayladağı Köy Ürünleri', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0299', 'paid', now() - interval '84 days', now() - interval '54 days', now() - interval '86 days', 'Havale/EFT', now() - interval '86 days', now() - interval '86 days'),
  (pg_temp.did('payment:300'), pg_temp.did('shop:yayladagi-1'), 'Yayladağı Köy Ürünleri', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0300', 'paid', now() - interval '114 days', now() - interval '84 days', now() - interval '115 days', null, now() - interval '115 days', now() - interval '115 days'),
  (pg_temp.did('payment:301'), pg_temp.did('shop:yayladagi-1'), 'Yayladağı Köy Ürünleri', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0301', 'paid', now() - interval '144 days', now() - interval '114 days', now() - interval '144 days', 'Havale/EFT', now() - interval '144 days', now() - interval '144 days'),
  (pg_temp.did('payment:302'), pg_temp.did('shop:yayladagi-1'), 'Yayladağı Köy Ürünleri', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0302', 'paid', now() - interval '174 days', now() - interval '144 days', now() - interval '176 days', 'Havale/EFT', now() - interval '176 days', now() - interval '176 days'),
  (pg_temp.did('payment:303'), pg_temp.did('shop:yayladagi-2'), 'Yayladağı Fırını', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0303', 'paid', now() - interval '14 days', now() + interval '16 days', now() - interval '15 days', null, now() - interval '15 days', now() - interval '15 days'),
  (pg_temp.did('payment:304'), pg_temp.did('shop:yayladagi-2'), 'Yayladağı Fırını', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0304', 'paid', now() - interval '44 days', now() - interval '14 days', now() - interval '44 days', 'Havale/EFT', now() - interval '44 days', now() - interval '44 days'),
  (pg_temp.did('payment:305'), pg_temp.did('shop:yayladagi-2'), 'Yayladağı Fırını', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0305', 'paid', now() - interval '74 days', now() - interval '44 days', now() - interval '74 days', 'Havale/EFT', now() - interval '74 days', now() - interval '74 days'),
  (pg_temp.did('payment:306'), pg_temp.did('shop:yayladagi-2'), 'Yayladağı Fırını', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0306', 'paid', now() - interval '104 days', now() - interval '74 days', now() - interval '105 days', null, now() - interval '105 days', now() - interval '105 days'),
  (pg_temp.did('payment:307'), pg_temp.did('shop:yayladagi-2'), 'Yayladağı Fırını', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0307', 'paid', now() - interval '134 days', now() - interval '104 days', now() - interval '136 days', 'Havale/EFT', now() - interval '136 days', now() - interval '136 days'),
  (pg_temp.did('payment:308'), pg_temp.did('shop:yayladagi-3'), 'Ürgüdül Çay Bahçesi', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0308', 'paid', now() - interval '28 days', now() + interval '2 days', now() - interval '28 days', 'Havale/EFT', now() - interval '28 days', now() - interval '28 days'),
  (pg_temp.did('payment:309'), pg_temp.did('shop:yayladagi-3'), 'Ürgüdül Çay Bahçesi', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0309', 'paid', now() - interval '58 days', now() - interval '28 days', now() - interval '58 days', null, now() - interval '58 days', now() - interval '58 days'),
  (pg_temp.did('payment:310'), pg_temp.did('shop:yayladagi-3'), 'Ürgüdül Çay Bahçesi', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0310', 'paid', now() - interval '88 days', now() - interval '58 days', now() - interval '90 days', 'Havale/EFT', now() - interval '90 days', now() - interval '90 days'),
  (pg_temp.did('payment:311'), pg_temp.did('shop:yayladagi-3'), 'Ürgüdül Çay Bahçesi', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0311', 'paid', now() - interval '118 days', now() - interval '88 days', now() - interval '120 days', 'Havale/EFT', now() - interval '120 days', now() - interval '120 days'),
  (pg_temp.did('payment:312'), pg_temp.did('shop:yayladagi-3'), 'Ürgüdül Çay Bahçesi', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0312', 'paid', now() - interval '148 days', now() - interval '118 days', now() - interval '149 days', null, now() - interval '149 days', now() - interval '149 days'),
  (pg_temp.did('payment:313'), pg_temp.did('shop:yayladagi-3'), 'Ürgüdül Çay Bahçesi', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0313', 'paid', now() - interval '178 days', now() - interval '148 days', now() - interval '178 days', 'Havale/EFT', now() - interval '178 days', now() - interval '178 days'),
  (pg_temp.did('payment:314'), pg_temp.did('shop:yayladagi-3'), 'Ürgüdül Çay Bahçesi', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0314', 'paid', now() - interval '208 days', now() - interval '178 days', now() - interval '210 days', 'Havale/EFT', now() - interval '210 days', now() - interval '210 days'),
  (pg_temp.did('payment:315'), pg_temp.did('shop:belen-4'), 'Kıcı Hırdavat & Ev', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0315', 'pending', null, null, null, 'Havale bekleniyor', now() - interval '1 days', now() - interval '1 days'),
  (pg_temp.did('payment:316'), pg_temp.did('shop:yayladagi-3'), 'Ürgüdül Çay Bahçesi', 250, 'TRY', 30, 'iyzico', 'DEMO-IYZ-0316', 'failed', null, null, null, 'Kart limiti yetersiz', now() - interval '1 days', now() - interval '1 days'),
  (pg_temp.did('payment:317'), pg_temp.did('shop:iskenderun-6'), 'Sahil Kuaför Nur', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0317', 'pending', null, null, null, 'Yenileme hatırlatması gönderildi', now() - interval '2 days', now() - interval '2 days'),
  (pg_temp.did('payment:318'), pg_temp.did('shop:reyhanli-5'), 'Atatürk Caddesi Giyim', 250, 'TRY', 30, 'manual', 'DEMO-MAN-0318', 'refunded', null, null, now() - interval '1 days', 'İşletme kapanışı nedeniyle iade', now() - interval '1 days', now() - interval '1 days');

-- -------------------------------------------------------------------------------------
-- 8. Vitrin: banner + duyuru, bildirim geçmişi, KVKK başvuruları
--    (planlanmış bildirim YOK: gönderim kuyruğu demo yüzünden gerçek kullanıcılara mesaj atmaz)
-- -------------------------------------------------------------------------------------
insert into public.banners (id, title, subtitle, bg_color, link_type, link_value, district, starts_at, ends_at, is_active, sort) values
  (pg_temp.did('banner:1'), 'Hatay''ın esnafı burada', '15 ilçeden yüzlerce fırsat — haritadan yakınındaki esnafı keşfet', '#B23A2B', 'route', '/map', null, now() - interval '10 days', null, true, 1),
  (pg_temp.did('banner:2'), 'Künefe haftası başladı', 'Kurtuluş Künefe & Tatlı''da porsiyon 179 TL', '#8A4B14', 'campaign', pg_temp.did('campaign:antakya-1:1')::text, null, now() - interval '4 days', now() + interval '10 days', true, 2),
  (pg_temp.did('banner:3'), 'İskenderun sahil lezzetleri', 'Liman Balık Restoran''da günlük taze balık', '#1F5F8B', 'shop', pg_temp.did('shop:iskenderun-1')::text, 'iskenderun', now() - interval '3 days', now() + interval '20 days', true, 3),
  (pg_temp.did('banner:4'), 'Kış indirimleri', 'Giyim ve ev ürünlerinde %40''a varan fırsatlar', '#1F6F5C', 'route', '/shops', null, now() - interval '2 days', now() + interval '25 days', true, 4),
  (pg_temp.did('banner:5'), 'Kurban Bayramı fırsatları', 'Geçmiş dönem banner''ı (süresi doldu)', '#6B4C9A', 'none', null, null, now() - interval '60 days', now() - interval '40 days', false, 5);

insert into public.announcements (id, title, body, kind, audience, district, link_type, link_value, starts_at, ends_at, is_active, dismissible, sort) values
  (pg_temp.did('announcement:1'), 'Fırsat alarmı kur', 'Takip ettiğin esnaf yeni kampanya açtığında ya da ilçende anlık fırsat çıktığında ilk sen haberdar ol.', 'promo', 'customers', null, 'route', '/alerts', now() - interval '5 days', now() + interval '30 days', true, true, 1),
  (pg_temp.did('announcement:2'), 'Aylık performans raporu yayında', 'Performans sekmesinden geçen ayın görüntülenme, arama ve yol tarifi özetini inceleyebilirsiniz.', 'info', 'merchants', null, 'route', '/merchant/stats', now() - interval '3 days', now() + interval '20 days', true, true, 1);

insert into public.push_notifications (id, title, body, audience, district, category, route, channel, status, target_count, success_count, failure_count, sent_at, created_at, updated_at) values
  (pg_temp.did('push:1'), 'Hafta sonu fırsatları başladı', 'Antakya''da künefe, kebap ve kahvaltıda indirimler seni bekliyor.', 'customers', 'antakya', null, '/', 'push', 'sent', 412, 398, 14, now() - interval '22 days', now() - interval '22 days', now() - interval '22 days'),
  (pg_temp.did('push:2'), 'İskenderun''da yeni esnaflar', 'Sahil şeridindeki yeni işletmeleri haritada keşfet.', 'customers', 'iskenderun', null, '/map', 'push', 'sent', 287, 279, 8, now() - interval '15 days', now() - interval '15 days', now() - interval '15 days'),
  (pg_temp.did('push:3'), 'Aboneliğiniz bitmek üzere', 'Kampanyalarınızın yayında kalması için aboneliğinizi yenileyin.', 'merchants_expiring', null, null, '/merchant/subscription', 'push', 'sent', 6, 6, 0, now() - interval '9 days', now() - interval '9 days', now() - interval '9 days'),
  (pg_temp.did('push:4'), 'Yeni özellik: canlı durum notu', 'Müşterilerinize "Taze ürün geldi" gibi kısa notlar paylaşın.', 'merchants_active', null, null, '/merchant/shop', 'push', 'sent', 58, 55, 3, now() - interval '4 days', now() - interval '4 days', now() - interval '4 days'),
  (pg_temp.did('push:5'), 'Fırıncılarda sabah fırsatı', 'Mahallendeki fırınlarda sıcak ekmek ve kaytaz kampanyaları.', 'customers', null, 'firin-tatli', '/', 'push', 'failed', 0, 0, 0, null, now() - interval '2 days', now() - interval '2 days');
update public.push_notifications set error = 'FCM yapılandırması eksik (demo kaydı)' where id = pg_temp.did('push:5');

insert into public.privacy_requests (id, user_id, name, email, phone, kind, message, status, response, due_at, completed_at, created_at, updated_at)
select pg_temp.did('privacy:' || x.i), pg_temp.did('user:' || x.ukey), u.name, u.email, u.phone, x.kind, x.msg, x.status, x.resp,
       now() - make_interval(days => x.d) + interval '30 days',
       case when x.status = 'completed' then now() - make_interval(days => x.d - 6) end,
       now() - make_interval(days => x.d), now() - make_interval(days => greatest(x.d - 6, 0))
from (values
  (1, 'cust-03', 'export', 'Hakkımda tutulan verilerin bir kopyasını talep ediyorum.', 'open', null::text, 3),
  (2, 'cust-11', 'deletion', 'Hesabımı ve tüm verilerimi silmenizi istiyorum.', 'in_progress', null, 9),
  (3, 'cust-24', 'correction', 'Telefon numaram hatalı kayıtlı, düzeltilmesini rica ederim.', 'completed', 'Telefon numaranız güncellendi.', 20)
) x(i, ukey, kind, msg, status, resp, d)
join demo_users u on u.key = x.ukey;

commit;

-- Özet
select 'kullanıcı' as tablo, count(*) from public.profiles where email like '%@hatayesnafim.test'
union all select 'işletme', count(*) from public.shops s join public.profiles p on p.id = s.owner_id where p.email like '%@hatayesnafim.test'
union all select 'kampanya', count(*) from public.campaigns c join public.shops s on s.id = c.shop_id join public.profiles p on p.id = s.owner_id where p.email like '%@hatayesnafim.test'
union all select 'günlük istatistik', count(*) from public.daily_stats d join public.shops s on s.id = d.shop_id join public.profiles p on p.id = s.owner_id where p.email like '%@hatayesnafim.test';

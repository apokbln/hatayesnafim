# Hatay Mobil Esnafım — MVP

Hatay'daki yerel esnafın haftalık kampanyalarını paylaştığı, müşterilerin ilçe ve kategoriye göre gezdiği platform.

```
hatay-esnafim/
├─ supabase/                 Supabase (veritabanı + kimlik + görsel deposu + Edge Functions)
│   ├─ migrations/           Postgres şeması, RLS, RPC fonksiyonları, storage politikaları
│   ├─ functions/            account (kayıt / hesap silme), admin (esnaf açma, şifre, hesap kapatma), push (FCM)
│   ├─ scripts/seed.mjs      Admin hesabı + demo veriler
│   ├─ scripts/render-legal.mjs  Yasal metinleri statik HTML olarak üretir
│   └─ legal/                Yasal metin şablonları
├─ mobile/                   Flutter mobil uygulama (Müşteri + Esnaf) — lib/main.dart
├─ admin-panel/              Web yönetim paneli (React + TypeScript + Tailwind + Vite)
└─ docs/ARCHITECTURE.md      Mimari kararlar
```

> **Not (28.11.2026):** Proje MongoDB + Express'ten **Supabase**'e taşındı. Ayrı bir API sunucusu yoktur;
> uygulama ve admin paneli doğrudan Supabase'e bağlanır. Yetki kontrolleri veritabanı fonksiyonlarındadır.

---

## 1. Gerekenler

| Program | Nereden | Kontrol |
|---|---|---|
| Flutter SDK (stable) | docs.flutter.dev | `flutter doctor` |
| Supabase CLI | `brew install supabase/tap/supabase` | `supabase --version` |
| Node.js 20+ | nodejs.org | `node -v` (yalnızca seed / yasal metin betikleri için) |

---

## 2. Supabase projesini kur (bir kez)

Proje: `https://tzxvbftxepcrqqejhwnq.supabase.co`

```bash
supabase login                                   # projenin bulunduğu hesapla
supabase link --project-ref tzxvbftxepcrqqejhwnq
supabase db push                                 # supabase/migrations → şema, fonksiyonlar, storage kovası, pg_cron görevi
supabase functions deploy account admin push images     # Edge Functions
```

> CLI kullanmak istemezseniz: Dashboard → **SQL Editor**'e `supabase/migrations/20261128000000_init.sql` içeriğini
> yapıştırıp çalıştırın; fonksiyonları `supabase functions deploy` ile yükleyin.

### Dashboard ayarları

1. **Authentication → Sign In / Providers → Email**
   - *Allow new users to sign up*: **kapalı** (kayıt `account` Edge Function'ı ile yapılır; doğrudan signUp gerekmez)
   - *Confirm email*: **kapalı** (eski sistemle aynı: hesap hemen kullanılabilir)
   - *Email OTP Length*: **6**
2. **Authentication → Emails → SMTP Settings** → *Enable Custom SMTP* (Resend):

   | Alan | Değer |
   |---|---|
   | Sender email | `destek@hatayesnafim.com` (Resend'de doğrulanmış alan adından) |
   | Sender name | `Hatay Mobil Esnafım` |
   | Host | `smtp.resend.com` |
   | Port | `465` |
   | Username | `resend` |
   | Password | Resend API anahtarı (`re_...`) |

   Alan adını önce Resend → **Domains** bölümünden ekleyip DNS kayıtlarıyla (SPF, DKIM) doğrulayın; doğrulanmamış
   adresten gönderim yapılamaz. Supabase'in yerleşik e-postası saatte birkaç e-postayla sınırlıdır ve yalnızca
   ekip üyelerine gider; canlıda özel SMTP zorunludur. Ardından **Authentication → Rate Limits → Emails** sınırını
   ihtiyaca göre yükseltin.
3. **Authentication → Emails → Reset Password** şablonu — uygulama 6 haneli kod bekler.
   Konu: `Şifre sıfırlama kodunuz: {{ .Token }}`, gövde: [`supabase/templates/reset-password.html`](supabase/templates/reset-password.html)
   dosyasının içeriği.
4. **Ayarlar** (destek telefonu, abonelik ücreti, yasal metin adresi) → SQL Editor:
   ```sql
   update app_config set
     subscription_price_try = 250,
     support_phone = '05358577789', support_whatsapp = '905358577789', support_email = 'destek@hatayesnafim.com',
     legal_base_url = 'https://ALANADINIZ.com';   -- yasal sayfaların yayınlandığı adres
   ```

> Uygulama ayarlarının çoğu (abonelik ücreti, destek bilgileri, bakım modu, kampanya onayı, yasaklı kelimeler,
> ilçe/kategori listeleri, yasal metinler, SSS, özellik anahtarları) artık **Yönetim Paneli → Uygulama Ayarları**
> ve **Yasal Metinler ve SSS** sayfalarından yönetilir; SQL gerekmez.

### Bildirim ve iletişim kanalları

Panelde **Bildirim ve İletişim** sayfası üç kanalı destekler. Ayarlanmayan kanal panelde "ayarlı değil" olarak görünür.

| Kanal | Secret'lar |
|---|---|
| Push (FCM) | `FIREBASE_SERVICE_ACCOUNT` — Firebase → Proje ayarları → *Hizmet hesapları* → **Yeni özel anahtar oluştur** (JSON) |
| E-posta (Resend) | `RESEND_API_KEY`, `MAIL_FROM` (ör. `Hatay Mobil Esnafım <destek@hatayesnafim.com>`, alan adı Resend'de doğrulanmış olmalı) |
| SMS (Netgsm) | `NETGSM_USERCODE`, `NETGSM_PASSWORD`, `NETGSM_HEADER` (onaylı SMS başlığı) |

```bash
supabase secrets set FIREBASE_SERVICE_ACCOUNT="$(cat firebase-service-account.json)"
supabase secrets set RESEND_API_KEY=re_xxx MAIL_FROM="Hatay Mobil Esnafım <destek@hatayesnafim.com>"
supabase secrets set NETGSM_USERCODE=... NETGSM_PASSWORD=... NETGSM_HEADER=...
supabase functions deploy push
```

iOS için APNs anahtarını Firebase'e yükleyin (Proje ayarları → Cloud Messaging → APNs Authentication Key).

> ⚠️ Ticari elektronik ileti (reklam/kampanya duyurusu) gönderimi için alıcıların İYS onayı gerekir.
> E-posta ve SMS kanallarını yalnızca bilgilendirme amaçlı (abonelik hatırlatma vb.) kullanın.

### Zamanlanmış gönderim (pg_cron + pg_net)

`20261129000000_admin_panel_v2.sql` migration'ı `pg_cron` ve `pg_net` eklentilerini açar ve her dakika çalışan
`dispatch-scheduled-messages` görevini kurar. Görev, zamanı gelen mesaj varsa `push` fonksiyonunu çağırır.

- Eklentiler açılamazsa migration bir uyarıyla devam eder: Dashboard → **Database → Extensions** → `pg_cron` ve `pg_net`'i açıp
  migration'ın son `do $$ ... $$` bloğunu SQL Editor'de tekrar çalıştırın.
- Fonksiyon adresi `private.settings` tablosundaki `functions_url` değerinden okunur (varsayılan: bu projenin adresi).
  Farklı bir projede: `update private.settings set value = 'https://PROJE.supabase.co/functions/v1' where key = 'functions_url';`

### Yönetici rolleri

| Rol | Erişim |
|---|---|
| Süper Admin | Her şey |
| Moderatör | Genel bakış, analiz, esnafları görüntüleme, kampanyalar, onay kuyruğu, şikayetler |
| Muhasebe | Genel bakış, analiz + gelir raporu, esnafları görüntüleme, abonelik uzatma, ödemeler |

Yeni yönetici: **Kullanıcılar ve Yöneticiler → Yönetici ekle** (geçici şifre üretilir, ilk girişte değiştirilir).
Yetki kontrolleri veritabanında (`private.require_perm`) ve Edge Function'larda yapılır; panel yalnızca yetkili sayfaları gösterir.
Tüm yönetici işlemleri **İşlem Kaydı**'na yazılır.

---

## 3. Admin hesabı ve demo veriler

```bash
cp supabase/.env.example supabase/.env     # SUPABASE_SECRET_KEY + ADMIN_EMAIL / ADMIN_PASSWORD doldurun
node supabase/scripts/seed.mjs             # admin hesabı
node supabase/scripts/seed.mjs --demo      # + 4 onaylı demo esnaf, 1 bekleyen esnaf, örnek kampanyalar
node supabase/scripts/seed.mjs --reset-admin-password
```

**Geniş demo verisi (15 ilçenin tamamı):** `supabase/scripts/seed_demo.sql` — 67 işletme, ~220 kampanya (aktif / yaklaşan /
bitmiş / anlık fırsat / vitrin / moderasyon), 41 müşteri, son 60 günün performans istatistikleri, takipler, şikayetler, ödemeler,
banner ve duyurular. Tekrar çalıştırılabilir; görseller boştur. Yalnızca geliştirme/test projesinde kullanın.

```bash
psql "$DATABASE_URL" -f supabase/scripts/seed_demo.sql      # veya SQL Editor'e yapıştırın
```

Girişler (şifre `Demo.12345`): esnaf `demo.esnaf@hatayesnafim.test`, müşteri `demo.musteri@hatayesnafim.test`.
Kaldırma bloğu dosyanın başındaki açıklamadadır (tüm `@hatayesnafim.test` hesapları ve bağlı veriler silinir).

> ⚠️ **Secret key** (`sb_secret_...`) yalnızca `supabase/.env` içinde ve sunucu tarafında kullanılır.
> Mobil uygulamaya, `mobile/` klasörüne veya git'e **asla** konmaz. Uygulama yalnızca *publishable key* kullanır.

---

## 4. Mobil uygulamayı çalıştır

```bash
cd mobile
flutter pub get
flutter run
```

Supabase adresi ve publishable key `lib/core/config/env.dart` içinde varsayılan olarak tanımlıdır.
Farklı bir proje için: `flutter run --dart-define-from-file=prod.json` (örnek: `prod.json.example`).

---

## 5. Yönetim paneli (React)

`admin-panel/` klasöründe; React 18 + TypeScript + Tailwind CSS + Vite. Veriler doğrudan Supabase'ten gelir
(aynı RPC'ler ve Edge Function'lar); ayrı bir API sunucusu yoktur. Gereken: Node.js 20+.

```bash
cd admin-panel
npm install
npm run dev          # http://localhost:5000
npm run build        # canlı → dist/
```

Supabase adresi ve publishable key `src/lib/supabase.ts` içinde varsayılan olarak tanımlıdır. Farklı bir proje için
`.env.example` → `.env` kopyalayıp `VITE_SUPABASE_URL` / `VITE_SUPABASE_PUBLISHABLE_KEY` girin. **Secret key asla konmaz.**

### Vercel'de yayınlama

Repo kökündeki `vercel.json` hazır; Vercel'de ek ayar gerekmez:

1. vercel.com → **Add New → Project** → GitHub'daki `hatayesnafim` reposunu seçin (**Import**).
2. *Framework Preset*: **Other** bırakın, *Root Directory*: **boş (repo kökü)**. Build/Output ayarları `vercel.json`'dan okunur:
   `npm ci --prefix admin-panel` → `npm run build --prefix admin-panel` → `admin-panel/dist`.

   Yayın düzeni: `/` herkese açık tanıtım sayfası (`admin-panel/site/index.html`), `/legal/*` yasal metinler
   (`admin-panel/site/legal/`), **`/panel`** yönetim paneli (React uygulaması, `base: '/panel/'`).
3. **Deploy**. Sonraki her `git push` (master) otomatik yayınlanır; diğer dallar önizleme adresi alır.
4. (İsteğe bağlı) *Settings → Domains*: alan adınızı ekleyin. Panel `https://ALANADINIZ.com/panel` adresindedir.
5. (İsteğe bağlı) Farklı bir Supabase projesi için *Settings → Environment Variables*:
   `VITE_SUPABASE_URL`, `VITE_SUPABASE_PUBLISHABLE_KEY` (girilmezse varsayılan proje kullanılır).

Yasal sayfalar aynı adreste `/legal/kvkk.html` vb. olarak yayınlanır; bu adresin kökünü panelden
**Uygulama Ayarları → Genel → Yasal metin web adresi** alanına yazın.

> Alternatif: Vercel'de *Root Directory* = `admin-panel` seçilirse `admin-panel/vercel.json` kullanılır (Output: `dist`).

---

## 6. Yasal metinler (KVKK, gizlilik, koşullar, hesap silme)

Metinler veritabanında tutulur ve **Yönetim Paneli → Yasal Metinler ve SSS** sayfasından düzenlenir; mobil uygulama
bunları kendi içinde gösterir. "Kullanıcılardan yeniden onay iste" seçilirse sürüm yükselir ve tüm kullanıcılar bir
sonraki girişte yeni Kullanım Koşulları'nı onaylar. Mağaza listeleri (Google Play) için statik web sayfaları da üretilebilir:

```bash
node supabase/scripts/render-legal.mjs      # → admin-panel/site/legal/*.html
```

Yönetim paneli derlemesiyle birlikte `https://ALANADINIZ.com/legal/kvkk.html` gibi yayınlanır.
Bu adresin kökünü `app_config.legal_base_url` alanına yazın; uygulama bağlantıları oradan alır.
Google Play için: *Gizlilik politikası* → `/legal/gizlilik.html`, *Hesap silme* → `/legal/hesap-silme.html`.

---

## 7. Deneme senaryosu

| # | Nerede | Ne yapılır | Beklenen |
|---|---|---|---|
| 1 | Mobil | Uygulamayı aç | Demo kampanyalar kart görünümünde listelenir |
| 2 | Mobil | Sol üstten "Defne" seç, "Kasap / Manav" çipine dokun | Liste filtrelenir |
| 3 | Mobil | Bir kampanyaya dokun | Detay, adres, Ara / WhatsApp butonları |
| 4 | Mobil | Hesabım → "Esnaf mısınız?" → formu doldur | "Başvurunuz inceleniyor" ekranı |
| 5 | Admin | Genel Bakış → bekleyen esnaf → **Onayla** (14 gün) | Durum "Onaylı", abonelik 14 gün |
| 6 | Mobil | Esnaf ekranında "Durumu kontrol et" | Kampanyalarım sekmeleri açılır |
| 7 | Mobil | **Kampanya Ekle** → görsel, başlık, fiyat, süre | "Yayında" sekmesinde ve müşteri akışında görünür |
| 8 | Admin | Esnaf detayı → **Süre ekle / ayarla** → geçmiş bir tarih | Kampanyaları müşteri akışından anında kaybolur |
| 9 | Admin | Tekrar **30 gün ekle**, tutar gir | Kampanyalar geri gelir; Ödemeler sayfasında kayıt oluşur |
| 10 | Admin | Ayarlar → Moderasyon → **Kampanya onayı** aç | Esnafın yeni kampanyası "İncelemede" sekmesine düşer |
| 11 | Admin | Onay Kuyruğu → **Onayla** | Kampanya müşteri akışında görünür, esnafa bildirim gider |
| 12 | Admin | Vitrin → Banner ekle, bir kampanyayı **Sponsorlu** yap | Ana sayfada banner ve "Öne çıkanlar" şeridi |
| 13 | Admin | Ayarlar → **Bakım modu** aç | Mobil uygulama bakım ekranı gösterir |
| 14 | Mobil | Hesabım → **KVKK başvurusu** | Panelde KVKK Başvuruları'nda 30 günlük süreyle görünür |

Demo esnaf hesapları: `demo-kunefe@hatayesnafim.com`, `demo-market@…`, `demo-kasap@…`, `demo-giyim@…`, `demo-bekleyen@…` — şifre: `Demo12345`

---

## 8. Adil gösterim ve keşif özellikleri (`20261130000000_fair_discovery.sql`)

`supabase db push` ve `supabase functions deploy push` ile birlikte gelir. Yönetim panelinde **Ayarlar → Kampanya kuralları /
Keşif ve bildirim** bölümünden sınırlar, **Ayarlar → Özellik anahtarları** bölümünden her özellik ayrı ayrı açılıp kapatılır.

| Özellik | Nasıl çalışır |
|---|---|
| **Adil sıralama** ("Senin için") | Puan = adil gösterim %40 (son 7 günde az gösterilen işletme öne) + ilçe/konum %25 + güncellik %15 + kategori ilgisi %10 + kalite %5 + oturum rastgeleliği %5. Önce her işletmenin en iyi kampanyası gelir (tek işletme listeyi kaplayamaz). Yeni işletmeye ilk 7 gün keşif desteği. Sıra oturum içinde sabit, oturumlar arasında döner. İlçeler ayrı hesaplanır. Esnaflar sekmesi de artık alfabetik değil. |
| **Gösterim ölçümü** | Kart ekrana gelince işletme kimliği toplu gönderilir (`track_impressions`); aynı cihaz aynı gün bir kez sayılır. Kişisel veri tutulmaz. |
| **Görünürlük Merkezi** | Esnaf panelinde son 7 gün vs önceki 7 gün: gösterim, görüntülenme, arama/WhatsApp *dokunuşu* (satış değil), ilçe ortalamasıyla kıyas, öneriler. |
| **Anlık fırsat** | Esnaf 1–6 saatlik (ayarlanabilir), isteğe bağlı stoklu kampanya açar; günde en fazla 2 (ayarlanabilir). Gerçek geri sayım, kalan stok listeden hızlıca güncellenir; tükenen fırsat akıştan kalkar. |
| **Harita** | `flutter_map` + `vector_map_tiles` + OpenFreeMap vektör stilleri: açık temada *Positron*, koyu temada *Dark* (Uber tarzı sade; ücretsiz, API anahtarı yok, ticari kullanım serbest). Esnaf konumunu İşletmem'den işaretler; müşteri haritada kategori / indirim / bitiş / anlık filtreler, yol tarifi alır. |
| **Takip + fırsat alarmları** | Üyelik gerekmez (cihaz bazında). Yeni kampanya yalnızca ilgilenen cihazlara bildirilir: takip > anlık fırsat > kategori alarmı. Cihaz başına günde en fazla 2, işletme başına günde en fazla 2 bildirim (ayarlanabilir). pg_cron her dakika `push` fonksiyonunu `run_alerts` ile tetikler. |
| **Vitrin Paketi** | Aynı anda en fazla 5 sponsorlu kampanya (ayarlanabilir); her oturumda kendi aralarında adil sırayla döner, her zaman "Sponsorlu" etiketlidir. |
| **Kaydedilenler, koyu tema** | Kalp ile kaydetme (cihazda), Hesabım → Görünüm'den Sistem / Açık / Koyu tema. |

### Etkileşim içgörüleri (`20261201000000_engagement_insights.sql`)

| Özellik | Nasıl çalışır |
|---|---|
| **Yol tarifi metriği** | Müşterinin "Yol tarifi" dokunuşu sayılır (aynı kişi 10 dk içinde tek). Görünürlük Merkezi ve aylık raporda görünür. |
| **Bugünün notu** | Esnaf Kampanyalar ekranından "Bugün açığız", "Taze ürün geldi" gibi kısa bir not paylaşır; profilde ve kartlarda yeşil işaretle görünür, gece yarısı kendiliğinden kalkar. |
| **Aylık rapor** | Görünürlük Merkezi'nde ay ay (önceki aya göre değişimle). Her ayın 1'i 10:00'da esnafa özet bildirimi gider (`run_monthly_reports`, pg_cron). |
| **Kategori ortalaması** | "Benzer esnaflardan %20 daha iyi dönüşüm" gibi kıyas; rakip adı veya verisi gösterilmez. |
| **İzinler** | Bildirim izni açılışta değil; takip / alarm / esnaf paneli sırasında kısa bir açıklamadan sonra istenir. Konum izni de ilk kullanımda açıklamayla istenir. |
| **Bildirim sınırı** | Cihaz başına günde varsayılan en fazla 2 kampanya bildirimi (Ayarlar'dan değiştirilebilir). |

**Harita stilleri:** OpenFreeMap (tiles.openfreemap.org) ücretsiz, sınırsız ve ticari kullanıma açıktır; bağışla ayakta kalan bir
projedir. Stil indirilemezse uygulama gri tonlu OSM raster yedeğe düşer. Başka bir stil derleme sırasında verilebilir:

```bash
flutter build apk --dart-define=MAP_STYLE_LIGHT="https://.../style.json" --dart-define=MAP_STYLE_DARK="https://.../style.json"
```

---

### Görsel hattı — Cloudflare R2 (`20261203000000_image_pipeline.sql` + `functions/images`)

Mobil uygulama ve panelden yüklenen tüm görseller tek bir servisten geçer:

1. **İstemci** (telefon / tarayıcı) görseli kutunun 1,5 katına küçültür, EXIF yönünü uygular, WebP'ye çevirir.
2. **`images` Edge Function** (magick-wasm): EXIF yönü → sRGB → EXIF/GPS/XMP/ICC silme → boyutlandırma → adaptif WebP
   (ör. kampanya: 1080 px %82 → %75 → %68 → 900 px %72 → 720 px %70; 100 KB hedefin altına inince durur, 150 KB'ı geçen reddedilir).
   Şeffaf logolar şeffaf kalır; afişlerde `sharp-yuv` ile yazı/fiyat kenarları net tutulur. Kampanyalar için 320 × 320 küçük resim de üretilir.
3. Dosya adı çıktının SHA-256'sıdır: `campaigns/<hash>.webp`, `businesses/…`, `logos/…`, `banners/…`, `thumbnails/…`.
   Aynı görsel tek kopya saklanır; yüklenen dosyanın hash'i daha önce görüldüyse hiç işlenmeden mevcut kayıt döner.
4. `storage_assets` tablosu her dosyayı izler (pending → attached → orphaned). pg_cron her gün 03:30'da temizliği çalıştırır:
   bağlanmamış (24 sa) ve değiştirilen/silinen kayıtların görselleri, arşiv süresi (90 gün) dolan kampanya görselleri silinir.

| Tür | Kutu | Kalite | Hedef / üst sınır |
|---|---|---|---|
| Kampanya | 1080 × 1350 | %82→%68 | 100 / 150 KB |
| Logo | 400 × 400 | %85 | 30 / 40 KB |
| Profil | 400 × 400 | %80 | 25 / 30 KB |
| Kapak, banner | 1280 × 720 | %80–82 | 100 / 120 KB |
| Kategori | 512 × 512 | %80 | 40 / 50 KB |
| Küçük resim | 320 × 320 | %75 | 15 / 20 KB |

**Bütçe:** 0–5 GB normal · 5–7 GB panelde bilgi · 7–8 GB arşiv süresi 30 güne iner · 8–9 GB uyarı, 14 gün · **9 GB'ta yeni yükleme durur**.
Eşikler `private.settings` içinde (`storage_*_gb`, `storage_archive_days`, `storage_uploads_per_hour`). Durum: panel → **Görsel Depolama**.

Kurulum:

```bash
# Cloudflare → R2 → kova oluştur (ör. hatayesnafim) → Settings → Custom Domain: cdn.hatayesnafim.com
# R2 → Manage API tokens → "Object Read & Write" (yalnızca bu kova) → Access Key ID + Secret Access Key
supabase secrets set R2_ACCOUNT_ID=<hesap-id> R2_BUCKET=hatayesnafim R2_PUBLIC_URL=https://cdn.hatayesnafim.com \
  R2_ACCESS_KEY_ID=<access-key-id> R2_SECRET_ACCESS_KEY=<secret-access-key>
# İsteğe bağlı: R2_S3_ENDPOINT=https://<hesap-id>.r2.cloudflarestorage.com (varsayılan bu)
# Yalnızca API token'ınız varsa R2_ACCESS_KEY_ID/SECRET yerine R2_API_TOKEN=<token> verin (anahtarlar ondan türetilir)
supabase functions deploy images
```

Dosyalar `Cache-Control: public, max-age=31536000, immutable` ve `Content-Type: image/webp` ile yazılır; hash adı değiştiği için
önbellek temizlemek gerekmez. Eski Supabase Storage görselleri çalışmaya devam eder (geçiş dönemi).

## Eski backend

Node.js + MongoDB backend'i kaldırıldı. `backend/.env` dosyası git geçmişinde yer aldığı için içindeki
JWT/SMTP/Cloudinary anahtarlarını geçersiz kılmanız (rotate) önerilir.

---

## Sık karşılaşılan sorunlar

| Belirti | Çözüm |
|---|---|
| Mobilde "Sunucuya bağlanılamadı" | İnternet bağlantısını ve `env.dart`'taki Supabase adresini kontrol edin |
| Kayıt / giriş sırasında "Sunucu hatası (404)" | Edge Functions yüklenmemiş: `supabase functions deploy account admin push images` |
| "permission denied for function ..." | Migration eksik/yarım uygulanmış: `supabase db push` |
| Şifre sıfırlama e-postasında kod yok | Reset Password şablonuna `{{ .Token }}` ekleyin |
| Bildirim gönderilemiyor (CHANNEL_NOT_CONFIGURED) | İlgili kanalın secret'larını ekleyin (bkz. Bildirim ve iletişim kanalları), sonra `supabase functions deploy push` |
| Zamanlanmış mesaj "Zamanlandı"da kalıyor | `pg_cron` / `pg_net` eklentileri açık mı? `select * from cron.job;` ile görevi kontrol edin |
| Panelde bir sayfa görünmüyor | Yönetici rolünüz o sayfaya yetkili değil (Kullanıcılar ve Yöneticiler → rol) |
| Mobil uygulama "Kısa bir bakımdayız" diyor | Panel → Uygulama Ayarları → Bakım modu kapalı olmalı |
| Görsel yüklenmiyor | Dosya JPG/PNG/WEBP ve 5 MB altı olmalı; kampanya görseli için esnaf onaylı olmalı |

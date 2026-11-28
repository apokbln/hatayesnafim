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
├─ mobile/                   Flutter
│   ├─ lib/main.dart         →  Mobil uygulama (Müşteri + Esnaf)
│   └─ lib/main_admin.dart   →  Web yönetim paneli (Admin)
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
supabase db push                                 # supabase/migrations → şema, fonksiyonlar, storage kovası
supabase functions deploy account admin push     # Edge Functions
```

> CLI kullanmak istemezseniz: Dashboard → **SQL Editor**'e `supabase/migrations/20261128000000_init.sql` içeriğini
> yapıştırıp çalıştırın; fonksiyonları `supabase functions deploy` ile yükleyin.

### Dashboard ayarları

1. **Authentication → Sign In / Providers → Email**
   - *Allow new users to sign up*: **kapalı** (kayıt `account` Edge Function'ı ile yapılır; doğrudan signUp gerekmez)
   - *Confirm email*: **kapalı** (eski sistemle aynı: hesap hemen kullanılabilir)
   - *Email OTP Length*: **6**
2. **Authentication → Emails → Reset Password** şablonu — uygulama 6 haneli kod bekler, şablonda kodu gösterin:
   ```html
   <h2>Hatay Mobil Esnafım</h2>
   <p>Şifre sıfırlama kodunuz:</p>
   <p style="font-size:32px;font-weight:bold;letter-spacing:8px">{{ .Token }}</p>
   <p>Kod 15 dakika geçerlidir. Bu isteği siz yapmadıysanız dikkate almayın.</p>
   ```
3. **Authentication → Emails → SMTP Settings**: kendi SMTP sağlayıcınızı girin (Supabase'in yerleşik e-postası saatte birkaç e-postayla sınırlıdır).
4. **Ayarlar** (destek telefonu, abonelik ücreti, yasal metin adresi) → SQL Editor:
   ```sql
   update app_config set
     subscription_price_try = 250,
     support_phone = '05358577789', support_whatsapp = '905358577789', support_email = 'destek@hatayesnafim.com',
     legal_base_url = 'https://ALANADINIZ.com';   -- yasal sayfaların yayınlandığı adres
   ```

### Push bildirimleri (FCM)

Firebase Console → Proje ayarları → *Hizmet hesapları* → **Yeni özel anahtar oluştur** → inen JSON'u secret olarak ekleyin:

```bash
supabase secrets set FIREBASE_SERVICE_ACCOUNT="$(cat firebase-service-account.json)"
```

iOS için APNs anahtarını Firebase'e yükleyin (Proje ayarları → Cloud Messaging → APNs Authentication Key).

---

## 3. Admin hesabı ve demo veriler

```bash
cp supabase/.env.example supabase/.env     # SUPABASE_SECRET_KEY + ADMIN_EMAIL / ADMIN_PASSWORD doldurun
node supabase/scripts/seed.mjs             # admin hesabı
node supabase/scripts/seed.mjs --demo      # + 4 onaylı demo esnaf, 1 bekleyen esnaf, örnek kampanyalar
node supabase/scripts/seed.mjs --reset-admin-password
```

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

## 5. Admin paneli

```bash
cd mobile
flutter run -d chrome -t lib/main_admin.dart --web-port 5000        # geliştirme
flutter build web -t lib/main_admin.dart --release                   # canlı → build/web
```

`build/web` klasörünü herhangi bir statik barındırmaya yükleyin (Firebase Hosting, Netlify, Vercel, Cloudflare Pages).
Yasal metinler aynı derlemeye `legal/*.html` olarak dahildir (bkz. aşağı).

---

## 6. Yasal metinler (KVKK, gizlilik, koşullar, hesap silme)

```bash
node supabase/scripts/render-legal.mjs      # → mobile/web/legal/*.html
```

Admin paneli web derlemesiyle birlikte `https://ALANADINIZ.com/legal/kvkk.html` gibi yayınlanır.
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

Demo esnaf hesapları: `demo-kunefe@hatayesnafim.com`, `demo-market@…`, `demo-kasap@…`, `demo-giyim@…`, `demo-bekleyen@…` — şifre: `Demo12345`

---

## Eski backend

Node.js + MongoDB backend'i kaldırıldı. `backend/.env` dosyası git geçmişinde yer aldığı için içindeki
JWT/SMTP/Cloudinary anahtarlarını geçersiz kılmanız (rotate) önerilir.

---

## Sık karşılaşılan sorunlar

| Belirti | Çözüm |
|---|---|
| Mobilde "Sunucuya bağlanılamadı" | İnternet bağlantısını ve `env.dart`'taki Supabase adresini kontrol edin |
| Kayıt / giriş sırasında "Sunucu hatası (404)" | Edge Functions yüklenmemiş: `supabase functions deploy account admin push` |
| "permission denied for function ..." | Migration eksik/yarım uygulanmış: `supabase db push` |
| Şifre sıfırlama e-postasında kod yok | Reset Password şablonuna `{{ .Token }}` ekleyin |
| Bildirim gönderilemiyor (PUSH_NOT_CONFIGURED) | `supabase secrets set FIREBASE_SERVICE_ACCOUNT=...` sonra `supabase functions deploy push` |
| Görsel yüklenmiyor | Dosya JPG/PNG/WEBP ve 5 MB altı olmalı; kampanya görseli için esnaf onaylı olmalı |

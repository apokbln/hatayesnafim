# Hatay Mobil Esnafım — MVP

Hatay'daki yerel esnafın haftalık kampanyalarını paylaştığı, müşterilerin ilçe ve kategoriye göre gezdiği platform.

```
hatay-esnafim/
├─ backend/   Node.js + Express 5 + MongoDB  →  REST API (port 4000)
├─ mobile/    Flutter
│   ├─ lib/main.dart         →  Mobil uygulama (Müşteri + Esnaf)
│   └─ lib/main_admin.dart   →  Web yönetim paneli (Admin)
└─ docs/ARCHITECTURE.md      →  Şemalar, uç noktalar, mimari kararlar
```

---

## 1. Gerekenler (bir kez kurulur)

| Program | Nereden | Kontrol |
|---|---|---|
| Node.js 20+ (LTS) | nodejs.org | `node -v` |
| Flutter SDK (stable) | docs.flutter.dev/get-started/install | `flutter doctor` |
| Android Studio (emülatör için) | developer.android.com/studio | `flutter doctor` içinde ✓ |
| Google Chrome | — | admin paneli için |
| MongoDB | Atlas (ücretsiz M0) **veya** Docker: `docker run -d -p 27017:27017 mongo:8` | — |

`flutter doctor` çıktısında Android toolchain ve Chrome satırları ✓ olmalı (Xcode sadece Mac'te iOS için gerekir).

---

## 2. Backend'i başlat (Terminal 1)

```bash
cd backend
npm install
cp .env.example .env          # Windows: copy .env.example .env
```

`.env` içinde en az şunları doldurun:

```
MONGODB_URI=mongodb+srv://kullanici:sifre@cluster0.xxxxx.mongodb.net/hatay_esnafim
JWT_ACCESS_SECRET=<uzun-rastgele-metin-1>
JWT_REFRESH_SECRET=<uzun-rastgele-metin-2>
ADMIN_EMAIL=admin@hatayesnafim.com
ADMIN_PASSWORD=GucluBirSifre123!
SUPPORT_PHONE=05XXXXXXXXX
SUPPORT_WHATSAPP=905XXXXXXXXX
```

Rastgele metin: `node -e "console.log(require('crypto').randomBytes(48).toString('hex'))"`

Cloudinary alanları boş kalabilir — bu durumda görseller `backend/uploads` klasörüne kaydedilir (geliştirme için yeterli).

```bash
npm run seed:demo     # admin + 4 onaylı demo esnaf + 1 bekleyen esnaf + örnek kampanyalar
npm run dev           # → [api] http://localhost:4000/api/v1
```

Kontrol: tarayıcıda http://localhost:4000/api/v1/campaigns → demo kampanyalar JSON olarak gelmeli.

---

## 3. Flutter projesini hazırla (bir kez)

```bash
cd mobile
flutter create . --org com.hatayesnafim --project-name hatay_esnafim --platforms=android,ios,web
node tool/patch_platforms.js      # Android internet/http izni + iOS galeri izni
flutter pub get
```

> `flutter create .` mevcut `lib/` ve `pubspec.yaml` dosyalarına dokunmaz; sadece eksik `android/`, `ios/`, `web/` klasörlerini oluşturur.

---

## 4. Mobil uygulamayı çalıştır (Terminal 2)

Android Studio → Device Manager'dan bir emülatör başlatın, sonra:

```bash
cd mobile
flutter run
```

Uygulama emülatörde `10.0.2.2:4000` adresinden backend'e otomatik bağlanır.

**Gerçek telefonda** (bilgisayarla aynı Wi-Fi'da, USB hata ayıklama açık):

```bash
# Bilgisayarın yerel IP'si: Windows → ipconfig, Mac → ipconfig getifaddr en0
flutter run --dart-define=API_BASE_URL=http://192.168.1.20:4000/api/v1
```

Windows güvenlik duvarı sorarsa Node.js'e "Özel ağ" izni verin.

---

## 5. Admin panelini çalıştır (Terminal 3)

```bash
cd mobile
flutter run -d chrome -t lib/main_admin.dart --web-port 5000
```

`.env` dosyasındaki `ADMIN_EMAIL` / `ADMIN_PASSWORD` ile giriş yapın.

---

## 6. Deneme senaryosu

| # | Nerede | Ne yapılır | Beklenen |
|---|---|---|---|
| 1 | Mobil | Uygulamayı aç | Demo kampanyalar kart görünümünde listelenir |
| 2 | Mobil | Sol üstten "Defne" seç, "Kasap / Manav" çipine dokun | Liste filtrelenir; sağ üstten liste görünümüne geçilebilir |
| 3 | Mobil | Bir kampanyaya dokun | Detay, adres, Ara / WhatsApp butonları |
| 4 | Mobil | Hesabım → "Esnaf mısınız?" → formu doldur | "Başvurunuz inceleniyor" ekranı |
| 5 | Admin | Genel Bakış → "Onay bekleyen esnaf" → işletmeyi aç → **Onayla** (14 gün) | Durum "Onaylı", abonelik 14 gün |
| 6 | Mobil | Esnaf ekranında "Durumu kontrol et" | Kampanyalarım sekmeleri açılır |
| 7 | Mobil | **Kampanya Ekle** → görsel, başlık, fiyat, süre → kaydet | "Yayında" sekmesinde görünür, müşteri akışında da çıkar |
| 8 | Admin | Esnaf detayı → **Süre ekle / ayarla** → "Tarih belirle" ile geçmiş bir tarih seç | Esnafın kampanyaları müşteri akışından anında kaybolur |
| 9 | Admin | Tekrar **30 gün ekle**, tutar gir | Kampanyalar geri gelir; Ödemeler sayfasında kayıt oluşur |

Demo esnaf hesapları: `demo-kunefe@hatayesnafim.com`, `demo-market@…`, `demo-kasap@…`, `demo-giyim@…`, `demo-bekleyen@…` — şifre: `Demo12345`

---

## Sık karşılaşılan sorunlar

| Belirti | Çözüm |
|---|---|
| Mobilde "Sunucuya bağlanılamadı" | Backend çalışıyor mu? Gerçek telefonda `--dart-define=API_BASE_URL` ile bilgisayarın IP'sini verin; `node tool/patch_platforms.js` çalıştırıldı mı? |
| `Cleartext HTTP traffic not permitted` | `node tool/patch_platforms.js` çalıştırıp uygulamayı yeniden başlatın (hot reload yetmez) |
| Admin panelinde CORS hatası | `.env` → `CORS_ORIGINS=http://localhost:5000` ve `--web-port 5000` aynı olmalı |
| `MongoServerSelectionError` | Atlas → Network Access → 0.0.0.0/0 ekleyin; şifrede özel karakter varsa URL-encode edin |
| `flutter pub get` sürüm çakışması | `flutter upgrade` ile Flutter'ı güncelleyin, sonra tekrar deneyin |
| Görsel yüklenmiyor | Dosya JPG/PNG/WEBP ve 5 MB altı olmalı; esnaf onaylı olmalı |

# Hatay Mobil Esnafım — Mimari Doküman

## ★ Güncel mimari: Supabase (28.11.2026)

MongoDB + Node.js/Express API kaldırıldı; yerine **Supabase** kullanılıyor. Ayrı bir API sunucusu yok.

| Eski | Yeni |
|---|---|
| MongoDB (Mongoose modelleri) | Postgres tabloları — `supabase/migrations/20261128000000_init.sql` |
| Express uç noktaları | `SECURITY DEFINER` RPC fonksiyonları (aynı JSON şekillerini döndürür) |
| JWT access/refresh + `tokenVersion` | Supabase Auth (oturum yenileme, oturum iptali `auth.sessions`) |
| bcrypt + `User.password` | Supabase Auth şifreleri |
| zod doğrulaması | RPC içinde doğrulama (`private.shop_input`, `private.apply_campaign_input`) + Edge Function'larda zod |
| Cloudinary / `backend/uploads` | Storage `images` kovası: `shops/<shopId>/...`, esnaf yalnızca kendi klasörüne yazar |
| `Campaign.shopInfo` kopyası + `syncFromShop` hook'u | Kaldırıldı — kampanya ↔ işletme indeksli JOIN (tutarsızlık riski yok) |
| Bellek içi tekrar sayım filtresi / express-rate-limit | `private.event_dedupe`, `private.rate_limits` tabloları (sunucu yeniden başlasa da korunur) |
| firebase-admin | `push` Edge Function — FCM HTTP v1 (servis hesabı secret'ı) |
| nodemailer şifre sıfırlama kodu | Supabase Auth OTP (`resetPasswordForEmail` + `verifyOTP(type: recovery)`) |
| `/legal/*` Express sayfaları | `supabase/scripts/render-legal.mjs` → statik HTML |

**Güvenlik modeli:** Tüm tablolarda RLS açık ve politika yok; `anon`/`authenticated` rolleri tablolara doğrudan erişemez.
İstemci yalnızca `public` şemasındaki RPC'leri çağırabilir; her RPC rolü/sahipliği kendisi kontrol eder
(`private.me()`, `private.my_shop()`, `private.require_admin()`). `svc_*` fonksiyonları yalnızca `service_role`
(Edge Functions) içindir. Hatalar `ERRCODE 'PT4xx'` ile fırlatılır → HTTP durum kodu; `DETAIL` = makine kodu, `HINT` = form alanı.

### Uç nokta → RPC / Edge Function eşlemesi

| Eski REST | Yeni |
|---|---|
| `GET /meta` | `rpc get_meta` |
| `GET /campaigns`, `/campaigns/:id` | `rpc list_campaigns`, `get_campaign` |
| `GET /shops`, `/shops/:idOrSlug` (+`/campaigns`) | `rpc list_shops`, `get_shop` (profil + kampanyalar tek istekte) |
| `POST /events`, `/reports`, `/client-errors` | `rpc track_event`, `create_report`, `log_client_error` |
| `POST /devices`, `/devices/unregister` | `rpc register_device`, `unregister_device` |
| `POST /auth/login`, `/auth/refresh`, `/auth/logout` | Supabase Auth `signInWithPassword` / otomatik yenileme / `signOut` + `rpc get_me(p_login)` |
| `POST /auth/register`, `/auth/register-merchant`, `/auth/me/delete` | Edge Function `account` |
| `GET/PATCH /auth/me`, `POST /auth/me/accept-terms` | `rpc get_me`, `update_me`, `accept_terms` |
| `PATCH /auth/me/password`, `forgot/reset-password` | Supabase Auth `updateUser`, `resetPasswordForEmail`, `verifyOTP` |
| `/merchant/*` | `rpc merchant_*` (görseller Storage'a doğrudan yüklenir → `merchant_set_shop_image`) |
| `/admin/*` (veri) | `rpc admin_*` |
| `POST /admin/shops`, `/admin/users/:id/reset-password`, `PATCH /admin/users/:id/status` | Edge Function `admin` |
| `/admin/notifications*` | Edge Function `push` + `rpc admin_list_push` |

---

> Aşağıdaki bölümler MVP'nin ilk (MongoDB/Express) tasarımını anlatır; alan adları ve iş kuralları aynen korunmuştur.

# (Geçmiş) MVP Mimari Dokümanı (Adım 1)

> Kapsam: Müşteri + Esnaf tek mobil uygulama (Flutter), Admin & ödeme web paneli (Flutter Web), Node.js/Express REST API, MongoDB (Mongoose).
> Kapsam dışı: QR/kupon sistemi, canlı GPS/harita. Adres metin olarak tutulur.

---

## 0. Temel Tasarım Kararları

| Karar | Gerekçe |
|---|---|
| **Kampanya içinde `shopInfo` kopyası (denormalizasyon)** | Ana sayfa akışı `$lookup` olmadan tek indeksli sorguyla çalışır. Kartta işletme adı/logo/ilçe için ek sorgu yok. |
| **Abonelik bitince otomatik gizleme = sorgu filtresi** (`shopInfo.subscriptionEndsAt > now`) | Cron job gerekmez; bitiş anında saniyesinde gizlenir. Esnaf ödeme yapınca/admin uzatınca anında geri gelir. |
| **Shop kaydedilince kampanyalar senkronlanır** (`post('save')` → `Campaign.syncFromShop`) | Onay/red, abonelik uzatma, ilçe/kategori/logo değişimi kampanyalara tek `updateMany` ile yansır. Kural: Shop güncellemeleri **her zaman `doc.save()`** ile yapılır. |
| **Müşteri girişi zorunlu değil** | Uygulama açılınca doğrudan kampanya akışı (misafir mod). `customer` rolü ileride favori/bildirim için hazır bekler. |
| **1 esnaf hesabı = 1 işletme** (`Shop.owner` unique) | MVP sadeliği. Çok şubeli yapı ileride `owner` unique kaldırılarak açılabilir. |
| **İlçe/kategori sabitleri backend'de tek kaynak**, `GET /meta` ile Flutter'a | Yeni kategori eklemek uygulama güncellemesi gerektirmez. |
| **Abonelik bitişinin tek doğruluk kaynağı `Shop.subscription.endsAt`** | `Payment` koleksiyonu sadece geçmiş/muhasebe kaydıdır. |
| **Admin paneli aynı Flutter projesinde ayrı entrypoint** (`main_admin.dart`) | Modeller, API istemcisi, tema ortak; admin kodu mobil build'e girmez. |

---

## 1. MongoDB Şemaları

Kod dosyaları: `backend/src/config/constants.js`, `backend/src/models/{User,Shop,Campaign,Payment}.js`

### 1.1 `User`
| Alan | Tip | Not |
|---|---|---|
| name | String, zorunlu | max 80 |
| email | String, zorunlu, unique | lowercase |
| phone | String | TR cep regex |
| password | String, `select:false` | bcrypt (12 round), pre-save hash |
| role | enum `customer \| merchant \| admin` | varsayılan `customer` |
| isActive | Boolean | admin hesabı kapatabilir |
| tokenVersion | Number, `select:false` | artırılınca tüm refresh token'lar geçersiz |
| lastLoginAt, createdAt, updatedAt | Date | |

### 1.2 `Shop`
| Alan | Tip | Not |
|---|---|---|
| owner | ObjectId → User, unique | |
| name, slug, description | String | slug otomatik (`kunefeci-ali-4f2a`) |
| category | enum (10 kategori) | `gida-market`, `kasap-manav`, `kafe-restoran`, `giyim`, `hizmet`… |
| district | enum (15 ilçe) | Antakya, Altınözü, Arsuz, Belen, Defne, Dörtyol, Erzin, Hassa, İskenderun, Kırıkhan, Kumlu, Payas, Reyhanlı, Samandağ, Yayladağı |
| neighborhood | String | opsiyonel mahalle |
| address | String, zorunlu | açık adres metni (harita yok) |
| phone, whatsapp | String | |
| logo, cover | `{ url, publicId }` | Cloudinary/S3 |
| status | enum `pending \| approved \| rejected \| suspended` | varsayılan `pending` |
| statusReason, reviewedAt, reviewedBy | | red/askı sebebi esnafa gösterilir |
| subscription.endsAt | Date \| null | **abonelik bitişi** |
| subscription.lastExtendedAt / lastExtendedBy | | denetim izi |
| *virtual* isSubscriptionActive, subscriptionDaysLeft, isPublic | | |

İndeksler: `{status, district, category}`, `subscription.endsAt`, text(`name`, turkish).

### 1.3 `Campaign`
| Alan | Tip | Not |
|---|---|---|
| shop | ObjectId → Shop | |
| title, description | String | 100 / 1000 karakter |
| oldPrice, newPrice, unit | Number / String | ikisi birlikte veya hiç; `newPrice < oldPrice` |
| discountPercent | Number | **otomatik hesaplanır** |
| image | `{ url, publicId }` | |
| startsAt, endsAt | Date | `endsAt > startsAt`, max 45 gün |
| isPublished | Boolean | esnaf silmeden yayından kaldırabilir |
| isHiddenByAdmin | Boolean | moderasyon |
| shopInfo | `{ name, slug, logoUrl, district, category, isApproved, subscriptionEndsAt }` | **denormalize kopya** |
| viewCount | Number | basit istatistik |

**Müşteri görünürlük filtresi** (`Campaign.publicFilter`):
```js
{
  isPublished: true, isHiddenByAdmin: false,
  'shopInfo.isApproved': true,
  startsAt: { $lte: now }, endsAt: { $gt: now },
  'shopInfo.subscriptionEndsAt': { $gt: now },
  // + opsiyonel: shopInfo.district, shopInfo.category, $text
}
```
Ana indeks ESR kuralına göre: eşitlikler → `createdAt:-1` → aralıklar.

### 1.4 `Payment` (opsiyonel 4. koleksiyon)
`shop, amount, currency, periodDays, provider (iyzico|paytr|manual), providerRef, status (pending|paid|failed|refunded), coveredFrom, coveredTo, paidAt, createdBy, note`

**Abonelik uzatma kuralı:** `yeniBitiş = max(şimdi, mevcutBitiş) + periodDays` → erken ödeyen esnaf gün kaybetmez.

---

## 2. Backend API Endpoint Listesi

**Base URL:** `/api/v1` · **Auth:** `Authorization: Bearer <accessToken>` (JWT, 15 dk) + refresh token (30 gün)
**Standart yanıt:** `{ success, data, meta? }` · Hata: `{ success:false, error:{ code, message, details? } }`
**Sayfalama:** `?page=1&limit=20` → `meta: { page, limit, total, hasMore }`

Yetki etiketleri: 🌐 Herkese açık · 👤 Giriş yapmış · 🏪 Esnaf · ✅ Onaylı esnaf · 🛡️ Admin

### 2.1 Sistem / Meta
| Metod | Yol | Yetki | Açıklama |
|---|---|---|---|
| GET | `/health` | 🌐 | Sağlık kontrolü (uptime, DB bağlantısı) |
| GET | `/meta` | 🌐 | İlçe ve kategori listeleri (key, label, icon) + uygulama min. sürüm |

### 2.2 Auth
| Metod | Yol | Yetki | Açıklama |
|---|---|---|---|
| POST | `/auth/register` | 🌐 | Müşteri kaydı (name, email, password, phone?) |
| POST | `/auth/register-merchant` | 🌐 | Esnaf kaydı: User (`merchant`) + Shop (`pending`) **tek transaction**'da oluşturulur |
| POST | `/auth/login` | 🌐 | E-posta + şifre → `{ user, shop?, accessToken, refreshToken }` |
| POST | `/auth/refresh` | 🌐 | Refresh token → yeni access/refresh çifti (rotation) |
| POST | `/auth/logout` | 👤 | Refresh token iptali (`tokenVersion++` ile tüm cihazlar opsiyonel) |
| GET | `/auth/me` | 👤 | Oturumdaki kullanıcı (+ esnafsa shop özeti ve onay/abonelik durumu) |
| PATCH | `/auth/me` | 👤 | Ad, telefon güncelleme |
| PATCH | `/auth/me/password` | 👤 | Şifre değiştirme (eski şifre doğrulamalı); `mustChangePassword` bayrağını kaldırır |
| POST | `/auth/me/delete` | 👤 | Hesap silme `{ password }` — esnafsa işletme, kampanyalar ve görseller de silinir (ödeme kayıtları saklanır). Admin hesabı silinemez |

### 2.3 Müşteri — Kampanya Akışı & Esnaf Profili (herkese açık)
| Metod | Yol | Yetki | Açıklama |
|---|---|---|---|
| GET | `/campaigns` | 🌐 | Aktif kampanyalar. Query: `district` (virgülle çoklu), `category` (çoklu), `q` (arama), `sort=newest\|ending_soon\|discount`, `page`, `limit` |
| GET | `/campaigns/:id` | 🌐 | Kampanya detayı + işletme profili (ad, adres, telefon, WhatsApp, logo). Görünür değilse 404. `viewCount` artırılır |
| GET | `/shops` | 🌐 | Görünür işletmeler listesi (`district`, `category`, `q`) — "Esnaflar" sekmesi için |
| GET | `/shops/:idOrSlug` | 🌐 | Herkese açık işletme profili (sadece onaylı + aboneliği aktif) |
| GET | `/shops/:idOrSlug/campaigns` | 🌐 | O işletmenin aktif kampanyaları |

### 2.4 Esnaf — İşletme Profili & Abonelik
| Metod | Yol | Yetki | Açıklama |
|---|---|---|---|
| GET | `/merchant/shop` | 🏪 | Kendi işletmesi (status, statusReason, abonelik bilgisi dahil) |
| PATCH | `/merchant/shop` | 🏪 | Profil düzenleme: name, description, category, district, neighborhood, address, phone, whatsapp. `rejected` durumundaysa düzenleme sonrası tekrar `pending`'e alınır |
| PUT | `/merchant/shop/logo` | 🏪 | Logo yükleme (multipart, eski görsel silinir) |
| PUT | `/merchant/shop/cover` | 🏪 | Kapak fotoğrafı yükleme |
| GET | `/merchant/subscription` | 🏪 | `{ isActive, endsAt, daysLeft, priceTry, support: { phone, whatsapp } }` |
| GET | `/merchant/payments` | 🏪 | Ödeme geçmişi |
| GET | `/merchant/stats` | ✅ | Basit özet: aktif kampanya sayısı, toplam görüntülenme |

### 2.5 Esnaf — Kampanya CRUD
| Metod | Yol | Yetki | Açıklama |
|---|---|---|---|
| GET | `/merchant/campaigns` | 🏪 | Kendi kampanyaları. `status=active\|scheduled\|expired\|unpublished\|all`, sayfalı |
| POST | `/merchant/campaigns` | ✅ | Yeni kampanya (title, description, oldPrice?, newPrice?, unit?, startsAt?, endsAt, image). Aktif kampanya limiti: 10. `shopInfo` sunucuda doldurulur |
| GET | `/merchant/campaigns/:id` | 🏪 | Tek kampanya (sahiplik kontrolü) |
| PATCH | `/merchant/campaigns/:id` | ✅ | Kampanya güncelleme |
| PATCH | `/merchant/campaigns/:id/publish` | ✅ | `{ isPublished: true\|false }` yayına al / durdur |
| DELETE | `/merchant/campaigns/:id` | 🏪 | Kampanya silme (görseli storage'dan da silinir) |
| POST | `/merchant/campaigns/:id/duplicate` | ✅ | "Geçen haftanın kampanyasını tekrarla" — yeni tarihlerle kopya |
| POST | `/uploads/image` | 🏪 | Kampanya görseli yükleme (multipart, max 5 MB, jpg/png/webp) → `{ url, publicId }` |

### 2.6 Ödeme (MVP: manuel tahsilat)
MVP'de online ödeme entegrasyonu **yok**. Esnaf ödemeyi elden/havale ile yapar; admin `PATCH /admin/shops/:id/subscription` ile süreyi uzatırken tutar/not girer ve sistem `provider: 'manual'` bir `Payment` kaydı oluşturur. Abonelik fiyatı ve destek iletişim bilgileri `GET /meta` içinde döner; mobil Abonelik ekranı "Yenilemek için bizi arayın / WhatsApp" gösterir.

Sonraki faz (iyzico/PayTR) için ayrılan uç noktalar: `POST /merchant/payments/checkout`, `POST /payments/callback/:provider`.

### 2.7 Admin
| Metod | Yol | Yetki | Açıklama |
|---|---|---|---|
| GET | `/admin/dashboard` | 🛡️ | Sayaçlar: bekleyen onay, aktif esnaf, aboneliği 7 gün içinde bitecek, aktif kampanya |
| GET | `/admin/shops` | 🛡️ | Liste. Query: `status`, `district`, `category`, `subscription=active\|expired\|expiring\|none`, `q`, sayfalı |
| GET | `/admin/shops/:id` | 🛡️ | İşletme detayı + sahip bilgisi + ödeme geçmişi |
| POST | `/admin/shops` | 🛡️ | Esnaf adına hesap + onaylı işletme aç `{ owner, shop, trialDays }` → `{ shop, temporaryPassword }` |
| PATCH | `/admin/shops/:id` | 🛡️ | İşletme bilgilerini düzenle (kampanyalardaki kopya bilgiler de güncellenir) |
| PATCH | `/admin/shops/:id/approve` | 🛡️ | Onayla. Body: `{ trialDays? }` (varsayılan 14) → deneme süresiyle abonelik başlatır |
| PATCH | `/admin/shops/:id/reject` | 🛡️ | Reddet. Body: `{ reason }` (zorunlu) |
| PATCH | `/admin/shops/:id/suspend` | 🛡️ | Askıya al `{ reason }` — kampanyalar anında gizlenir |
| PATCH | `/admin/shops/:id/reactivate` | 🛡️ | Askıyı kaldır (`approved`) |
| PATCH | `/admin/shops/:id/subscription` | 🛡️ | Abonelik yönetimi: `{ endsAt }` (tarih set) **veya** `{ extendDays }` (uzat); opsiyonel `{ amount, note }` ile `manual` Payment kaydı |
| GET | `/admin/campaigns` | 🛡️ | Tüm kampanyalar (`shop`, `district`, `hidden`), moderasyon için |
| PATCH | `/admin/campaigns/:id/hide` | 🛡️ | `{ hidden: true\|false }` uygunsuz içeriği gizle |
| DELETE | `/admin/campaigns/:id` | 🛡️ | Kampanyayı kalıcı sil |
| GET | `/admin/users` | 🛡️ | Kullanıcılar (`role`, `q`) |
| PATCH | `/admin/users/:id/status` | 🛡️ | `{ isActive }` hesabı aç/kapat |
| POST | `/admin/users/:id/reset-password` | 🛡️ | Geçici şifre üret → `{ temporaryPassword }`; kullanıcı ilk girişte yeni şifre belirlemek zorunda (`mustChangePassword`) |
| GET | `/admin/payments` | 🛡️ | Tüm ödemeler (`status`, `provider`, tarih aralığı) |

### 2.8 Backend klasör yapısı (Adım 2 için önizleme)
```
backend/
├─ src/
│  ├─ app.js                 # express, helmet, cors, rate-limit, routes
│  ├─ server.js              # DB bağlantısı + listen
│  ├─ config/                # env.js, db.js, constants.js
│  ├─ models/                # User, Shop, Campaign, Payment
│  ├─ middlewares/           # auth (JWT), requireRole, requireApprovedShop, validate (zod), upload (multer), errorHandler
│  ├─ modules/
│  │  ├─ auth/               # auth.routes.js, auth.controller.js, auth.service.js, auth.schemas.js
│  │  ├─ public/             # campaigns + shops (müşteri)
│  │  ├─ merchant/           # shop, campaigns, subscription
│  │  ├─ payments/
│  │  ├─ admin/
│  │  └─ meta/
│  ├─ services/              # storage.service (Cloudinary), payment.provider (iyzico adapter)
│  └─ utils/                 # ApiError, asyncHandler, pagination, dates
├─ scripts/seed.js           # admin kullanıcı + örnek veriler
└─ .env.example
```

---

## 3. Flutter Proje Mimarisi (uygulanan hâli)

**State management:** Riverpod 3 — kod üretimi (freezed / riverpod_generator) **kullanılmadı**; modeller elle yazılmış `fromJson` ile, provider'lar `Notifier` / `FutureProvider.family` ile tanımlı. Böylece `build_runner` adımı olmadan doğrudan çalışır.

**Tek kod tabanı, iki giriş noktası:**
- `lib/main.dart` → Mobil (Müşteri + Esnaf). Açılışta kampanya akışı; esnaf girişinde `/merchant/*` paneline yönlenir. Esnaf durumu `pending/rejected/suspended` ise panel durum ekranını gösterir.
- `lib/main_admin.dart` → Web admin paneli (`flutter run -d chrome -t lib/main_admin.dart`). Sadece `admin` rolü girebilir.

```
mobile/lib/
├─ main.dart, main_admin.dart
├─ app/
│  ├─ app.dart                 # ortak MaterialApp.router (tr_TR)
│  ├─ bootstrap.dart           # intl + SharedPreferences + ProviderScope
│  ├─ splash_screen.dart
│  ├─ router/app_router.dart   # mobil rotalar + rol bazlı redirect
│  ├─ router/admin_router.dart # admin rotaları
│  └─ theme/app_theme.dart
├─ core/
│  ├─ config/env.dart          # API_BASE_URL (--dart-define), göreli görsel url çözümü
│  ├─ models/models.dart       # Campaign, PublicShop, ManagedShop, ShopSummary, AppUser, Payment, Paginated
│  ├─ network/api_client.dart  # Dio + AuthInterceptor (TOKEN_EXPIRED → refresh → retry)
│  ├─ network/api_exception.dart
│  ├─ storage/token_storage.dart, prefs.dart
│  ├─ utils/formatters.dart, launchers.dart, validators.dart
│  └─ widgets/common.dart      # AppNetworkImage, ErrorView, EmptyView, StatusChip, dialoglar
└─ features/
   ├─ meta/meta.dart                         # ilçe & kategori (gömülü yedek + /meta)
   ├─ auth/auth_controller.dart, auth_screens.dart
   ├─ campaigns/campaign_providers.dart      # filtre, sonsuz kaydırmalı akış, detay
   ├─ campaigns/campaign_widgets.dart        # kart, liste satırı, ilçe seçici, kategori çipleri, iletişim kartı
   ├─ campaigns/campaign_screens.dart        # akış + detay
   ├─ shops/shop_screens.dart                # esnaf listesi + profili
   ├─ account/account_screen.dart
   ├─ merchant/merchant_providers.dart
   ├─ merchant/merchant_home.dart            # panel iskeleti, durum ekranı, Kampanyalarım
   ├─ merchant/campaign_form_screen.dart
   ├─ merchant/shop_and_subscription_screens.dart
   └─ admin/admin_providers.dart, admin_shell.dart, admin_shop_screens.dart, admin_other_screens.dart
```

**Paketler:** flutter_riverpod, go_router, dio, flutter_secure_storage, shared_preferences, cached_network_image, intl, image_picker, url_launcher, flutter_localizations.

**Görseller:** Backend Cloudinary ayarlı değilse dosyaları `backend/uploads` klasörüne kaydeder ve göreli url (`/uploads/x.jpg`) döner; Flutter bunu API adresine göre tamamlar.

---

## 4. Alınan Kararlar (18.11.2026)

**Ek (19.11.2026):**
- Arama `$text` yerine Türkçe harf ve büyük/küçük harf duyarsız kısmi regex ile yapılır (`utils/search.js`): "kunefe" → Künefe, "iskenderun" → İskenderun.
- Şifremi unuttum için MVP çözümü: admin geçici şifre atar, kullanıcı ilk girişte yeni şifre belirler. E-posta ile sıfırlama sonraki faz.
- Hesap silme uygulama içinden yapılır (mağaza zorunluluğu).
- Admin esnaf adına işletme açabilir ve bilgilerini düzenleyebilir.


1. **Ödeme:** MVP'de online ödeme yok; tahsilat elle yapılır, admin süreyi panelden uzatır (`manual` Payment kaydı). Web ödeme sayfası ve `features/payments` sonraki faza ertelendi.
2. **Görsel depolama:** Cloudinary.
3. **Deneme süresi:** Admin onayında varsayılan **14 gün** ücretsiz abonelik başlar (onay ekranında değiştirilebilir, 0 girilebilir).
4. **Mağaza kuralları:** Uygulama içinde ödeme alınmadığı ve dış ödeme sayfasına link verilmediği için App Store / Google Play ödeme kuralları sorun çıkarmaz. Mobil Abonelik ekranı yalnızca durum + destek iletişimi (telefon/WhatsApp) gösterir.

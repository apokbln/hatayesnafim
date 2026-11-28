# Hatay Mobil Esnafım API

Node.js 20+ · Express 5 · MongoDB (Mongoose 8) · Zod · JWT

## Kurulum

```bash
cd backend
npm install
cp .env.example .env      # MONGODB_URI, JWT_* ve ADMIN_* değerlerini doldurun
npm run seed:demo         # admin + demo esnaf/kampanyalar (sadece admin için: npm run seed)
npm run dev               # http://localhost:4000/api/v1
```

MongoDB yoksa: [MongoDB Atlas](https://www.mongodb.com/atlas) ücretsiz M0 kümesi veya `docker run -d -p 27017:27017 mongo:8`.

## Modül durumu

| Modül | Durum |
|---|---|
| Altyapı (hata yönetimi, doğrulama, JWT, rate limit, health) | ✅ |
| `/meta`, `/auth/*` | ✅ |
| `/campaigns`, `/shops` (müşteri) | ✅ |
| `/merchant/*`, `/uploads` (Cloudinary veya yerel disk) | ✅ |
| `/admin/*` | ✅ |

## Hızlı test (curl)

```bash
API=http://localhost:4000/api/v1

curl $API/health
curl $API/meta

# Esnaf kaydı → shop.status = "pending"
curl -X POST $API/auth/register-merchant -H "Content-Type: application/json" -d '{
  "owner": { "name": "Ali Usta", "email": "ali@ornek.com", "password": "Sifre1234", "phone": "0532 111 22 33" },
  "shop":  { "name": "Ali Usta Künefe", "category": "kafe-restoran", "district": "antakya",
             "address": "Kurtuluş Cad. No:10, Antakya", "phone": "0326 212 34 56" }
}'

# Giriş
curl -X POST $API/auth/login -H "Content-Type: application/json" \
  -d '{ "email": "ali@ornek.com", "password": "Sifre1234" }'

# Oturum bilgisi
curl $API/auth/me -H "Authorization: Bearer <accessToken>"

# Token yenileme
curl -X POST $API/auth/refresh -H "Content-Type: application/json" -d '{ "refreshToken": "<refreshToken>" }'
```

## Yanıt formatı

```jsonc
// Başarılı
{ "success": true, "data": { ... }, "meta": { "page": 1, "limit": 20, "total": 57, "hasMore": true } }

// Hata
{ "success": false, "error": { "code": "VALIDATION_ERROR", "message": "Gönderilen bilgiler geçersiz",
  "details": [{ "field": "shop.address", "message": "Açık adres en az 10 karakter olmalı" }] } }
```

### Hata kodları (Flutter tarafında kullanılacak)

| HTTP | code | Ne zaman |
|---|---|---|
| 400 | `VALIDATION_ERROR` | Form hatası (`details` alan bazlı) |
| 400 | `INVALID_ID`, `INVALID_JSON`, `INVALID_PASSWORD`, `UPLOAD_ERROR` | |
| 401 | `AUTH_REQUIRED`, `INVALID_TOKEN` | Oturum yok / bozuk |
| 401 | `TOKEN_EXPIRED` | Access token süresi doldu → **interceptor `/auth/refresh` çağırır** |
| 401 | `INVALID_REFRESH_TOKEN` | Refresh geçersiz → **çıkış yap, giriş ekranına git** |
| 401 | `INVALID_CREDENTIALS` | E-posta/şifre hatalı |
| 403 | `ACCOUNT_DISABLED`, `FORBIDDEN`, `SHOP_NOT_APPROVED` | |
| 404 | `NOT_FOUND`, `SHOP_NOT_FOUND`, `ROUTE_NOT_FOUND` | |
| 409 | `DUPLICATE` | E-posta zaten kayıtlı vb. |
| 429 | `RATE_LIMITED` | Çok fazla istek |

## Notlar

- **Express 5** kullanıldığı için async handler'lardaki hatalar otomatik yakalanır; `asyncHandler` sarmalayıcısına gerek yok. `req.query` salt-okunur olduğundan doğrulanmış veriler `req.validated.{body,query,params}` altındadır.
- **Shop güncellemeleri her zaman `doc.save()` ile yapılmalı** — kampanyalardaki `shopInfo` kopyasını senkronlayan hook `findOneAndUpdate` ile tetiklenmez.
- Çıkış (`/auth/logout`) ve şifre değişimi kullanıcının **tüm cihazlarındaki** oturumları kapatır (`tokenVersion`).

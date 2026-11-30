# Google Play yayın rehberi — Hatay Esnafım

Paket adı: `com.kablantech.hatayesnafim` · Sürüm: `pubspec.yaml` → `version` (her yüklemede `+` sonrasını artır).

## 1. Derleme

```bash
cd mobile
./tool/build_release.sh
```

- Çıktı: `build/app/outputs/bundle/release/app-release.aab` → Play Console'a bu yüklenir.
- `build/symbols/` klasörünü her sürüm için sakla (obfuscation haritası; çökme kayıtlarını çözmek için).
- Betik; `android/key.properties`, `prod.json` yoksa veya .aab debug anahtarıyla imzalanmışsa durur.

### Yükleme anahtarı — MUTLAKA YEDEKLE
- Keystore: `~/keys/hatay-esnafim-upload.jks`
- Şifre ve alias: `mobile/android/key.properties`
- İkisini şifre yöneticisine / USB'ye yedekle. Play App Signing açık olacağı için kaybedersen Play desteğinden
  anahtar sıfırlama istenebilir ama süreç günler sürer.
- Play Console → Uygulama bütünlüğü → **Play App Signing'i** (varsayılan) kabul et.

## 2. Mağaza girişi (Ana mağaza girişi)

| Alan | Değer |
|---|---|
| Uygulama adı (≤30) | Hatay Esnafım |
| Kısa açıklama (≤80) | Hatay'daki yerel esnafın güncel kampanyaları ve anlık fırsatları tek uygulamada. |
| Uygulama simgesi | `store/icon-512.png` |
| Öne çıkan görsel | `store/feature-graphic-1024x500.png` |
| Telefon ekran görüntüleri | En az 2, önerilen 4–8 (dikey, min. 1080 px genişlik önerilir) — **senin çekmen gerekiyor** |
| Kategori | Alışveriş |
| İletişim e-postası | (destek e-postan) |
| Web sitesi | https://www.hatayesnafim.com |
| Gizlilik politikası | https://www.hatayesnafim.com/legal/gizlilik |

**Ekran görüntüsü önerisi:** Ana sayfa (kampanya listesi) · Harita · Kampanya detayı · Esnaf sayfası · Favoriler · Esnaf paneli.

**Tam açıklama (≤4000):**

```
Hatay Esnafım, Hatay'ın 15 ilçesindeki yerel esnafın güncel kampanya ve indirimlerini tek bir yerde toplar.

• İlçene göre kampanyaları keşfet
• Haritada yakınındaki fırsatları gör
• Sınırlı süreli anlık fırsatları kaçırma
• Sevdiğin esnafı kaydet, yeni kampanyalarından haberdar ol
• Tek dokunuşla ara, WhatsApp'tan yaz veya yol tarifi al

Esnaf mısın? Ücretsiz esnaf hesabı aç, işletmeni tanıt ve kampanyalarını dakikalar içinde yayınla.
Kampanyalarının kaç kez görüntülendiğini ve kaç kişinin seninle iletişime geçtiğini panelden takip et.

Hatay'ın esnafına destek ol, kazançlı alışveriş yap.
```

## 3. Uygulama içeriği (Politika) formları

### Uygulama erişimi (App access)
"Tüm işlevler özel erişim olmadan kullanılamaz" → **Talimat ekle**:
- **Müşteri hesabı:** e-posta / şifre (canlıda test müşterisi oluştur)
- **Esnaf hesabı:** e-posta / şifre (canlıda onaylı, aktif abonelikli test esnafı oluştur; birkaç kampanyası olsun)
- Not: "Esnaf paneline giriş: Hesabım → Giriş yap; esnaf hesabıyla giriş yapınca panel otomatik açılır."

> Bu hesapları kapatma; inceleme ekibi her güncellemede kullanır.

### Reklamlar
**Hayır**, uygulama reklam içermiyor.

### İçerik derecelendirmesi (IARC anketi)
Kategori: "Tüm diğer uygulama türleri". Şiddet/cinsellik/kumar/uyuşturucu: Hayır.
Kullanıcılar arası mesajlaşma: **Hayır** (esnafla iletişim uygulama dışında telefon/WhatsApp).
Kullanıcı tarafından oluşturulan içerik: **Evet** — esnaflar kampanya/görsel yayınlıyor. Moderasyon: esnaf sayfasında
"Şikayet et" (yönetim panelinden `content_reports` bayrağı — **kapatma**, Play UGC politikası gerektiriyor) + yönetim panelinden içerik kaldırma.
Konum paylaşımı diğer kullanıcılarla: Hayır. Dijital satın alma: Hayır. → Beklenen sonuç: 3+/Herkes.

### Hedef kitle
**18 ve üzeri** seç (çocuklara yönelik değil; Aileler politikasına girmemek için 13 altı seçme).

### Haber uygulaması / COVID / Devlet uygulaması / Finans
Hepsi **Hayır**.

### Hesap silme
- Uygulama içinde: **Evet** (Hesabım → Hesabımı sil, şifre onaylı; esnafsa işletme ve kampanyalar da silinir)
- Web bağlantısı: https://www.hatayesnafim.com/legal/hesap-silme

### Veri güvenliği (Data safety)

Genel sorular:
- Veri topluyor veya paylaşıyor musunuz? **Evet**
- Tüm veriler aktarım sırasında şifreleniyor mu? **Evet** (yayın sürümünde yalnız HTTPS)
- Kullanıcılar veri silme talebinde bulunabilir mi? **Evet**
- Veriler üçüncü taraflarla **paylaşılmıyor** (Supabase, Firebase, Cloudflare R2 = hizmet sağlayıcı; "paylaşım" sayılmaz).

| Veri türü | Toplanıyor | İsteğe bağlı mı | Amaç | Not |
|---|---|---|---|---|
| Konum → Yaklaşık konum | Evet | İsteğe bağlı | Uygulama işlevselliği | Yakınımdakiler / harita; **geçici işleniyor** (sunucuda saklanmıyor) |
| Konum → Hassas konum | Evet | İsteğe bağlı | Uygulama işlevselliği | Aynı; esnafın dükkan konumu seçimi |
| Kişisel bilgi → Ad | Evet | Zorunlu (hesap açanlar) | Hesap yönetimi | |
| Kişisel bilgi → E-posta adresi | Evet | Zorunlu (hesap açanlar) | Hesap yönetimi, iletişim | |
| Kişisel bilgi → Telefon numarası | Evet | İsteğe bağlı (müşteri), zorunlu (esnaf) | Uygulama işlevselliği | Esnaf telefonu herkese açık gösterilir |
| Kişisel bilgi → Adres | Evet | Zorunlu (yalnız esnaf) | Uygulama işlevselliği | İşletme adresi |
| Fotoğraflar | Evet | İsteğe bağlı (esnaf) | Uygulama işlevselliği | Logo, kapak, kampanya görseli |
| Uygulama etkinliği → Uygulama etkileşimleri | Evet | Zorunlu | Analiz, uygulama işlevselliği | Görüntüleme/arama/WhatsApp tıklaması sayaçları (esnaf istatistikleri) |
| Uygulama bilgileri ve performansı → Kilitlenme günlükleri / Tanılama | Evet | Zorunlu | Analiz | `client_errors` hata kayıtları |
| Cihaz veya diğer kimlikler | Evet | Zorunlu | Uygulama işlevselliği (bildirim) | FCM bildirim jetonu |

Toplanmayanlar: finansal bilgi, sağlık, mesajlar, kişiler, takvim, ses, dosyalar, web geçmişi.

## 4. Test ve yayın

1. **Dahili test** kanalına ilk .aab'yi yükle, kendi cihazında Play'den kurup dene
   (giriş, kayıt, şifre sıfırlama bağlantısı, bildirim, harita, konum izni, görsel yükleme, hesap silme).
2. **Kişisel geliştirici hesabı** (Kasım 2023 sonrası açıldıysa): **Kapalı test** kanalında
   **en az 12 test kullanıcısı, kesintisiz 14 gün** katılım zorunlu → sonra "Üretime erişim başvurusu".
   Kuruluş (şirket) hesabıysa bu adım gerekmez.
3. Üretim → Ülke: Türkiye → Sürüm notu → İncelemeye gönder (ilk inceleme birkaç gün sürebilir).

## 5. Sonraki güncellemeler
- `pubspec.yaml` → `version: 1.0.1+2` (+ sonrası her yüklemede artar)
- `./tool/build_release.sh` → yükle
- Zorunlu güncelleme gerekirse: yönetim panelinden `min_app_version` yükselt.

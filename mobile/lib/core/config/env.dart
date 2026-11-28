/// Supabase bağlantısı ve dış adresler.
///
/// Değerler derleme sırasında verilebilir (önerilen):
///   flutter run --dart-define-from-file=env.json
///   env.json → { "SUPABASE_URL": "...", "SUPABASE_PUBLISHABLE_KEY": "sb_publishable_...", "LEGAL_BASE_URL": "https://..." }
///
/// Verilmezse aşağıdaki varsayılanlar kullanılır. Publishable key istemcide bulunmak üzere tasarlanmıştır
/// (yetkiler veritabanı fonksiyonları ve RLS ile korunur). SECRET KEY ASLA uygulamaya konmamalıdır.
class Env {
  Env._();

  static const supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://tzxvbftxepcrqqejhwnq.supabase.co',
  );

  static const supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: 'sb_publishable_bcr1TyZWqAsTVy2RoewMKg_-qS9mTeG',
  );

  /// Yasal metin sayfalarının yayınlandığı adres (ör. https://hatayesnafim.com).
  /// Veritabanındaki app_config.legal_base_url doluysa o kullanılır (uygulama güncellemesi gerekmez).
  static const legalBaseUrl = String.fromEnvironment('LEGAL_BASE_URL');

  /// Şifre sıfırlama e-postasındaki bağlantı uygulamayı bu adresle açar (Android intent-filter + iOS URL scheme).
  /// Supabase → Authentication → URL Configuration → Redirect URLs listesinde de bulunmalı.
  static const authRedirectUrl = 'hatayesnafim://reset-password';

  /// Görsel deposu (Storage) — herkese açık "images" kovası
  static const imageBucket = 'images';

  /// Harita döşemeleri (ücretsiz, API anahtarı gerekmez): varsayılan OpenStreetMap.
  /// Trafik artarsa OSM kullanım politikası gereği kendi döşeme sunucunuz veya ücretsiz katmanlı bir
  /// sağlayıcı (ör. MapTiler / Stadia) adresi derleme sırasında verilebilir:
  ///   --dart-define=MAP_TILE_URL=https://.../{z}/{x}/{y}.png
  static const mapTileUrl = String.fromEnvironment('MAP_TILE_URL', defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png');

  /// Harita atıf metni (lisans gereği haritada gösterilir)
  static const mapAttribution = String.fromEnvironment('MAP_ATTRIBUTION', defaultValue: '© OpenStreetMap katkıcıları');

  /// OSM politikası: istekler uygulamayı tanıtan bir kimlikle yapılmalı
  static const mapUserAgent = 'com.kablantech.hatayesnafim';

  /// Hatay merkezi (Antakya) — konum yokken harita başlangıcı
  static const hatayCenterLat = 36.2023;
  static const hatayCenterLng = 36.1613;
}

/// Görsel url'leri artık her zaman tam adres (Supabase Storage). Eski göreli yollar için güvenli geri dönüş.
String? resolveImageUrl(String? url) {
  if (url == null || url.isEmpty) return null;
  if (url.startsWith('http://') || url.startsWith('https://')) return url;
  final path = url.startsWith('/') ? url.substring(1) : url;
  return '${Env.supabaseUrl}/storage/v1/object/public/${Env.imageBucket}/$path';
}

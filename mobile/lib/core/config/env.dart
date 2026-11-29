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

  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL', defaultValue: 'https://tzxvbftxepcrqqejhwnq.supabase.co');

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

  /// Harita (Uber tarzı sade, ücretsiz, API anahtarı yok, ticari kullanıma açık): OpenFreeMap vektör stilleri.
  /// Açık temada "positron", koyu temada "dark". İstenirse derleme sırasında değiştirilebilir:
  ///   --dart-define=MAP_STYLE_LIGHT=https://.../style.json --dart-define=MAP_STYLE_DARK=...
  static const mapStyleLight = String.fromEnvironment('MAP_STYLE_LIGHT', defaultValue: 'https://tiles.openfreemap.org/styles/positron');
  static const mapStyleDark = String.fromEnvironment('MAP_STYLE_DARK', defaultValue: 'https://tiles.openfreemap.org/styles/dark');

  /// Vektör stil yüklenemezse yedek raster döşemeler (gri tonlu gösterilir)
  static const mapTileUrl = String.fromEnvironment('MAP_TILE_URL', defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png');

  /// Harita atıf metni (lisans gereği haritada gösterilir)
  static const mapAttribution = String.fromEnvironment('MAP_ATTRIBUTION', defaultValue: '© OpenFreeMap © OpenMapTiles © OpenStreetMap');

  /// OSM politikası: istekler uygulamayı tanıtan bir kimlikle yapılmalı
  static const mapUserAgent = 'com.kablantech.hatayesnafim';

  /// Hatay merkezi (Antakya) — konum yokken harita başlangıcı
  static const hatayCenterLat = 36.2023;
  static const hatayCenterLng = 36.1613;
}

/// Kampanya görselinin 320 × 320 küçük resmi (R2: campaigns/<hash>.webp → thumbnails/<hash>.webp).
/// Yalnızca yeni görsel hattıyla yüklenen kampanya görsellerinde vardır; diğerlerinde null döner.
final _campaignKey = RegExp(r'/campaigns/([0-9a-f]{64})\.webp$');

String? thumbnailUrlFor(String? url) {
  if (url == null) return null;
  final m = _campaignKey.firstMatch(url);
  if (m == null) return null;
  return url.replaceRange(m.start, m.end, '/thumbnails/${m.group(1)}.webp');
}

/// Görsel url'leri tam adrestir (Cloudflare R2 CDN veya eski Supabase Storage). Eski göreli yollar için güvenli geri dönüş.
String? resolveImageUrl(String? url) {
  if (url == null || url.isEmpty) return null;
  if (url.startsWith('http://') || url.startsWith('https://')) return url;
  final path = url.startsWith('/') ? url.substring(1) : url;
  return '${Env.supabaseUrl}/storage/v1/object/public/${Env.imageBucket}/$path';
}

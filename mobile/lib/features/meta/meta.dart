import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/json.dart';
import '../../core/network/api_client.dart';
import '../../core/utils/category_icons.dart';
import '../../core/utils/legal.dart';

class Option {
  const Option(this.key, this.label, {this.active = true, this.icon});

  final String key;
  final String label;

  /// Yönetim panelinden pasif yapılan kayıtlar seçicilerde gösterilmez, ama etiketleri çözülür
  final bool active;

  /// Yalnızca kategorilerde: Material simge adı (bkz. kCategoryIcons)
  final String? icon;
}

/// Yönetimden düzenlenebilen yasal metin (uygulama içinde veya web sayfasında açılır)
class LegalDocInfo {
  const LegalDocInfo({required this.key, required this.title, this.inApp = false});

  final String key;
  final String title;

  /// Metin veritabanında varsa uygulama içinde gösterilir; yoksa web sayfası açılır
  final bool inApp;
}

/// Özellik anahtarı (yönetim panelinden açılıp kapatılır)
class FeatureFlag {
  const FeatureFlag({required this.enabled, this.audience = 'all'});

  final bool enabled;

  /// all | customers | merchants
  final String audience;
}

/// Bilinen özellik anahtarları (veritabanındaki feature_flags.key)
class Flags {
  static const homeBanners = 'home_banners';
  static const featuredCampaigns = 'featured_campaigns';
  static const endingSoonStrip = 'ending_soon_strip';
  static const announcements = 'announcements';
  static const whatsappContact = 'whatsapp_contact';
  static const contentReports = 'content_reports';
  static const campaignDuplicate = 'campaign_duplicate';
  static const faq = 'faq';
  static const privacyRequests = 'privacy_requests';
  static const mapDiscovery = 'map_discovery';
  static const flashDeals = 'flash_deals';
  static const dealAlerts = 'deal_alerts';
  static const shopFollow = 'shop_follow';
  static const visibilityCenter = 'visibility_center';
}

class AppMeta {
  const AppMeta({
    required this.allDistricts,
    required this.allCategories,
    this.allReportReasons = fallbackReasons,
    this.priceTry = 0,
    this.periodDays = 30,
    this.trialDays = 14,
    this.supportPhone,
    this.supportWhatsapp,
    this.supportEmail,
    this.legalDocs = const [],
    this.minAppVersion,
    this.storeUrlAndroid,
    this.storeUrlIos,
    this.maintenance = false,
    this.maintenanceMessage,
    this.campaignApproval = false,
    this.maxCampaignDays = 45,
    this.flashMaxHours = 6,
    this.flashDailyLimit = 2,
    this.alertDailyCap = 4,
    this.flags = const {},
    this.loaded = false,
  });

  /// Pasifler dahil tüm kayıtlar (etiket çözmek için)
  final List<Option> allDistricts;
  final List<Option> allCategories;
  final List<Option> allReportReasons;

  final double priceTry;
  final int periodDays;
  final int trialDays;
  final String? supportPhone;
  final String? supportWhatsapp;
  final String? supportEmail;
  final List<LegalDocInfo> legalDocs;
  final String? minAppVersion;
  final String? storeUrlAndroid;
  final String? storeUrlIos;
  final bool maintenance;
  final String? maintenanceMessage;

  /// Kampanyalar yayından önce yönetici onayından geçiyor mu?
  final bool campaignApproval;
  final int maxCampaignDays;

  /// Anlık fırsat: en uzun süre (saat) ve esnaf başına günlük hak
  final int flashMaxHours;
  final int flashDailyLimit;

  /// Cihaz başına günlük en fazla alarm bildirimi
  final int alertDailyCap;
  final Map<String, FeatureFlag> flags;

  /// Sunucudan güncel bilgi geldi mi? (false: gömülü yedek liste)
  final bool loaded;

  /// Seçicilerde gösterilen (aktif) kayıtlar
  List<Option> get districts => allDistricts.where((d) => d.active).toList();
  List<Option> get categories => allCategories.where((c) => c.active).toList();
  List<Option> get reportReasons => allReportReasons.where((r) => r.active).toList();

  String districtLabel(String? key) =>
      allDistricts.firstWhere((d) => d.key == key, orElse: () => Option(key ?? '', key ?? '')).label;

  String categoryLabel(String? key) =>
      allCategories.firstWhere((c) => c.key == key, orElse: () => Option(key ?? '', key ?? '')).label;

  /// Özellik açık mı? Kayıt yoksa açık kabul edilir. [audience]: customers | merchants
  bool flag(String key, {String audience = 'customers'}) {
    final f = flags[key];
    if (f == null) return true;
    if (!f.enabled) return false;
    return f.audience == 'all' || f.audience == audience;
  }

  /// Uygulama sürümü yönetimin belirlediği en düşük sürümün altındaysa true
  bool isUpdateRequired(String currentVersion) {
    final min = minAppVersion;
    if (min == null || min.isEmpty) return false;
    List<int> parts(String v) => v.split('+').first.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    final a = parts(currentVersion);
    final b = parts(min);
    for (var i = 0; i < 3; i++) {
      final x = i < a.length ? a[i] : 0;
      final y = i < b.length ? b[i] : 0;
      if (x != y) return x < y;
    }
    return false;
  }

  static const fallbackReasons = [
    Option('misleading', 'Yanıltıcı fiyat veya indirim'),
    Option('inappropriate', 'Uygunsuz içerik veya görsel'),
    Option('fraud', 'Dolandırıcılık şüphesi'),
    Option('wrong_info', 'Yanlış adres veya iletişim bilgisi'),
    Option('closed', 'İşletme kapanmış'),
    Option('other', 'Diğer'),
  ];

  /// Sunucuya ulaşılamazsa kullanılan gömülü liste (supabase/migrations: districts / categories ile aynı)
  static const fallback = AppMeta(
    allDistricts: [
      Option('antakya', 'Antakya'),
      Option('altinozu', 'Altınözü'),
      Option('arsuz', 'Arsuz'),
      Option('belen', 'Belen'),
      Option('defne', 'Defne'),
      Option('dortyol', 'Dörtyol'),
      Option('erzin', 'Erzin'),
      Option('hassa', 'Hassa'),
      Option('iskenderun', 'İskenderun'),
      Option('kirikhan', 'Kırıkhan'),
      Option('kumlu', 'Kumlu'),
      Option('payas', 'Payas'),
      Option('reyhanli', 'Reyhanlı'),
      Option('samandag', 'Samandağ'),
      Option('yayladagi', 'Yayladağı'),
    ],
    allCategories: [
      Option('gida-market', 'Gıda / Market', icon: 'shopping_cart'),
      Option('kasap-manav', 'Kasap / Manav', icon: 'set_meal'),
      Option('firin-tatli', 'Fırın / Tatlıcı', icon: 'bakery_dining'),
      Option('kafe-restoran', 'Kafe / Restoran', icon: 'restaurant'),
      Option('giyim', 'Giyim / Ayakkabı', icon: 'checkroom'),
      Option('elektronik', 'Elektronik / Telefon', icon: 'devices'),
      Option('kozmetik', 'Kozmetik / Kişisel Bakım', icon: 'spa'),
      Option('ev-yasam', 'Ev / Yaşam', icon: 'chair'),
      Option('hizmet', 'Hizmet', icon: 'handyman'),
      Option('diger', 'Diğer', icon: 'storefront'),
    ],
  );

  factory AppMeta.fromJson(Object? json) {
    final m = asMap(json);
    final sub = asMap(m['subscription']);
    final support = asMap(m['support']);
    final legal = asMap(m['legal']);
    final store = asMap(m['storeUrls']);
    final maintenance = asMap(m['maintenance']);
    final flash = asMap(m['flash']);
    final alerts = asMap(m['alerts']);
    List<Option> opts(Object? v) => asList(v)
        .map((e) => Option('${e['key']}', '${e['label']}', active: e['active'] != false, icon: str(e['icon'])))
        .toList();
    final districts = opts(m['districts']);
    final categories = opts(m['categories']);
    final reasons = opts(m['reportReasons']);
    final flags = <String, FeatureFlag>{};
    asMap(m['flags']).forEach((k, v) {
      final f = asMap(v);
      flags[k] = FeatureFlag(enabled: f['enabled'] != false, audience: str(f['audience']) ?? 'all');
    });
    return AppMeta(
      allDistricts: districts.isEmpty ? fallback.allDistricts : districts,
      allCategories: categories.isEmpty ? fallback.allCategories : categories,
      allReportReasons: reasons.isEmpty ? fallbackReasons : reasons,
      priceTry: parseDouble(sub['priceTry']) ?? 0,
      periodDays: parseInt(sub['periodDays'], 30),
      trialDays: parseInt(sub['trialDays'], 14),
      supportPhone: str(support['phone']),
      supportWhatsapp: str(support['whatsapp']),
      supportEmail: str(support['email']),
      legalDocs: asList(legal['docs'])
          .map((d) => LegalDocInfo(key: '${d['key']}', title: '${d['title']}', inApp: d['inApp'] == true))
          .toList(),
      minAppVersion: str(m['minAppVersion']),
      storeUrlAndroid: str(store['android']),
      storeUrlIos: str(store['ios']),
      maintenance: maintenance['enabled'] == true,
      maintenanceMessage: str(maintenance['message']),
      campaignApproval: m['campaignApproval'] == true,
      maxCampaignDays: parseInt(m['maxCampaignDays'], 45),
      flashMaxHours: parseInt(flash['maxHours'], 6),
      flashDailyLimit: parseInt(flash['dailyLimit'], 2),
      alertDailyCap: parseInt(alerts['dailyCap'], 4),
      flags: flags,
      loaded: true,
    );
  }
}

/// Uygulama gömülü listeyle hemen açılır, arka planda /meta ile güncellenir.
class MetaController extends Notifier<AppMeta> {
  @override
  AppMeta build() {
    Future.microtask(load);
    return AppMeta.fallback;
  }

  Future<void> load() async {
    try {
      final data = await ref.read(apiProvider).rpc('get_meta');
      LegalLinks.baseUrl = str(asMap(asMap(data)['legal'])['baseUrl']);
      final meta = AppMeta.fromJson(data);
      _categoryIconNames = {for (final c in meta.allCategories) c.key: c.icon};
      if (ref.mounted) state = meta;
    } catch (_) {
      // Çevrimdışı: gömülü liste kullanılmaya devam eder
    }
  }
}

final metaProvider = NotifierProvider<MetaController, AppMeta>(MetaController.new);

/// Kategori anahtarı → simge adı (meta yüklenince güncellenir)
Map<String, String?> _categoryIconNames = {for (final c in AppMeta.fallback.allCategories) c.key: c.icon};

IconData categoryIcon(String? key) => iconForName(_categoryIconNames[key]);

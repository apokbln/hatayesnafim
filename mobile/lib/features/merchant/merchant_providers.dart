import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/models/models.dart';
import '../../core/network/api_client.dart';
import '../auth/auth_controller.dart';

class SubscriptionDetail {
  const SubscriptionDetail({required this.info, required this.priceTry, required this.periodDays, this.supportPhone, this.supportWhatsapp});

  final SubscriptionInfo info;
  final double priceTry;
  final int periodDays;
  final String? supportPhone;
  final String? supportWhatsapp;

  factory SubscriptionDetail.fromJson(Object? json) {
    final m = asMap(json);
    final support = asMap(m['support']);
    return SubscriptionDetail(
      info: SubscriptionInfo.fromJson(m),
      priceTry: parseDouble(m['priceTry']) ?? 0,
      periodDays: parseInt(m['periodDays'], 30),
      supportPhone: str(support['phone']),
      supportWhatsapp: str(support['whatsapp']),
    );
  }
}

class DailyCount {
  const DailyCount({required this.day, required this.views, required this.contacts});

  final DateTime day;
  final int views;
  final int contacts;
}

class TopCampaignStat {
  const TopCampaignStat({
    required this.id,
    required this.title,
    this.imageUrl,
    this.views = 0,
    this.calls = 0,
    this.whatsapps = 0,
    this.isExpired = false,
  });

  final String id;
  final String title;
  final String? imageUrl;
  final int views;
  final int calls;
  final int whatsapps;
  final bool isExpired;
}

/// Esnaf paneli istatistikleri (sadece sayılar; kimin baktığı/aradığı tutulmaz)
class MerchantStats {
  const MerchantStats({
    this.totalCampaigns = 0,
    this.activeCampaigns = 0,
    this.totalViews = 0,
    this.totalCalls = 0,
    this.totalWhatsapps = 0,
    this.campaignViews30 = 0,
    this.shopViews30 = 0,
    this.calls30 = 0,
    this.whatsapps30 = 0,
    this.daily = const [],
    this.topCampaigns = const [],
  });

  final int totalCampaigns;
  final int activeCampaigns;
  final int totalViews;
  final int totalCalls;
  final int totalWhatsapps;
  final int campaignViews30;
  final int shopViews30;
  final int calls30;
  final int whatsapps30;
  final List<DailyCount> daily;
  final List<TopCampaignStat> topCampaigns;

  bool get isEmpty => totalViews == 0 && totalCalls == 0 && totalWhatsapps == 0 && campaignViews30 == 0 && shopViews30 == 0;

  factory MerchantStats.fromJson(Object? json) {
    final m = asMap(json);
    final l = asMap(m['last30']);
    return MerchantStats(
      totalCampaigns: parseInt(m['totalCampaigns']),
      activeCampaigns: parseInt(m['activeCampaigns']),
      totalViews: parseInt(m['totalViews']),
      totalCalls: parseInt(m['totalCalls']),
      totalWhatsapps: parseInt(m['totalWhatsapps']),
      campaignViews30: parseInt(l['campaignViews']),
      shopViews30: parseInt(l['shopViews']),
      calls30: parseInt(l['calls']),
      whatsapps30: parseInt(l['whatsapps']),
      daily: [
        for (final d in asList(m['daily']))
          if (DateTime.tryParse('${d['day']}') case final day?)
            DailyCount(day: day, views: parseInt(d['views']), contacts: parseInt(d['contacts'])),
      ],
      topCampaigns: [
        for (final c in asList(m['topCampaigns']))
          TopCampaignStat(
            id: '${c['id']}',
            title: str(c['title']) ?? '',
            imageUrl: str(c['imageUrl']),
            views: parseInt(c['viewCount']),
            calls: parseInt(c['callCount']),
            whatsapps: parseInt(c['whatsappCount']),
            isExpired: c['isExpired'] == true,
          ),
      ],
    );
  }
}

/// Görünürlük Merkezi: son 7 gün vs önceki 7 gün (gösterim = ana sayfa / liste kartı ekrana geldi)
class VisibilityPeriod {
  const VisibilityPeriod({
    this.impressions = 0,
    this.campaignViews = 0,
    this.shopViews = 0,
    this.calls = 0,
    this.whatsapps = 0,
    this.directions = 0,
  });

  final int impressions;
  final int campaignViews;
  final int shopViews;
  final int calls;
  final int whatsapps;
  final int directions;

  int get views => campaignViews + shopViews;
  int get contacts => calls + whatsapps + directions;

  factory VisibilityPeriod.fromJson(Object? json) {
    final m = asMap(json);
    return VisibilityPeriod(
      impressions: parseInt(m['impressions']),
      campaignViews: parseInt(m['campaignViews']),
      shopViews: parseInt(m['shopViews']),
      calls: parseInt(m['calls']),
      whatsapps: parseInt(m['whatsapps']),
      directions: parseInt(m['directions']),
    );
  }
}

/// Kategori ortalaması (rakip adı / verisi yok): benzer esnafın son 7 gün ortalaması
class CategoryBenchmark {
  const CategoryBenchmark({required this.key, this.shopCount = 0, this.avgViews = 0, this.avgConversion = 0});

  final String key;
  final int shopCount;
  final int avgViews;

  /// (arama + WhatsApp + yol tarifi) / görüntülenme, yüzde
  final double avgConversion;

  factory CategoryBenchmark.fromJson(Object? json) {
    final m = asMap(json);
    return CategoryBenchmark(
      key: str(m['key']) ?? '',
      shopCount: parseInt(m['shopCount']),
      avgViews: parseInt(m['avgViews']),
      avgConversion: parseDouble(m['avgConversion']) ?? 0,
    );
  }
}

class MonthSummary {
  const MonthSummary({
    this.impressions = 0,
    this.views = 0,
    this.calls = 0,
    this.whatsapps = 0,
    this.directions = 0,
    this.newFollowers = 0,
  });

  final int impressions;
  final int views;
  final int calls;
  final int whatsapps;
  final int directions;
  final int newFollowers;

  factory MonthSummary.fromJson(Object? json) {
    final m = asMap(json);
    return MonthSummary(
      impressions: parseInt(m['impressions']),
      views: parseInt(m['views']),
      calls: parseInt(m['calls']),
      whatsapps: parseInt(m['whatsapps']),
      directions: parseInt(m['directions']),
      newFollowers: parseInt(m['newFollowers']),
    );
  }
}

/// Aylık performans raporu (bu ay veya seçilen ay + bir önceki ay)
class MonthlyReport {
  const MonthlyReport({
    required this.month,
    required this.current,
    required this.previous,
    this.isCurrent = true,
    this.campaignsCreated = 0,
  });

  final DateTime month;
  final MonthSummary current;
  final MonthSummary previous;
  final bool isCurrent;
  final int campaignsCreated;

  factory MonthlyReport.fromJson(Object? json) {
    final m = asMap(json);
    return MonthlyReport(
      month: DateTime.tryParse('${m['month']}-01') ?? DateTime.now(),
      current: MonthSummary.fromJson(m['current']),
      previous: MonthSummary.fromJson(m['previous']),
      isCurrent: m['isCurrent'] == true,
      campaignsCreated: parseInt(m['campaignsCreated']),
    );
  }
}

class VisibilityDay {
  const VisibilityDay({required this.day, required this.impressions, required this.views, required this.contacts});

  final DateTime day;
  final int impressions;
  final int views;
  final int contacts;
}

class VisibilityReport {
  const VisibilityReport({
    required this.current,
    required this.previous,
    required this.daily,
    this.districtKey,
    this.districtShopCount = 0,
    this.districtAvgImpressions = 0,
    this.followerCount = 0,
    this.newShopBoostUntil,
    this.hasLocation = false,
    this.activeCampaigns = 0,
    this.flashUsedToday = 0,
    this.flashDailyLimit = 0,
    this.flashMaxHours = 6,
    this.category,
    this.liveNote,
  });

  final CategoryBenchmark? category;
  final String? liveNote;

  final VisibilityPeriod current;
  final VisibilityPeriod previous;
  final List<VisibilityDay> daily;
  final String? districtKey;
  final int districtShopCount;
  final int districtAvgImpressions;
  final int followerCount;
  final DateTime? newShopBoostUntil;
  final bool hasLocation;
  final int activeCampaigns;
  final int flashUsedToday;
  final int flashDailyLimit;
  final int flashMaxHours;

  /// Önceki 7 güne göre değişim (%); önceki 0 ise null
  static int? change(int now, int before) => before == 0 ? null : (((now - before) / before) * 100).round();

  factory VisibilityReport.fromJson(Object? json) {
    final m = asMap(json);
    final district = asMap(m['district']);
    final flash = asMap(m['flash']);
    return VisibilityReport(
      current: VisibilityPeriod.fromJson(m['current']),
      previous: VisibilityPeriod.fromJson(m['previous']),
      daily: [
        for (final d in asList(m['daily']))
          if (DateTime.tryParse('${d['day']}') case final day?)
            VisibilityDay(
              day: day,
              impressions: parseInt(d['impressions']),
              views: parseInt(d['views']),
              contacts: parseInt(d['contacts']),
            ),
      ],
      districtKey: str(district['key']),
      districtShopCount: parseInt(district['shopCount']),
      districtAvgImpressions: parseInt(district['avgImpressions']),
      followerCount: parseInt(m['followerCount']),
      newShopBoostUntil: parseDate(m['newShopBoostUntil']),
      hasLocation: m['hasLocation'] == true,
      activeCampaigns: parseInt(m['activeCampaigns']),
      flashUsedToday: parseInt(flash['usedToday']),
      flashDailyLimit: parseInt(flash['dailyLimit']),
      flashMaxHours: parseInt(flash['maxHours'], 6),
      category: m['category'] == null ? null : CategoryBenchmark.fromJson(m['category']),
      liveNote: str(m['liveNote']),
    );
  }
}

class MerchantRepository {
  MerchantRepository(this._api, this._shopId);

  final Api _api;

  /// Oturumdaki esnafın işletme kimliği (görsel klasörü için)
  final String? Function() _shopId;

  // İşletme
  Future<ManagedShop> shop() async => ManagedShop.fromJson(await _api.rpc('merchant_get_shop'));

  Future<ManagedShop> updateShop(Map<String, dynamic> body) async =>
      ManagedShop.fromJson(await _api.rpc('merchant_update_shop', {'p_body': body}));

  Future<ManagedShop> uploadLogo(XFile file) => _setShopImage('logo', file);

  Future<ManagedShop> uploadCover(XFile file) => _setShopImage('cover', file);

  Future<ManagedShop> _setShopImage(String kind, XFile file) async {
    final img = await _api.uploadImage(shopId: await _requireShopId(), kind: kind, file: file);
    try {
      final m = asMap(await _api.rpc('merchant_set_shop_image', {'p_kind': kind, 'p_url': img.url, 'p_path': img.publicId}));
      unawaited(_api.removeImages([str(m['orphanedImage'])]));
      return ManagedShop.fromJson(m['shop']);
    } catch (e) {
      unawaited(_api.removeImages([img.publicId])); // kayıt başarısızsa yüklenen dosya boşta kalmasın
      rethrow;
    }
  }

  // Abonelik
  Future<SubscriptionDetail> subscription() async => SubscriptionDetail.fromJson(await _api.rpc('merchant_subscription'));

  Future<List<Payment>> payments() async => asList(await _api.rpc('merchant_payments')).map(Payment.fromJson).toList();

  Future<MerchantStats> stats() async => MerchantStats.fromJson(await _api.rpc('merchant_stats'));

  Future<VisibilityReport> visibility() async => VisibilityReport.fromJson(await _api.rpc('merchant_visibility'));

  Future<MonthlyReport> monthlyReport(DateTime month) async => MonthlyReport.fromJson(
    await _api.rpc('merchant_monthly_report', {'p_month': '${month.year}-${month.month.toString().padLeft(2, '0')}-01'}),
  );

  /// Canlı durum notu ("Bugün açığız"); boş → kaldır. Gün sonunda kendiliğinden kalkar.
  Future<ManagedShop> setLiveNote(String? note) async =>
      ManagedShop.fromJson(await _api.rpc('merchant_set_live_note', {'p_note': note ?? ''}));

  /// Anlık fırsat / stoklu kampanyada kalan adet
  Future<Campaign> updateStock(String id, int stockLeft) async =>
      Campaign.fromJson(await _api.rpc('merchant_update_stock', {'p_id': id, 'p_stock_left': stockLeft}));

  // Kampanyalar
  Future<List<Campaign>> campaigns(String status) async =>
      asList(await _api.rpc('merchant_list_campaigns', {'p_status': status})).map(Campaign.fromJson).toList();

  Future<Campaign> campaign(String id) async => Campaign.fromJson(await _api.rpc('merchant_get_campaign', {'p_id': id}));

  Future<Campaign> createCampaign(Map<String, dynamic> body) async =>
      Campaign.fromJson(await _api.rpc('merchant_create_campaign', {'p_body': body}));

  Future<Campaign> updateCampaign(String id, Map<String, dynamic> body) async {
    final m = asMap(await _api.rpc('merchant_update_campaign', {'p_id': id, 'p_body': body}));
    unawaited(_api.removeImages([str(m['orphanedImage'])]));
    return Campaign.fromJson(m['campaign']);
  }

  Future<void> setPublished(String id, bool value) => _api.rpc('merchant_set_published', {'p_id': id, 'p_value': value});

  Future<void> duplicate(String id) => _api.rpc('merchant_duplicate_campaign', {'p_id': id});

  Future<void> deleteCampaign(String id) async {
    final m = asMap(await _api.rpc('merchant_delete_campaign', {'p_id': id}));
    unawaited(_api.removeImages([str(m['orphanedImage'])]));
  }

  Future<ImageRef> uploadCampaignImage(XFile file) async => _api.uploadImage(shopId: await _requireShopId(), kind: 'campaign', file: file);

  Future<String> _requireShopId() async {
    final cached = _shopId();
    if (cached != null && cached.isNotEmpty) return cached;
    return (await shop()).id;
  }
}

final merchantRepositoryProvider = Provider<MerchantRepository>(
  (ref) => MerchantRepository(ref.watch(apiProvider), () => ref.read(authControllerProvider).shop?.id),
);

final merchantShopProvider = FutureProvider.autoDispose<ManagedShop>((ref) => ref.watch(merchantRepositoryProvider).shop());

final merchantSubscriptionProvider = FutureProvider.autoDispose<SubscriptionDetail>(
  (ref) => ref.watch(merchantRepositoryProvider).subscription(),
);

final merchantPaymentsProvider = FutureProvider.autoDispose<List<Payment>>((ref) => ref.watch(merchantRepositoryProvider).payments());

final merchantStatsProvider = FutureProvider.autoDispose<MerchantStats>((ref) => ref.watch(merchantRepositoryProvider).stats());

/// Aylık rapor (ay başı tarihi anahtar)
final merchantMonthlyReportProvider = FutureProvider.autoDispose.family<MonthlyReport, DateTime>(
  (ref, month) => ref.watch(merchantRepositoryProvider).monthlyReport(month),
);

final merchantVisibilityProvider = FutureProvider.autoDispose<VisibilityReport>(
  (ref) => ref.watch(merchantRepositoryProvider).visibility(),
);

final myCampaignsProvider = FutureProvider.autoDispose.family<List<Campaign>, String>((ref, status) {
  // Sekmeler arasında geçişte liste her seferinde yeniden çekilmesin (2 dk önbellek)
  final link = ref.keepAlive();
  final timer = Timer(const Duration(minutes: 2), link.close);
  ref.onDispose(timer.cancel);
  return ref.watch(merchantRepositoryProvider).campaigns(status);
});

final myCampaignProvider = FutureProvider.autoDispose.family<Campaign, String>(
  (ref, id) => ref.watch(merchantRepositoryProvider).campaign(id),
);

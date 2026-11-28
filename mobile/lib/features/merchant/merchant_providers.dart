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
  const TopCampaignStat({required this.id, required this.title, this.imageUrl, this.views = 0, this.calls = 0, this.whatsapps = 0, this.isExpired = false});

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

  Future<ImageRef> uploadCampaignImage(XFile file) async =>
      _api.uploadImage(shopId: await _requireShopId(), kind: 'campaign', file: file);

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

final merchantSubscriptionProvider =
    FutureProvider.autoDispose<SubscriptionDetail>((ref) => ref.watch(merchantRepositoryProvider).subscription());

final merchantPaymentsProvider = FutureProvider.autoDispose<List<Payment>>((ref) => ref.watch(merchantRepositoryProvider).payments());

final merchantStatsProvider = FutureProvider.autoDispose<MerchantStats>((ref) => ref.watch(merchantRepositoryProvider).stats());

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

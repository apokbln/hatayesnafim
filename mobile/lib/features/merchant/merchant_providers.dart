import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/models/models.dart';
import '../../core/network/api_client.dart';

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
  MerchantRepository(this._api);

  final Api _api;

  // İşletme
  Future<ManagedShop> shop() async => ManagedShop.fromJson((await _api.get('/merchant/shop')).data);

  Future<ManagedShop> updateShop(Map<String, dynamic> body) async =>
      ManagedShop.fromJson((await _api.patch('/merchant/shop', body: body)).data);

  Future<ManagedShop> uploadLogo(XFile file) async =>
      ManagedShop.fromJson((await _api.upload('/merchant/shop/logo', file, method: 'PUT')).data);

  Future<ManagedShop> uploadCover(XFile file) async =>
      ManagedShop.fromJson((await _api.upload('/merchant/shop/cover', file, method: 'PUT')).data);

  // Abonelik
  Future<SubscriptionDetail> subscription() async => SubscriptionDetail.fromJson((await _api.get('/merchant/subscription')).data);

  Future<List<Payment>> payments() async => ((await _api.get('/merchant/payments')).data as List? ?? []).map(Payment.fromJson).toList();

  Future<MerchantStats> stats() async => MerchantStats.fromJson((await _api.get('/merchant/stats')).data);

  // Kampanyalar
  Future<List<Campaign>> campaigns(String status) async =>
      ((await _api.get('/merchant/campaigns', query: {'status': status})).data as List? ?? []).map(Campaign.fromJson).toList();

  Future<Campaign> campaign(String id) async => Campaign.fromJson((await _api.get('/merchant/campaigns/$id')).data);

  Future<Campaign> createCampaign(Map<String, dynamic> body) async =>
      Campaign.fromJson((await _api.post('/merchant/campaigns', body: body)).data);

  Future<Campaign> updateCampaign(String id, Map<String, dynamic> body) async =>
      Campaign.fromJson((await _api.patch('/merchant/campaigns/$id', body: body)).data);

  Future<void> setPublished(String id, bool value) => _api.patch('/merchant/campaigns/$id/publish', body: {'isPublished': value});

  Future<void> duplicate(String id) => _api.post('/merchant/campaigns/$id/duplicate');

  Future<void> deleteCampaign(String id) => _api.delete('/merchant/campaigns/$id');

  Future<ImageRef> uploadCampaignImage(XFile file) async {
    final ref = ImageRef.fromJson((await _api.upload('/uploads/image', file)).data);
    if (ref == null) throw StateError('Görsel yüklenemedi');
    return ref;
  }
}

final merchantRepositoryProvider = Provider<MerchantRepository>((ref) => MerchantRepository(ref.watch(apiProvider)));

final merchantShopProvider = FutureProvider.autoDispose<ManagedShop>((ref) => ref.watch(merchantRepositoryProvider).shop());

final merchantSubscriptionProvider =
    FutureProvider.autoDispose<SubscriptionDetail>((ref) => ref.watch(merchantRepositoryProvider).subscription());

final merchantPaymentsProvider = FutureProvider.autoDispose<List<Payment>>((ref) => ref.watch(merchantRepositoryProvider).payments());

final merchantStatsProvider = FutureProvider.autoDispose<MerchantStats>((ref) => ref.watch(merchantRepositoryProvider).stats());

final myCampaignsProvider = FutureProvider.autoDispose.family<List<Campaign>, String>(
  (ref, status) => ref.watch(merchantRepositoryProvider).campaigns(status),
);

final myCampaignProvider = FutureProvider.autoDispose.family<Campaign, String>(
  (ref, id) => ref.watch(merchantRepositoryProvider).campaign(id),
);

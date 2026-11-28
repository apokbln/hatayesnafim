import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/network/api_client.dart';

class AdminDashboard {
  const AdminDashboard(this.m);

  final Map<String, dynamic> m;

  int get pendingShops => parseInt(m['pendingShops']);
  int get activeShops => parseInt(m['activeShops']);
  int get expiringSoonShops => parseInt(m['expiringSoonShops']);
  int get expiredShops => parseInt(m['expiredShops']);
  int get activeCampaigns => parseInt(m['activeCampaigns']);
  int get customers => parseInt(m['customers']);
  double get monthRevenueTry => parseDouble(m['monthRevenueTry']) ?? 0;
  int get openReports => parseInt(m['openReports']);
  int get openErrors => parseInt(m['openErrors']);
}

/// Kullanıcı şikayeti (admin moderasyonu)
class AdminReport {
  const AdminReport(this.m);

  final Map<String, dynamic> m;

  String get id => '${m['id']}';
  String get targetType => '${m['targetType']}';
  String? get campaignId => str(m['campaignId']);
  String get shopId => '${m['shopId']}';
  String? get campaignTitle => str(m['campaignTitle']);
  String get shopName => str(m['shopName']) ?? '(silinmiş işletme)';
  String get reasonLabel => str(m['reasonLabel']) ?? '${m['reason']}';
  String? get note => str(m['note']);
  String get status => '${m['status']}';
  String? get adminNote => str(m['adminNote']);
  DateTime? get createdAt => parseDate(m['createdAt']);
  String get reporterLabel {
    final r = asMap(m['reporter']);
    return r.isEmpty ? 'Misafir kullanıcı' : '${r['name']} (${r['email']})';
  }

  static AdminReport fromJson(Object? json) => AdminReport(asMap(json));
}

typedef AdminReportQuery = ({String? status, int page});

/// Uygulama hata kaydı (kendi çökme takibimiz)
class AdminClientError {
  const AdminClientError(this.m);

  final Map<String, dynamic> m;

  String get id => '${m['id']}';
  String get message => '${m['message']}';
  String? get stack => str(m['stack']);
  String? get context => str(m['context']);
  bool get fatal => m['fatal'] == true;
  String? get platform => str(m['platform']);
  String? get appVersion => str(m['appVersion']);
  int get count => parseInt(m['count']);
  DateTime? get firstSeenAt => parseDate(m['firstSeenAt']);
  DateTime? get lastSeenAt => parseDate(m['lastSeenAt']);
  bool get resolved => m['resolved'] == true;

  static AdminClientError fromJson(Object? json) => AdminClientError(asMap(json));
}

typedef AdminErrorQuery = ({bool? resolved, int page});

typedef AdminShopDetail = ({ManagedShop shop, List<Payment> payments, int totalCampaigns, int activeCampaigns});

typedef AdminShopQuery = ({String? status, String? subscription, String? district, String q, int page});
typedef AdminCampaignQuery = ({String? shopId, String? hidden, String? status, String q, int page});
typedef AdminUserQuery = ({String? role, String q, int page});

class AdminRepository {
  AdminRepository(this._api);

  final Api _api;

  Future<AdminDashboard> dashboard() async => AdminDashboard(asMap((await _api.get('/admin/dashboard')).data));

  Future<Paginated<ManagedShop>> shops(AdminShopQuery q) async {
    final r = await _api.get('/admin/shops', query: {
      'status': q.status,
      'subscription': q.subscription,
      'district': q.district,
      'q': q.q,
      'page': q.page,
      'limit': 20,
    });
    return Paginated.fromJson(r.data, r.meta, ManagedShop.fromJson);
  }

  Future<AdminShopDetail> shop(String id) async {
    final m = asMap((await _api.get('/admin/shops/$id')).data);
    final stats = asMap(m['stats']);
    return (
      shop: ManagedShop.fromJson(m['shop']),
      payments: asList(m['payments']).map(Payment.fromJson).toList(),
      totalCampaigns: parseInt(stats['totalCampaigns']),
      activeCampaigns: parseInt(stats['activeCampaigns']),
    );
  }

  /// Esnaf adına hesap + onaylı işletme açar. Geçici şifre sadece bu yanıtta döner.
  Future<({ManagedShop shop, String temporaryPassword})> createShop(Map<String, dynamic> body) async {
    final m = asMap((await _api.post('/admin/shops', body: body)).data);
    return (shop: ManagedShop.fromJson(m['shop']), temporaryPassword: '${m['temporaryPassword']}');
  }

  Future<ManagedShop> updateShop(String id, Map<String, dynamic> body) async =>
      ManagedShop.fromJson((await _api.patch('/admin/shops/$id', body: body)).data);

  /// Geçici şifre üretir; kullanıcı ilk girişte yeni şifre belirler
  Future<String> resetPassword(String userId) async {
    final m = asMap((await _api.post('/admin/users/$userId/reset-password')).data);
    return '${m['temporaryPassword']}';
  }

  Future<void> approve(String id, int trialDays) => _api.patch('/admin/shops/$id/approve', body: {'trialDays': trialDays});

  Future<void> reject(String id, String reason) => _api.patch('/admin/shops/$id/reject', body: {'reason': reason});

  Future<void> suspend(String id, String reason) => _api.patch('/admin/shops/$id/suspend', body: {'reason': reason});

  Future<void> reactivate(String id) => _api.patch('/admin/shops/$id/reactivate');

  Future<void> updateSubscription(String id, {int? extendDays, DateTime? endsAt, double? amount, String? note}) =>
      _api.patch('/admin/shops/$id/subscription', body: {
        if (extendDays != null) 'extendDays': extendDays,
        if (endsAt != null) 'endsAt': endsAt.toUtc().toIso8601String(),
        if (amount != null) 'amount': amount,
        if (note != null && note.isNotEmpty) 'note': note,
      });

  Future<Paginated<Campaign>> campaigns(AdminCampaignQuery q) async {
    final r = await _api.get('/admin/campaigns', query: {
      'shopId': q.shopId,
      'hidden': q.hidden,
      'status': q.status,
      'q': q.q,
      'page': q.page,
      'limit': 20,
    });
    return Paginated.fromJson(r.data, r.meta, Campaign.fromJson);
  }

  Future<void> hideCampaign(String id, bool hidden) => _api.patch('/admin/campaigns/$id/hide', body: {'hidden': hidden});

  Future<void> deleteCampaign(String id) => _api.delete('/admin/campaigns/$id');

  Future<Paginated<AppUser>> users(AdminUserQuery q) async {
    final r = await _api.get('/admin/users', query: {'role': q.role, 'q': q.q, 'page': q.page, 'limit': 20});
    return Paginated.fromJson(r.data, r.meta, AppUser.fromJson);
  }

  Future<void> setUserActive(String id, bool active) => _api.patch('/admin/users/$id/status', body: {'isActive': active});

  Future<Paginated<AdminReport>> reports(AdminReportQuery q) async {
    final r = await _api.get('/admin/reports', query: {'status': q.status, 'page': q.page, 'limit': 20});
    return Paginated.fromJson(r.data, r.meta, AdminReport.fromJson);
  }

  Future<void> updateReport(String id, {required String status, String? adminNote, bool hideCampaign = false}) =>
      _api.patch('/admin/reports/$id', body: {
        'status': status,
        if (adminNote != null && adminNote.isNotEmpty) 'adminNote': adminNote,
        if (hideCampaign) 'hideCampaign': true,
      });

  Future<Paginated<AdminClientError>> clientErrors(AdminErrorQuery q) async {
    final r = await _api.get('/admin/client-errors', query: {'resolved': q.resolved?.toString(), 'page': q.page, 'limit': 20});
    return Paginated.fromJson(r.data, r.meta, AdminClientError.fromJson);
  }

  Future<void> setClientErrorResolved(String id, bool resolved) => _api.patch('/admin/client-errors/$id', body: {'resolved': resolved});

  Future<void> deleteResolvedClientErrors() => _api.delete('/admin/client-errors');

  Future<Paginated<Payment>> payments(int page) async {
    final r = await _api.get('/admin/payments', query: {'page': page, 'limit': 20});
    return Paginated.fromJson(r.data, r.meta, Payment.fromJson);
  }
}

final adminRepositoryProvider = Provider<AdminRepository>((ref) => AdminRepository(ref.watch(apiProvider)));

final adminDashboardProvider = FutureProvider.autoDispose<AdminDashboard>((ref) => ref.watch(adminRepositoryProvider).dashboard());

final adminShopsProvider = FutureProvider.autoDispose.family<Paginated<ManagedShop>, AdminShopQuery>(
  (ref, q) => ref.watch(adminRepositoryProvider).shops(q),
);

final adminShopDetailProvider = FutureProvider.autoDispose.family<AdminShopDetail, String>(
  (ref, id) => ref.watch(adminRepositoryProvider).shop(id),
);

final adminCampaignsProvider = FutureProvider.autoDispose.family<Paginated<Campaign>, AdminCampaignQuery>(
  (ref, q) => ref.watch(adminRepositoryProvider).campaigns(q),
);

final adminUsersProvider = FutureProvider.autoDispose.family<Paginated<AppUser>, AdminUserQuery>(
  (ref, q) => ref.watch(adminRepositoryProvider).users(q),
);

final adminPaymentsProvider = FutureProvider.autoDispose.family<Paginated<Payment>, int>(
  (ref, page) => ref.watch(adminRepositoryProvider).payments(page),
);

final adminReportsProvider = FutureProvider.autoDispose.family<Paginated<AdminReport>, AdminReportQuery>(
  (ref, q) => ref.watch(adminRepositoryProvider).reports(q),
);

final adminClientErrorsProvider = FutureProvider.autoDispose.family<Paginated<AdminClientError>, AdminErrorQuery>(
  (ref, q) => ref.watch(adminRepositoryProvider).clientErrors(q),
);

/// Bir işletmede değişiklik yapıldığında ilgili tüm listeleri tazeler
void invalidateAdminShopData(WidgetRef ref, String shopId) {
  ref.invalidate(adminShopDetailProvider(shopId));
  ref.invalidate(adminShopsProvider);
  ref.invalidate(adminDashboardProvider);
  ref.invalidate(adminPaymentsProvider);
}

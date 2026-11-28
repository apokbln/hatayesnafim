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

  static String? _s(String? v) => v == null || v.isEmpty ? null : v;

  Future<AdminDashboard> dashboard() async => AdminDashboard(asMap(await _api.rpc('admin_dashboard')));

  Future<Paginated<ManagedShop>> shops(AdminShopQuery q) => _api.page(
        'admin_list_shops',
        {
          'p_status': _s(q.status),
          'p_subscription': _s(q.subscription),
          'p_district': _s(q.district),
          'p_category': null,
          'p_q': _s(q.q),
          'p_page': q.page,
          'p_limit': 20,
        },
        ManagedShop.fromJson,
      );

  Future<AdminShopDetail> shop(String id) async {
    final m = asMap(await _api.rpc('admin_get_shop', {'p_id': id}));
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
    final m = asMap(await _api.fn('admin', {'action': 'create_shop', ...body}));
    return (shop: ManagedShop.fromJson(m['shop']), temporaryPassword: '${m['temporaryPassword']}');
  }

  Future<ManagedShop> updateShop(String id, Map<String, dynamic> body) async =>
      ManagedShop.fromJson(await _api.rpc('admin_update_shop', {'p_id': id, 'p_body': body}));

  /// Geçici şifre üretir; kullanıcı ilk girişte yeni şifre belirler
  Future<String> resetPassword(String userId) async {
    final m = asMap(await _api.fn('admin', {'action': 'reset_password', 'userId': userId}));
    return '${m['temporaryPassword']}';
  }

  Future<void> approve(String id, int trialDays) => _api.rpc('admin_approve_shop', {'p_id': id, 'p_trial_days': trialDays});

  Future<void> reject(String id, String reason) => _api.rpc('admin_reject_shop', {'p_id': id, 'p_reason': reason});

  Future<void> suspend(String id, String reason) => _api.rpc('admin_suspend_shop', {'p_id': id, 'p_reason': reason});

  Future<void> reactivate(String id) => _api.rpc('admin_reactivate_shop', {'p_id': id});

  Future<void> updateSubscription(String id, {int? extendDays, DateTime? endsAt, double? amount, String? note}) =>
      _api.rpc('admin_update_subscription', {
        'p_id': id,
        'p_extend_days': extendDays,
        'p_ends_at': endsAt?.toUtc().toIso8601String(),
        'p_amount': amount,
        'p_note': _s(note),
      });

  Future<Paginated<Campaign>> campaigns(AdminCampaignQuery q) => _api.page(
        'admin_list_campaigns',
        {
          'p_shop_id': _s(q.shopId),
          'p_district': null,
          'p_hidden': q.hidden == null || q.hidden!.isEmpty ? null : q.hidden == 'true',
          'p_status': _s(q.status),
          'p_q': _s(q.q),
          'p_page': q.page,
          'p_limit': 20,
        },
        Campaign.fromJson,
      );

  Future<void> hideCampaign(String id, bool hidden) => _api.rpc('admin_hide_campaign', {'p_id': id, 'p_hidden': hidden});

  Future<void> deleteCampaign(String id) async {
    final m = asMap(await _api.rpc('admin_delete_campaign', {'p_id': id}));
    await _api.removeImages([str(m['orphanedImage'])]);
  }

  Future<Paginated<AppUser>> users(AdminUserQuery q) => _api.page(
        'admin_list_users',
        {'p_role': _s(q.role), 'p_is_active': null, 'p_q': _s(q.q), 'p_page': q.page, 'p_limit': 20},
        AppUser.fromJson,
      );

  Future<void> setUserActive(String id, bool active) => _api.fn('admin', {'action': 'set_user_status', 'userId': id, 'isActive': active});

  Future<Paginated<AdminReport>> reports(AdminReportQuery q) => _api.page(
        'admin_list_reports',
        {'p_status': _s(q.status), 'p_page': q.page, 'p_limit': 20},
        AdminReport.fromJson,
      );

  Future<void> updateReport(String id, {required String status, String? adminNote, bool hideCampaign = false}) =>
      _api.rpc('admin_update_report', {
        'p_id': id,
        'p_status': status,
        'p_admin_note': _s(adminNote),
        'p_hide_campaign': hideCampaign,
      });

  Future<Paginated<AdminClientError>> clientErrors(AdminErrorQuery q) => _api.page(
        'admin_list_client_errors',
        {'p_resolved': q.resolved, 'p_page': q.page, 'p_limit': 20},
        AdminClientError.fromJson,
      );

  Future<void> setClientErrorResolved(String id, bool resolved) =>
      _api.rpc('admin_set_client_error_resolved', {'p_id': id, 'p_resolved': resolved});

  Future<void> deleteResolvedClientErrors() => _api.rpc('admin_delete_resolved_client_errors');

  Future<Paginated<Payment>> payments(int page) =>
      _api.page('admin_list_payments', {'p_shop_id': null, 'p_page': page, 'p_limit': 20}, Payment.fromJson);

  // Push bildirimleri (Edge Function: FCM)
  Future<Map<String, dynamic>> pushAudience(String? district) async =>
      asMap(await _api.fn('push', {'action': 'audience', 'district': district}));

  Future<Paginated<Map<String, dynamic>>> pushHistory(int page) =>
      _api.page('admin_list_push', {'p_page': page, 'p_limit': 20}, asMap);

  Future<Map<String, dynamic>> sendPush(Map<String, dynamic> body) async =>
      asMap(await _api.fn('push', {'action': 'send', ...body}));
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

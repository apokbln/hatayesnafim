import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import '../../core/storage/prefs.dart';
import '../discovery/discovery_providers.dart';

// ---------------------------------------------------------------------------
// Repository (müşteri tarafı, herkese açık uç noktalar)
// ---------------------------------------------------------------------------

typedef CampaignDetail = ({Campaign campaign, PublicShop shop});
typedef ShopProfile = ({PublicShop shop, List<Campaign> campaigns});

class PublicRepository {
  PublicRepository(this._api, this._clientId);

  final Api _api;

  /// Misafir kullanıcıda tekrar sayımı önlemek için cihaz kimliği
  final String _clientId;

  static List<String>? _keys(String? v) => v == null || v.isEmpty ? null : v.split(',');

  /// Kampanya akışı. [seed]: oturum tohumu (adil sıra oturum içinde sabit kalır),
  /// [lat]/[lng]: kullanıcı konumu (izin verdiyse), [interests]: cihazdaki kategori ilgisi
  Future<Paginated<Campaign>> campaigns(
    CampaignFilter f, {
    int page = 1,
    int limit = 20,
    String? seed,
    double? lat,
    double? lng,
    List<String>? interests,
    bool flashOnly = false,
  }) =>
      _api.page(
        'list_campaigns',
        {
          'p_district': _keys(f.district),
          'p_category': _keys(f.category),
          'p_q': f.q.isEmpty ? null : f.q,
          'p_sort': f.sort.apiValue,
          'p_page': page,
          'p_limit': limit,
          'p_seed': seed,
          'p_lat': lat,
          'p_lng': lng,
          'p_interests': interests == null || interests.isEmpty ? null : interests,
          'p_flash': flashOnly,
        },
        Campaign.fromJson,
      );

  Future<CampaignDetail> campaign(String id) async {
    final m = asMap(await _api.rpc('get_campaign', {'p_id': id, 'p_client': _clientId}));
    return (campaign: Campaign.fromJson(m['campaign']), shop: PublicShop.fromJson(m['shop']));
  }

  Future<List<PublicShop>> shops({String? district, String? category, String? q, String? seed, double? lat, double? lng, bool nearest = false}) async {
    final page = await _api.page(
      'list_shops',
      {
        'p_district': _keys(district),
        'p_category': _keys(category),
        'p_q': (q ?? '').isEmpty ? null : q,
        'p_page': 1,
        'p_limit': 50,
        'p_seed': seed,
        'p_lat': lat,
        'p_lng': lng,
        'p_sort': nearest ? 'nearest' : 'smart',
      },
      PublicShop.fromJson,
    );
    return page.items;
  }

  /// İşletme profili + aktif kampanyaları tek istekte
  Future<ShopProfile> shop(String idOrSlug) async {
    final m = asMap(await _api.rpc('get_shop', {'p_id_or_slug': idOrSlug, 'p_client': _clientId}));
    return (shop: PublicShop.fromJson(m['shop']), campaigns: asList(m['campaigns']).map(Campaign.fromJson).toList());
  }
}

final publicRepositoryProvider = Provider<PublicRepository>(
  (ref) => PublicRepository(ref.watch(apiProvider), ref.watch(installIdProvider)),
);

// ---------------------------------------------------------------------------
// Filtre (ilçe + kategori + arama + sıralama), ilçe/kategori cihazda hatırlanır
// ---------------------------------------------------------------------------

enum CampaignSort {
  smart('smart', 'Senin için', 'Adil sıra: az gösterilen esnaf öne çıkar'),
  nearest('nearest', 'En yakın', 'Konumuna en yakın esnaf'),
  newest('newest', 'En yeni', 'Son eklenen kampanyalar'),
  endingSoon('ending_soon', 'Yakında bitecek', 'Süresi dolmak üzere olanlar'),
  discount('discount', 'En yüksek indirim', 'İndirim oranına göre');

  const CampaignSort(this.apiValue, this.label, this.hint);

  final String apiValue;
  final String label;
  final String hint;
}

const _keep = Object();

class CampaignFilter {
  const CampaignFilter({this.district, this.category, this.q = '', this.sort = CampaignSort.smart});

  final String? district;
  final String? category;
  final String q;
  final CampaignSort sort;

  bool get hasFilters => district != null || category != null || q.isNotEmpty;

  CampaignFilter copyWith({Object? district = _keep, Object? category = _keep, String? q, CampaignSort? sort}) {
    return CampaignFilter(
      district: identical(district, _keep) ? this.district : district as String?,
      category: identical(category, _keep) ? this.category : category as String?,
      q: q ?? this.q,
      sort: sort ?? this.sort,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CampaignFilter && other.district == district && other.category == category && other.q == q && other.sort == sort;

  @override
  int get hashCode => Object.hash(district, category, q, sort);
}

class CampaignFilterController extends Notifier<CampaignFilter> {
  @override
  CampaignFilter build() {
    final prefs = ref.watch(sharedPrefsProvider);
    return CampaignFilter(district: prefs.getString(PrefKeys.district), category: prefs.getString(PrefKeys.category));
  }

  void setDistrict(String? key) {
    _save(PrefKeys.district, key);
    state = state.copyWith(district: key);
  }

  void setCategory(String? key) {
    _save(PrefKeys.category, key);
    state = state.copyWith(category: key);
  }

  void setQuery(String q) {
    if (q.trim() != state.q) state = state.copyWith(q: q.trim());
  }

  void setSort(CampaignSort sort) => state = state.copyWith(sort: sort);

  void clear() {
    _save(PrefKeys.district, null);
    _save(PrefKeys.category, null);
    state = CampaignFilter(sort: state.sort == CampaignSort.nearest ? CampaignSort.nearest : CampaignSort.smart);
  }

  void _save(String key, String? value) {
    final prefs = ref.read(sharedPrefsProvider);
    value == null ? prefs.remove(key) : prefs.setString(key, value);
  }
}

final campaignFilterProvider = NotifierProvider<CampaignFilterController, CampaignFilter>(CampaignFilterController.new);

// ---------------------------------------------------------------------------
// Kart / liste görünümü tercihi
// ---------------------------------------------------------------------------

enum FeedViewMode { card, list }

class FeedViewModeController extends Notifier<FeedViewMode> {
  @override
  FeedViewMode build() {
    final saved = ref.watch(sharedPrefsProvider).getString(PrefKeys.viewMode);
    return saved == 'list' ? FeedViewMode.list : FeedViewMode.card;
  }

  void toggle() {
    state = state == FeedViewMode.card ? FeedViewMode.list : FeedViewMode.card;
    ref.read(sharedPrefsProvider).setString(PrefKeys.viewMode, state.name);
  }
}

final feedViewModeProvider = NotifierProvider<FeedViewModeController, FeedViewMode>(FeedViewModeController.new);

// ---------------------------------------------------------------------------
// Sonsuz kaydırmalı kampanya akışı
// ---------------------------------------------------------------------------

class FeedState {
  const FeedState({
    this.items = const [],
    this.page = 0,
    this.hasMore = false,
    this.isLoading = false,
    this.isLoadingMore = false,
    this.loadMoreFailed = false,
    this.error,
  });

  final List<Campaign> items;
  final int page;
  final bool hasMore;
  final bool isLoading;
  final bool isLoadingMore;

  /// Sonraki sayfa yüklenemedi: kaydırma her olayda tekrar istek atmasın, kullanıcı "Tekrar dene"ye bassın
  final bool loadMoreFailed;
  final String? error;

  bool get canLoadMore => !isLoading && !isLoadingMore && hasMore && !loadMoreFailed;

  FeedState copyWith({List<Campaign>? items, int? page, bool? hasMore, bool? isLoadingMore, bool? loadMoreFailed}) => FeedState(
        items: items ?? this.items,
        page: page ?? this.page,
        hasMore: hasMore ?? this.hasMore,
        isLoadingMore: isLoadingMore ?? this.isLoadingMore,
        loadMoreFailed: loadMoreFailed ?? this.loadMoreFailed,
      );
}

class CampaignFeedController extends Notifier<FeedState> {
  int _requestId = 0;

  PublicRepository get _repo => ref.read(publicRepositoryProvider);

  @override
  FeedState build() {
    final filter = ref.watch(campaignFilterProvider);
    // Oturum değişince (uzun aradan sonra) adil sıra yenilenir
    ref.watch(sessionSeedProvider);
    // Konum yalnızca ~1 km değişince akışı etkiler; ilk izin kontrolü bitmeden istek atılmaz (çift istek yok)
    final locReady = ref.watch(userLocationProvider.select((l) => l.ready));
    ref.watch(userLocationProvider.select((l) => l.coarseKey));
    if (!locReady) return const FeedState(isLoading: true);
    Future.microtask(() => _loadFirst(filter));
    return const FeedState(isLoading: true);
  }

  Future<Paginated<Campaign>> _fetch(CampaignFilter filter, int page) {
    final loc = ref.read(userLocationProvider);
    return _repo.campaigns(
      filter,
      page: page,
      seed: ref.read(sessionSeedProvider),
      lat: loc.inRegion ? loc.lat : null,
      lng: loc.inRegion ? loc.lng : null,
      interests: ref.read(categoryInterestsProvider).top(),
    );
  }

  Future<void> _loadFirst(CampaignFilter filter) async {
    final id = ++_requestId;
    try {
      final page = await _fetch(filter, 1);
      if (!ref.mounted || id != _requestId) return;
      state = FeedState(items: page.items, page: 1, hasMore: page.hasMore);
    } catch (e) {
      if (!ref.mounted || id != _requestId) return;
      state = FeedState(error: ApiException.from(e).message);
    }
  }

  Future<void> refresh() => _loadFirst(ref.read(campaignFilterProvider));

  Future<void> loadMore() async {
    if (!state.canLoadMore) return;
    final id = _requestId;
    state = state.copyWith(isLoadingMore: true);
    try {
      final next = await _fetch(ref.read(campaignFilterProvider), state.page + 1);
      if (!ref.mounted || id != _requestId) return;
      // Sayfalar arasında yeni kampanya eklenirse aynı kayıt iki kez gelmesin
      final seen = {for (final c in state.items) c.id};
      final fresh = next.items.where((c) => !seen.contains(c.id));
      state = state.copyWith(items: [...state.items, ...fresh], page: state.page + 1, hasMore: next.hasMore, isLoadingMore: false);
    } catch (_) {
      if (!ref.mounted || id != _requestId) return;
      state = state.copyWith(isLoadingMore: false, loadMoreFailed: true);
    }
  }

  /// "Tekrar dene": hata bayrağını kaldırıp sonraki sayfayı yeniden ister
  Future<void> retryLoadMore() {
    if (state.loadMoreFailed) state = state.copyWith(loadMoreFailed: false);
    return loadMore();
  }
}

final campaignFeedProvider = NotifierProvider<CampaignFeedController, FeedState>(CampaignFeedController.new);

// ---------------------------------------------------------------------------
// Detay ve esnaf sayfaları
// ---------------------------------------------------------------------------

final campaignDetailProvider = FutureProvider.autoDispose.family<CampaignDetail, String>(
  (ref, id) => ref.watch(publicRepositoryProvider).campaign(id),
);

final shopProfileProvider = FutureProvider.autoDispose.family<ShopProfile, String>(
  (ref, idOrSlug) => ref.watch(publicRepositoryProvider).shop(idOrSlug),
);

/// [loc]: "En yakın" sıralamasında ~1 km hassasiyetli konum anahtarı (konum değişince liste yenilenir)
typedef ShopListQuery = ({String? district, String? category, String q, bool nearest, String? loc});

final shopListProvider = FutureProvider.autoDispose.family<List<PublicShop>, ShopListQuery>((ref, query) {
  final loc = ref.read(userLocationProvider);
  return ref.watch(publicRepositoryProvider).shops(
        district: query.district,
        category: query.category,
        q: query.q,
        seed: ref.watch(sessionSeedProvider),
        lat: loc.inRegion ? loc.lat : null,
        lng: loc.inRegion ? loc.lng : null,
        nearest: query.nearest,
      );
});

/// Ana sayfadaki "Anlık fırsatlar" şeridi: seçili ilçedeki saatlik / stoklu fırsatlar (bitişe göre)
final flashDealsProvider = FutureProvider.autoDispose<List<Campaign>>((ref) async {
  final district = ref.watch(campaignFilterProvider.select((f) => f.district));
  final link = ref.keepAlive();
  final timer = Timer(const Duration(minutes: 1), link.close);
  ref.onDispose(timer.cancel);
  final page = await ref.watch(publicRepositoryProvider).campaigns(
        CampaignFilter(district: district, sort: CampaignSort.endingSoon),
        limit: 12,
        flashOnly: true,
      );
  return page.items;
});

/// Ana sayfadaki "Son fırsatlar" şeridi: aynı ilçe/kategoride bitmek üzere olan kampanyalar
final endingSoonProvider = FutureProvider.autoDispose<List<Campaign>>((ref) async {
  // Yalnızca ilçe/kategori değişince yeniden çekilir (arama/sıralama değişimi etkilemez)
  final (district, category) = ref.watch(campaignFilterProvider.select((f) => (f.district, f.category)));
  // Arama yapılırken şerit gizlenir; arama temizlenince tekrar çekilmesin diye kısa süre önbellekte kalır
  final link = ref.keepAlive();
  final timer = Timer(const Duration(minutes: 2), link.close);
  ref.onDispose(timer.cancel);
  final page = await ref.watch(publicRepositoryProvider).campaigns(
        CampaignFilter(district: district, category: category, sort: CampaignSort.endingSoon),
        limit: 8,
      );
  // Sadece 3 gün içinde bitenler şeritte gösterilir (anlık fırsatların kendi şeridi var)
  final limit = DateTime.now().add(const Duration(days: 3));
  return page.items.where((c) => c.endsAt.isBefore(limit) && !c.isFlash).toList();
});

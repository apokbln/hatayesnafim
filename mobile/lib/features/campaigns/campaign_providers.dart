import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import '../../core/storage/prefs.dart';

// ---------------------------------------------------------------------------
// Repository (müşteri tarafı, herkese açık uç noktalar)
// ---------------------------------------------------------------------------

typedef CampaignDetail = ({Campaign campaign, PublicShop shop});
typedef ShopProfile = ({PublicShop shop, List<Campaign> campaigns});

class PublicRepository {
  PublicRepository(this._api);

  final Api _api;

  Future<Paginated<Campaign>> campaigns(CampaignFilter f, {int page = 1, int limit = 20}) async {
    final r = await _api.get('/campaigns', query: {
      'district': f.district,
      'category': f.category,
      'q': f.q,
      'sort': f.sort.apiValue,
      'page': page,
      'limit': limit,
    });
    return Paginated.fromJson(r.data, r.meta, Campaign.fromJson);
  }

  Future<CampaignDetail> campaign(String id) async {
    final m = asMap((await _api.get('/campaigns/$id')).data);
    return (campaign: Campaign.fromJson(m['campaign']), shop: PublicShop.fromJson(m['shop']));
  }

  Future<List<PublicShop>> shops({String? district, String? category, String? q}) async {
    final r = await _api.get('/shops', query: {'district': district, 'category': category, 'q': q, 'limit': 50});
    return (r.data as List? ?? []).map(PublicShop.fromJson).toList();
  }

  Future<ShopProfile> shop(String idOrSlug) async {
    final (s, c) = await (_api.get('/shops/$idOrSlug'), _api.get('/shops/$idOrSlug/campaigns')).wait;
    return (shop: PublicShop.fromJson(s.data), campaigns: (c.data as List? ?? []).map(Campaign.fromJson).toList());
  }
}

final publicRepositoryProvider = Provider<PublicRepository>((ref) => PublicRepository(ref.watch(apiProvider)));

// ---------------------------------------------------------------------------
// Filtre (ilçe + kategori + arama + sıralama), ilçe/kategori cihazda hatırlanır
// ---------------------------------------------------------------------------

enum CampaignSort {
  newest('newest', 'En yeni'),
  endingSoon('ending_soon', 'Yakında bitecek'),
  discount('discount', 'En yüksek indirim');

  const CampaignSort(this.apiValue, this.label);

  final String apiValue;
  final String label;
}

const _keep = Object();

class CampaignFilter {
  const CampaignFilter({this.district, this.category, this.q = '', this.sort = CampaignSort.newest});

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
    state = const CampaignFilter();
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
    this.error,
  });

  final List<Campaign> items;
  final int page;
  final bool hasMore;
  final bool isLoading;
  final bool isLoadingMore;
  final String? error;

  FeedState copyWith({List<Campaign>? items, int? page, bool? hasMore, bool? isLoadingMore}) => FeedState(
        items: items ?? this.items,
        page: page ?? this.page,
        hasMore: hasMore ?? this.hasMore,
        isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      );
}

class CampaignFeedController extends Notifier<FeedState> {
  int _requestId = 0;

  PublicRepository get _repo => ref.read(publicRepositoryProvider);

  @override
  FeedState build() {
    final filter = ref.watch(campaignFilterProvider);
    Future.microtask(() => _loadFirst(filter));
    return const FeedState(isLoading: true);
  }

  Future<void> _loadFirst(CampaignFilter filter) async {
    final id = ++_requestId;
    try {
      final page = await _repo.campaigns(filter);
      if (!ref.mounted || id != _requestId) return;
      state = FeedState(items: page.items, page: 1, hasMore: page.hasMore);
    } catch (e) {
      if (!ref.mounted || id != _requestId) return;
      state = FeedState(error: ApiException.from(e).message);
    }
  }

  Future<void> refresh() => _loadFirst(ref.read(campaignFilterProvider));

  Future<void> loadMore() async {
    if (state.isLoading || state.isLoadingMore || !state.hasMore) return;
    final id = _requestId;
    state = state.copyWith(isLoadingMore: true);
    try {
      final next = await _repo.campaigns(ref.read(campaignFilterProvider), page: state.page + 1);
      if (!ref.mounted || id != _requestId) return;
      state = state.copyWith(items: [...state.items, ...next.items], page: state.page + 1, hasMore: next.hasMore, isLoadingMore: false);
    } catch (_) {
      if (!ref.mounted || id != _requestId) return;
      state = state.copyWith(isLoadingMore: false);
    }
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

typedef ShopListQuery = ({String? district, String? category, String q});

final shopListProvider = FutureProvider.autoDispose.family<List<PublicShop>, ShopListQuery>(
  (ref, query) => ref.watch(publicRepositoryProvider).shops(district: query.district, category: query.category, q: query.q),
);

/// Ana sayfadaki "Son fırsatlar" şeridi: aynı ilçe/kategoride bitmek üzere olan kampanyalar
final endingSoonProvider = FutureProvider.autoDispose<List<Campaign>>((ref) async {
  final f = ref.watch(campaignFilterProvider);
  final page = await ref.watch(publicRepositoryProvider).campaigns(
        CampaignFilter(district: f.district, category: f.category, sort: CampaignSort.endingSoon),
        limit: 8,
      );
  // Sadece 3 gün içinde bitenler şeritte gösterilir
  final limit = DateTime.now().add(const Duration(days: 3));
  return page.items.where((c) => c.endsAt.isBefore(limit)).toList();
});

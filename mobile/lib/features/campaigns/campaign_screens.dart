import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/app_theme.dart';
import '../../core/models/models.dart';
import '../../core/network/api_exception.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/image_viewer.dart';
import '../../core/navigation/navigation.dart';
import '../discovery/discovery_providers.dart';
import '../discovery/favorites_screens.dart';
import '../discovery/permissions.dart';
import '../engagement/engagement.dart';
import '../home/home_content.dart';
import '../auth/member_prompt.dart';
import '../meta/meta.dart';
import 'campaign_providers.dart';
import 'campaign_widgets.dart';

// ===========================================================================
// Ana sayfa: kampanya akışı
// ===========================================================================

class CampaignFeedScreen extends ConsumerStatefulWidget {
  const CampaignFeedScreen({super.key});

  @override
  ConsumerState<CampaignFeedScreen> createState() => _CampaignFeedScreenState();
}

class _CampaignFeedScreenState extends ConsumerState<CampaignFeedScreen> {
  final _scroll = ScrollController();
  late final TextEditingController _search;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _search = TextEditingController(text: ref.read(campaignFilterProvider).q);
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  // Sona yaklaşınca sonraki sayfa. Önce durum okunur: yükleniyorsa / hata varsa / bittiyse istek atılmaz.
  void _onScroll() {
    if (_scroll.position.extentAfter < 700 && ref.read(campaignFeedProvider).canLoadMore) {
      ref.read(campaignFeedProvider.notifier).loadMore();
    }
  }

  // Ekranın tamamı yeniden çizilmesin diye setState yok: temizle ikonu ValueListenableBuilder ile güncellenir
  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () => ref.read(campaignFilterProvider.notifier).setQuery(value));
  }

  void _clearSearch() {
    _search.clear();
    _onSearchChanged('');
  }

  void _clearFilters() {
    _debounce?.cancel();
    _search.clear();
    ref.read(campaignFilterProvider.notifier).clear();
  }

  Future<void> _refresh() async {
    ref.invalidate(endingSoonProvider);
    ref.invalidate(flashDealsProvider);
    ref.invalidate(homeContentProvider);
    unawaited(ref.read(metaProvider.notifier).load());
    await ref.read(campaignFeedProvider.notifier).refresh();
  }

  /// Bu build hiçbir provider'ı izlemez: her bölüm yalnızca kendi ihtiyacı olan durumu dinleyen
  /// küçük bir Consumer'dır. Böylece yazarken / sayfa yüklenirken sadece ilgili parça yeniden çizilir.
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _refresh,
          edgeOffset: 8,
          child: CustomScrollView(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              // ---- Üst alan: konum + başlık + arama ----
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 12, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [Expanded(child: DistrictSelectorButton()), _AlertsButton(), SizedBox(width: 4), BrandMark(size: 40)],
                      ),
                      const SizedBox(height: 18),
                      const _FeedTitle(),
                      const SizedBox(height: 4),
                      Text('Mahallendeki esnafın güncel indirimleri', style: TextStyle(color: AppColors.inkSoft)),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: DecoratedBox(
                              decoration: BoxDecoration(borderRadius: BorderRadius.circular(AppRadius.md), boxShadow: kSoftShadow),
                              child: TextField(
                                controller: _search,
                                onChanged: _onSearchChanged,
                                textInputAction: TextInputAction.search,
                                decoration: InputDecoration(
                                  hintText: 'Künefe, kıyma, mont ara...',
                                  prefixIcon: Icon(LucideIcons.search, color: AppColors.inkSoft),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(AppRadius.md),
                                    borderSide: BorderSide.none,
                                  ),
                                  suffixIcon: ValueListenableBuilder<TextEditingValue>(
                                    valueListenable: _search,
                                    builder:
                                        (_, v, _) =>
                                            v.text.isEmpty
                                                ? const SizedBox.shrink()
                                                : IconButton(icon: const Icon(LucideIcons.x), onPressed: _clearSearch),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const _MapShortcut(),
                        ],
                      ),
                      const SizedBox(height: 14),
                    ],
                  ),
                ),
              ),

              // ---- Kategoriler (kaydırırken üstte sabit) ----
              const SliverPersistentHeader(pinned: true, delegate: _CategoryHeader()),

              // ---- Duyurular + bannerlar (yönetim panelinden) ----
              const _HomeTop(),

              // ---- Anlık fırsatlar ----
              const _FlashDealsSliver(),

              // ---- Vitrin (öne çıkan / sponsorlu) ----
              const _Featured(),

              // ---- Son fırsatlar şeridi ----
              const _EndingSoonSliver(),

              // ---- Liste başlığı + sıralama ----
              const _FeedListHeader(),

              // ---- Akış ----
              _FeedSlivers(onRetry: _refresh, onClearFilters: _clearFilters),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryHeader extends SliverPersistentHeaderDelegate {
  const _CategoryHeader();

  static const _height = 58.0;

  @override
  double get minExtent => _height;
  @override
  double get maxExtent => _height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    return ColoredBox(color: AppColors.cream, child: const Padding(padding: EdgeInsets.only(top: 4, bottom: 12), child: CategoryChipBar()));
  }

  @override
  bool shouldRebuild(covariant _CategoryHeader oldDelegate) => false;
}

/// Fırsat alarmları kısayolu (zil)
class _AlertsButton extends ConsumerWidget {
  const _AlertsButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(metaProvider.select((m) => m.flag(Flags.dealAlerts)))) return const SizedBox.shrink();
    return IconButton(tooltip: 'Fırsat alarmlarım', onPressed: () => context.push('/alerts'), icon: const Icon(LucideIcons.bell));
  }
}

/// Arama kutusunun yanında harita kısayolu
class _MapShortcut extends ConsumerWidget {
  const _MapShortcut();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(metaProvider.select((m) => m.flag(Flags.mapDiscovery)))) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(left: 10, right: 4),
      child: Material(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: () => context.go('/map'),
          child: SizedBox(width: 52, height: 52, child: Icon(LucideIcons.map, color: AppColors.surface)),
        ),
      ),
    );
  }
}

/// "Antakya'nın fırsatları" — yalnızca ilçe veya etiket değişince yeniden çizilir
class _FeedTitle extends ConsumerWidget {
  const _FeedTitle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final district = ref.watch(campaignFilterProvider.select((f) => f.district));
    final label = district == null ? 'Hatay' : ref.watch(metaProvider.select((m) => m.districtLabel(district)));
    return Text.rich(
      TextSpan(
        style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, height: 1.2),
        children: [TextSpan(text: '${withGenitive(label)} '), TextSpan(text: 'fırsatları', style: TextStyle(color: AppColors.brand))],
      ),
    );
  }
}

/// İlçe değişince ana sayfa içerikleri o ilçeye göre yenilenir
class _HomeTop extends ConsumerWidget {
  const _HomeTop();

  @override
  Widget build(BuildContext context, WidgetRef ref) => HomeTopSliver(district: ref.watch(campaignFilterProvider.select((f) => f.district)));
}

class _Featured extends ConsumerWidget {
  const _Featured();

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      FeaturedSliver(district: ref.watch(campaignFilterProvider.select((f) => f.district)));
}

class _FlashDealsSliver extends ConsumerWidget {
  const _FlashDealsSliver();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final show =
        ref.watch(campaignFilterProvider.select((f) => f.q.isEmpty)) && ref.watch(metaProvider.select((m) => m.flag(Flags.flashDeals)));
    if (!show) return const SliverToBoxAdapter(child: SizedBox.shrink());
    final items = ref.watch(flashDealsProvider).value ?? const [];
    if (items.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
    final scope = ref.watch(campaignFilterProvider.select((f) => f.district));
    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: 'Anlık fırsatlar',
            subtitle: 'Saatle sınırlı · stoklar gerçek',
            icon: LucideIcons.zap,
            gradient: AppColors.flashGradient,
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
          ),
          SizedBox(
            height: 232,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder:
                  (_, i) => ImpressionMarker(
                    shopId: items[i].shop.id,
                    scope: scope,
                    child: FlashDealCard(key: ValueKey(items[i].id), campaign: items[i]),
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EndingSoonSliver extends ConsumerWidget {
  const _EndingSoonSliver();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final show =
        ref.watch(campaignFilterProvider.select((f) => f.q.isEmpty && f.sort != CampaignSort.endingSoon)) &&
        ref.watch(metaProvider.select((m) => m.flag(Flags.endingSoonStrip)));
    return SliverToBoxAdapter(child: show ? const _EndingSoonStrip() : const SizedBox.shrink());
  }
}

class _FeedListHeader extends ConsumerWidget {
  const _FeedListHeader();

  Future<void> _selectSort(BuildContext context, WidgetRef ref, CampaignSort s) async {
    Haptics.selection();
    if (s == CampaignSort.nearest && !await requestLocation(context, ref)) return;
    ref.read(campaignFilterProvider.notifier).setSort(s);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (q, sort) = ref.watch(campaignFilterProvider.select((f) => (f.q, f.sort)));
    final mode = ref.watch(feedViewModeProvider);
    final locLoading = ref.watch(userLocationProvider.select((l) => l.loading));
    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 22, 4, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    q.isNotEmpty ? '"$q" için sonuçlar' : 'Tüm kampanyalar',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  tooltip: 'Sıralama nasıl çalışır?',
                  icon: Icon(LucideIcons.info, color: AppColors.inkSoft, size: 21),
                  onPressed: () => showFairRankingInfo(context),
                ),
                IconButton(
                  tooltip: mode == FeedViewMode.card ? 'Liste görünümü' : 'Kart görünümü',
                  icon: Icon(mode == FeedViewMode.card ? LucideIcons.list : LucideIcons.galleryVerticalEnd, color: AppColors.inkSoft),
                  onPressed: () {
                    Haptics.selection();
                    ref.read(feedViewModeProvider.notifier).toggle();
                  },
                ),
              ],
            ),
          ),
          SizedBox(
            height: 38,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                for (final s in CampaignSort.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      selected: s == sort,
                      showCheckmark: false,
                      avatar:
                          s == CampaignSort.nearest && locLoading
                              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                              : Icon(
                                switch (s) {
                                  CampaignSort.smart => LucideIcons.sparkles,
                                  CampaignSort.nearest => LucideIcons.navigation,
                                  CampaignSort.newest => LucideIcons.sparkles,
                                  CampaignSort.endingSoon => LucideIcons.hourglass,
                                  CampaignSort.discount => LucideIcons.percent,
                                },
                                size: 16,
                                color: s == sort ? AppColors.surface : AppColors.inkSoft,
                              ),
                      label: Text(s.label),
                      labelStyle: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        color: s == sort ? AppColors.surface : AppColors.ink,
                      ),
                      onSelected: (_) => _selectSort(context, ref, s),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

/// Şeffaflık: müşteri ve esnafa sıralamanın nasıl yapıldığını anlatır
Future<void> showFairRankingInfo(BuildContext context) {
  Widget row(IconData icon, String title, String body) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: AppColors.brandSoft, borderRadius: BorderRadius.circular(AppRadius.sm)),
          child: Icon(icon, size: 20, color: AppColors.brand),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(body, style: TextStyle(color: AppColors.inkSoft, fontSize: 13.5, height: 1.4)),
            ],
          ),
        ),
      ],
    ),
  );
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder:
        (ctx) => SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.paddingOf(ctx).bottom),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Sıralama nasıl çalışır?', style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 6),
              Text('Kimseye torpil yok: sıra kurallı ve otomatik.', style: TextStyle(color: AppColors.inkSoft)),
              const SizedBox(height: 20),
              row(
                LucideIcons.scale,
                'Adil gösterim',
                'Son 7 günde az gösterilen işletmeler öne alınır. Her müşteri dükkanları farklı sırayla görür.',
              ),
              row(LucideIcons.navigation, 'Yakınlık ve ilçe', 'Seçtiğin ilçe ve (izin verdiysen) konumuna yakın esnaf daha üstte çıkar.'),
              row(LucideIcons.sparkles, 'Güncellik', 'Yeni eklenen kampanyalar ve yeni katılan işletmeler kısa süre destek alır.'),
              row(
                LucideIcons.galleryHorizontal,
                'Herkese yer var',
                'Önce her işletmenin en iyi kampanyası gösterilir; tek bir işletme listeyi kaplayamaz.',
              ),
              row(
                LucideIcons.megaphone,
                'Sponsorlu alan ayrı',
                '"Sponsorlu" etiketli kampanyalar ücretli vitrin alanındadır ve her zaman etiketlenir.',
              ),
            ],
          ),
        ),
  );
}

/// Akış listesi + alt bilgi. Sayfa yüklenirken yalnızca bu grup yeniden çizilir.
class _FeedSlivers extends ConsumerWidget {
  const _FeedSlivers({required this.onRetry, required this.onClearFilters});

  final Future<void> Function() onRetry;
  final VoidCallback onClearFilters;

  static const _pad = EdgeInsets.symmetric(horizontal: 16);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feed = ref.watch(campaignFeedProvider);
    final mode = ref.watch(feedViewModeProvider);
    final isCard = mode == FeedViewMode.card;

    if (feed.isLoading && feed.items.isEmpty) {
      return SliverPadding(
        padding: _pad,
        sliver: SliverToBoxAdapter(
          child: Shimmer(
            child: Column(
              children: [
                for (var i = 0; i < 3; i++) ...[
                  if (i > 0) SizedBox(height: isCard ? 16 : 10),
                  isCard ? const CampaignCardSkeleton() : const CampaignListTileSkeleton(),
                ],
              ],
            ),
          ),
        ),
      );
    }
    if (feed.error != null && feed.items.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(padding: const EdgeInsets.only(top: 40), child: ErrorView(message: feed.error!, onRetry: onRetry)),
      );
    }
    if (feed.items.isEmpty) {
      final (hasFilters, district, q) = ref.watch(campaignFilterProvider.select((f) => (f.hasFilters, f.district, f.q)));
      final alerts = ref.watch(metaProvider.select((m) => m.flag(Flags.dealAlerts)));
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: EmptyView(
            icon: q.isNotEmpty ? LucideIcons.searchX : LucideIcons.tag,
            title: q.isNotEmpty ? '"$q" için sonuç yok' : 'Burada şimdilik kampanya yok',
            subtitle:
                q.isNotEmpty
                    ? 'Daha kısa bir kelime dene ya da tüm Hatay\'da ara.'
                    : 'Yeni bir fırsat çıktığında haber vermemizi ister misin?',
            action: Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                if (district != null)
                  FilledButton.tonal(
                    onPressed: () => ref.read(campaignFilterProvider.notifier).setDistrict(null),
                    child: const Text('Tüm Hatay\'a bak'),
                  ),
                if (hasFilters) OutlinedButton(onPressed: onClearFilters, child: const Text('Filtreleri temizle')),
                if (alerts && q.isEmpty)
                  FilledButton.icon(
                    onPressed: () => showAlertEditor(context),
                    icon: const Icon(LucideIcons.bellRing, size: 18),
                    label: const Text('Haber ver'),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    // Gösterim ilçe bazında sayılır (adil sıralama ilçe bazında hesaplanır)
    final scope = ref.watch(campaignFilterProvider.select((f) => f.district));
    return SliverMainAxisGroup(
      slivers: [
        SliverPadding(
          padding: _pad,
          sliver: SliverList.separated(
            itemCount: feed.items.length,
            separatorBuilder: (_, _) => SizedBox(height: isCard ? 16 : 10),
            itemBuilder: (_, i) {
              final c = feed.items[i];
              return ImpressionMarker(
                key: ValueKey(c.id),
                shopId: c.shop.id,
                scope: scope,
                child: isCard ? CampaignCard(campaign: c) : CampaignListTile(campaign: c),
              );
            },
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Center(
              child:
                  feed.isLoadingMore
                      ? const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.6))
                      : feed.loadMoreFailed
                      ? TextButton.icon(
                        onPressed: () => ref.read(campaignFeedProvider.notifier).retryLoadMore(),
                        icon: const Icon(LucideIcons.refreshCw),
                        label: const Text('Daha fazla yüklenemedi · Tekrar dene'),
                      )
                      : !feed.hasMore
                      ? Text('Hepsi bu kadar 🎉', style: TextStyle(color: AppColors.inkSoft, fontWeight: FontWeight.w700))
                      : const SizedBox(height: 24),
            ),
          ),
        ),
      ],
    );
  }
}

class _EndingSoonStrip extends ConsumerWidget {
  const _EndingSoonStrip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(endingSoonProvider).value;
    if (items == null || items.isEmpty) return const SizedBox.shrink();
    final scope = ref.watch(campaignFilterProvider.select((f) => f.district));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: 'Kaçırma, bitmek üzere',
          subtitle: '3 gün içinde sona erecek kampanyalar',
          icon: LucideIcons.flame,
          iconColor: AppColors.urgent,
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 12),
        ),
        SizedBox(
          height: 214,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder:
                (_, i) => ImpressionMarker(
                  shopId: items[i].shop.id,
                  scope: scope,
                  child: EndingSoonCard(key: ValueKey(items[i].id), campaign: items[i]),
                ),
          ),
        ),
      ],
    );
  }
}

// ===========================================================================
// Kampanya detayı
// ===========================================================================

class CampaignDetailScreen extends ConsumerWidget {
  const CampaignDetailScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(campaignDetailProvider(id));

    return async.when(
      loading:
          () => Scaffold(
            body: Shimmer(
              child: ListView(
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.zero,
                children: [
                  Hero(tag: campaignHeroTag(id), child: const SizedBox(height: 340, width: double.infinity, child: Skeleton(radius: 0))),
                  const Padding(
                    padding: EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Skeleton(width: 90, height: 26, radius: 13),
                            SizedBox(width: 8),
                            Skeleton(width: 80, height: 26, radius: 13),
                          ],
                        ),
                        SizedBox(height: 16),
                        Skeleton(height: 24),
                        SizedBox(height: 8),
                        Skeleton(width: 200, height: 24),
                        SizedBox(height: 20),
                        Skeleton(height: 84, radius: AppRadius.lg),
                        SizedBox(height: 12),
                        Skeleton(height: 60, radius: AppRadius.md),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      error:
          (e, _) => Scaffold(
            appBar: AppBar(leading: const AppBackButton()),
            body: ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(campaignDetailProvider(id))),
          ),
      data: (d) => GuestViewCounter(campaignId: id, child: _CampaignDetailBody(detail: d)),
    );
  }
}

class _CampaignDetailBody extends ConsumerWidget {
  const _CampaignDetailBody({required this.detail});

  final CampaignDetail detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = detail.campaign;
    final theme = Theme.of(context);
    final saving = c.hasPrice ? c.oldPrice! - c.newPrice! : null;
    final urgent = isEndingSoon(c.endsAt);
    final showReports = ref.watch(metaProvider.select((m) => m.flag(Flags.contentReports)));
    final categoryLabel = ref.watch(metaProvider.select((m) => m.categoryLabel(c.shop.category)));
    final districtLabel = ref.watch(metaProvider.select((m) => m.districtLabel(c.shop.district)));

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: 340,
            automaticallyImplyLeading: false,
            backgroundColor: AppColors.cream,
            leadingWidth: 64,
            leading: Padding(
              padding: const EdgeInsets.only(left: 12, top: 4, bottom: 4),
              child: CircleIconButton(icon: LucideIcons.arrowLeft, tooltip: 'Geri', onPressed: () => goBack(context, ref)),
            ),
            actions: [
              Padding(padding: const EdgeInsets.only(top: 4, bottom: 4), child: SaveButton(campaignId: c.id, size: 22)),
              if (showReports)
                Padding(
                  padding: const EdgeInsets.only(left: 8, right: 12, top: 4, bottom: 4),
                  child: CircleIconButton(
                    icon: LucideIcons.flag,
                    tooltip: 'Şikayet et',
                    onPressed: () => showReportSheet(context, campaignId: c.id, subject: '"${c.title}" · ${c.shop.name}'),
                  ),
                )
              else
                const SizedBox(width: 12),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  FullImageOnTap(
                    url: c.image?.url,
                    label: c.title,
                    child: Hero(
                      tag: campaignHeroTag(c.id),
                      child: AppNetworkImage(url: c.image?.url, placeholderIcon: categoryIcon(c.shop.category)),
                    ),
                  ),
                  if (c.image?.url != null)
                    const Positioned(
                      right: 16,
                      bottom: 38,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(color: Colors.black45, shape: BoxShape.circle),
                          child: Padding(padding: EdgeInsets.all(8), child: Icon(Icons.fullscreen_rounded, size: 22, color: Colors.white)),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 16,
                    bottom: 38,
                    child: Row(
                      children: [
                        if (c.isFlash) ...[const FlashBadge(), const SizedBox(width: 6)],
                        if (c.discountPercent != null) DiscountBadge(percent: c.discountPercent!, large: true),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // Fotoğrafın altına oturan yuvarlak köşeli içerik başlangıcı
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(24),
              child: Container(
                height: 24,
                decoration: BoxDecoration(
                  color: AppColors.cream,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      AppPill(icon: categoryIcon(c.shop.category), label: categoryLabel),
                      AppPill(icon: LucideIcons.mapPin, label: districtLabel),
                      if (c.featured != null) FeaturedPill(label: c.featured!.label, sponsored: c.featured!.isSponsored),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(c.title, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, height: 1.2)),
                  const SizedBox(height: 16),

                  if (c.isFlash) ...[_FlashPanel(campaign: c), const SizedBox(height: 12)],

                  // Fiyat kutusu
                  if (c.hasPrice) ...[
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                        border: Border.all(color: AppColors.line),
                      ),
                      child: Row(
                        children: [
                          Expanded(child: PriceRow(campaign: c, large: true)),
                          if (saving != null && saving > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(color: AppColors.pistachioSoft, borderRadius: BorderRadius.circular(AppRadius.md)),
                              child: Column(
                                children: [
                                  Text('Kazancın', style: TextStyle(fontSize: 11, color: AppColors.pistachio, fontWeight: FontWeight.w700)),
                                  Text(
                                    formatPrice(saving),
                                    style: TextStyle(fontSize: 17, color: AppColors.pistachio, fontWeight: FontWeight.w900),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  // Süre kutusu (anlık fırsatta panelde gösterildi)
                  if (!c.isFlash)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: urgent ? AppColors.urgent.withValues(alpha: 0.12) : AppColors.surface,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        border: urgent ? null : Border.all(color: AppColors.line),
                      ),
                      child: Row(
                        children: [
                          Icon(urgent ? LucideIcons.flame : LucideIcons.calendarCheck, color: urgent ? AppColors.urgent : AppColors.ink),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(endsInLabel(c.endsAt), style: const TextStyle(fontWeight: FontWeight.w900)),
                                Text(
                                  '${formatDate(c.endsAt)} tarihine kadar geçerli',
                                  style: TextStyle(fontSize: 12.5, color: AppColors.inkSoft),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                  if (c.description != null && c.description!.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    Text('Kampanya detayı', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 8),
                    Text(c.description!, style: theme.textTheme.bodyLarge?.copyWith(height: 1.55)),
                  ],
                  const SizedBox(height: 26),
                  Text('İşletme', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 10),
                  ShopContactCard(shop: detail.shop, showActions: false),
                ],
              ),
            ),
          ),
        ],
      ),
      // Sabit alt bar: Ara / WhatsApp
      bottomNavigationBar: Container(
        decoration: BoxDecoration(color: AppColors.surface, border: Border(top: BorderSide(color: AppColors.line))),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child:
                c.isSoldOut
                    ? Container(
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: AppColors.surfaceAlt, borderRadius: BorderRadius.circular(AppRadius.md)),
                      child: Text('Bu fırsat tükendi', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.inkSoft)),
                    )
                    : ContactButtons(
                      shopId: detail.shop.id,
                      campaignId: c.id,
                      phone: detail.shop.phone,
                      whatsapp: detail.shop.whatsapp,
                      whatsappText: 'Merhaba, Hatay Esnafım uygulamasında "${c.title}" kampanyanızı gördüm.',
                    ),
          ),
        ),
      ),
    );
  }
}

/// Anlık fırsat paneli: canlı geri sayım + gerçek stok
class _FlashPanel extends StatelessWidget {
  const _FlashPanel({required this.campaign});

  final Campaign campaign;

  @override
  Widget build(BuildContext context) {
    final c = campaign;
    return Container(
      padding: const EdgeInsets.all(1.6),
      decoration: BoxDecoration(gradient: AppColors.flashGradient, borderRadius: BorderRadius.circular(AppRadius.lg + 2)),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(AppRadius.lg)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(gradient: AppColors.flashGradient, borderRadius: BorderRadius.circular(AppRadius.sm)),
                  child: const Icon(LucideIcons.zap, color: Colors.white, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Anlık fırsat bitimine',
                        style: TextStyle(color: AppColors.inkSoft, fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                      LiveCountdown(
                        endsAt: c.endsAt,
                        style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: AppColors.flash, letterSpacing: -0.5),
                      ),
                    ],
                  ),
                ),
                Text(formatTime(c.endsAt), style: TextStyle(color: AppColors.inkSoft, fontWeight: FontWeight.w700)),
              ],
            ),
            if (c.hasStock) ...[const SizedBox(height: 14), StockBar(campaign: c)],
          ],
        ),
      ),
    );
  }
}

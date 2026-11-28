import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/app_theme.dart';
import '../../core/network/api_exception.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../engagement/engagement.dart';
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
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 600) {
        ref.read(campaignFeedProvider.notifier).loadMore();
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    setState(() {}); // temizle ikonunu güncelle
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () => ref.read(campaignFilterProvider.notifier).setQuery(value));
  }

  Future<void> _refresh() async {
    ref.invalidate(endingSoonProvider);
    await ref.read(campaignFeedProvider.notifier).refresh();
  }

  @override
  Widget build(BuildContext context) {
    final feed = ref.watch(campaignFeedProvider);
    final mode = ref.watch(feedViewModeProvider);
    final filter = ref.watch(campaignFilterProvider);
    final meta = ref.watch(metaProvider);
    final showEndingSoon = filter.q.isEmpty && filter.sort != CampaignSort.endingSoon;
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: CustomScrollView(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              // ---- Üst alan: konum + başlık + arama ----
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Expanded(child: DistrictSelectorButton()),
                          BrandMark(size: 40),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Text.rich(
                        TextSpan(
                          style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900, height: 1.2),
                          children: [
                            TextSpan(text: '${withGenitive(filter.district == null ? 'Hatay' : meta.districtLabel(filter.district))} '),
                            const TextSpan(text: 'fırsatları', style: TextStyle(color: AppColors.brand)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text('Mahallendeki esnafın bu haftaki indirimleri', style: TextStyle(color: AppColors.inkSoft)),
                      const SizedBox(height: 16),
                      Container(
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(AppRadius.md), boxShadow: kSoftShadow),
                        child: TextField(
                          controller: _search,
                          onChanged: _onSearchChanged,
                          textInputAction: TextInputAction.search,
                          decoration: InputDecoration(
                            hintText: 'Ne arıyorsun? (künefe, kıyma, mont...)',
                            prefixIcon: const Icon(Icons.search_rounded, color: AppColors.inkSoft),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(AppRadius.md),
                              borderSide: BorderSide.none,
                            ),
                            suffixIcon: _search.text.isEmpty
                                ? null
                                : IconButton(
                                    icon: const Icon(Icons.close_rounded),
                                    onPressed: () {
                                      _search.clear();
                                      _onSearchChanged('');
                                    },
                                  ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                    ],
                  ),
                ),
              ),

              // ---- Kategoriler ----
              const SliverToBoxAdapter(child: CategoryChipBar()),

              // ---- Son fırsatlar şeridi ----
              if (showEndingSoon) const SliverToBoxAdapter(child: _EndingSoonStrip()),

              // ---- Liste başlığı ----
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 18, 8, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          filter.q.isNotEmpty ? '"${filter.q}" için sonuçlar' : 'Tüm kampanyalar',
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
                        ),
                      ),
                      PopupMenuButton<CampaignSort>(
                        tooltip: 'Sırala',
                        initialValue: filter.sort,
                        onSelected: (s) => ref.read(campaignFilterProvider.notifier).setSort(s),
                        itemBuilder: (_) => [for (final s in CampaignSort.values) PopupMenuItem(value: s, child: Text(s.label))],
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          child: Row(
                            children: [
                              const Icon(Icons.swap_vert_rounded, size: 18, color: AppColors.inkSoft),
                              const SizedBox(width: 4),
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 130),
                                child: Text(filter.sort.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.inkSoft)),
                              ),
                            ],
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: mode == FeedViewMode.card ? 'Liste görünümü' : 'Kart görünümü',
                        icon: Icon(mode == FeedViewMode.card ? Icons.view_list_rounded : Icons.view_agenda_rounded, color: AppColors.inkSoft),
                        onPressed: () => ref.read(feedViewModeProvider.notifier).toggle(),
                      ),
                    ],
                  ),
                ),
              ),

              // ---- Akış ----
              ..._buildFeed(feed, mode, filter),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildFeed(FeedState feed, FeedViewMode mode, CampaignFilter filter) {
    const pad = EdgeInsets.symmetric(horizontal: 16);

    if (feed.isLoading && feed.items.isEmpty) {
      return [
        SliverPadding(
          padding: pad,
          sliver: SliverList.separated(
            itemCount: 3,
            separatorBuilder: (_, __) => const SizedBox(height: 16),
            itemBuilder: (_, __) => const CampaignCardSkeleton(),
          ),
        ),
      ];
    }
    if (feed.error != null && feed.items.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 40),
            child: ErrorView(message: feed.error!, onRetry: _refresh),
          ),
        ),
      ];
    }
    if (feed.items.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 24),
            child: EmptyView(
              icon: Icons.local_offer_rounded,
              title: 'Şu an aktif kampanya yok',
              subtitle: filter.hasFilters ? 'Farklı bir ilçe veya kategori dene.' : 'Yeni kampanyalar eklendikçe burada görünecek.',
              action: filter.hasFilters
                  ? OutlinedButton(
                      onPressed: () {
                        _search.clear();
                        ref.read(campaignFilterProvider.notifier).clear();
                      },
                      child: const Text('Filtreleri temizle'),
                    )
                  : null,
            ),
          ),
        ),
      ];
    }

    return [
      SliverPadding(
        padding: pad,
        sliver: SliverList.separated(
          itemCount: feed.items.length,
          separatorBuilder: (_, __) => SizedBox(height: mode == FeedViewMode.card ? 16 : 10),
          itemBuilder: (_, i) {
            final c = feed.items[i];
            return mode == FeedViewMode.card ? CampaignCard(campaign: c) : CampaignListTile(campaign: c);
          },
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: feed.isLoadingMore
                ? const CircularProgressIndicator()
                : !feed.hasMore
                    ? const Text('Hepsi bu kadar 🎉', style: TextStyle(color: AppColors.inkSoft, fontWeight: FontWeight.w700))
                    : const SizedBox(height: 24),
          ),
        ),
      ),
    ];
  }
}

class _EndingSoonStrip extends ConsumerWidget {
  const _EndingSoonStrip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(endingSoonProvider);
    return async.when(
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
      data: (items) {
        if (items.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(color: AppColors.urgent.withValues(alpha: 0.15), shape: BoxShape.circle),
                    child: const Icon(Icons.local_fire_department_rounded, size: 18, color: AppColors.urgent),
                  ),
                  const SizedBox(width: 8),
                  Text('Kaçırma, bitmek üzere', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900)),
                ],
              ),
            ),
            SizedBox(
              height: 204,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (_, i) => EndingSoonCard(campaign: items[i]),
              ),
            ),
          ],
        );
      },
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
    final meta = ref.watch(metaProvider);

    return async.when(
      loading: () => Scaffold(
        body: Stack(
          children: [
            Hero(tag: campaignHeroTag(id), child: const SizedBox(height: 340, width: double.infinity, child: Skeleton(radius: 0))),
            const SafeArea(child: Padding(padding: EdgeInsets.all(8), child: BackButton())),
          ],
        ),
      ),
      error: (e, _) => Scaffold(
        appBar: AppBar(),
        body: ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(campaignDetailProvider(id))),
      ),
      data: (d) {
        final c = d.campaign;
        final theme = Theme.of(context);
        final saving = c.hasPrice ? c.oldPrice! - c.newPrice! : null;
        final urgent = isEndingSoon(c.endsAt);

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
                  child: CircleIconButton(icon: Icons.arrow_back_rounded, tooltip: 'Geri', onPressed: () => context.pop()),
                ),
                actions: [
                  Padding(
                    padding: const EdgeInsets.only(right: 12, top: 4, bottom: 4),
                    child: CircleIconButton(
                      icon: Icons.flag_outlined,
                      tooltip: 'Şikayet et',
                      onPressed: () => showReportSheet(context, campaignId: c.id, subject: '"${c.title}" · ${c.shop.name}'),
                    ),
                  ),
                ],
                flexibleSpace: FlexibleSpaceBar(
                  background: Stack(
                    fit: StackFit.expand,
                    children: [
                      Hero(
                        tag: campaignHeroTag(c.id),
                        child: AppNetworkImage(url: c.image?.url, placeholderIcon: categoryIcon(c.shop.category)),
                      ),
                      if (c.discountPercent != null)
                        Positioned(left: 16, bottom: 36, child: DiscountBadge(percent: c.discountPercent!, large: true)),
                    ],
                  ),
                ),
                // Fotoğrafın altına oturan yuvarlak köşeli içerik başlangıcı
                bottom: PreferredSize(
                  preferredSize: const Size.fromHeight(24),
                  child: Container(
                    height: 24,
                    decoration: const BoxDecoration(
                      color: AppColors.cream,
                      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.lg + 4)),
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
                          _InfoPill(icon: categoryIcon(c.shop.category), label: meta.categoryLabel(c.shop.category)),
                          _InfoPill(icon: Icons.location_on_rounded, label: meta.districtLabel(c.shop.district)),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(c.title, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900, height: 1.2)),
                      const SizedBox(height: 14),

                      // Fiyat kutusu
                      if (c.hasPrice)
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
                                      const Text('Kazancın', style: TextStyle(fontSize: 11, color: AppColors.pistachio, fontWeight: FontWeight.w700)),
                                      Text(formatPrice(saving),
                                          style: const TextStyle(fontSize: 17, color: AppColors.pistachio, fontWeight: FontWeight.w900)),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      if (c.hasPrice) const SizedBox(height: 12),

                      // Süre kutusu
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: urgent ? AppColors.urgent.withValues(alpha: 0.12) : AppColors.brandSoft.withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(AppRadius.md),
                        ),
                        child: Row(
                          children: [
                            Icon(urgent ? Icons.local_fire_department_rounded : Icons.event_available_rounded,
                                color: urgent ? AppColors.urgent : AppColors.ink),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(endsInLabel(c.endsAt), style: const TextStyle(fontWeight: FontWeight.w900)),
                                  Text('${formatDate(c.endsAt)} tarihine kadar geçerli',
                                      style: const TextStyle(fontSize: 12.5, color: AppColors.inkSoft)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                      if (c.description != null && c.description!.isNotEmpty) ...[
                        const SizedBox(height: 22),
                        Text('Kampanya detayı', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900)),
                        const SizedBox(height: 8),
                        Text(c.description!, style: theme.textTheme.bodyLarge?.copyWith(height: 1.5)),
                      ],
                      const SizedBox(height: 24),
                      Text('İşletme', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900)),
                      const SizedBox(height: 10),
                      ShopContactCard(shop: d.shop, showActions: false),
                    ],
                  ),
                ),
              ),
            ],
          ),
          // Sabit alt bar: Ara / WhatsApp
          bottomNavigationBar: Container(
            decoration: const BoxDecoration(
              color: AppColors.surface,
              border: Border(top: BorderSide(color: AppColors.line)),
            ),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: ContactButtons(
                  shopId: d.shop.id,
                  campaignId: c.id,
                  phone: d.shop.phone,
                  whatsapp: d.shop.whatsapp,
                  whatsappText: 'Merhaba, Hatay Mobil Esnafım uygulamasında "${c.title}" kampanyanızı gördüm.',
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _InfoPill extends StatelessWidget {
  const _InfoPill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: AppColors.inkSoft),
          const SizedBox(width: 5),
          Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}

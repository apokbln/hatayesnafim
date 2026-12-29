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
import '../campaigns/campaign_providers.dart';
import '../campaigns/campaign_widgets.dart';
import '../discovery/discovery_providers.dart';
import '../discovery/map_widgets.dart';
import '../discovery/permissions.dart';
import '../engagement/engagement.dart';
import '../meta/meta.dart';

// ===========================================================================
// Esnaflar listesi (ana sayfadaki ilçe/kategori seçimini kullanır).
// Alfabetik değil: adil sıra (az gösterilen öne) veya en yakın.
// ===========================================================================

class ShopListScreen extends ConsumerStatefulWidget {
  const ShopListScreen({super.key});

  @override
  ConsumerState<ShopListScreen> createState() => _ShopListScreenState();
}

class _ShopListScreenState extends ConsumerState<ShopListScreen> {
  final _search = TextEditingController();
  String _q = '';
  bool _nearest = false;
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _toggleNearest() async {
    Haptics.selection();
    if (!_nearest && !await requestLocation(context, ref)) return;
    if (!mounted) return;
    setState(() => _nearest = !_nearest);
  }

  @override
  Widget build(BuildContext context) {
    // Yalnızca ilçe/kategori: akıştaki arama/sıralama değişimi arka plandaki bu sekmeyi yeniden çizmesin
    final (district, category) = ref.watch(campaignFilterProvider.select((f) => (f.district, f.category)));
    // "En yakın" seçiliyken konum ~1 km değişirse liste yenilenir
    final loc = _nearest ? ref.watch(userLocationProvider.select((l) => l.coarseKey)) : null;
    final query = (district: district, category: category, q: _q, nearest: _nearest, loc: loc);
    final async = ref.watch(shopListProvider(query));
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () => ref.refresh(shopListProvider(query).future),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const DistrictSelectorButton(),
                      const SizedBox(height: 18),
                      Text('Esnaflar', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      Text('Bölgendeki işletmeleri keşfet, takip et', style: TextStyle(color: AppColors.inkSoft)),
                      const SizedBox(height: 16),
                      DecoratedBox(
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(AppRadius.md), boxShadow: kSoftShadow),
                        child: TextField(
                          controller: _search,
                          decoration: InputDecoration(
                            hintText: 'İşletme adı ara',
                            prefixIcon: Icon(LucideIcons.search, color: AppColors.inkSoft),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(AppRadius.md),
                              borderSide: BorderSide.none,
                            ),
                          ),
                          onChanged: (v) {
                            _debounce?.cancel();
                            _debounce = Timer(const Duration(milliseconds: 400), () => setState(() => _q = v.trim()));
                          },
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: CategoryChipBar()),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _nearest ? 'Sana en yakın' : 'Adil sırayla',
                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      FilterChip(
                        selected: _nearest,
                        showCheckmark: false,
                        avatar: Icon(LucideIcons.navigation, size: 16, color: _nearest ? AppColors.surface : AppColors.inkSoft),
                        label: const Text('En yakın'),
                        labelStyle: TextStyle(fontWeight: FontWeight.w700, color: _nearest ? AppColors.surface : AppColors.ink),
                        onSelected: (_) => _toggleNearest(),
                      ),
                    ],
                  ),
                ),
              ),
              ...async.when<List<Widget>>(
                loading:
                    () => [
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        sliver: SliverToBoxAdapter(
                          child: Shimmer(
                            child: Column(
                              children: [
                                for (var i = 0; i < 6; i++) ...[
                                  if (i > 0) const SizedBox(height: 10),
                                  const Skeleton(height: 88, radius: AppRadius.lg),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                error:
                    (e, _) => [
                      SliverToBoxAdapter(
                        child: ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(shopListProvider(query))),
                      ),
                    ],
                data:
                    (shops) =>
                        shops.isEmpty
                            ? [
                              const SliverToBoxAdapter(
                                child: EmptyView(icon: LucideIcons.store, title: 'Bu filtrelerle işletme bulunamadı'),
                              ),
                            ]
                            : [
                              SliverPadding(
                                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                                sliver: SliverList.separated(
                                  itemCount: shops.length,
                                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                                  itemBuilder:
                                      (_, i) => ImpressionMarker(
                                        key: ValueKey(shops[i].id),
                                        shopId: shops[i].id,
                                        scope: district,
                                        child: _ShopTile(shop: shops[i]),
                                      ),
                                ),
                              ),
                            ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShopTile extends ConsumerWidget {
  const _ShopTile({required this.shop});

  final PublicShop shop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (categoryLabel, districtLabel) = ref.watch(
      metaProvider.select((m) => (m.categoryLabel(shop.category), m.districtLabel(shop.district))),
    );
    final count = shop.activeCampaignCount ?? 0;
    return Pressable(
      onTap: () {
        ref.read(categoryInterestsProvider).bump(shop.category);
        context.push('/shop/${shop.id}');
      },
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: AppColors.line),
        ),
        child: Row(
          children: [
            ShopAvatar(logoUrl: shop.logoUrl, radius: 30),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          shop.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                        ),
                      ),
                      if (shop.isVerified) ...[const SizedBox(width: 4), const VerifiedBadge(size: 16)],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Icon(categoryIcon(shop.category), size: 14, color: AppColors.inkSoft),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          categoryLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: AppColors.inkSoft, fontSize: 13),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(LucideIcons.mapPin, size: 14, color: AppColors.inkSoft),
                      Flexible(
                        child: Text(
                          districtLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: AppColors.inkSoft, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      AppPill(
                        small: true,
                        icon: LucideIcons.tag,
                        label: count == 0 ? 'Kampanya yok' : '$count kampanya',
                        color: count == 0 ? AppColors.inkSoft : AppColors.pistachio,
                      ),
                      if (shop.liveNote != null) LiveNoteBadge(note: shop.liveNote!, compact: true),
                      if ((shop.maxDiscount ?? 0) > 0) AppPill(small: true, label: '%${shop.maxDiscount}\'e varan', color: AppColors.brand),
                      if (shop.hasLocation) DistanceLabel(lat: shop.lat, lng: shop.lng),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            FollowButton(shopId: shop.id, compact: true),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
// Esnaf profili
// ===========================================================================

class ShopProfileScreen extends ConsumerWidget {
  const ShopProfileScreen({super.key, required this.idOrSlug});

  final String idOrSlug;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(shopProfileProvider(idOrSlug));

    return async.when(
      loading:
          () => Scaffold(
            body: Shimmer(
              child: ListView(
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.zero,
                children: const [
                  Skeleton(height: _coverHeight, radius: 0),
                  Padding(
                    padding: EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Skeleton(width: 220, height: 26),
                        SizedBox(height: 12),
                        Skeleton(width: 160, height: 14),
                        SizedBox(height: 20),
                        Skeleton(height: 52, radius: AppRadius.md),
                        SizedBox(height: 20),
                        Skeleton(height: 110, radius: AppRadius.lg),
                        SizedBox(height: 10),
                        Skeleton(height: 110, radius: AppRadius.lg),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      error:
          (e, _) => Scaffold(
            appBar: AppBar(leading: const AppBackButton(fallback: '/shops')),
            body: ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(shopProfileProvider(idOrSlug))),
          ),
      data: (data) => _ShopProfileBody(data: data),
    );
  }
}

class _ShopProfileBody extends ConsumerWidget {
  const _ShopProfileBody({required this.data});

  final ShopProfile data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = data.shop;
    final theme = Theme.of(context);
    final showReports = ref.watch(metaProvider.select((m) => m.flag(Flags.contentReports)));
    final (categoryLabel, districtLabel) = ref.watch(
      metaProvider.select((m) => (m.categoryLabel(shop.category), m.districtLabel(shop.district))),
    );
    // Takipçi sayısı: sunucu sayısı + bu cihazdaki iyimser değişiklik
    final following = ref.watch(followsProvider.select((s) => s.contains(shop.id)));
    final followers = shop.followerCount + (following == shop.isFollowing ? 0 : (following ? 1 : -1));
    final address = '${shop.address}, $districtLabel / Hatay';

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          // Kapak + logo aynı katmanda: logo kapağın üstüne taşar ve her zaman önde görünür
          SliverToBoxAdapter(
            child: SizedBox(
              height: _coverHeight + _logoOverhang,
              child: Stack(
                children: [
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: _coverHeight,
                    child: FullImageOnTap(
                      url: shop.coverUrl,
                      label: '${shop.name} kapak fotoğrafı',
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          AppNetworkImage(url: shop.coverUrl, placeholderIcon: categoryIcon(shop.category)),
                          const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Color(0x40000000), Colors.transparent, Color(0x40000000)],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    top: MediaQuery.paddingOf(context).top + 8,
                    left: 12,
                    child: CircleIconButton(icon: LucideIcons.arrowLeft, tooltip: 'Geri', onPressed: () => goBack(context, ref, fallback: '/shops')),
                  ),
                  if (showReports)
                    Positioned(
                      top: MediaQuery.paddingOf(context).top + 8,
                      right: 12,
                      child: CircleIconButton(
                        icon: LucideIcons.flag,
                        tooltip: 'Şikayet et',
                        onPressed: () => showReportSheet(context, shopId: shop.id, subject: shop.name),
                      ),
                    ),
                  Positioned(
                    left: 20,
                    bottom: 0,
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.cream, width: 4),
                        boxShadow: kSoftShadow,
                      ),
                      child: FullImageOnTap(
                        url: shop.logoUrl,
                        label: '${shop.name} logosu',
                        child: ShopAvatar(logoUrl: shop.logoUrl, radius: 42),
                      ),
                    ),
                  ),
                  Positioned(right: 20, bottom: 4, child: FollowButton(shopId: shop.id)),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Flexible(child: Text(shop.name, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800))),
                      if (shop.isVerified) ...[const SizedBox(width: 6), const VerifiedBadge(size: 22)],
                    ],
                  ),
                  if (shop.isVerified)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        'Doğrulanmış işletme',
                        style: TextStyle(color: AppColors.info, fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  if (shop.liveNote != null) ...[const SizedBox(height: 10), LiveNoteBadge(note: shop.liveNote!)],
                  const SizedBox(height: 14),
                  // Özet sayılar
                  Row(
                    children: [
                      _Stat(value: '${data.campaigns.length}', label: 'Aktif kampanya'),
                      _StatDivider(),
                      _Stat(value: formatInt(followers < 0 ? 0 : followers), label: 'Takipçi'),
                      if (shop.hasLocation) ...[
                        _StatDivider(),
                        Expanded(
                          child: Column(
                            children: [
                              DistanceLabel(
                                lat: shop.lat,
                                lng: shop.lng,
                                withIcon: false,
                                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: AppColors.ink),
                              ),
                              Text('Uzaklık', style: TextStyle(fontSize: 12, color: AppColors.inkSoft)),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      AppPill(icon: categoryIcon(shop.category), label: categoryLabel),
                      AppPill(icon: LucideIcons.mapPin, label: districtLabel),
                    ],
                  ),
                  if (shop.description != null && shop.description!.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(shop.description!, style: theme.textTheme.bodyLarge?.copyWith(height: 1.5)),
                  ],
                  const SizedBox(height: 18),
                  ContactButtons(
                    shopId: shop.id,
                    phone: shop.phone,
                    whatsapp: shop.whatsapp,
                    whatsappText: 'Merhaba, Hatay Esnafım uygulamasından ulaşıyorum.',
                  ),
                  const SizedBox(height: 18),
                  // Konum: mini harita + yol tarifi
                  if (shop.hasLocation) ...[
                    MiniMap(
                      lat: shop.lat!,
                      lng: shop.lng!,
                      onTap: () => openShopDirections(context, ref, shopId: shop.id, lat: shop.lat!, lng: shop.lng!, label: shop.name),
                    ),
                    const SizedBox(height: 10),
                  ],
                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: Border.all(color: AppColors.line),
                    ),
                    child: Row(
                      children: [
                        Icon(LucideIcons.mapPin, color: AppColors.inkSoft),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(address),
                              const SizedBox(height: 2),
                              Text('Telefon: ${formatPhone(shop.phone)}', style: TextStyle(color: AppColors.inkSoft, fontSize: 12.5)),
                            ],
                          ),
                        ),
                        if (shop.hasLocation)
                          TextButton.icon(
                            onPressed:
                                () => openShopDirections(context, ref, shopId: shop.id, lat: shop.lat!, lng: shop.lng!, label: shop.name),
                            icon: const Icon(LucideIcons.route, size: 18),
                            label: const Text('Yol tarifi'),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 26),
                  Text('Kampanyalar', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
          if (data.campaigns.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(AppRadius.lg)),
                  child: Row(
                    children: [
                      Icon(LucideIcons.bellRing, color: AppColors.brand),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Şu an aktif kampanya yok. Takip edersen yeni kampanyasında haber veririz.',
                          style: TextStyle(color: AppColors.inkSoft),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
              sliver: SliverList.separated(
                itemCount: data.campaigns.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (_, i) => CampaignListTile(key: ValueKey(data.campaigns[i].id), campaign: data.campaigns[i], showShop: false),
              ),
            ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(value, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: AppColors.ink)),
          Text(label, style: TextStyle(fontSize: 12, color: AppColors.inkSoft)),
        ],
      ),
    );
  }
}

class _StatDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Container(width: 1, height: 30, color: AppColors.line);
}

const double _coverHeight = 200;
const double _logoOverhang = 48;

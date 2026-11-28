import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/app_theme.dart';
import '../../core/models/models.dart';
import '../../core/network/api_exception.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../campaigns/campaign_providers.dart';
import '../campaigns/campaign_widgets.dart';
import '../engagement/engagement.dart';
import '../meta/meta.dart';

// ===========================================================================
// Esnaflar listesi (ana sayfadaki ilçe/kategori seçimini kullanır)
// ===========================================================================

class ShopListScreen extends ConsumerStatefulWidget {
  const ShopListScreen({super.key});

  @override
  ConsumerState<ShopListScreen> createState() => _ShopListScreenState();
}

class _ShopListScreenState extends ConsumerState<ShopListScreen> {
  final _search = TextEditingController();
  String _q = '';
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Yalnızca ilçe/kategori: akıştaki arama/sıralama değişimi arka plandaki bu sekmeyi yeniden çizmesin
    final (district, category) = ref.watch(campaignFilterProvider.select((f) => (f.district, f.category)));
    final query = (district: district, category: category, q: _q);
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
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const DistrictSelectorButton(),
                      const SizedBox(height: 18),
                      Text('Esnaflar', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
                      const SizedBox(height: 4),
                      const Text('Bölgendeki işletmeleri keşfet', style: TextStyle(color: AppColors.inkSoft)),
                      const SizedBox(height: 16),
                      Container(
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(AppRadius.md), boxShadow: kSoftShadow),
                        child: TextField(
                          controller: _search,
                          decoration: InputDecoration(
                            hintText: 'İşletme adı ara',
                            prefixIcon: const Icon(Icons.search_rounded, color: AppColors.inkSoft),
                            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md), borderSide: BorderSide.none),
                          ),
                          onChanged: (v) {
                            _debounce?.cancel();
                            _debounce = Timer(const Duration(milliseconds: 400), () => setState(() => _q = v.trim()));
                          },
                        ),
                      ),
                      const SizedBox(height: 18),
                    ],
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: CategoryChipBar()),
              const SliverToBoxAdapter(child: SizedBox(height: 8)),
              ...async.when<List<Widget>>(
                loading: () => [
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverList.separated(
                      itemCount: 5,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, __) => const Skeleton(height: 84, radius: AppRadius.lg),
                    ),
                  ),
                ],
                error: (e, _) => [
                  SliverToBoxAdapter(
                    child: ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(shopListProvider(query))),
                  ),
                ],
                data: (shops) => shops.isEmpty
                    ? [
                        const SliverToBoxAdapter(
                          child: EmptyView(icon: Icons.storefront_rounded, title: 'Bu filtrelerle işletme bulunamadı'),
                        ),
                      ]
                    : [
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                          sliver: SliverList.separated(
                            itemCount: shops.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 10),
                            itemBuilder: (_, i) => _ShopTile(shop: shops[i]),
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
    final (categoryLabel, districtLabel) =
        ref.watch(metaProvider.select((m) => (m.categoryLabel(shop.category), m.districtLabel(shop.district))));
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => context.push('/shop/${shop.id}'),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                ShopAvatar(logoUrl: shop.logoUrl, radius: 28),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(child: Text(shop.name, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
                          if (shop.isVerified) ...[const SizedBox(width: 4), const VerifiedBadge(size: 16)],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(categoryIcon(shop.category), size: 14, color: AppColors.inkSoft),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(categoryLabel,
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.inkSoft, fontSize: 13)),
                          ),
                          const SizedBox(width: 10),
                          const Icon(Icons.location_on_rounded, size: 14, color: AppColors.inkSoft),
                          Text(districtLabel, style: const TextStyle(color: AppColors.inkSoft, fontSize: 13)),
                        ],
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: const BoxDecoration(color: AppColors.cream, shape: BoxShape.circle),
                  child: const Icon(Icons.chevron_right_rounded, color: AppColors.inkSoft),
                ),
              ],
            ),
          ),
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
    final meta = ref.watch(metaProvider);

    return async.when(
      loading: () => Scaffold(appBar: AppBar(), body: const LoadingView()),
      error: (e, _) => Scaffold(
        appBar: AppBar(),
        body: ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(shopProfileProvider(idOrSlug))),
      ),
      data: (data) {
        final shop = data.shop;
        final theme = Theme.of(context);
        final address = '${shop.address}, ${meta.districtLabel(shop.district)} / Hatay';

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
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            AppNetworkImage(url: shop.coverUrl, placeholderIcon: categoryIcon(shop.category)),
                            const DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [Color(0x33000000), Colors.transparent, Color(0x33000000)],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Geri butonu (durum çubuğunun altında)
                      Positioned(
                        top: MediaQuery.paddingOf(context).top + 8,
                        left: 12,
                        child: CircleIconButton(icon: Icons.arrow_back_rounded, tooltip: 'Geri', onPressed: () => context.pop()),
                      ),
                      if (meta.flag(Flags.contentReports))
                      Positioned(
                        top: MediaQuery.paddingOf(context).top + 8,
                        right: 12,
                        child: CircleIconButton(
                          icon: Icons.flag_outlined,
                          tooltip: 'Şikayet et',
                          onPressed: () => showReportSheet(context, shopId: shop.id, subject: shop.name),
                        ),
                      ),
                      // Logo: kapağın alt kenarına taşar
                      Positioned(
                        left: 20,
                        bottom: 0,
                        child: Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: AppColors.cream, width: 4),
                            boxShadow: kSoftShadow,
                          ),
                          child: ShopAvatar(logoUrl: shop.logoUrl, radius: 40),
                        ),
                      ),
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
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Flexible(child: Text(shop.name, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900))),
                            if (shop.isVerified) ...[const SizedBox(width: 6), const VerifiedBadge(size: 22)],
                          ],
                        ),
                        if (shop.isVerified)
                          const Padding(
                            padding: EdgeInsets.only(top: 2),
                            child: Text('Doğrulanmış işletme', style: TextStyle(color: AppColors.info, fontSize: 12.5, fontWeight: FontWeight.w700)),
                          ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            _Pill(icon: categoryIcon(shop.category), label: meta.categoryLabel(shop.category)),
                            _Pill(icon: Icons.location_on_rounded, label: meta.districtLabel(shop.district)),
                            _Pill(icon: Icons.local_offer_rounded, label: '${data.campaigns.length} aktif kampanya'),
                          ],
                        ),
                        if (shop.description != null && shop.description!.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          Text(shop.description!, style: theme.textTheme.bodyLarge?.copyWith(height: 1.5)),
                        ],
                        const SizedBox(height: 16),
                        ContactButtons(
                          shopId: shop.id,
                          phone: shop.phone,
                          whatsapp: shop.whatsapp,
                          whatsappText: 'Merhaba, Hatay Mobil Esnafım uygulamasından ulaşıyorum.',
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(AppRadius.md),
                            border: Border.all(color: AppColors.line),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.place_rounded, color: AppColors.inkSoft),
                              const SizedBox(width: 10),
                              Expanded(child: Text(address)),
                              IconButton(
                                tooltip: 'Adresi kopyala',
                                icon: const Icon(Icons.copy_rounded, size: 18, color: AppColors.inkSoft),
                                onPressed: () async {
                                  await Clipboard.setData(ClipboardData(text: address));
                                  if (context.mounted) showSnack(context, 'Adres kopyalandı');
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Text('Telefon: ${formatPhone(shop.phone)}', style: const TextStyle(color: AppColors.inkSoft, fontSize: 13)),
                        ),
                        const SizedBox(height: 24),
                        Text('Kampanyalar', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
                        const SizedBox(height: 12),
                      ],
                  ),
                ),
              ),
              if (data.campaigns.isEmpty)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(20, 0, 20, 32),
                    child: Text('Bu işletmenin şu an aktif kampanyası yok.', style: TextStyle(color: AppColors.inkSoft)),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                  sliver: SliverList.separated(
                    itemCount: data.campaigns.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, i) => CampaignListTile(campaign: data.campaigns[i], showShop: false),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

const double _coverHeight = 200;
const double _logoOverhang = 44;

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.label});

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

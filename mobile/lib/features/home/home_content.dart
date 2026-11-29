import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme/app_theme.dart';
import '../../core/models/models.dart';
import '../../core/network/api_client.dart';
import '../../core/navigation/navigation.dart';
import '../../core/storage/prefs.dart';
import '../../core/widgets/common.dart';
import '../campaigns/campaign_providers.dart';
import '../campaigns/campaign_widgets.dart';
import '../discovery/discovery_providers.dart';
import '../meta/meta.dart';

// ===========================================================================
// Yönetim panelinden yönetilen ana sayfa içerikleri:
// bannerlar, duyurular, öne çıkan / sponsorlu kampanyalar (get_home RPC)
// ===========================================================================

class HomeBanner {
  const HomeBanner(this.m);

  final Map<String, dynamic> m;

  String get id => '${m['id']}';
  String get title => '${m['title']}';
  String? get subtitle => str(m['subtitle']);
  String? get imageUrl => str(m['imageUrl']);
  String? get bgColor => str(m['bgColor']);
  String get linkType => str(m['linkType']) ?? 'none';
  String? get linkValue => str(m['linkValue']);
}

class HomeAnnouncement {
  const HomeAnnouncement(this.m);

  final Map<String, dynamic> m;

  String get id => '${m['id']}';
  String get title => '${m['title']}';
  String get body => '${m['body']}';
  String get kind => str(m['kind']) ?? 'info';
  bool get dismissible => m['dismissible'] != false;
  String get linkType => str(m['linkType']) ?? 'none';
  String? get linkValue => str(m['linkValue']);
  String get updatedAt => str(m['updatedAt']) ?? '';

  /// Kapatma anahtarı: duyuru güncellenirse tekrar gösterilir
  String get dismissKey => '$id|$updatedAt';
}

class HomeContent {
  const HomeContent({this.banners = const [], this.announcements = const [], this.featured = const []});

  final List<HomeBanner> banners;
  final List<HomeAnnouncement> announcements;
  final List<Campaign> featured;
}

typedef HomeQuery = ({String? district, String audience});

final homeContentProvider = FutureProvider.autoDispose.family<HomeContent, HomeQuery>((ref, q) async {
  // Vitrin (sponsorlu) sırası oturum bazında döner: sabit "1. sıra" yok
  final seed = q.audience == 'customers' ? ref.watch(sessionSeedProvider) : null;
  final m = asMap(await ref.watch(apiProvider).rpc('get_home', {'p_district': q.district, 'p_audience': q.audience, 'p_seed': seed}));
  return HomeContent(
    banners: asList(m['banners']).map(HomeBanner.new).toList(),
    announcements: asList(m['announcements']).map(HomeAnnouncement.new).toList(),
    featured: asList(m['featured']).map(Campaign.fromJson).toList(),
  );
});

// ---------------------------------------------------------------------------
// Kapatılan duyurular (cihazda saklanır)
// ---------------------------------------------------------------------------

const _dismissedKey = 'dismissed_announcements';

class DismissedAnnouncements extends Notifier<Set<String>> {
  @override
  Set<String> build() => (ref.watch(sharedPrefsProvider).getStringList(_dismissedKey) ?? const []).toSet();

  void dismiss(String key) {
    final next = {...state, key};
    // Liste şişmesin: son 100 kayıt
    final list = next.toList();
    final trimmed = list.length > 100 ? list.sublist(list.length - 100) : list;
    ref.read(sharedPrefsProvider).setStringList(_dismissedKey, trimmed);
    state = trimmed.toSet();
  }
}

final dismissedAnnouncementsProvider = NotifierProvider<DismissedAnnouncements, Set<String>>(DismissedAnnouncements.new);

// ---------------------------------------------------------------------------
// Bağlantı açma
// ---------------------------------------------------------------------------

Future<void> openHomeLink(BuildContext context, String type, String? value) async {
  if (value == null || value.isEmpty) return;
  switch (type) {
    case 'campaign':
      context.push('/campaign/$value');
    case 'shop':
      context.push('/shop/$value');
    case 'route':
      // Sekme sayfası seçilir; diğerleri (alarmlar, SSS…) üstüne açılır → geri dönülebilir
      openAppRoute(GoRouter.of(context), value);
    case 'url':
      var ok = false;
      try {
        ok = await launchUrl(Uri.parse(value), mode: LaunchMode.externalApplication);
      } catch (_) {}
      if (!ok && context.mounted) showSnack(context, 'Bağlantı açılamadı', error: true);
  }
}

Color? _parseHex(String? hex) {
  if (hex == null || !RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(hex)) return null;
  return Color(int.parse('FF${hex.substring(1)}', radix: 16));
}

// ---------------------------------------------------------------------------
// Banner şeridi (otomatik kayan)
// ---------------------------------------------------------------------------

class HomeBannerCarousel extends StatefulWidget {
  const HomeBannerCarousel({super.key, required this.banners});

  final List<HomeBanner> banners;

  @override
  State<HomeBannerCarousel> createState() => _HomeBannerCarouselState();
}

class _HomeBannerCarouselState extends State<HomeBannerCarousel> {
  final _controller = PageController(viewportFraction: 0.92);
  Timer? _timer;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || widget.banners.length < 2 || !_controller.hasClients) return;
      final next = (_page + 1) % widget.banners.length;
      _controller.animateToPage(next, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final banners = widget.banners;
    return Column(
      children: [
        AspectRatio(
          aspectRatio: 16 / 7,
          child: PageView.builder(
            controller: _controller,
            itemCount: banners.length,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (_, i) => Padding(padding: const EdgeInsets.symmetric(horizontal: 5), child: _BannerCard(banner: banners[i])),
          ),
        ),
        if (banners.length > 1) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < banners.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: i == _page ? 18 : 6,
                  height: 6,
                  decoration: BoxDecoration(color: i == _page ? AppColors.brand : AppColors.line, borderRadius: BorderRadius.circular(3)),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _BannerCard extends StatelessWidget {
  const _BannerCard({required this.banner});

  final HomeBanner banner;

  @override
  Widget build(BuildContext context) {
    final bg = _parseHex(banner.bgColor) ?? AppColors.brand;
    final hasImage = banner.imageUrl != null && banner.imageUrl!.isNotEmpty;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: Material(
        color: bg,
        child: InkWell(
          onTap: banner.linkType == 'none' ? null : () => openHomeLink(context, banner.linkType, banner.linkValue),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (hasImage)
                AppNetworkImage(url: banner.imageUrl)
              else
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [bg, Color.lerp(bg, Colors.black, 0.25)!],
                    ),
                  ),
                ),
              if (hasImage)
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Color(0x99000000)],
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: hasImage ? MainAxisAlignment.end : MainAxisAlignment.center,
                  children: [
                    Text(
                      banner.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 19, height: 1.2),
                    ),
                    if (banner.subtitle != null && banner.subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        banner.subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.92), fontSize: 13.5),
                      ),
                    ],
                    if (banner.linkType != 'none') ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.pill)),
                        child: Text('Göz at', style: TextStyle(color: bg, fontWeight: FontWeight.w900, fontSize: 12.5)),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Duyuru kartları
// ---------------------------------------------------------------------------

class AnnouncementList extends ConsumerWidget {
  const AnnouncementList({super.key, required this.items, this.padding = const EdgeInsets.symmetric(horizontal: 16)});

  final List<HomeAnnouncement> items;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dismissed = ref.watch(dismissedAnnouncementsProvider);
    final visible = items.where((a) => !a.dismissible || !dismissed.contains(a.dismissKey)).toList();
    if (visible.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: Column(
        children: [
          for (final a in visible)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AnnouncementCard(
                item: a,
                onDismiss: a.dismissible ? () => ref.read(dismissedAnnouncementsProvider.notifier).dismiss(a.dismissKey) : null,
              ),
            ),
        ],
      ),
    );
  }
}

class AnnouncementCard extends StatelessWidget {
  const AnnouncementCard({super.key, required this.item, this.onDismiss});

  final HomeAnnouncement item;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final (color, icon) = switch (item.kind) {
      'success' => (AppColors.success, LucideIcons.circleCheck),
      'warning' => (AppColors.warning, LucideIcons.triangleAlert),
      'promo' => (AppColors.brand, LucideIcons.flame),
      _ => (AppColors.info, LucideIcons.megaphone),
    };
    final hasLink = item.linkType != 'none' && (item.linkValue?.isNotEmpty ?? false);
    return Material(
      color: color.withValues(alpha: 0.08),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: BorderSide(color: color.withValues(alpha: 0.25)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: hasLink ? () => openHomeLink(context, item.linkType, item.linkValue) : null,
        child: Padding(
          padding: EdgeInsets.fromLTRB(14, 12, onDismiss == null ? 14 : 4, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.title, style: const TextStyle(fontWeight: FontWeight.w900)),
                    const SizedBox(height: 2),
                    Text(item.body, style: const TextStyle(fontSize: 13.5, height: 1.35)),
                    if (hasLink) ...[
                      const SizedBox(height: 6),
                      Text('Ayrıntılar →', style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 13)),
                    ],
                  ],
                ),
              ),
              if (onDismiss != null)
                IconButton(
                  tooltip: 'Kapat',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(LucideIcons.x, size: 18, color: AppColors.inkSoft),
                  onPressed: onDismiss,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Öne çıkanlar şeridi
// ---------------------------------------------------------------------------

class FeaturedStrip extends ConsumerWidget {
  const FeaturedStrip({super.key, required this.items});

  final List<Campaign> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasSponsored = items.any((c) => c.featured?.isSponsored ?? false);
    final scope = ref.watch(campaignFilterProvider.select((f) => f.district));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: 'Haftanın vitrini',
          subtitle: hasSponsored ? 'Sponsorlu ve öne çıkan kampanyalar' : 'Öne çıkan kampanyalar',
          icon: LucideIcons.star,
          iconColor: AppColors.warning,
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 12),
          trailing:
              hasSponsored
                  ? IconButton(
                    tooltip: 'Sponsorlu nedir?',
                    icon: Icon(LucideIcons.info, size: 20, color: AppColors.inkSoft),
                    onPressed:
                        () => showSnack(context, 'Sponsorlu kampanyalar ücretli vitrin alanındadır ve her oturumda adil sırayla döner.'),
                  )
                  : null,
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
                  child: EndingSoonCard(key: ValueKey(items[i].id), campaign: items[i], width: 230),
                ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Ana sayfa bölümleri (sliver)
// ---------------------------------------------------------------------------

/// Müşteri ana sayfası: banner + duyurular (kategori çubuğunun üstünde)
class HomeTopSliver extends ConsumerWidget {
  const HomeTopSliver({super.key, required this.district});

  final String? district;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final meta = ref.watch(metaProvider);
    final showBanners = meta.flag(Flags.homeBanners);
    final showAnn = meta.flag(Flags.announcements);
    if (!showBanners && !showAnn) return const SliverToBoxAdapter(child: SizedBox.shrink());
    final data = ref.watch(homeContentProvider((district: district, audience: 'customers'))).value;
    if (data == null) return const SliverToBoxAdapter(child: SizedBox.shrink());
    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showAnn) AnnouncementList(items: data.announcements),
          if (showBanners && data.banners.isNotEmpty)
            Padding(padding: const EdgeInsets.only(bottom: 16), child: HomeBannerCarousel(banners: data.banners)),
        ],
      ),
    );
  }
}

/// Öne çıkanlar şeridi (kategori çubuğunun altında)
class FeaturedSliver extends ConsumerWidget {
  const FeaturedSliver({super.key, required this.district});

  final String? district;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final show = ref.watch(metaProvider.select((m) => m.flag(Flags.featuredCampaigns)));
    final searching = ref.watch(campaignFilterProvider.select((f) => f.q.isNotEmpty));
    if (!show || searching) return const SliverToBoxAdapter(child: SizedBox.shrink());
    final items = ref.watch(homeContentProvider((district: district, audience: 'customers'))).value?.featured ?? const [];
    return SliverToBoxAdapter(child: items.isEmpty ? const SizedBox.shrink() : FeaturedStrip(items: items));
  }
}

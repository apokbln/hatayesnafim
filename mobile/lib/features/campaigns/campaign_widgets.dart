import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/app_theme.dart';
import '../../core/models/models.dart';
import '../../core/network/api_exception.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/launchers.dart';
import '../../core/widgets/common.dart';
import '../auth/member_prompt.dart';
import '../discovery/discovery_providers.dart';
import '../discovery/permissions.dart';
import '../engagement/engagement.dart';
import '../meta/meta.dart';
import 'campaign_providers.dart';

String campaignHeroTag(String id) => 'campaign-image-$id';

/// Yol tarifi: dokunuş esnafın görünürlük raporuna sayılır (kişi bilgisi tutulmaz)
void openShopDirections(
  BuildContext context,
  WidgetRef ref, {
  required String shopId,
  required double lat,
  required double lng,
  String? label,
}) {
  Haptics.light();
  ref.read(engagementRepositoryProvider).track('directions', shopId: shopId);
  openDirections(context, lat, lng, label: label);
}

/// Esnafın bugünkü canlı notu: yeşil nabız noktası + kısa metin ("Bugün açığız")
class LiveNoteBadge extends StatelessWidget {
  const LiveNoteBadge({super.key, required this.note, this.compact = false});

  final String note;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.success;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10, vertical: compact ? 3 : 5),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(AppRadius.pill)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 7, height: 7, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              note,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: compact ? 11.5 : 12.5),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Fiyat / indirim / süre / stok rozetleri
// ---------------------------------------------------------------------------

class PriceRow extends StatelessWidget {
  const PriceRow({super.key, required this.campaign, this.large = false});

  final Campaign campaign;
  final bool large;

  @override
  Widget build(BuildContext context) {
    if (!campaign.hasPrice) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final unit = campaign.unit != null && campaign.unit!.isNotEmpty ? ' / ${campaign.unit}' : '';
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.end,
      spacing: 8,
      children: [
        Text.rich(
          TextSpan(
            text: formatPrice(campaign.newPrice!),
            style: (large ? theme.textTheme.headlineMedium : theme.textTheme.titleLarge)?.copyWith(
              color: AppColors.brand,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
            ),
            children: [
              if (unit.isNotEmpty)
                TextSpan(text: unit, style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.inkSoft, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.only(bottom: large ? 6 : 3),
          child: Text(
            formatPrice(campaign.oldPrice!),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: AppColors.inkSoft,
              decoration: TextDecoration.lineThrough,
              decorationColor: AppColors.inkSoft,
            ),
          ),
        ),
      ],
    );
  }
}

/// Gerçek indirim oranı rozeti (fiyat girilen kampanyalarda sunucu hesaplar)
class DiscountBadge extends StatelessWidget {
  const DiscountBadge({super.key, required this.percent, this.large = false});

  final int percent;
  final bool large;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: large ? 14 : 10, vertical: large ? 7 : 5),
      decoration: BoxDecoration(
        gradient: AppColors.brandGradient,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: Text(
        '%$percent İNDİRİM',
        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: large ? 14 : 11, letterSpacing: 0.3),
      ),
    );
  }
}

/// "Anlık fırsat" rozeti
class FlashBadge extends StatelessWidget {
  const FlashBadge({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 7 : 10, vertical: compact ? 3 : 5),
      decoration: BoxDecoration(
        gradient: AppColors.flashGradient,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        boxShadow: const [BoxShadow(color: Color(0x337C3AED), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.zap, size: compact ? 12 : 14, color: Colors.white),
          const SizedBox(width: 2),
          Text(
            compact ? 'ANLIK' : 'ANLIK FIRSAT',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: compact ? 10 : 11, letterSpacing: 0.4),
          ),
        ],
      ),
    );
  }
}

/// Kalan süre: "01:42:09" (yalnızca bu küçük metin her saniye yeniden çizilir)
class LiveCountdown extends ConsumerWidget {
  const LiveCountdown({super.key, required this.endsAt, this.style});

  final DateTime endsAt;
  final TextStyle? style;

  static String format(Duration d) {
    if (d.isNegative) return 'Sona erdi';
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (h >= 24) return '${(h / 24).floor()} gün ${h % 24} sa';
    return '${h.toString().padLeft(2, '0')}:$m:$s';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(secondTickerProvider).value ?? DateTime.now();
    return Text(
      format(endsAt.difference(now)),
      style: (style ?? const TextStyle()).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
    );
  }
}

/// Kalan süre etiketi. Anlık fırsatta canlı geri sayım, normal kampanyada "Son 3 gün".
class EndsInChip extends StatelessWidget {
  const EndsInChip({super.key, required this.endsAt, this.live = false});

  final DateTime endsAt;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final urgent = live || isEndingSoon(endsAt);
    final fg = urgent ? Colors.white : AppColors.ink;
    final style = TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w800);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: live ? Colors.black.withValues(alpha: 0.62) : (urgent ? AppColors.urgent : AppColors.surface.withValues(alpha: 0.94)),
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(live ? LucideIcons.timer : LucideIcons.clock, size: 14, color: fg),
          const SizedBox(width: 4),
          live ? LiveCountdown(endsAt: endsAt, style: style) : Text(endsInLabel(endsAt), style: style),
        ],
      ),
    );
  }
}

/// Stok çubuğu: "Son 3 adet" (esnafın girdiği gerçek stok)
class StockBar extends StatelessWidget {
  const StockBar({super.key, required this.campaign, this.dense = false});

  final Campaign campaign;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    if (!campaign.hasStock) return const SizedBox.shrink();
    final left = campaign.stockLeft!;
    final low = left <= 5 || campaign.stockRatio <= 0.25;
    final color = left == 0 ? AppColors.inkSoft : (low ? AppColors.urgent : AppColors.flash);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(left == 0 ? LucideIcons.packageX : LucideIcons.package, size: dense ? 13 : 15, color: color),
            const SizedBox(width: 4),
            Text(
              left == 0 ? 'Tükendi' : (low ? 'Son $left adet!' : '$left / ${campaign.stockTotal} adet kaldı'),
              style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: dense ? 11.5 : 12.5),
            ),
          ],
        ),
        SizedBox(height: dense ? 4 : 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.pill),
          child: LinearProgressIndicator(
            value: campaign.stockRatio,
            minHeight: dense ? 4 : 6,
            color: color,
            backgroundColor: AppColors.surfaceAlt,
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Kaydet (kalp) ve takip butonları: iyimser + dokunsal geri bildirim
// ---------------------------------------------------------------------------

class SaveButton extends ConsumerWidget {
  const SaveButton({super.key, required this.campaignId, this.onImage = true, this.size = 20});

  final String campaignId;

  /// Fotoğraf üzerinde (yarı saydam daire) veya düz ikon
  final bool onImage;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Yalnızca bu kampanyanın durumu izlenir: başka kampanya kaydedilince bu buton yeniden çizilmez
    final saved = ref.watch(savedCampaignsProvider.select((l) => l.contains(campaignId)));
    void toggle() {
      Haptics.light();
      final now = ref.read(savedCampaignsProvider.notifier).toggle(campaignId);
      final router = GoRouter.of(context); // mesaj, kart listeden kalktıktan sonra da ekranda kalabilir
      showSnack(
        context,
        now ? 'Kaydedildi · Favoriler sekmesinde' : 'Kaydedilenlerden çıkarıldı',
        action: now ? SnackBarAction(label: 'Gör', onPressed: () => router.go('/favorites')) : null,
      );
      if (now) maybePromptMembership(context, ref, MemberPromptReason.saved);
    }

    final icon = AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      transitionBuilder: (child, a) => ScaleTransition(scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack), child: child),
      child: Icon(
        saved ? Icons.favorite_rounded : LucideIcons.heart,
        key: ValueKey(saved),
        size: size,
        color: saved ? AppColors.urgent : (onImage ? AppColors.ink : AppColors.inkSoft),
      ),
    );
    return Semantics(
      button: true,
      label: saved ? 'Kaydedilenlerden çıkar' : 'Kaydet',
      child:
          onImage
              ? Material(
                color: AppColors.surface.withValues(alpha: 0.92),
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: toggle,
                  child: Padding(padding: const EdgeInsets.all(8), child: icon),
                ),
              )
              : IconButton(onPressed: toggle, icon: icon, tooltip: saved ? 'Kaydedilenlerden çıkar' : 'Kaydet'),
    );
  }
}

class FollowButton extends ConsumerWidget {
  const FollowButton({super.key, required this.shopId, this.compact = false});

  final String shopId;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(metaProvider.select((m) => m.flag(Flags.shopFollow)))) return const SizedBox.shrink();
    final following = ref.watch(followsProvider.select((s) => s.contains(shopId)));

    Future<void> toggle() async {
      Haptics.light();
      try {
        final r = await ref.read(followsProvider.notifier).toggle(shopId);
        if (!context.mounted) return;
        if (r.following) {
          // Bildirim izni burada, takip anında istenir (açılışta değil)
          await ensureNotificationPermission(context);
          if (!context.mounted) return;
          final router = GoRouter.of(context);
          showSnack(
            context,
            r.alertCreated ? 'Takip ediliyor · Yeni kampanyalarında bildirim alacaksın' : 'Takip ediliyor',
            action: SnackBarAction(label: 'Alarmlar', onPressed: () => router.push('/alerts')),
          );
          // İlk takipte bildirim izni sorulur; üst üste iki pencere açılmasın
          if (!r.alertCreated) await maybePromptMembership(context, ref, MemberPromptReason.followed);
        }
      } catch (e) {
        if (context.mounted) showSnack(context, ApiException.from(e).message, error: true);
      }
    }

    final label = following ? 'Takiptesin' : 'Takip et';
    final icon = following ? LucideIcons.bellRing : LucideIcons.plus;
    final style =
        following
            ? OutlinedButton.styleFrom(
              minimumSize: Size(0, compact ? 36 : 44),
              padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 16),
              foregroundColor: AppColors.ink,
            )
            : FilledButton.styleFrom(
              minimumSize: Size(0, compact ? 36 : 44),
              padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 16),
              backgroundColor: AppColors.ink,
              foregroundColor: AppColors.surface,
            );
    final child = AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: Row(
        key: ValueKey(following),
        mainAxisSize: MainAxisSize.min,
        children: [Icon(icon, size: 18), const SizedBox(width: 6), Text(label, style: TextStyle(fontSize: compact ? 13 : 14))],
      ),
    );
    return following
        ? OutlinedButton(style: style, onPressed: toggle, child: child)
        : FilledButton(style: style, onPressed: toggle, child: child);
  }
}

/// Kullanıcı konumu varsa işletmeye uzaklık ("1,2 km")
class DistanceLabel extends ConsumerWidget {
  const DistanceLabel({super.key, required this.lat, required this.lng, this.style, this.withIcon = true});

  final double? lat;
  final double? lng;
  final TextStyle? style;
  final bool withIcon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (lat == null || lng == null) return const SizedBox.shrink();
    // ~1 km'lik değişimlerde güncellenir (her GPS oynamasında değil)
    final key = ref.watch(userLocationProvider.select((l) => l.coarseKey));
    if (key == null) return const SizedBox.shrink();
    final loc = ref.read(userLocationProvider);
    final km = distanceKm(loc.lat!, loc.lng!, lat!, lng!);
    final text = Text(formatDistance(km), style: style ?? TextStyle(fontSize: 12, color: AppColors.inkSoft, fontWeight: FontWeight.w700));
    if (!withIcon) return text;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [Icon(LucideIcons.navigation, size: 12, color: AppColors.inkSoft), const SizedBox(width: 3), text],
    );
  }
}

/// İşletme adı + ilçe (+ uzaklık) satırı (kartların altında)
class _ShopLine extends ConsumerWidget {
  const _ShopLine({required this.shop, this.avatarRadius = 12});

  final CampaignShop shop;
  final double avatarRadius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Tüm meta yerine yalnızca etiket izlenir: /meta yüklendiğinde etiket aynıysa kart yeniden çizilmez
    final districtLabel = ref.watch(metaProvider.select((m) => m.districtLabel(shop.district)));
    final theme = Theme.of(context);
    return Row(
      children: [
        ShopAvatar(logoUrl: shop.logoUrl, radius: avatarRadius),
        const SizedBox(width: 8),
        Flexible(
          flex: 3,
          child: Text(
            shop.name,
            style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w800, color: AppColors.ink),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (shop.isVerified) ...[const SizedBox(width: 3), const VerifiedBadge(size: 14)],
        if (shop.liveNote != null) ...[
          const SizedBox(width: 5),
          Tooltip(
            message: shop.liveNote!,
            child: Container(width: 7, height: 7, decoration: BoxDecoration(color: AppColors.success, shape: BoxShape.circle)),
          ),
        ],
        const SizedBox(width: 8),
        Icon(LucideIcons.mapPin, size: 13, color: AppColors.inkSoft),
        const SizedBox(width: 2),
        Flexible(
          flex: 2,
          child: Text(
            districtLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(color: AppColors.inkSoft),
          ),
        ),
        if (shop.lat != null) ...[
          const SizedBox(width: 6),
          DistanceLabel(
            lat: shop.lat,
            lng: shop.lng,
            withIcon: false,
            style: theme.textTheme.bodySmall?.copyWith(color: AppColors.inkSoft, fontWeight: FontWeight.w700),
          ),
        ],
      ],
    );
  }
}

void _openCampaign(BuildContext context, WidgetRef ref, Campaign c) {
  ref.read(categoryInterestsProvider).bump(c.shop.category);
  context.push('/campaign/${c.id}');
}

// ---------------------------------------------------------------------------
// Kampanya kartı (büyük fotoğraf)
// ---------------------------------------------------------------------------

class CampaignCard extends ConsumerWidget {
  const CampaignCard({super.key, required this.campaign});

  final Campaign campaign;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final c = campaign;
    return Pressable(
      onTap: () => _openCampaign(context, ref, c),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.xl),
          boxShadow: kSoftShadow,
          border: c.isFlash ? Border.all(color: AppColors.flash.withValues(alpha: 0.45), width: 1.4) : null,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 16 / 10,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Hero(
                    tag: campaignHeroTag(c.id),
                    child: AppNetworkImage(url: c.image?.url, placeholderIcon: categoryIcon(c.shop.category)),
                  ),
                  // Alt kısımda okunabilirlik için yumuşak karartma
                  const Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 70,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Color(0x73000000)],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 12,
                    left: 12,
                    right: 60,
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (c.isFlash) const FlashBadge(),
                        if (c.discountPercent != null) DiscountBadge(percent: c.discountPercent!),
                      ],
                    ),
                  ),
                  Positioned(top: 10, right: 10, child: SaveButton(campaignId: c.id)),
                  Positioned(left: 12, bottom: 12, child: EndsInChip(endsAt: c.endsAt, live: c.isFlash)),
                  if (c.featured != null)
                    Positioned(right: 12, bottom: 12, child: FeaturedPill(label: c.featured!.label, sponsored: c.featured!.isSponsored)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.title,
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, height: 1.25),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (c.hasPrice) ...[const SizedBox(height: 6), PriceRow(campaign: c)],
                  if (c.hasStock) ...[const SizedBox(height: 10), StockBar(campaign: c, dense: true)],
                  const SizedBox(height: 12),
                  _ShopLine(shop: c.shop),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Liste satırı (kompakt)
// ---------------------------------------------------------------------------

class CampaignListTile extends ConsumerWidget {
  const CampaignListTile({super.key, required this.campaign, this.showShop = true});

  final Campaign campaign;
  final bool showShop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final c = campaign;
    return Pressable(
      onTap: () => _openCampaign(context, ref, c),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: c.isFlash ? AppColors.flash.withValues(alpha: 0.45) : AppColors.line),
        ),
        padding: const EdgeInsets.all(10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.md),
              child: SizedBox(
                width: 100,
                height: 100,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Hero(
                      tag: campaignHeroTag(c.id),
                      child: AppNetworkImage(url: c.image?.url, placeholderIcon: categoryIcon(c.shop.category)),
                    ),
                    if (c.isFlash)
                      const Positioned(left: 6, top: 6, child: FlashBadge(compact: true))
                    else if (c.discountPercent != null)
                      Positioned(
                        left: 6,
                        top: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(gradient: AppColors.brandGradient, borderRadius: BorderRadius.circular(AppRadius.pill)),
                          child: Text(
                            '%${c.discountPercent}',
                            style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 100),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (c.featured != null) ...[
                                FeaturedPill(label: c.featured!.label, sponsored: c.featured!.isSponsored),
                                const SizedBox(height: 4),
                              ],
                              Text(
                                c.title,
                                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800, height: 1.2),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        SizedBox(width: 34, height: 34, child: SaveButton(campaignId: c.id, onImage: false, size: 19)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child:
                              c.hasPrice
                                  ? Text.rich(
                                    TextSpan(
                                      children: [
                                        TextSpan(
                                          text: formatPrice(c.newPrice!),
                                          style: TextStyle(color: AppColors.brand, fontWeight: FontWeight.w800, fontSize: 16),
                                        ),
                                        const TextSpan(text: '  '),
                                        TextSpan(
                                          text: formatPrice(c.oldPrice!),
                                          style: TextStyle(color: AppColors.inkSoft, decoration: TextDecoration.lineThrough, fontSize: 12),
                                        ),
                                      ],
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  )
                                  : const SizedBox.shrink(),
                        ),
                        const SizedBox(width: 8),
                        _EndsInTag(endsAt: c.endsAt, live: c.isFlash),
                      ],
                    ),
                    if (c.hasStock) ...[const SizedBox(height: 8), StockBar(campaign: c, dense: true)],
                    if (showShop) ...[const SizedBox(height: 10), _ShopLine(shop: c.shop, avatarRadius: 9)],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Liste satırı için küçük "Son 3 gün" / canlı geri sayım etiketi
class _EndsInTag extends StatelessWidget {
  const _EndsInTag({required this.endsAt, this.live = false});

  final DateTime endsAt;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final urgent = live || isEndingSoon(endsAt);
    final color = live ? AppColors.flash : (urgent ? AppColors.urgent : AppColors.inkSoft);
    final style = TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w800);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: urgent ? color.withValues(alpha: 0.12) : AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(live ? LucideIcons.timer : LucideIcons.clock, size: 12, color: color),
          const SizedBox(width: 3),
          live ? LiveCountdown(endsAt: endsAt, style: style) : Text(endsInLabel(endsAt), style: style),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Şerit kartları (yatay kaydırma): bitmek üzere / öne çıkan / anlık fırsat
// ---------------------------------------------------------------------------

class EndingSoonCard extends ConsumerWidget {
  const EndingSoonCard({super.key, required this.campaign, this.width = 220});

  final Campaign campaign;
  final double width;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = campaign;
    return SizedBox(
      width: width,
      child: Pressable(
        onTap: () => _openCampaign(context, ref, c),
        child: Container(
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(AppRadius.lg), boxShadow: kSoftShadow),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 112,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    AppNetworkImage(url: c.image?.url, placeholderIcon: categoryIcon(c.shop.category)),
                    if (c.featured != null)
                      Positioned(left: 8, top: 8, child: FeaturedPill(label: c.featured!.label, sponsored: c.featured!.isSponsored))
                    else if (c.discountPercent != null)
                      Positioned(left: 8, top: 8, child: DiscountBadge(percent: c.discountPercent!)),
                    Positioned(right: 6, top: 6, child: SaveButton(campaignId: c.id, size: 17)),
                    Positioned(left: 8, bottom: 8, child: EndsInChip(endsAt: c.endsAt, live: c.isFlash)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 9, 12, 11),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            c.shop.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: AppColors.inkSoft, fontSize: 12.5),
                          ),
                        ),
                        if (c.shop.isVerified) ...[const SizedBox(width: 3), const VerifiedBadge(size: 13)],
                      ],
                    ),
                    if (c.hasPrice) ...[
                      const SizedBox(height: 2),
                      Text(formatPrice(c.newPrice!), style: TextStyle(color: AppColors.brand, fontWeight: FontWeight.w900)),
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

/// Anlık fırsat kartı: canlı geri sayım + stok çubuğu
class FlashDealCard extends ConsumerWidget {
  const FlashDealCard({super.key, required this.campaign});

  final Campaign campaign;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = campaign;
    return SizedBox(
      width: 250,
      child: Pressable(
        onTap: () => _openCampaign(context, ref, c),
        child: Container(
          padding: const EdgeInsets.all(1.6),
          decoration: BoxDecoration(
            gradient: AppColors.flashGradient,
            borderRadius: BorderRadius.circular(AppRadius.lg + 2),
            boxShadow: kSoftShadow,
          ),
          child: Container(
            decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(AppRadius.lg)),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 108,
                  width: double.infinity,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      AppNetworkImage(url: c.image?.url, placeholderIcon: categoryIcon(c.shop.category)),
                      if (c.discountPercent != null) Positioned(left: 8, top: 8, child: DiscountBadge(percent: c.discountPercent!)),
                      Positioned(right: 6, top: 6, child: SaveButton(campaignId: c.id, size: 17)),
                      Positioned(left: 8, bottom: 8, child: EndsInChip(endsAt: c.endsAt, live: true)),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 9, 12, 11),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              c.shop.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: AppColors.inkSoft, fontSize: 12.5),
                            ),
                          ),
                          if (c.hasPrice)
                            Text(formatPrice(c.newPrice!), style: TextStyle(color: AppColors.brand, fontWeight: FontWeight.w900)),
                        ],
                      ),
                      if (c.hasStock) ...[const SizedBox(height: 8), StockBar(campaign: c, dense: true)],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Yükleniyor iskeletleri (tek parıltı animasyonu)
// ---------------------------------------------------------------------------

class CampaignCardSkeleton extends StatelessWidget {
  const CampaignCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(AppRadius.xl)),
      clipBehavior: Clip.antiAlias,
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(aspectRatio: 16 / 10, child: Skeleton(radius: 0)),
          Padding(
            padding: EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Skeleton(width: 230, height: 18),
                SizedBox(height: 10),
                Skeleton(width: 120, height: 24),
                SizedBox(height: 16),
                Row(children: [Skeleton(width: 24, height: 24, radius: 12), SizedBox(width: 8), Skeleton(width: 140, height: 12)]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class CampaignListTileSkeleton extends StatelessWidget {
  const CampaignListTileSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(AppRadius.lg)),
      child: const Row(
        children: [
          Skeleton(width: 100, height: 100, radius: AppRadius.md),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Skeleton(height: 15),
                SizedBox(height: 8),
                Skeleton(width: 120, height: 15),
                SizedBox(height: 18),
                Skeleton(width: 90, height: 18),
                SizedBox(height: 12),
                Skeleton(width: 150, height: 11),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Yatay şerit iskeleti
class StripSkeleton extends StatelessWidget {
  const StripSkeleton({super.key, this.height = 200, this.width = 220});

  final double height;
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Shimmer(
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: 3,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: (_, _) => Skeleton(width: width, height: height - 10, radius: AppRadius.lg),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Filtre bileşenleri (kampanya akışı ve esnaf listesi ortak kullanır)
// ---------------------------------------------------------------------------

class DistrictSelectorButton extends ConsumerWidget {
  const DistrictSelectorButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final district = ref.watch(campaignFilterProvider.select((f) => f.district));
    final label = district == null ? 'Tüm Hatay' : ref.watch(metaProvider.select((m) => m.districtLabel(district)));
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.md),
      onTap: () => showDistrictPicker(context, ref),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(gradient: AppColors.brandGradient, borderRadius: BorderRadius.circular(AppRadius.sm)),
              child: const Icon(LucideIcons.mapPin, color: Colors.white, size: 21),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Konumun', maxLines: 1, style: TextStyle(fontSize: 11.5, color: AppColors.inkSoft, fontWeight: FontWeight.w600)),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          label,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.ink),
                        ),
                      ),
                      Icon(LucideIcons.chevronDown, color: AppColors.ink),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showDistrictPicker(BuildContext context, WidgetRef ref) {
  final meta = ref.read(metaProvider);
  final current = ref.read(campaignFilterProvider).district;

  Widget chip(BuildContext ctx, String? key, String label) {
    final selected = current == key;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      labelStyle: TextStyle(fontWeight: FontWeight.w800, color: selected ? AppColors.surface : AppColors.ink),
      onSelected: (_) {
        Haptics.selection();
        ref.read(campaignFilterProvider.notifier).setDistrict(key);
        Navigator.pop(ctx);
      },
    );
  }

  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    // Varsayılan panel ekranın yarısıyla sınırlı; 16 ilçe sığmadığı için uzamasına izin ver
    isScrollControlled: true,
    useSafeArea: true,
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
    builder:
        (ctx) => SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.paddingOf(ctx).bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Hangi ilçedesin?', style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 4),
              Text('Seçtiğin ilçedeki kampanyaları gösterelim', style: TextStyle(color: AppColors.inkSoft)),
              const SizedBox(height: 18),
              Wrap(
                spacing: 8,
                runSpacing: 10,
                children: [chip(ctx, null, 'Tüm Hatay'), for (final d in meta.districts) chip(ctx, d.key, d.label)],
              ),
            ],
          ),
        ),
  );
}

/// İkonlu kategori çipleri (yatay kaydırma)
class CategoryChipBar extends ConsumerWidget {
  const CategoryChipBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(campaignFilterProvider.select((f) => f.category));
    final categories = ref.watch(metaProvider.select((m) => m.categories));
    final notifier = ref.read(campaignFilterProvider.notifier);

    Widget chip(String? key, String label, IconData icon) {
      final isSelected = selected == key;
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Material(
          color: isSelected ? AppColors.ink : AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            side: BorderSide(color: isSelected ? AppColors.ink : AppColors.line),
          ),
          child: InkWell(
            customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
            onTap: () {
              Haptics.selection();
              if (key != null) ref.read(categoryInterestsProvider).bump(key);
              notifier.setCategory(isSelected && key != null ? null : key);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 18, color: isSelected ? AppColors.surface : AppColors.brand),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: isSelected ? AppColors.surface : AppColors.ink),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: 42,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [chip(null, 'Tümü', LucideIcons.layoutGrid), for (final c in categories) chip(c.key, c.label, categoryIcon(c.key))],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// İşletme iletişim kartı (kampanya detayı + esnaf profili)
// ---------------------------------------------------------------------------

class ShopContactCard extends ConsumerWidget {
  const ShopContactCard({super.key, required this.shop, this.showProfileButton = true, this.showActions = true, this.whatsappText});

  final PublicShop shop;
  final bool showProfileButton;
  final bool showActions;
  final String? whatsappText;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final districtLabel = ref.watch(metaProvider.select((m) => m.districtLabel(shop.district)));
    final categoryLabel = ref.watch(metaProvider.select((m) => m.categoryLabel(shop.category)));
    final theme = Theme.of(context);
    final parts = [shop.address, if (shop.neighborhood != null && !shop.address.contains(shop.neighborhood!)) shop.neighborhood!];
    final fullAddress = '${parts.join(', ')}, $districtLabel / Hatay';

    Widget infoRow(IconData icon, String text, {Widget? trailing}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: AppColors.surfaceAlt, borderRadius: BorderRadius.circular(AppRadius.sm)),
            child: Icon(icon, size: 18, color: AppColors.inkSoft),
          ),
          const SizedBox(width: 12),
          Expanded(child: Padding(padding: const EdgeInsets.only(top: 7), child: Text(text, style: theme.textTheme.bodyMedium))),
          if (trailing != null) trailing,
        ],
      ),
    );

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.line),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  onTap: showProfileButton ? () => context.push('/shop/${shop.id}') : null,
                  child: Row(
                    children: [
                      ShopAvatar(logoUrl: shop.logoUrl, radius: 26),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(child: Text(shop.name, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
                                if (shop.isVerified) ...[const SizedBox(width: 4), const VerifiedBadge(size: 18)],
                              ],
                            ),
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                Flexible(child: Text(categoryLabel, style: theme.textTheme.bodySmall?.copyWith(color: AppColors.inkSoft))),
                                if (shop.hasLocation) ...[const SizedBox(width: 8), DistanceLabel(lat: shop.lat, lng: shop.lng)],
                              ],
                            ),
                            if (shop.liveNote != null) ...[const SizedBox(height: 6), LiveNoteBadge(note: shop.liveNote!, compact: true)],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FollowButton(shopId: shop.id, compact: true),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(),
          const SizedBox(height: 6),
          infoRow(
            LucideIcons.mapPin,
            fullAddress,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (shop.hasLocation)
                  IconButton(
                    tooltip: 'Yol tarifi',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(LucideIcons.route, size: 20, color: AppColors.info),
                    onPressed: () => openShopDirections(context, ref, shopId: shop.id, lat: shop.lat!, lng: shop.lng!, label: shop.name),
                  ),
                IconButton(
                  tooltip: 'Adresi kopyala',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(LucideIcons.copy, size: 18, color: AppColors.inkSoft),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: fullAddress));
                    Haptics.selection();
                    if (context.mounted) showSnack(context, 'Adres kopyalandı');
                  },
                ),
              ],
            ),
          ),
          infoRow(LucideIcons.phone, formatPhone(shop.phone)),
          if (showActions) ...[
            const SizedBox(height: 12),
            ContactButtons(shopId: shop.id, phone: shop.phone, whatsapp: shop.whatsapp, whatsappText: whatsappText),
          ],
        ],
      ),
    );
  }
}

/// Ara + WhatsApp buton çifti. Dokunmalar esnafın istatistiklerine sayılır (kişi bilgisi tutulmaz;
/// satış olarak raporlanmaz, "dokunma" olarak gösterilir).
class ContactButtons extends ConsumerWidget {
  const ContactButtons({super.key, required this.shopId, required this.phone, this.campaignId, this.whatsapp, this.whatsappText});

  final String shopId;
  final String? campaignId;
  final String phone;
  final String? whatsapp;
  final String? whatsappText;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void track(String type) => ref.read(engagementRepositoryProvider).track(type, shopId: shopId, campaignId: campaignId);
    final showWhatsapp = ref.watch(metaProvider.select((m) => m.flag(Flags.whatsappContact)));

    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppColors.ink, foregroundColor: AppColors.surface),
            onPressed: () {
              Haptics.light();
              track('call');
              callPhone(context, phone);
            },
            icon: const Icon(LucideIcons.phone),
            label: const Text('Ara'),
          ),
        ),
        if (whatsapp != null && showWhatsapp) ...[
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: AppColors.pistachio),
              onPressed: () {
                Haptics.light();
                track('whatsapp');
                openWhatsApp(context, whatsapp!, text: whatsappText);
              },
              icon: const Icon(LucideIcons.messageCircle),
              label: const Text('WhatsApp'),
            ),
          ),
        ],
      ],
    );
  }
}

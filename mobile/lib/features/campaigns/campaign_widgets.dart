import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/app_theme.dart';
import '../../core/models/models.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/launchers.dart';
import '../../core/widgets/common.dart';
import '../engagement/engagement.dart';
import '../meta/meta.dart';
import 'campaign_providers.dart';

String campaignHeroTag(String id) => 'campaign-image-$id';

// ---------------------------------------------------------------------------
// Fiyat / indirim / süre rozetleri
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
            style: (large ? theme.textTheme.headlineMedium : theme.textTheme.titleLarge)
                ?.copyWith(color: AppColors.brand, fontWeight: FontWeight.w900, letterSpacing: -0.5),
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

class DiscountBadge extends StatelessWidget {
  const DiscountBadge({super.key, required this.percent, this.large = false});

  final int percent;
  final bool large;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: large ? 14 : 10, vertical: large ? 7 : 5),
      decoration: BoxDecoration(
        color: AppColors.brand,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2))],
      ),
      child: Text(
        '%$percent İNDİRİM',
        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: large ? 14 : 11, letterSpacing: 0.3),
      ),
    );
  }
}

class EndsInChip extends StatelessWidget {
  const EndsInChip({super.key, required this.endsAt});

  final DateTime endsAt;

  @override
  Widget build(BuildContext context) {
    final urgent = isEndingSoon(endsAt);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: urgent ? AppColors.urgent : Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.schedule_rounded, size: 14, color: urgent ? Colors.white : AppColors.ink),
          const SizedBox(width: 4),
          Text(
            endsInLabel(endsAt),
            style: TextStyle(color: urgent ? Colors.white : AppColors.ink, fontSize: 12, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

/// İşletme adı + ilçe satırı (kartların altında)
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
        const SizedBox(width: 8),
        const Icon(Icons.location_on_rounded, size: 13, color: AppColors.inkSoft),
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
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Kampanya kartı (büyük fotoğraf)
// ---------------------------------------------------------------------------

class CampaignCard extends StatelessWidget {
  const CampaignCard({super.key, required this.campaign});

  final Campaign campaign;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: kSoftShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => context.push('/campaign/${campaign.id}'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 16 / 10,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Hero(
                      tag: campaignHeroTag(campaign.id),
                      child: AppNetworkImage(url: campaign.image?.url, placeholderIcon: categoryIcon(campaign.shop.category)),
                    ),
                    if (campaign.discountPercent != null)
                      Positioned(top: 12, left: 12, child: DiscountBadge(percent: campaign.discountPercent!)),
                    Positioned(top: 12, right: 12, child: EndsInChip(endsAt: campaign.endsAt)),
                    if (campaign.featured != null)
                      Positioned(
                        left: 12,
                        bottom: 12,
                        child: FeaturedPill(label: campaign.featured!.label, sponsored: campaign.featured!.isSponsored),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      campaign.title,
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, height: 1.25),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (campaign.hasPrice) ...[const SizedBox(height: 6), PriceRow(campaign: campaign)],
                    const SizedBox(height: 12),
                    const Divider(),
                    const SizedBox(height: 10),
                    _ShopLine(shop: campaign.shop),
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
// Liste satırı (kompakt)
// ---------------------------------------------------------------------------

class CampaignListTile extends StatelessWidget {
  const CampaignListTile({super.key, required this.campaign, this.showShop = true});

  final Campaign campaign;
  final bool showShop;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md + 2),
        border: Border.all(color: AppColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => context.push('/campaign/${campaign.id}'),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  child: SizedBox(
                    width: 96,
                    height: 96,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Hero(
                          tag: campaignHeroTag(campaign.id),
                          child: AppNetworkImage(url: campaign.image?.url, placeholderIcon: categoryIcon(campaign.shop.category)),
                        ),
                        if (campaign.discountPercent != null)
                          Positioned(
                            left: 6,
                            top: 6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(color: AppColors.brand, borderRadius: BorderRadius.circular(AppRadius.pill)),
                              child: Text('%${campaign.discountPercent}',
                                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900)),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 96),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        if (campaign.featured != null) ...[
                          FeaturedPill(label: campaign.featured!.label, sponsored: campaign.featured!.isSponsored),
                          const SizedBox(height: 4),
                        ],
                        Text(
                          campaign.title,
                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800, height: 1.2),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 6),
                        // Fiyat solda, kalan süre etiketi sağda
                        Row(
                          children: [
                            Expanded(
                              child: campaign.hasPrice
                                  ? Text.rich(
                                      TextSpan(children: [
                                        TextSpan(
                                          text: formatPrice(campaign.newPrice!),
                                          style: const TextStyle(color: AppColors.brand, fontWeight: FontWeight.w900, fontSize: 16),
                                        ),
                                        const TextSpan(text: '  '),
                                        TextSpan(
                                          text: formatPrice(campaign.oldPrice!),
                                          style: const TextStyle(color: AppColors.inkSoft, decoration: TextDecoration.lineThrough, fontSize: 12),
                                        ),
                                      ]),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    )
                                  : const SizedBox.shrink(),
                            ),
                            const SizedBox(width: 8),
                            _EndsInTag(endsAt: campaign.endsAt),
                          ],
                        ),
                        // İşletme satırı artık tüm genişliği kullanır
                        if (showShop) ...[
                          const SizedBox(height: 10),
                          _ShopLine(shop: campaign.shop, avatarRadius: 9),
                        ],
                      ],
                    ),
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

/// Liste satırı için küçük "Son 3 gün" etiketi
class _EndsInTag extends StatelessWidget {
  const _EndsInTag({required this.endsAt});

  final DateTime endsAt;

  @override
  Widget build(BuildContext context) {
    final urgent = isEndingSoon(endsAt);
    final color = urgent ? AppColors.urgent : AppColors.inkSoft;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: urgent ? AppColors.urgent.withValues(alpha: 0.12) : AppColors.brandSoft,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.schedule_rounded, size: 12, color: color),
          const SizedBox(width: 3),
          Text(endsInLabel(endsAt), style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// "Son fırsatlar" şeridi kartı (yatay kaydırma)
// ---------------------------------------------------------------------------

class EndingSoonCard extends StatelessWidget {
  const EndingSoonCard({super.key, required this.campaign});

  final Campaign campaign;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 220,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          boxShadow: kSoftShadow,
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => context.push('/campaign/${campaign.id}'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 104,
                  width: double.infinity,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      AppNetworkImage(url: campaign.image?.url, placeholderIcon: categoryIcon(campaign.shop.category)),
                      Positioned(left: 8, bottom: 8, child: EndsInChip(endsAt: campaign.endsAt)),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(campaign.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(
                        campaign.hasPrice ? formatPrice(campaign.newPrice!) : campaign.shop.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: campaign.hasPrice ? AppColors.brand : AppColors.inkSoft,
                          fontWeight: campaign.hasPrice ? FontWeight.w900 : FontWeight.w600,
                        ),
                      ),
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
// Yükleniyor iskeleti
// ---------------------------------------------------------------------------

class CampaignCardSkeleton extends StatelessWidget {
  const CampaignCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(AppRadius.lg)),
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
                Skeleton(width: 220, height: 18),
                SizedBox(height: 10),
                Skeleton(width: 110, height: 22),
                SizedBox(height: 16),
                Skeleton(width: 160, height: 12),
              ],
            ),
          ),
        ],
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
    final meta = ref.watch(metaProvider);
    final label = district == null ? 'Tüm Hatay' : meta.districtLabel(district);
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.md),
      onTap: () => showDistrictPicker(context, ref),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: const BoxDecoration(color: AppColors.brandSoft, shape: BoxShape.circle),
              child: const Icon(Icons.location_on_rounded, color: AppColors.ink, size: 20),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Konum', maxLines: 1, style: TextStyle(fontSize: 11, color: AppColors.inkSoft, fontWeight: FontWeight.w600)),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(label,
                            overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: AppColors.ink)),
                      ),
                      const Icon(Icons.keyboard_arrow_down_rounded, color: AppColors.ink),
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
      labelStyle: TextStyle(fontWeight: FontWeight.w800, color: selected ? Colors.white : AppColors.ink),
      onSelected: (_) {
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
    builder: (ctx) => SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.paddingOf(ctx).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Hangi ilçedesin?', style: Theme.of(ctx).textTheme.titleLarge),
          const SizedBox(height: 4),
          const Text('Seçtiğin ilçedeki kampanyaları gösterelim', style: TextStyle(color: AppColors.inkSoft)),
          const SizedBox(height: 18),
          Wrap(
            spacing: 8,
            runSpacing: 10,
            children: [
              chip(ctx, null, 'Tüm Hatay'),
              for (final d in meta.districts) chip(ctx, d.key, d.label),
            ],
          ),
        ],
      ),
    ),
  );
}

/// İkonlu kategori kutucukları (yatay kaydırma)
class CategoryChipBar extends ConsumerWidget {
  const CategoryChipBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(campaignFilterProvider.select((f) => f.category));
    final meta = ref.watch(metaProvider);
    final notifier = ref.read(campaignFilterProvider.notifier);

    Widget tile(String? key, String label, IconData icon) {
      final isSelected = selected == key;
      return Padding(
        padding: const EdgeInsets.only(right: 10),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: () => notifier.setCategory(isSelected && key != null ? null : key),
          child: SizedBox(
            width: 74,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    color: isSelected ? AppColors.ink : AppColors.surface,
                    borderRadius: BorderRadius.circular(AppRadius.md + 2),
                    border: Border.all(color: isSelected ? AppColors.ink : AppColors.line),
                    boxShadow: isSelected ? kSoftShadow : null,
                  ),
                  child: Icon(icon, color: isSelected ? Colors.white : AppColors.ink, size: 26),
                ),
                const SizedBox(height: 6),
                Flexible(
                  child: Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.15,
                    fontWeight: isSelected ? FontWeight.w900 : FontWeight.w700,
                    color: isSelected ? AppColors.ink : AppColors.inkSoft,
                  ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: 116,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          tile(null, 'Tümü', Icons.apps_rounded),
          // "Gıda / Market" → "Gıda" + "Market" iki satır görünür
          for (final c in meta.categories) tile(c.key, c.label.replaceAll(' / ', '\n'), categoryIcon(c.key)),
        ],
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
    final meta = ref.watch(metaProvider);
    final theme = Theme.of(context);
    final parts = [shop.address, if (shop.neighborhood != null && !shop.address.contains(shop.neighborhood!)) shop.neighborhood!];
    final fullAddress = '${parts.join(', ')}, ${meta.districtLabel(shop.district)} / Hatay';

    Widget infoRow(IconData icon, String text, {Widget? trailing}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(color: AppColors.cream, borderRadius: BorderRadius.circular(AppRadius.sm)),
                child: Icon(icon, size: 18, color: AppColors.inkSoft),
              ),
              const SizedBox(width: 12),
              Expanded(child: Padding(padding: const EdgeInsets.only(top: 6), child: Text(text, style: theme.textTheme.bodyMedium))),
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
          InkWell(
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
                          Flexible(child: Text(shop.name, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900))),
                          if (shop.isVerified) ...[const SizedBox(width: 4), const VerifiedBadge(size: 18)],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(meta.categoryLabel(shop.category), style: theme.textTheme.bodySmall?.copyWith(color: AppColors.inkSoft)),
                    ],
                  ),
                ),
                if (showProfileButton) const Icon(Icons.chevron_right_rounded, color: AppColors.inkSoft),
              ],
            ),
          ),
          const SizedBox(height: 10),
          const Divider(),
          const SizedBox(height: 6),
          infoRow(
            Icons.place_rounded,
            fullAddress,
            trailing: IconButton(
              tooltip: 'Adresi kopyala',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.copy_rounded, size: 18, color: AppColors.inkSoft),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: fullAddress));
                if (context.mounted) showSnack(context, 'Adres kopyalandı');
              },
            ),
          ),
          infoRow(Icons.call_rounded, formatPhone(shop.phone)),
          if (showActions) ...[
            const SizedBox(height: 12),
            ContactButtons(shopId: shop.id, phone: shop.phone, whatsapp: shop.whatsapp, whatsappText: whatsappText),
          ],
        ],
      ),
    );
  }
}

/// Ara + WhatsApp buton çifti. Tıklamalar esnafın istatistiklerine sayılır (kişi bilgisi tutulmaz).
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
            onPressed: () {
              track('call');
              callPhone(context, phone);
            },
            icon: const Icon(Icons.call_rounded),
            label: const Text('Ara'),
          ),
        ),
        if (whatsapp != null && showWhatsapp) ...[
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: AppColors.pistachio),
              onPressed: () {
                track('whatsapp');
                openWhatsApp(context, whatsapp!, text: whatsappText);
              },
              icon: const Icon(Icons.chat_rounded),
              label: const Text('WhatsApp'),
            ),
          ),
        ],
      ],
    );
  }
}

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/app_theme.dart';
import '../../core/network/api_exception.dart';
import '../../core/widgets/common.dart';
import '../../core/navigation/navigation.dart';
import '../campaigns/campaign_providers.dart';
import '../campaigns/campaign_widgets.dart';
import '../meta/meta.dart';
import 'discovery_providers.dart';
import 'permissions.dart';

// ===========================================================================
// Favoriler: kaydedilen kampanyalar + takip edilen işletmeler (cihazda; üyelik gerekmez)
// ===========================================================================

class FavoritesScreen extends ConsumerWidget {
  const FavoritesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showAlerts = ref.watch(metaProvider.select((m) => m.flag(Flags.dealAlerts)));
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Favorilerim'),
          actions: [
            if (showAlerts)
              TextButton.icon(
                onPressed: () => context.push('/alerts'),
                icon: const Icon(LucideIcons.bellRing, size: 20),
                label: const Text('Alarmlar'),
              ),
            const SizedBox(width: 8),
          ],
          bottom: const PillTabBar(tabs: ['Kaydedilenler', 'Takip ettiklerim']),
        ),
        body: const TabBarView(children: [_SavedTab(), _FollowsTab()]),
      ),
    );
  }
}

class _SavedTab extends ConsumerWidget {
  const _SavedTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ids = ref.watch(savedCampaignsProvider);
    if (ids.isEmpty) {
      return EmptyView(
        icon: LucideIcons.heart,
        title: 'Henüz kaydettiğin kampanya yok',
        subtitle: 'Beğendiğin kampanyalardaki kalbe dokun; burada toplansın.',
        action: OutlinedButton(onPressed: () => context.go('/'), child: const Text('Kampanyalara göz at')),
      );
    }
    final async = ref.watch(savedCampaignsDataProvider);
    return RefreshIndicator(
      onRefresh: () => ref.refresh(savedCampaignsDataProvider.future),
      child: async.when(
        loading:
            () => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Shimmer(
                  child: Column(
                    children: [
                      for (var i = 0; i < 4; i++) ...[if (i > 0) const SizedBox(height: 10), const CampaignListTileSkeleton()],
                    ],
                  ),
                ),
              ],
            ),
        error:
            (e, _) => ListView(
              children: [
                const SizedBox(height: 60),
                ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(savedCampaignsDataProvider)),
              ],
            ),
        data: (items) {
          // Kaldırılanlar anında listeden düşer (yeniden istek atılmaz)
          final visible = items.where((c) => ids.contains(c.id)).toList();
          if (visible.isEmpty) {
            return ListView(
              children: const [
                SizedBox(height: 60),
                EmptyView(
                  icon: LucideIcons.history,
                  title: 'Kaydettiğin kampanyaların süresi doldu',
                  subtitle: 'Süresi dolan kampanyalar listeden otomatik kaldırılır.',
                ),
              ],
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            itemCount: visible.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (_, i) => CampaignListTile(key: ValueKey(visible[i].id), campaign: visible[i]),
          );
        },
      ),
    );
  }
}

class _FollowsTab extends ConsumerWidget {
  const _FollowsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final followed = ref.watch(followsProvider);
    if (followed.isEmpty) {
      return EmptyView(
        icon: LucideIcons.store,
        title: 'Henüz takip ettiğin işletme yok',
        subtitle: 'Sevdiğin esnafı takip et, yeni kampanyalarında ilk sen haberdar ol.',
        action: OutlinedButton(onPressed: () => context.go('/shops'), child: const Text('Esnaflara göz at')),
      );
    }
    final async = ref.watch(myFollowsProvider);
    return RefreshIndicator(
      onRefresh: () => ref.refresh(myFollowsProvider.future),
      child: async.when(
        loading:
            () => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Shimmer(
                  child: Column(
                    children: [
                      for (var i = 0; i < 4; i++) ...[
                        if (i > 0) const SizedBox(height: 10),
                        const Skeleton(height: 76, radius: AppRadius.lg),
                      ],
                    ],
                  ),
                ),
              ],
            ),
        error:
            (e, _) => ListView(
              children: [
                const SizedBox(height: 60),
                ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(myFollowsProvider)),
              ],
            ),
        data: (shops) {
          // Takipten çıkarılan anında kaybolmasın: yanlışlıkla dokunulduysa geri alınabilsin diye liste sabit kalır
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            itemCount: shops.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (_, i) {
              final s = shops[i];
              final count = s.activeCampaignCount ?? 0;
              return Pressable(
                key: ValueKey(s.id),
                onTap: () => context.push('/shop/${s.id}'),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    border: Border.all(color: AppColors.line),
                  ),
                  child: Row(
                    children: [
                      ShopAvatar(logoUrl: s.logoUrl, radius: 26),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    s.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w800),
                                  ),
                                ),
                                if (s.isVerified) ...[const SizedBox(width: 4), const VerifiedBadge(size: 15)],
                              ],
                            ),
                            const SizedBox(height: 4),
                            AppPill(
                              small: true,
                              icon: LucideIcons.tag,
                              label: count == 0 ? 'Şu an kampanya yok' : '$count aktif kampanya',
                              color: count == 0 ? AppColors.inkSoft : AppColors.pistachio,
                            ),
                          ],
                        ),
                      ),
                      FollowButton(shopId: s.id, compact: true),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

// ===========================================================================
// Fırsat alarmları
// ===========================================================================

class AlertsScreen extends ConsumerWidget {
  const AlertsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(dealAlertsProvider);
    final cap = ref.watch(metaProvider.select((m) => m.alertDailyCap));
    return Scaffold(
      appBar: AppBar(leading: const AppBackButton(fallback: '/favorites'), title: const Text('Fırsat alarmlarım')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showAlertEditor(context),
        icon: const Icon(LucideIcons.bellPlus),
        label: const Text('Alarm kur'),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(dealAlertsProvider.future),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: AppColors.brandSoft, borderRadius: BorderRadius.circular(AppRadius.lg)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(LucideIcons.bellRing, color: AppColors.brand),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Sadece ilgilendiğin fırsatlar için bildirim gelir. Spam yok: günde en fazla $cap bildirim, '
                      'bir işletmeden de günde en fazla birkaç tane.',
                      style: TextStyle(height: 1.4, color: AppColors.ink),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            ...async.when<List<Widget>>(
              loading:
                  () => [
                    Shimmer(
                      child: Column(
                        children: [
                          for (var i = 0; i < 3; i++) ...[
                            if (i > 0) const SizedBox(height: 10),
                            const Skeleton(height: 72, radius: AppRadius.lg),
                          ],
                        ],
                      ),
                    ),
                  ],
              error: (e, _) => [ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(dealAlertsProvider))],
              data:
                  (alerts) =>
                      alerts.isEmpty
                          ? [
                            const SizedBox(height: 30),
                            const EmptyView(
                              icon: LucideIcons.bell,
                              title: 'Henüz alarm kurmadın',
                              subtitle: 'Ör. "Antakya\'da kafe kampanyaları" veya "Giyimde %30 ve üzeri indirim".',
                            ),
                          ]
                          : [for (final a in alerts) Padding(padding: const EdgeInsets.only(bottom: 10), child: _AlertTile(alert: a))],
            ),
          ],
        ),
      ),
    );
  }
}

class _AlertTile extends ConsumerWidget {
  const _AlertTile({required this.alert});

  final DealAlert alert;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final meta = ref.watch(metaProvider);
    final (icon, color, gradient) = switch (alert.kind) {
      DealAlertKind.follows => (LucideIcons.store, AppColors.info, null),
      DealAlertKind.flash => (LucideIcons.zap, AppColors.flash, AppColors.flashGradient),
      _ => (LucideIcons.tag, AppColors.brand, null),
    };
    final title = switch (alert.kind) {
      DealAlertKind.follows => 'Takip ettiğim işletmeler',
      DealAlertKind.flash => alert.category == null ? 'Anlık fırsatlar' : '${meta.categoryLabel(alert.category)} · anlık fırsatlar',
      _ => [
        alert.category == null ? 'Tüm kategoriler' : meta.categoryLabel(alert.category),
        if (alert.minDiscount != null && alert.minDiscount! > 0) '%${alert.minDiscount} ve üzeri indirim',
      ].join(' · '),
    };
    final subtitle =
        alert.kind == DealAlertKind.follows
            ? 'Yeni kampanya paylaştıklarında'
            : (alert.district == null ? 'Tüm ilçeler' : meta.districtLabel(alert.district));

    Future<void> run(Future<void> Function() action) async {
      try {
        await action();
      } catch (e) {
        if (context.mounted) showSnack(context, ApiException.from(e).message, error: true);
      }
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              gradient: gradient,
              color: gradient == null ? color.withValues(alpha: 0.12) : null,
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Icon(icon, color: gradient == null ? color : Colors.white),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(subtitle, style: TextStyle(color: AppColors.inkSoft, fontSize: 13)),
              ],
            ),
          ),
          Switch(
            value: alert.isActive,
            onChanged: (v) {
              Haptics.selection();
              run(() => ref.read(dealAlertsProvider.notifier).setActive(alert, v));
            },
          ),
          PopupMenuButton<String>(
            icon: Icon(LucideIcons.ellipsisVertical, color: AppColors.inkSoft),
            onSelected: (v) {
              if (v == 'edit') showAlertEditor(context, initial: alert);
              if (v == 'delete') run(() => ref.read(dealAlertsProvider.notifier).remove(alert.id));
            },
            itemBuilder:
                (_) => [
                  if (alert.kind != DealAlertKind.follows) const PopupMenuItem(value: 'edit', child: Text('Düzenle')),
                  const PopupMenuItem(value: 'delete', child: Text('Sil')),
                ],
          ),
        ],
      ),
    );
  }
}

/// Alarm oluştur / düzenle
Future<void> showAlertEditor(BuildContext context, {DealAlert? initial}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _AlertEditor(initial: initial),
  );
}

class _AlertEditor extends ConsumerStatefulWidget {
  const _AlertEditor({this.initial});

  final DealAlert? initial;

  @override
  ConsumerState<_AlertEditor> createState() => _AlertEditorState();
}

class _AlertEditorState extends ConsumerState<_AlertEditor> {
  late String _kind = widget.initial?.kind ?? DealAlertKind.category;
  // Yeni alarmda varsayılan: ana sayfada seçili ilçe
  late String? _district = widget.initial != null ? widget.initial!.district : ref.read(campaignFilterProvider).district;
  late String? _category = widget.initial?.category;
  late int _minDiscount = widget.initial?.minDiscount ?? 0;
  bool _busy = false;

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await ref.read(dealAlertsProvider.notifier).save({
        if (widget.initial != null) 'id': widget.initial!.id,
        if (widget.initial == null) 'kind': _kind,
        'district': _district,
        'category': _category,
        if (_kind == DealAlertKind.category) 'minDiscount': _minDiscount == 0 ? null : _minDiscount,
      });
      Haptics.light();
      if (mounted) await ensureNotificationPermission(context);
      if (mounted) {
        Navigator.pop(context);
        showSnack(context, widget.initial == null ? 'Alarm kuruldu' : 'Alarm güncellendi');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showSnack(context, ApiException.from(e).message, error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = ref.watch(metaProvider);
    final showFlash = meta.flag(Flags.flashDeals);
    InputDecoration deco(String label) => InputDecoration(labelText: label);

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom + MediaQuery.paddingOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.initial == null ? 'Fırsat alarmı kur' : 'Alarmı düzenle', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          if (widget.initial == null && showFlash) ...[
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: DealAlertKind.category, icon: Icon(LucideIcons.tag), label: Text('Kampanyalar')),
                ButtonSegment(value: DealAlertKind.flash, icon: Icon(LucideIcons.zap), label: Text('Anlık fırsatlar')),
              ],
              selected: {_kind},
              onSelectionChanged: (s) => setState(() => _kind = s.first),
            ),
            const SizedBox(height: 16),
          ],
          DropdownButtonFormField<String?>(
            initialValue: _district,
            decoration: deco('İlçe'),
            items: [
              const DropdownMenuItem(value: null, child: Text('Tüm ilçeler')),
              for (final d in meta.districts) DropdownMenuItem(value: d.key, child: Text(d.label)),
            ],
            onChanged: (v) => setState(() => _district = v),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String?>(
            initialValue: _category,
            decoration: deco('Kategori'),
            items: [
              const DropdownMenuItem(value: null, child: Text('Tüm kategoriler')),
              for (final c in meta.categories) DropdownMenuItem(value: c.key, child: Text(c.label)),
            ],
            onChanged: (v) => setState(() => _category = v),
          ),
          if (_kind == DealAlertKind.category) ...[
            const SizedBox(height: 16),
            Text('En az indirim', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.inkSoft)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final v in const [0, 10, 20, 30, 50])
                  ChoiceChip(
                    label: Text(v == 0 ? 'Hepsi' : '%$v+'),
                    selected: _minDiscount == v,
                    onSelected: (_) => setState(() => _minDiscount = v),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 20),
          BusyButton(busy: _busy, onPressed: _save, label: widget.initial == null ? 'Alarmı kur' : 'Kaydet', icon: LucideIcons.check),
        ],
      ),
    );
  }
}

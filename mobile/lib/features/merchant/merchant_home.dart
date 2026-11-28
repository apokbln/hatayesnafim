import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/app_theme.dart';
import '../../core/models/models.dart';
import '../../core/network/api_exception.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/launchers.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/double_back_exit.dart';
import '../account/account_screen.dart';
import '../auth/auth_controller.dart';
import '../home/home_content.dart';
import '../meta/meta.dart';
import 'merchant_providers.dart';

// ===========================================================================
// Esnaf paneli iskeleti (alt menü)
// ===========================================================================

class MerchantShell extends ConsumerStatefulWidget {
  const MerchantShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  ConsumerState<MerchantShell> createState() => _MerchantShellState();
}

/// Esnaf uygulamaya her geri döndüğünde işletme durumunu sunucudan tazeler:
/// admin askıya aldıysa, yeniden açtıysa veya aboneliği uzattıysa panel hemen güncellenir.
class _MerchantShellState extends ConsumerState<MerchantShell> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => ref.read(authControllerProvider.notifier).refreshMe());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shell = widget.shell;
    return DoubleBackToExit(
      shell: shell,
      child: Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.local_offer_outlined), selectedIcon: Icon(Icons.local_offer), label: 'Kampanyalarım'),
          NavigationDestination(icon: Icon(Icons.insights_outlined), selectedIcon: Icon(Icons.insights), label: 'İstatistik'),
          NavigationDestination(icon: Icon(Icons.storefront_outlined), selectedIcon: Icon(Icons.storefront), label: 'İşletmem'),
          NavigationDestination(icon: Icon(Icons.workspace_premium_outlined), selectedIcon: Icon(Icons.workspace_premium), label: 'Abonelik'),
        ],
      ),
      ),
    );
  }
}

/// Tüm esnaf sekmelerinde AppBar sağ üst menüsü
class MerchantMenuButton extends ConsumerWidget {
  const MerchantMenuButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopupMenuButton<String>(
      onSelected: (v) async {
        switch (v) {
          case 'customer':
            context.go('/');
          case 'refresh':
            await ref.read(authControllerProvider.notifier).refreshMe();
            ref.invalidate(myCampaignsProvider);
            ref.invalidate(merchantShopProvider);
            ref.invalidate(merchantSubscriptionProvider);
            ref.invalidate(merchantStatsProvider);
            ref.invalidate(homeContentProvider);
            unawaited(ref.read(metaProvider.notifier).load());
          case 'password':
            context.push('/change-password');
          case 'faq':
            context.push('/faq?audience=merchants');
          case 'privacy':
            context.push('/privacy-request');
          case 'delete':
            await showDeleteAccountDialog(context, ref);
          case 'logout':
            final ok = await confirmDialog(context, title: 'Çıkış yap', message: 'Hesabınızdan çıkış yapılsın mı?', confirmLabel: 'Çıkış yap');
            if (ok && context.mounted) {
              context.go('/');
              await ref.read(authControllerProvider.notifier).logout();
            }
        }
      },
      itemBuilder: (_) => [
        _menuItem('customer', Icons.visibility_outlined, 'Müşteri görünümü'),
        _menuItem('refresh', Icons.refresh, 'Yenile'),
        _menuItem('password', Icons.lock_outline, 'Şifre değiştir'),
        if (ref.read(metaProvider).flag(Flags.faq, audience: 'merchants')) _menuItem('faq', Icons.help_outline_rounded, 'Sık sorulan sorular'),
        if (ref.read(metaProvider).flag(Flags.privacyRequests, audience: 'merchants'))
          _menuItem('privacy', Icons.privacy_tip_outlined, 'Kişisel verilerim (KVKK)'),
        _menuItem('logout', Icons.logout, 'Çıkış yap'),
        _menuItem('delete', Icons.delete_forever_outlined, 'Hesabımı sil', color: AppColors.danger),
      ],
    );
  }
}

PopupMenuItem<String> _menuItem(String value, IconData icon, String label, {Color? color}) => PopupMenuItem<String>(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 20, color: color ?? AppColors.inkSoft),
          const SizedBox(width: 12),
          Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
        ],
      ),
    );

// ===========================================================================
// Onaylanmamış işletme durumu (Onay Bekliyor / Reddedildi / Askıda)
// ===========================================================================

class MerchantStatusView extends ConsumerStatefulWidget {
  const MerchantStatusView({super.key, required this.shop});

  final ShopSummary shop;

  @override
  ConsumerState<MerchantStatusView> createState() => _MerchantStatusViewState();
}

/// Onay beklerken durumu arka planda kontrol eder: 30 sn'de bir ve uygulamaya her geri dönüldüğünde.
/// Admin onayladığı anda AuthState güncellenir ve MyCampaignsScreen yönetim ekranına geçer.
class _MerchantStatusViewState extends ConsumerState<MerchantStatusView> {
  Timer? _poll;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 30), (_) => _check());
    _lifecycle = AppLifecycleListener(onResume: _check);
  }

  @override
  void dispose() {
    _poll?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  void _check() {
    if (widget.shop.status != ShopStatus.approved) {
      ref.read(authControllerProvider.notifier).refreshMe();
    }
  }

  @override
  Widget build(BuildContext context) {
    final shop = widget.shop;
    final meta = ref.watch(metaProvider);
    final (icon, color, title, body) = switch (shop.status) {
      ShopStatus.pending => (
          Icons.mark_email_read_outlined,
          AppColors.warning,
          'Hesap açma isteğiniz gönderildi',
          'İsteğiniz yönetici onayına sunuldu. Onaylandığında hesabınız aktif hale gelir, '
              'bu ekran kendiliğinden açılır ve ${meta.trialDays} gün ücretsiz deneme süreniz başlar.',
        ),
      ShopStatus.rejected => (
          Icons.error_outline,
          AppColors.danger,
          'Başvurunuz reddedildi',
          'Sebep: ${shop.statusReason ?? '-'}\n\nBilgilerinizi düzelttiğinizde başvurunuz otomatik olarak tekrar incelemeye alınır.',
        ),
      _ => (
          Icons.block,
          AppColors.danger,
          'İşletmeniz askıya alındı',
          'Sebep: ${shop.statusReason ?? '-'}\n\nKampanyalarınız şu an müşterilere gösterilmiyor. Detay için bizimle iletişime geçin.',
        ),
    };

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SizedBox(height: 24),
        Icon(icon, size: 72, color: color),
        const SizedBox(height: 16),
        Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 12),
        Text(body, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
        if (shop.status != ShopStatus.approved) ...[
          const SizedBox(height: 16),
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
              SizedBox(width: 8),
              Text('Durumunuz otomatik kontrol ediliyor', style: TextStyle(color: AppColors.muted)),
            ],
          ),
        ],
        const SizedBox(height: 28),
        FilledButton.icon(
          onPressed: () async {
            await ref.read(authControllerProvider.notifier).refreshMe();
            if (context.mounted) showSnack(context, 'Durum güncellendi');
          },
          icon: const Icon(Icons.refresh),
          label: const Text('Durumu kontrol et'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () => context.go('/merchant/shop'),
          icon: const Icon(Icons.edit_outlined),
          label: Text(shop.status == ShopStatus.rejected ? 'Bilgileri düzenle ve tekrar gönder' : 'İşletme bilgilerini düzenle'),
        ),
        if (shop.status == ShopStatus.suspended && meta.supportPhone != null) ...[
          const SizedBox(height: 10),
          TextButton.icon(
            onPressed: () => callPhone(context, meta.supportPhone!),
            icon: const Icon(Icons.call),
            label: const Text('Destek hattını ara'),
          ),
        ],
      ],
    );
  }
}

// ===========================================================================
// Kampanyalarım
// ===========================================================================

const _tabs = [
  (CampaignStatus.active, 'Yayında'),
  (CampaignStatus.review, 'İncelemede'),
  (CampaignStatus.scheduled, 'Planlı'),
  (CampaignStatus.unpublished, 'Taslak'),
  (CampaignStatus.expired, 'Biten'),
];

class MyCampaignsScreen extends ConsumerWidget {
  const MyCampaignsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final shop = auth.shop;

    // Admin onayladığı an (pending/rejected → approved) kutlama diyaloğu
    ref.listen<AuthState>(authControllerProvider, (prev, next) {
      final was = prev?.shop?.status;
      if (was != null && was != ShopStatus.approved && next.shop?.status == ShopStatus.approved) {
        _showApprovedDialog(context, next.shop!, reactivated: was == ShopStatus.suspended);
      }
    });

    // Kayıttan hemen sonra bir kez: "Hesap açma isteğiniz gönderildi"
    if (ref.watch(registrationNoticeProvider) && shop != null && !shop.isApproved) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted || !ref.read(registrationNoticeProvider)) return;
        ref.read(registrationNoticeProvider.notifier).consume();
        _showRequestSentDialog(context);
      });
    }

    if (shop == null) {
      return Scaffold(appBar: AppBar(title: const Text('Kampanyalarım'), actions: const [MerchantMenuButton()]), body: const LoadingView());
    }

    if (!shop.isApproved) {
      return Scaffold(
        appBar: AppBar(title: Text(shop.name), actions: const [MerchantMenuButton()]),
        body: RefreshIndicator(
          onRefresh: () => ref.read(authControllerProvider.notifier).refreshMe(),
          child: MerchantStatusView(shop: shop),
        ),
      );
    }

    return DefaultTabController(
      length: _tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: Text(shop.name),
          actions: const [MerchantMenuButton()],
          bottom: TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [for (final t in _tabs) Tab(text: t.$2)]),
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () async {
            final saved = await context.push<bool>('/merchant/campaigns/new');
            if (saved == true) ref.invalidate(myCampaignsProvider);
          },
          icon: const Icon(Icons.add),
          label: const Text('Kampanya Ekle'),
        ),
        body: Column(
          children: [
            _MerchantAnnouncements(district: shop.district),
            _SubscriptionBanner(subscription: shop.subscription),
            Expanded(
              child: TabBarView(children: [for (final t in _tabs) _CampaignTab(status: t.$1)]),
            ),
          ],
        ),
      ),
    );
  }
}

void _showRequestSentDialog(BuildContext context) {
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.mark_email_read_outlined, size: 48, color: AppColors.success),
      title: const Text('Hesap açma isteğiniz gönderildi'),
      content: const Text(
        'Bilgileriniz yönetici onayına sunuldu. Hesabınız onaylandığında aktif hale gelecek ve '
        'kampanya eklemeye başlayabileceksiniz.\n\nBu sürede işletme bilgilerinizi düzenleyebilirsiniz.',
        textAlign: TextAlign.center,
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Tamam'))],
    ),
  );
}

void _showApprovedDialog(BuildContext context, ShopSummary shop, {bool reactivated = false}) {
  final sub = shop.subscription;
  if (reactivated) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.verified, size: 48, color: AppColors.success),
        title: const Text('Hesabınız yeniden aktif'),
        content: Text(
          sub.isActive
              ? '${shop.name} tekrar yayında. Kampanyalarınız müşterilere yeniden gösteriliyor.'
              : '${shop.name} tekrar aktif, ancak aboneliğiniz sona erdiği için kampanyalarınız henüz görünmüyor. '
                  'Abonelik sekmesinden bize ulaşabilirsiniz.',
          textAlign: TextAlign.center,
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Tamam'))],
      ),
    );
    return;
  }
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.verified, size: 48, color: AppColors.success),
      title: const Text('Hesabınız onaylandı!'),
      content: Text(
        sub.isActive
            ? '${shop.name} artık aktif. ${sub.daysLeft} günlük ücretsiz deneme süreniz başladı; '
                'ilk kampanyanızı hemen ekleyebilirsiniz.'
            : '${shop.name} artık aktif. İlk kampanyanızı hemen ekleyebilirsiniz.',
        textAlign: TextAlign.center,
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Sonra')),
        FilledButton(
          onPressed: () {
            Navigator.pop(ctx);
            context.push<bool>('/merchant/campaigns/new');
          },
          child: const Text('İlk kampanyamı ekle'),
        ),
      ],
    ),
  );
}

/// Yönetim panelinden esnaflara yayınlanan duyurular
class _MerchantAnnouncements extends ConsumerWidget {
  const _MerchantAnnouncements({required this.district});

  final String district;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(metaProvider.select((m) => m.flag(Flags.announcements, audience: 'merchants')))) return const SizedBox.shrink();
    final items = ref.watch(homeContentProvider((district: district, audience: 'merchants'))).value?.announcements ?? const [];
    if (items.isEmpty) return const SizedBox.shrink();
    return ConstrainedBox(
      // Çok duyuru varsa liste alanını yemesin
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.35),
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(top: 10),
        child: AnnouncementList(items: items, padding: const EdgeInsets.symmetric(horizontal: 12)),
      ),
    );
  }
}

class _SubscriptionBanner extends StatelessWidget {
  const _SubscriptionBanner({required this.subscription});

  final SubscriptionInfo subscription;

  @override
  Widget build(BuildContext context) {
    final String? text;
    final Color color;
    if (!subscription.isActive) {
      text = 'Aboneliğiniz sona erdi. Kampanyalarınız müşterilere gösterilmiyor.';
      color = AppColors.danger;
    } else if (subscription.daysLeft <= 3) {
      text = 'Aboneliğinizin bitmesine ${subscription.daysLeft} gün kaldı.';
      color = AppColors.warning;
    } else {
      return const SizedBox.shrink();
    }
    return Material(
      color: color.withValues(alpha: 0.12),
      child: InkWell(
        onTap: () => context.go('/merchant/subscription'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: color),
              const SizedBox(width: 10),
              Expanded(child: Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w600))),
              Icon(Icons.chevron_right, color: color),
            ],
          ),
        ),
      ),
    );
  }
}

class _CampaignTab extends ConsumerWidget {
  const _CampaignTab({required this.status});

  final String status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(myCampaignsProvider(status));
    return async.when(
      loading: () => const LoadingView(),
      error: (e, _) => ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(myCampaignsProvider(status))),
      data: (items) {
        if (items.isEmpty) {
          return RefreshIndicator(
            onRefresh: () => ref.refresh(myCampaignsProvider(status).future),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                const SizedBox(height: 60),
                EmptyView(
                  icon: Icons.local_offer_outlined,
                  title: status == CampaignStatus.active ? 'Yayında kampanyanız yok' : 'Bu bölümde kampanya yok',
                  subtitle: status == CampaignStatus.active ? 'Sağ alttaki "Kampanya Ekle" ile haftanın fırsatlarını paylaşın.' : null,
                ),
              ],
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: () => ref.refresh(myCampaignsProvider(status).future),
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (_, i) => _MerchantCampaignTile(campaign: items[i]),
          ),
        );
      },
    );
  }
}

class _MerchantCampaignTile extends ConsumerWidget {
  const _MerchantCampaignTile({required this.campaign});

  final Campaign campaign;

  Color _statusColor(String s) => switch (s) {
        CampaignStatus.active => AppColors.success,
        CampaignStatus.scheduled => AppColors.info,
        CampaignStatus.hidden => AppColors.danger,
        CampaignStatus.pendingReview => AppColors.warning,
        CampaignStatus.rejected => AppColors.danger,
        _ => AppColors.muted,
      };

  Future<void> _run(BuildContext context, WidgetRef ref, Future<void> Function() action, String success) async {
    try {
      await action();
      ref.invalidate(myCampaignsProvider);
      if (context.mounted) showSnack(context, success);
    } catch (e) {
      if (context.mounted) showSnack(context, ApiException.from(e).message, error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(merchantRepositoryProvider);
    final c = campaign;
    final theme = Theme.of(context);

    Future<void> edit() async {
      final saved = await context.push<bool>('/merchant/campaigns/${c.id}/edit', extra: c);
      if (saved == true) ref.invalidate(myCampaignsProvider);
    }

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: edit,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(width: 76, height: 76, child: AppNetworkImage(url: c.image?.url, placeholderIcon: Icons.local_offer_outlined)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    if (c.hasPrice)
                      Text('${formatPrice(c.newPrice!)}  ·  eski ${formatPrice(c.oldPrice!)}', style: theme.textTheme.bodySmall),
                    Text('${formatShortDate(c.startsAt)} – ${formatShortDate(c.endsAt)}', style: theme.textTheme.bodySmall?.copyWith(color: AppColors.muted)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        StatusChip(label: CampaignStatus.label(c.status), color: _statusColor(c.status)),
                        for (final (icon, count, tip) in [
                          (Icons.visibility_outlined, c.viewCount, 'görüntülenme'),
                          (Icons.call_outlined, c.callCount + c.whatsappCount, 'arama / WhatsApp'),
                        ])
                          Tooltip(
                            message: '$count $tip',
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(icon, size: 14, color: AppColors.muted),
                                const SizedBox(width: 3),
                                Text('$count', style: theme.textTheme.bodySmall?.copyWith(color: AppColors.muted)),
                              ],
                            ),
                          ),
                      ],
                    ),
                    if (c.status == CampaignStatus.rejected && c.moderationNote != null) ...[
                      const SizedBox(height: 6),
                      Text('Red sebebi: ${c.moderationNote}',
                          style: theme.textTheme.bodySmall?.copyWith(color: AppColors.danger, fontWeight: FontWeight.w700)),
                      Text('Düzenleyip kaydettiğinizde tekrar incelenir.', style: theme.textTheme.bodySmall?.copyWith(color: AppColors.muted)),
                    ] else if (c.status == CampaignStatus.pendingReview) ...[
                      const SizedBox(height: 6),
                      Text('Yönetici onayından sonra müşterilere gösterilecek.',
                          style: theme.textTheme.bodySmall?.copyWith(color: AppColors.warning, fontWeight: FontWeight.w600)),
                    ],
                  ],
                ),
              ),
              PopupMenuButton<String>(
                onSelected: (v) async {
                  switch (v) {
                    case 'edit':
                      await edit();
                    case 'publish':
                      await _run(context, ref, () => repo.setPublished(c.id, !c.isPublished), c.isPublished ? 'Yayından kaldırıldı' : 'Yayına alındı');
                    case 'duplicate':
                      await _run(
                        context,
                        ref,
                        () => repo.duplicate(c.id),
                        ref.read(metaProvider).campaignApproval ? 'Kampanya kopyalandı, onaydan sonra yayına çıkacak' : 'Kampanya kopyalandı ve yayına alındı',
                      );
                    case 'delete':
                      final ok = await confirmDialog(context, title: 'Kampanyayı sil', message: '"${c.title}" kalıcı olarak silinsin mi?', confirmLabel: 'Sil', destructive: true);
                      if (ok && context.mounted) await _run(context, ref, () => repo.deleteCampaign(c.id), 'Kampanya silindi');
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('Düzenle')),
                  if (c.status != CampaignStatus.expired)
                    PopupMenuItem(value: 'publish', child: Text(c.isPublished ? 'Yayından kaldır' : 'Yayına al')),
                  if (ref.read(metaProvider).flag(Flags.campaignDuplicate, audience: 'merchants'))
                    const PopupMenuItem(value: 'duplicate', child: Text('Kopyala (yeni dönem için)')),
                  const PopupMenuItem(value: 'delete', child: Text('Sil', style: TextStyle(color: AppColors.danger))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

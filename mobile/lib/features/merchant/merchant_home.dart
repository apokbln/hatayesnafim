import 'package:lucide_icons_flutter/lucide_icons.dart';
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
import '../discovery/permissions.dart';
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
    // Esnaf için bildirimler önemli (onay, inceleme, aylık rapor): panel açılınca kısa açıklamayla istenir
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ensureNotificationPermission(context, merchant: true);
    });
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
        bottomNavigationBar: AppBottomNav(
          index: shell.currentIndex,
          onTap: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
          items: const [
            AppNavItem(icon: LucideIcons.tags, label: 'Kampanyalar'),
            AppNavItem(icon: LucideIcons.chartNoAxesColumnIncreasing, label: 'Performans'),
            AppNavItem(icon: LucideIcons.store, label: 'İşletmem'),
            AppNavItem(icon: LucideIcons.creditCard, label: 'Abonelik'),
          ],
        ),
      ),
    );
  }
}

/// Tüm esnaf sekmelerinde AppBar sağ üstü: Ayarlar (gruplu ayar sayfası)
class MerchantMenuButton extends ConsumerWidget {
  const MerchantMenuButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IconButton(
      tooltip: 'Ayarlar',
      icon: const Icon(LucideIcons.settings),
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => const _MerchantSettingsSheet(),
      ),
    );
  }
}

class _MerchantSettingsSheet extends ConsumerWidget {
  const _MerchantSettingsSheet();

  Future<void> _refresh(BuildContext context, WidgetRef ref) async {
    // Pencere kapanınca ref kullanılamaz: sağlayıcı kabı kapanmadan önce alınır
    final container = ProviderScope.containerOf(context, listen: false);
    Navigator.pop(context);
    await container.read(authControllerProvider.notifier).refreshMe();
    container.invalidate(myCampaignsProvider);
    container.invalidate(merchantShopProvider);
    container.invalidate(merchantSubscriptionProvider);
    container.invalidate(merchantStatsProvider);
    container.invalidate(merchantVisibilityProvider);
    container.invalidate(homeContentProvider);
    unawaited(container.read(metaProvider.notifier).load());
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final meta = ref.watch(metaProvider);
    final shop = ref.watch(authControllerProvider.select((a) => a.shop));
    void go(String route, {bool push = true}) {
      Navigator.pop(context);
      push ? context.push(route) : context.go(route);
    }

    return ListView(
      shrinkWrap: true,
      padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        if (shop != null)
          Row(
            children: [
              ShopAvatar(logoUrl: shop.logoUrl, radius: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(shop.name, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                    Text('Esnaf hesabı', style: TextStyle(color: AppColors.inkSoft, fontSize: 12.5)),
                  ],
                ),
              ),
            ],
          ),
        SettingsGroup(
          title: 'Panel',
          children: [
            SettingsTile(icon: LucideIcons.eye, color: AppColors.info, title: 'Müşteri görünümü', subtitle: 'Uygulamayı müşterinin gözünden gör', onTap: () => go('/', push: false)),
            SettingsTile(icon: LucideIcons.refreshCw, color: AppColors.success, title: 'Verileri yenile', onTap: () => _refresh(context, ref)),
          ],
        ),
        const _SheetHeader('Görünüm'),
        const ThemeSelector(),
        SettingsGroup(
          title: 'Hesap',
          children: [
            SettingsTile(icon: LucideIcons.keyRound, color: AppColors.info, title: 'Şifre değiştir', onTap: () => go('/change-password')),
            SettingsTile(
              icon: LucideIcons.logOut,
              color: AppColors.inkSoft,
              title: 'Çıkış yap',
              onTap: () async {
                final ok = await confirmDialog(context, title: 'Çıkış yap', message: 'Hesabından çıkış yapılsın mı?', confirmLabel: 'Çıkış yap');
                if (ok && context.mounted) {
                  Navigator.pop(context);
                  context.go('/');
                  await ref.read(authControllerProvider.notifier).logout();
                }
              },
            ),
            SettingsTile(
              icon: LucideIcons.trash2,
              title: 'Hesabımı sil',
              destructive: true,
              onTap: () => showDeleteAccountDialog(context, ref),
            ),
          ],
        ),
        SettingsGroup(
          title: 'Yardım',
          children: [
            if (meta.flag(Flags.faq, audience: 'merchants'))
              SettingsTile(icon: LucideIcons.circleQuestionMark, color: AppColors.info, title: 'Sık sorulan sorular', onTap: () => go('/faq?audience=merchants')),
            if (meta.supportWhatsapp != null)
              SettingsTile(
                icon: LucideIcons.messageCircle,
                color: AppColors.success,
                title: 'WhatsApp ile destek',
                external: true,
                onTap: () => openWhatsApp(context, meta.supportWhatsapp!),
              ),
            if (meta.flag(Flags.privacyRequests, audience: 'merchants'))
              SettingsTile(icon: LucideIcons.shieldCheck, color: AppColors.inkSoft, title: 'Kişisel verilerim (KVKK)', onTap: () => go('/privacy-request')),
          ],
        ),
      ],
    );
  }
}

class _SheetHeader extends StatelessWidget {
  const _SheetHeader(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
        child: Text(text.toUpperCase(), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.9, color: AppColors.inkSoft)),
      );
}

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
        LucideIcons.mailCheck,
        AppColors.warning,
        'Başvurun alındı',
        'İşletme bilgilerini kontrol ediyoruz. Genellikle 1 iş günü içinde sonuçlanır.',
      ),
      ShopStatus.rejected => (
        LucideIcons.circleAlert,
        AppColors.danger,
        'Başvurunda düzeltme gerekiyor',
        'Not: ${shop.statusReason ?? '-'}\n\nBilgilerini düzelttiğinde başvurun otomatik olarak tekrar incelenir.',
      ),
      _ => (
        LucideIcons.ban,
        AppColors.danger,
        'İşletmen geçici olarak durduruldu',
        'Not: ${shop.statusReason ?? '-'}\n\nKampanyaların şu an müşterilere gösterilmiyor. Ayrıntı için bize ulaşabilirsin.',
      ),
    };

    final theme = Theme.of(context);
    final pending = shop.status == ShopStatus.pending;
    Widget step(int i, String label, {required bool done, required bool active}) => Row(
      children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: done ? AppColors.success : (active ? AppColors.brand : AppColors.surfaceAlt),
            shape: BoxShape.circle,
          ),
          child:
              done
                  ? const Icon(LucideIcons.check, size: 16, color: Colors.white)
                  : Text('$i', style: TextStyle(fontWeight: FontWeight.w800, color: active ? Colors.white : AppColors.inkSoft)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              color: done || active ? AppColors.ink : AppColors.inkSoft,
            ),
          ),
        ),
      ],
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
      children: [
        Center(
          child: Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
            child: Icon(icon, size: 42, color: color),
          ),
        ),
        const SizedBox(height: 18),
        Text(title, textAlign: TextAlign.center, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        Text(body, textAlign: TextAlign.center, style: TextStyle(color: AppColors.inkSoft, height: 1.45)),
        if (pending) ...[
          const SizedBox(height: 24),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: AppColors.line),
            ),
            child: Column(
              children: [
                step(1, 'Başvuru gönderildi', done: true, active: false),
                const SizedBox(height: 12),
                step(2, 'Yönetici inceliyor', done: false, active: true),
                const SizedBox(height: 12),
                step(3, '${meta.trialDays} gün ücretsiz deneme başlar', done: false, active: false),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: 8),
              Text('Onaylanınca bu ekran kendiliğinden açılır', style: TextStyle(color: AppColors.inkSoft, fontSize: 13)),
            ],
          ),
        ],
        const SizedBox(height: 24),
        OutlinedButton.icon(
          onPressed: () => context.go('/merchant/shop'),
          icon: const Icon(LucideIcons.pencil),
          label: Text(shop.status == ShopStatus.rejected ? 'Bilgileri düzelt ve tekrar gönder' : 'İşletme bilgilerini düzenle'),
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: () async {
            await ref.read(authControllerProvider.notifier).refreshMe();
            if (context.mounted) showSnack(context, 'Durum güncellendi');
          },
          icon: const Icon(LucideIcons.refreshCw),
          label: const Text('Şimdi kontrol et'),
        ),
        if (shop.status == ShopStatus.suspended && meta.supportPhone != null) ...[
          TextButton.icon(
            onPressed: () => callPhone(context, meta.supportPhone!),
            icon: const Icon(LucideIcons.phone),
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
      return Scaffold(
        appBar: AppBar(title: const Text('Kampanyalarım'), actions: const [MerchantMenuButton()]),
        body: const ListSkeleton(count: 4, height: 104),
      );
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
          bottom: PillTabBar(scrollable: true, tabs: [for (final t in _tabs) t.$2]),
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () async {
            final saved = await context.push<bool>('/merchant/campaigns/new');
            if (saved == true) ref.invalidate(myCampaignsProvider);
          },
          icon: const Icon(LucideIcons.plus),
          label: const Text('Yeni kampanya'),
        ),
        body: Column(
          children: [
            _MerchantAnnouncements(district: shop.district),
            _SubscriptionBanner(subscription: shop.subscription),
            const _LiveNoteCard(),
            Expanded(child: TabBarView(children: [for (final t in _tabs) _CampaignTab(status: t.$1)])),
          ],
        ),
      ),
    );
  }
}

void _showRequestSentDialog(BuildContext context) {
  showDialog<void>(
    context: context,
    builder:
        (ctx) => AlertDialog(
          icon: Icon(LucideIcons.mailCheck, size: 48, color: AppColors.success),
          title: const Text('Başvurun alındı'),
          content: const Text(
            'İşletme bilgilerini kontrol ediyoruz. Onaylanınca '
            'kampanya eklemeye başlayabilirsin.\n\nBu sırada işletme bilgilerini düzenleyebilirsin.',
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
      builder:
          (ctx) => AlertDialog(
            icon: Icon(LucideIcons.badgeCheck, size: 48, color: AppColors.success),
            title: const Text('İşletmen yeniden yayında'),
            content: Text(
              sub.isActive
                  ? '${shop.name} tekrar yayında. Kampanyaların yeniden gösteriliyor.'
                  : '${shop.name} tekrar aktif, ancak aboneliğin bittiği için kampanyaların henüz görünmüyor. '
                      'Abonelik sekmesinden bize ulaşabilirsin.',
              textAlign: TextAlign.center,
            ),
            actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Tamam'))],
          ),
    );
    return;
  }
  showDialog<void>(
    context: context,
    builder:
        (ctx) => AlertDialog(
          icon: Icon(LucideIcons.badgeCheck, size: 48, color: AppColors.success),
          title: const Text('İşletmen onaylandı! 🎉'),
          content: Text(
            sub.isActive
                ? '${shop.name} artık aktif. ${sub.daysLeft} günlük ücretsiz deneme süreniz başladı; '
                    'ilk kampanyanı hemen ekleyebilirsin.'
                : '${shop.name} artık yayında. İlk kampanyanı hemen ekleyebilirsin.',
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
      text = 'Aboneliğin bitti; kampanyaların şu an görünmüyor.';
      color = AppColors.danger;
    } else if (subscription.daysLeft <= 3) {
      text = 'Aboneliğinin bitmesine ${subscription.daysLeft} gün kaldı.';
      color = AppColors.warning;
    } else {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: Material(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: () => context.go('/merchant/subscription'),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(LucideIcons.info, color: color),
                const SizedBox(width: 10),
                Expanded(child: Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 13.5))),
                Icon(LucideIcons.chevronRight, color: color),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Bugünün canlı notu: müşteriler profilde ve kartlarda görür, gün sonunda kendiliğinden kalkar
class _LiveNoteCard extends ConsumerWidget {
  const _LiveNoteCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final note = ref.watch(merchantShopProvider.select((a) => a.value?.liveNote));
    final loaded = ref.watch(merchantShopProvider.select((a) => a.hasValue));
    if (!loaded) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: () => showLiveNoteSheet(context, current: note),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(AppRadius.md), border: Border.all(color: AppColors.line)),
            child: Row(
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(color: note == null ? AppColors.line : AppColors.success, shape: BoxShape.circle),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Bugünün notu', style: TextStyle(fontSize: 11.5, color: AppColors.inkSoft, fontWeight: FontWeight.w700)),
                      Text(
                        note ?? 'Müşterilerine bugün kısa bir not bırak',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.w700, color: note == null ? AppColors.inkSoft : AppColors.ink),
                      ),
                    ],
                  ),
                ),
                Text(note == null ? 'Ekle' : 'Değiştir', style: TextStyle(color: AppColors.brand, fontWeight: FontWeight.w800)),
                const SizedBox(width: 6),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showLiveNoteSheet(BuildContext context, {String? current}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _LiveNoteSheet(current: current),
  );
}

class _LiveNoteSheet extends ConsumerStatefulWidget {
  const _LiveNoteSheet({this.current});

  final String? current;

  @override
  ConsumerState<_LiveNoteSheet> createState() => _LiveNoteSheetState();
}

class _LiveNoteSheetState extends ConsumerState<_LiveNoteSheet> {
  late final _text = TextEditingController(text: widget.current ?? '');
  bool _busy = false;

  static const _presets = ['Bugün açığız', 'Şu an açığız', 'Taze ürün geldi', 'Son ürünler', 'Bugün erken kapatıyoruz', 'Paket servis var'];

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save(String? note) async {
    setState(() => _busy = true);
    try {
      await ref.read(merchantRepositoryProvider).setLiveNote(note);
      ref.invalidate(merchantShopProvider);
      ref.invalidate(merchantVisibilityProvider);
      Haptics.light();
      if (mounted) {
        Navigator.pop(context);
        showSnack(context, note == null || note.isEmpty ? 'Not kaldırıldı' : 'Not paylaşıldı · gece yarısı kendiliğinden kalkar');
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
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom + MediaQuery.paddingOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Bugünün notu', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text('Profilinde ve kampanya kartlarında görünür. Gece yarısı kendiliğinden kalkar.', style: TextStyle(color: AppColors.inkSoft)),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in _presets)
                ActionChip(
                  label: Text(p),
                  onPressed: () {
                    Haptics.selection();
                    _text.text = p;
                  },
                ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _text,
            maxLength: 60,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Not', hintText: 'Ör. Taze künefe çıktı'),
          ),
          const SizedBox(height: 8),
          BusyButton(busy: _busy, onPressed: () => _save(_text.text.trim()), label: 'Paylaş', icon: LucideIcons.check),
          if (widget.current != null)
            TextButton(
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              onPressed: _busy ? null : () => _save(null),
              child: const Text('Notu kaldır'),
            ),
        ],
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
      loading:
          () => ListView(
            padding: const EdgeInsets.all(12),
            children: [
              Shimmer(
                child: Column(
                  children: [
                    for (var i = 0; i < 4; i++) ...[
                      if (i > 0) const SizedBox(height: 10),
                      const Skeleton(height: 104, radius: AppRadius.lg),
                    ],
                  ],
                ),
              ),
            ],
          ),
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
                  icon: LucideIcons.tag,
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
            itemBuilder: (_, i) => _MerchantCampaignTile(key: ValueKey(items[i].id), campaign: items[i]),
          ),
        );
      },
    );
  }
}

class _MerchantCampaignTile extends ConsumerWidget {
  const _MerchantCampaignTile({super.key, required this.campaign});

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
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: SizedBox(
                  width: 80,
                  height: 80,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      AppNetworkImage(url: c.image?.url, placeholderIcon: LucideIcons.tag),
                      if (c.isFlash)
                        Positioned(
                          left: 4,
                          top: 4,
                          child: Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              gradient: AppColors.flashGradient,
                              borderRadius: BorderRadius.circular(AppRadius.pill),
                            ),
                            child: const Icon(LucideIcons.zap, size: 13, color: Colors.white),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    if (c.hasPrice)
                      Text('${formatPrice(c.newPrice!)}  ·  eski ${formatPrice(c.oldPrice!)}', style: theme.textTheme.bodySmall),
                    Text(
                      c.isFlash
                          ? 'Anlık fırsat · ${formatDateTime(c.endsAt)} bitiş'
                          : '${formatShortDate(c.startsAt)} – ${formatShortDate(c.endsAt)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: c.isFlash ? AppColors.flash : AppColors.muted,
                        fontWeight: c.isFlash ? FontWeight.w700 : null,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        StatusChip(label: CampaignStatus.label(c.status), color: _statusColor(c.status)),
                        for (final (icon, count, tip) in [
                          (LucideIcons.eye, c.viewCount, 'görüntülenme'),
                          (LucideIcons.phone, c.callCount + c.whatsappCount, 'arama / WhatsApp'),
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
                    if (c.hasStock && c.status != CampaignStatus.expired) ...[const SizedBox(height: 8), _StockControl(campaign: c)],
                    if (c.status == CampaignStatus.rejected && c.moderationNote != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Red sebebi: ${c.moderationNote}',
                        style: theme.textTheme.bodySmall?.copyWith(color: AppColors.danger, fontWeight: FontWeight.w700),
                      ),
                      Text('Düzenleyip kaydedince tekrar incelenir.', style: theme.textTheme.bodySmall?.copyWith(color: AppColors.muted)),
                    ] else if (c.status == CampaignStatus.pendingReview) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Yönetici onayından sonra müşterilere gösterilecek.',
                        style: theme.textTheme.bodySmall?.copyWith(color: AppColors.warning, fontWeight: FontWeight.w600),
                      ),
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
                      await _run(
                        context,
                        ref,
                        () => repo.setPublished(c.id, !c.isPublished),
                        c.isPublished ? 'Yayından kaldırıldı' : 'Yayına alındı',
                      );
                    case 'duplicate':
                      await _run(
                        context,
                        ref,
                        () => repo.duplicate(c.id),
                        ref.read(metaProvider).campaignApproval
                            ? 'Kampanya kopyalandı, onaydan sonra yayına çıkacak'
                            : 'Kampanya kopyalandı ve yayına alındı',
                      );
                    case 'delete':
                      final ok = await confirmDialog(
                        context,
                        title: 'Kampanyayı sil',
                        message: '"${c.title}" kalıcı olarak silinsin mi?',
                        confirmLabel: 'Sil',
                        destructive: true,
                      );
                      if (ok && context.mounted) await _run(context, ref, () => repo.deleteCampaign(c.id), 'Kampanya silindi');
                  }
                },
                itemBuilder:
                    (_) => [
                      const PopupMenuItem(value: 'edit', child: Text('Düzenle')),
                      if (c.status != CampaignStatus.expired)
                        PopupMenuItem(value: 'publish', child: Text(c.isPublished ? 'Yayından kaldır' : 'Yayına al')),
                      if (ref.read(metaProvider).flag(Flags.campaignDuplicate, audience: 'merchants'))
                        const PopupMenuItem(value: 'duplicate', child: Text('Kopyala (yeni dönem için)')),
                      PopupMenuItem(value: 'delete', child: Text('Sil', style: TextStyle(color: AppColors.danger))),
                    ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Kalan stok: anında güncellenir (iyimser), art arda dokunuşlar tek istekte gönderilir
class _StockControl extends ConsumerStatefulWidget {
  const _StockControl({required this.campaign});

  final Campaign campaign;

  @override
  ConsumerState<_StockControl> createState() => _StockControlState();
}

class _StockControlState extends ConsumerState<_StockControl> {
  late int _left = widget.campaign.stockLeft ?? 0;
  late int _saved = _left;
  late final MerchantRepository _repo;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    // dispose sırasında ref kullanılamaz: depo burada alınır
    _repo = ref.read(merchantRepositoryProvider);
  }

  int get _total => widget.campaign.stockTotal ?? 0;

  @override
  void dispose() {
    // Bekleyen değişiklik varsa kaybolmasın
    if (_debounce?.isActive ?? false) {
      _debounce!.cancel();
      _repo.updateStock(widget.campaign.id, _left).then((_) {}, onError: (_) {});
    }
    super.dispose();
  }

  void _set(int v) {
    final next = v.clamp(0, _total);
    if (next == _left) return;
    Haptics.selection();
    setState(() => _left = next);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 700), _commit);
  }

  Future<void> _commit() async {
    final target = _left;
    try {
      await _repo.updateStock(widget.campaign.id, target);
      _saved = target;
      if (target == 0 && mounted) showSnack(context, 'Tükendi olarak işaretlendi: müşterilere artık gösterilmiyor');
    } catch (e) {
      if (!mounted) return;
      setState(() => _left = _saved);
      showSnack(context, ApiException.from(e).message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final soldOut = _left == 0;
    Widget btn(IconData icon, VoidCallback? onTap) => SizedBox(
      width: 32,
      height: 32,
      child: IconButton.filledTonal(
        padding: EdgeInsets.zero,
        iconSize: 18,
        // Varsayılan 48px dokunma alanı 32px kutuya sığmayıp satırı taşırıyordu
        style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
          minimumSize: const Size(32, 32),
          fixedSize: const Size(32, 32),
        ),
        onPressed: onTap,
        icon: Icon(icon),
      ),
    );
    // Wrap: dar ekranlarda "Tükendi" butonu taşmak yerine alt satıra iner
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.package, size: 16, color: soldOut ? AppColors.danger : AppColors.inkSoft),
            const SizedBox(width: 6),
            Text(
              soldOut ? 'Tükendi' : '$_left / $_total',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: soldOut ? AppColors.danger : AppColors.ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 8),
            btn(LucideIcons.minus, soldOut ? null : () => _set(_left - 1)),
            const SizedBox(width: 6),
            btn(LucideIcons.plus, _left >= _total ? null : () => _set(_left + 1)),
          ],
        ),
        OutlinedButton(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 34),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            foregroundColor: AppColors.danger,
            side: BorderSide(color: soldOut ? AppColors.danger.withValues(alpha: 0.3) : AppColors.danger),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          onPressed: soldOut ? null : () => _set(0),
          child: const Text('Tükendi'),
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/app_theme.dart';
import '../../core/network/api_exception.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../auth/auth_controller.dart';
import '../auth/auth_screens.dart';
import 'admin_providers.dart';

// ===========================================================================
// Admin girişi (sadece admin rolü)
// ===========================================================================

class AdminLoginScreen extends ConsumerWidget {
  const AdminLoginScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Admin olmayan biri giriş yaparsa oturumu kapat ve uyar
    ref.listen<AuthState>(authControllerProvider, (prev, next) async {
      if (next.isLoggedIn && !next.isAdmin) {
        await ref.read(authControllerProvider.notifier).logout();
        if (context.mounted) showSnack(context, 'Bu panel yalnızca yöneticiler içindir', error: true);
      }
    });
    return const LoginScreen(title: 'Yönetim Paneli', showRegisterLinks: false);
  }
}

// ===========================================================================
// Yan menülü iskelet
// ===========================================================================

const _destinations = [
  ('/', Icons.dashboard_outlined, 'Genel Bakış'),
  ('/shops', Icons.storefront_outlined, 'Esnaflar'),
  ('/campaigns', Icons.local_offer_outlined, 'Kampanyalar'),
  ('/reports', Icons.flag_outlined, 'Şikayetler'),
  ('/errors', Icons.bug_report_outlined, 'Hatalar'),
  ('/users', Icons.people_outline, 'Kullanıcılar'),
  ('/payments', Icons.receipt_long_outlined, 'Ödemeler'),
  ('/notifications', Icons.notifications_outlined, 'Bildirimler'),
];

/// Telefon / dar tarayıcı penceresi: yan menü yerine çekmece menü, tek sütun düzen
const kAdminCompactWidth = 720.0;

bool isAdminCompact(BuildContext context) => MediaQuery.sizeOf(context).width < kAdminCompactWidth;

/// Liste kenar boşluğu (dar ekranda daha az)
EdgeInsets adminListPadding(BuildContext context) =>
    EdgeInsets.symmetric(horizontal: isAdminCompact(context) ? 12 : 20, vertical: 8);

/// Dar ekranda menüyü açabilmek için iskeletin anahtarı
final adminShellScaffoldKey = GlobalKey<ScaffoldState>();

class AdminShell extends ConsumerWidget {
  const AdminShell({super.key, required this.location, required this.child});

  final String location;
  final Widget child;

  /// Menüde olmayan sayfalarda (ör. şifre değiştir) hiçbir öğe seçili görünmez
  int? get _index {
    if (location == '/') return 0;
    for (var i = _destinations.length - 1; i > 0; i--) {
      if (location.startsWith(_destinations[i].$1)) return i;
    }
    return null;
  }

  Future<void> _logout(WidgetRef ref) => ref.read(authControllerProvider.notifier).logout();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    final user = ref.watch(authControllerProvider).user;

    // ---- Telefon: çekmece menü ----
    if (width < kAdminCompactWidth) {
      void go(String path) {
        adminShellScaffoldKey.currentState?.closeDrawer();
        context.go(path);
      }

      return Scaffold(
        key: adminShellScaffoldKey,
        drawer: NavigationDrawer(
          selectedIndex: _index,
          onDestinationSelected: (i) => go(_destinations[i].$1),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 20, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Hatay Mobil Esnafım', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                  const Text('Yönetim Paneli', style: TextStyle(color: AppColors.muted)),
                  if (user != null) ...[
                    const SizedBox(height: 6),
                    Text(user.name, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                  ],
                ],
              ),
            ),
            for (final d in _destinations) NavigationDrawerDestination(icon: Icon(d.$2), label: Text(d.$3)),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 28, vertical: 8), child: Divider()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: ListTile(
                leading: const Icon(Icons.lock_outline),
                title: const Text('Şifre değiştir'),
                selected: location == '/password',
                shape: const StadiumBorder(),
                onTap: () => go('/password'),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: ListTile(
                leading: const Icon(Icons.logout),
                title: const Text('Çıkış yap'),
                shape: const StadiumBorder(),
                onTap: () {
                  adminShellScaffoldKey.currentState?.closeDrawer();
                  _logout(ref);
                },
              ),
            ),
          ],
        ),
        body: child,
      );
    }

    // ---- Masaüstü / tablet: yan menü ----
    final wide = width > 1100;
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            extended: wide,
            selectedIndex: _index,
            onDestinationSelected: (i) => context.go(_destinations[i].$1),
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: wide
                  ? const Text('Hatay Mobil Esnafım\nYönetim', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16))
                  : const Icon(Icons.storefront, size: 32),
            ),
            trailing: Expanded(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (wide && user != null) Text(user.name, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                      IconButton(
                        tooltip: 'Şifre değiştir',
                        isSelected: location == '/password',
                        icon: const Icon(Icons.lock_outline),
                        selectedIcon: const Icon(Icons.lock),
                        onPressed: () => context.go('/password'),
                      ),
                      IconButton(tooltip: 'Çıkış yap', icon: const Icon(Icons.logout), onPressed: () => _logout(ref)),
                    ],
                  ),
                ),
              ),
            ),
            destinations: [
              for (final d in _destinations) NavigationRailDestination(icon: Icon(d.$2), label: Text(d.$3)),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// Admin sayfalarının ortak başlık + içerik düzeni.
/// Dar ekranda: sol üstte menü (veya geri) butonu, filtreler "Filtreler" düğmesiyle açılır.
class AdminPage extends StatefulWidget {
  const AdminPage({super.key, required this.title, required this.child, this.actions = const [], this.filters, this.backTo});

  final String title;
  final Widget child;
  final List<Widget> actions;
  final Widget? filters;

  /// Verilirse başlıkta geri butonu bu adrese gider (ör. esnaf detayı → /shops)
  final String? backTo;

  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage> {
  bool _filtersOpen = false;

  @override
  Widget build(BuildContext context) {
    final compact = isAdminCompact(context);
    final Widget? leading = widget.backTo != null
        ? BackButton(onPressed: () => context.go(widget.backTo!))
        : compact
            ? const AdminMenuButton()
            : null;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: leading,
        title: Text(widget.title),
        titleSpacing: leading == null ? null : 0,
        actions: [...widget.actions, SizedBox(width: compact ? 4 : 12)],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.filters != null)
            if (!compact)
              Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 8), child: widget.filters)
            else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 12, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _filtersOpen = !_filtersOpen),
                    icon: Icon(_filtersOpen ? Icons.expand_less : Icons.filter_list),
                    label: Text(_filtersOpen ? 'Filtreleri gizle' : 'Filtreler'),
                  ),
                ),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 180),
                alignment: Alignment.topCenter,
                child: _filtersOpen
                    ? Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 10), child: widget.filters)
                    : const SizedBox(width: double.infinity),
              ),
            ],
          Expanded(child: widget.child),
        ],
      ),
    );
  }
}

/// Dar ekranda çekmece menüyü açan buton (kendi Scaffold'u olan sayfalar için)
class AdminMenuButton extends StatelessWidget {
  const AdminMenuButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'Menü',
        icon: const Icon(Icons.menu),
        onPressed: () => adminShellScaffoldKey.currentState?.openDrawer(),
      );
}

/// Filtre alanı: geniş ekranda sabit genişlik, dar ekranda tam satır
class AdminFilterField extends StatelessWidget {
  const AdminFilterField({super.key, required this.width, required this.child});

  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(width: isAdminCompact(context) ? double.infinity : width, child: child);
}

/// Dar ekranda sığmayan segment butonları yatay kaydırılır
class AdminSegmentScroller extends StatelessWidget {
  const AdminSegmentScroller({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      isAdminCompact(context) ? SingleChildScrollView(scrollDirection: Axis.horizontal, child: child) : child;
}

/// Liste satırı: geniş ekranda tek satır (bilgi + işlemler sağda),
/// dar ekranda iki katlı (üstte başlık, altta durum rozetleri ve işlem butonları).
class AdminListCard extends StatelessWidget {
  const AdminListCard({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.info = const [],
    this.actions = const [],
    this.onTap,
  });

  final Widget? leading;
  final String title;
  final String? subtitle;
  final List<Widget> info;
  final List<Widget> actions;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final compact = isAdminCompact(context);
    final titleW = Text(title, style: const TextStyle(fontWeight: FontWeight.w700));
    final subtitleW = subtitle == null ? null : Text(subtitle!, style: const TextStyle(color: AppColors.muted, fontSize: 13));

    if (!compact) {
      return Card(
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          leading: leading,
          title: titleW,
          subtitle: subtitleW,
          isThreeLine: subtitle != null && subtitle!.contains('\n'),
          trailing: info.isEmpty && actions.isEmpty
              ? null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (info.isNotEmpty)
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [for (final (i, w) in info.indexed) ...[if (i > 0) const SizedBox(height: 4), w]],
                      ),
                    if (info.isNotEmpty && actions.isNotEmpty) const SizedBox(width: 8),
                    ...actions,
                  ],
                ),
          onTap: onTap,
        ),
      );
    }

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.fromLTRB(14, 12, actions.isEmpty ? 14 : 4, actions.isEmpty ? 12 : 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (leading != null) ...[leading!, const SizedBox(width: 12)],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [titleW, if (subtitleW != null) ...[const SizedBox(height: 2), subtitleW]],
                    ),
                  ),
                ],
              ),
              if (info.isNotEmpty || actions.isNotEmpty) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: info)),
                    ...actions,
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class PaginationBar extends StatelessWidget {
  const PaginationBar({super.key, required this.page, required this.hasMore, required this.total, required this.onPage});

  final int page;
  final bool hasMore;
  final int total;
  final ValueChanged<int> onPage;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Row(
        children: [
          Text('Toplam $total kayıt', style: const TextStyle(color: AppColors.muted)),
          const Spacer(),
          IconButton(onPressed: page > 1 ? () => onPage(page - 1) : null, icon: const Icon(Icons.chevron_left)),
          Text('Sayfa $page'),
          IconButton(onPressed: hasMore ? () => onPage(page + 1) : null, icon: const Icon(Icons.chevron_right)),
        ],
      ),
    );
  }
}

// ===========================================================================
// Genel bakış
// ===========================================================================

class AdminDashboardScreen extends ConsumerWidget {
  const AdminDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(adminDashboardProvider);
    return AdminPage(
      title: 'Genel Bakış',
      actions: [IconButton(onPressed: () => ref.invalidate(adminDashboardProvider), icon: const Icon(Icons.refresh))],
      child: async.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(adminDashboardProvider)),
        data: (d) => LayoutBuilder(
          builder: (context, c) {
            final compact = isAdminCompact(context);
            final pad = compact ? 12.0 : 20.0;
            // Dar ekranda iki sütun, geniş ekranda sabit genişlikli kartlar
            final w = compact ? (c.maxWidth - pad * 2 - 10) / 2 : 250.0;
            return SingleChildScrollView(
              padding: EdgeInsets.all(pad),
              child: Wrap(
                spacing: compact ? 10 : 16,
                runSpacing: compact ? 10 : 16,
                children: [
              _StatCard(width: w, compact: compact, 
                label: 'Onay bekleyen esnaf',
                value: '${d.pendingShops}',
                icon: Icons.hourglass_top,
                color: AppColors.warning,
                highlight: d.pendingShops > 0,
                onTap: () => context.go('/shops?status=pending'),
              ),
              _StatCard(width: w, compact: compact, 
                label: 'Açık şikayet',
                value: '${d.openReports}',
                icon: Icons.flag_outlined,
                color: AppColors.danger,
                highlight: d.openReports > 0,
                onTap: () => context.go('/reports'),
              ),
              if (d.openErrors > 0)
                _StatCard(
                  width: w,
                  compact: compact,
                  label: 'Uygulama hatası',
                  value: '${d.openErrors}',
                  icon: Icons.bug_report_outlined,
                  color: AppColors.warning,
                  highlight: true,
                  onTap: () => context.go('/errors'),
                ),
              _StatCard(width: w, compact: compact, label: 'Aktif abone esnaf', value: '${d.activeShops}', icon: Icons.verified, color: AppColors.success, onTap: () => context.go('/shops?subscription=active')),
              _StatCard(width: w, compact: compact, label: '7 gün içinde bitecek', value: '${d.expiringSoonShops}', icon: Icons.schedule, color: AppColors.warning, onTap: () => context.go('/shops?subscription=expiring')),
              _StatCard(width: w, compact: compact, label: 'Aboneliği biten', value: '${d.expiredShops}', icon: Icons.error_outline, color: AppColors.danger, onTap: () => context.go('/shops?subscription=expired')),
              _StatCard(width: w, compact: compact, label: 'Yayındaki kampanya', value: '${d.activeCampaigns}', icon: Icons.local_offer, color: AppColors.info, onTap: () => context.go('/campaigns')),
              _StatCard(width: w, compact: compact, label: 'Kayıtlı müşteri', value: '${d.customers}', icon: Icons.people, color: AppColors.info, onTap: () => context.go('/users')),
              _StatCard(width: w, compact: compact, label: 'Bu ay tahsilat', value: formatPrice(d.monthRevenueTry), icon: Icons.payments_outlined, color: AppColors.success, onTap: () => context.go('/payments')),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.width,
    required this.compact,
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.onTap,
    this.highlight = false,
  });

  final double width;
  final bool compact;
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final valueStyle = (compact ? Theme.of(context).textTheme.titleLarge : Theme.of(context).textTheme.headlineSmall)
        ?.copyWith(fontWeight: FontWeight.w800);
    final avatar = CircleAvatar(
      radius: compact ? 16 : 20,
      backgroundColor: color.withValues(alpha: 0.15),
      foregroundColor: color,
      child: Icon(icon, size: compact ? 18 : 24),
    );
    return SizedBox(
      width: width,
      child: Card(
        margin: EdgeInsets.zero,
        color: highlight ? color.withValues(alpha: 0.1) : null,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.all(compact ? 14 : 20),
            child: compact
                // Dar ekran: simge üstte, değer ve etiket altta (iki sütuna sığsın)
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      avatar,
                      const SizedBox(height: 10),
                      FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: valueStyle)),
                      Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
                    ],
                  )
                : Row(
                    children: [
                      avatar,
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(value, style: valueStyle),
                            Text(label, style: const TextStyle(color: AppColors.muted)),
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

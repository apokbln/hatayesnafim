import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme/app_theme.dart';
import '../../core/utils/crash_reporter.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/launchers.dart';
import '../../core/widgets/common.dart';
import '../meta/meta.dart';

/// Yönetim panelinden açılan bakım modu ve zorunlu güncelleme (en düşük sürüm) kontrolü.
/// Mobil uygulamada yönlendiricinin üstünde durur: koşul varsa tüm ekranı kaplar.
class AppGate extends ConsumerStatefulWidget {
  const AppGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AppGate> createState() => _AppGateState();
}

class _AppGateState extends ConsumerState<AppGate> {
  late final AppLifecycleListener _lifecycle;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    // Uygulamaya her dönüşte ayarlar tazelenir (bakım kapandıysa / yeni sürüm istendiyse hemen yansır)
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(_reload()));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _reload() => ref.read(metaProvider.notifier).load();

  @override
  Widget build(BuildContext context) {
    final meta = ref.watch(metaProvider);
    // Bakım sırasında 5 dakikada bir otomatik kontrol
    if (meta.maintenance && _poll == null) {
      _poll = Timer.periodic(const Duration(minutes: 5), (_) => unawaited(_reload()));
    } else if (!meta.maintenance && _poll != null) {
      _poll?.cancel();
      _poll = null;
    }

    final Widget? overlay =
        meta.maintenance
            ? MaintenanceScreen(meta: meta, onRetry: _reload)
            : meta.isUpdateRequired(kAppVersion)
            ? UpdateRequiredScreen(meta: meta)
            : null;
    if (overlay == null) return widget.child;
    // Yönlendirici arka planda kalır (durum kaybolmaz), üstünde tam ekran uyarı
    return Stack(children: [Offstage(child: widget.child), Positioned.fill(child: overlay)]);
  }
}

class MaintenanceScreen extends StatefulWidget {
  const MaintenanceScreen({super.key, required this.meta, required this.onRetry});

  final AppMeta meta;
  final Future<void> Function() onRetry;

  @override
  State<MaintenanceScreen> createState() => _MaintenanceScreenState();
}

class _MaintenanceScreenState extends State<MaintenanceScreen> {
  bool _busy = false;

  Future<void> _retry() async {
    setState(() => _busy = true);
    await widget.onRetry();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final meta = widget.meta;
    final message =
        (meta.maintenanceMessage?.trim().isNotEmpty ?? false)
            ? meta.maintenanceMessage!
            : 'Uygulamayı iyileştirmek için kısa bir çalışma yapıyoruz. Birazdan tekrar dene.';
    return _GateScaffold(
      icon: LucideIcons.construction,
      color: AppColors.warning,
      title: 'Kısa bir bakımdayız',
      message: message,
      actions: [
        BusyButton(busy: _busy, onPressed: _retry, label: 'Tekrar dene', icon: LucideIcons.refreshCw),
        if (meta.supportWhatsapp != null || meta.supportPhone != null) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              if (meta.supportPhone != null)
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => callPhone(context, meta.supportPhone!),
                    icon: const Icon(LucideIcons.phone),
                    label: Text(formatPhone(meta.supportPhone!), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ),
              if (meta.supportPhone != null && meta.supportWhatsapp != null) const SizedBox(width: 10),
              if (meta.supportWhatsapp != null)
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => openWhatsApp(context, meta.supportWhatsapp!),
                    icon: const Icon(LucideIcons.messageCircle),
                    label: const Text('WhatsApp'),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class UpdateRequiredScreen extends StatelessWidget {
  const UpdateRequiredScreen({super.key, required this.meta});

  final AppMeta meta;

  @override
  Widget build(BuildContext context) {
    final url = defaultTargetPlatform == TargetPlatform.iOS ? meta.storeUrlIos : meta.storeUrlAndroid;
    return _GateScaffold(
      icon: LucideIcons.download,
      color: AppColors.brand,
      title: 'Yeni sürüm gerekli',
      message:
          'Uygulamayı kullanmaya devam etmek için en son sürüme güncelleyin. '
          '(Yüklü sürüm: ${kAppVersion.split('+').first} · Gereken: ${meta.minAppVersion})',
      actions: [
        SizedBox(
          width: double.infinity,
          height: 50,
          child: FilledButton.icon(
            onPressed:
                url == null
                    ? null
                    : () async {
                      var ok = false;
                      try {
                        ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
                      } catch (_) {}
                      if (!ok && context.mounted) showSnack(context, 'Mağaza açılamadı', error: true);
                    },
            icon: const Icon(LucideIcons.download),
            label: Text(url == null ? 'Uygulama mağazasından güncelleyin' : 'Şimdi güncelle'),
          ),
        ),
      ],
    );
  }
}

class _GateScaffold extends StatelessWidget {
  const _GateScaffold({required this.icon, required this.color, required this.title, required this.message, required this.actions});

  final IconData icon;
  final Color color;
  final String title;
  final String message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: AppColors.cream,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const BrandMark(size: 64),
                  const SizedBox(height: 28),
                  Container(
                    width: 96,
                    height: 96,
                    decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
                    child: Icon(icon, size: 48, color: color),
                  ),
                  const SizedBox(height: 22),
                  Text(title, textAlign: TextAlign.center, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
                  const SizedBox(height: 10),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge?.copyWith(color: AppColors.inkSoft, height: 1.5),
                  ),
                  const SizedBox(height: 28),
                  ...actions,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

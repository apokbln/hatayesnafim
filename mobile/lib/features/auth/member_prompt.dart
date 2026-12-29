import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/theme/app_theme.dart';
import '../../core/storage/prefs.dart';
import 'auth_controller.dart';

/// Misafiri üyeliğe davet eden pencere. Hiçbir içerik kilitlenmez: "Şimdi değil" her zaman vardır
/// (App Store kuralı 5.1.1(v): hesap gerektirmeyen özellikler girişsiz kullanılabilmeli).

enum MemberPromptReason { browse, saved, followed }

/// Kaç farklı kampanya incelendikten sonra davet edilir
const _viewsBeforePrompt = 3;

/// İki davet arasında en az bu kadar süre geçer
const _cooldown = Duration(days: 3);

/// Bu kadar davetten sonra kendiliğinden sorulmaz (Hesabım sayfasından üye olunabilir)
const _maxPrompts = 5;

bool _showing = false;

/// Koşullar uygunsa davet penceresini gösterir.
Future<void> maybePromptMembership(BuildContext context, WidgetRef ref, MemberPromptReason reason) async {
  if (_showing || ref.read(authControllerProvider).status != AuthStatus.guest) return;
  final prefs = ref.read(sharedPrefsProvider);
  final count = prefs.getInt(PrefKeys.memberPromptCount) ?? 0;
  if (count >= _maxPrompts) return;
  final last = DateTime.fromMillisecondsSinceEpoch(prefs.getInt(PrefKeys.memberPromptAt) ?? 0);
  if (DateTime.now().difference(last) < _cooldown) return;
  if (ModalRoute.of(context)?.isCurrent == false) return; // başka bir sayfa / pencere açık

  _showing = true;
  final router = GoRouter.of(context);
  try {
    unawaited(prefs.setInt(PrefKeys.memberPromptAt, DateTime.now().millisecondsSinceEpoch));
    unawaited(prefs.setInt(PrefKeys.memberPromptCount, count + 1));
    unawaited(prefs.remove(PrefKeys.guestViews));
    final route = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _MemberPromptSheet(reason: reason),
    );
    if (route != null) unawaited(router.push(route));
  } finally {
    _showing = false;
  }
}

class _MemberPromptSheet extends StatelessWidget {
  const _MemberPromptSheet({required this.reason});

  final MemberPromptReason reason;

  @override
  Widget build(BuildContext context) {
    final title = switch (reason) {
      MemberPromptReason.browse => 'Fırsatları hesabında topla',
      MemberPromptReason.saved => 'Kaydettiğin kaybolmasın',
      MemberPromptReason.followed => 'Takip ettiklerin kaybolmasın',
    };
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(24, 0, 24, 20 + MediaQuery.paddingOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(gradient: AppColors.brandGradient, borderRadius: BorderRadius.circular(20)),
              child: Icon(reason == MemberPromptReason.followed ? LucideIcons.store : LucideIcons.heart, color: Colors.white, size: 30),
            ),
          ),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 6),
          Text(
            'Ücretsiz üye ol; kaydettiğin kampanyalar ve takip ettiğin esnaf hesabında saklansın.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.inkSoft, height: 1.4),
          ),
          const SizedBox(height: 18),
          for (final p in const [
            'Telefon değiştirsen de listelerin geri gelir',
            'Üyelik müşteriler için ücretsiz',
            'Üye olmadan da kampanyalara bakmaya devam edebilirsin',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(LucideIcons.circleCheck, size: 20, color: AppColors.success),
                  const SizedBox(width: 10),
                  Expanded(child: Text(p, style: const TextStyle(height: 1.35))),
                ],
              ),
            ),
          const SizedBox(height: 10),
          FilledButton(onPressed: () => Navigator.pop(context, '/register'), child: const Text('Ücretsiz üye ol')),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: () => Navigator.pop(context, '/login'), child: const Text('Zaten üyeyim, giriş yap')),
          const SizedBox(height: 4),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.inkSoft),
            onPressed: () => Navigator.pop(context),
            child: const Text('Şimdi değil'),
          ),
        ],
      ),
    );
  }
}

/// Kampanya detayını sarar: misafirin incelediği farklı kampanyaları sayar, sınıra gelince
/// birkaç saniye sonra (kampanya okunabilsin diye) üyeliğe davet eder.
class GuestViewCounter extends ConsumerStatefulWidget {
  const GuestViewCounter({super.key, required this.campaignId, required this.child});

  final String campaignId;
  final Widget child;

  @override
  ConsumerState<GuestViewCounter> createState() => _GuestViewCounterState();
}

class _GuestViewCounterState extends ConsumerState<GuestViewCounter> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (ref.read(authControllerProvider).status != AuthStatus.guest) return;
    final prefs = ref.read(sharedPrefsProvider);
    final seen = {...?prefs.getStringList(PrefKeys.guestViews), widget.campaignId};
    if (seen.length <= _viewsBeforePrompt) unawaited(prefs.setStringList(PrefKeys.guestViews, seen.toList()));
    if (seen.length < _viewsBeforePrompt) return;
    _timer = Timer(const Duration(seconds: 4), () {
      if (mounted) maybePromptMembership(context, ref, MemberPromptReason.browse);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

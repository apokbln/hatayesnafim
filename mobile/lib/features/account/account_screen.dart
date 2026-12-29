import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app.dart';
import '../../app/theme/app_theme.dart';
import '../../core/models/models.dart';
import '../../core/network/api_exception.dart';
import '../../core/utils/crash_reporter.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/launchers.dart';
import '../../core/utils/legal.dart';
import '../../core/widgets/common.dart';
import '../auth/auth_controller.dart';
import '../discovery/discovery_providers.dart';
import '../legal/legal_screens.dart';
import '../meta/meta.dart';

class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final meta = ref.watch(metaProvider);
    final theme = Theme.of(context);
    final savedCount = ref.watch(savedCampaignsProvider.select((l) => l.length));
    final followCount = ref.watch(followsProvider.select((s) => s.length));

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          children: [
            Text('Hesabım', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 16),
            if (!auth.isLoggedIn) ...[
              _Panel(
                child: Column(
                  children: [
                    const BrandMark(size: 60),
                    const SizedBox(height: 14),
                    Text('Hoş geldin!', style: theme.textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Text(
                      'Ücretsiz üye ol; kaydettiğin kampanyalar ve takip ettiğin esnaf telefon değiştirsen de kaybolmasın. '
                      'Kampanyalara üye olmadan da bakabilirsin.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.inkSoft, height: 1.4),
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(onPressed: () => context.push('/login'), child: const Text('Giriş yap')),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(onPressed: () => context.push('/register'), child: const Text('Kayıt ol')),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _MerchantCta(trialDays: meta.trialDays),
            ] else ...[
              _Panel(
                child: Row(
                  children: [
                    Container(
                      width: 54,
                      height: 54,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(gradient: AppColors.brandGradient, shape: BoxShape.circle),
                      child: Text(
                        auth.user!.name.isNotEmpty ? auth.user!.name[0].toUpperCase() : '?',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 22),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(auth.user!.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                          Text(auth.user!.email, style: TextStyle(color: AppColors.inkSoft, fontSize: 13)),
                          const SizedBox(height: 6),
                          StatusChip(label: UserRole.label(auth.user!.role), color: AppColors.info),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (auth.isMerchant && auth.shop != null) ...[
                const SizedBox(height: 12),
                _Panel(
                  child: Row(
                    children: [
                      ShopAvatar(logoUrl: auth.shop!.logoUrl, radius: 24),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(child: Text(auth.shop!.name, style: const TextStyle(fontWeight: FontWeight.w800))),
                                if (auth.shop!.isVerified) ...[const SizedBox(width: 4), const VerifiedBadge(size: 16)],
                              ],
                            ),
                            const SizedBox(height: 6),
                            ShopStatusChip(status: auth.shop!.status),
                          ],
                        ),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                        onPressed: () => context.go('/merchant/campaigns'),
                        child: const Text('Panel'),
                      ),
                    ],
                  ),
                ),
              ],
              // Müşteri hesabıyla da işletme eklenebilir (aynı hesap esnaf hesabına dönüşür)
              if (!auth.isMerchant && !auth.isAdmin) ...[const SizedBox(height: 12), _MerchantCta(trialDays: meta.trialDays)],
            ],

            // ---- Keşif kısayolları (üyelik gerekmez) ----
            if (!auth.isMerchant) ...[
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: _QuickTile(
                      icon: Icons.favorite_rounded,
                      color: AppColors.urgent,
                      title: 'Kaydedilenler',
                      value: '$savedCount',
                      onTap: () => context.go('/favorites'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _QuickTile(
                      icon: LucideIcons.store,
                      color: AppColors.info,
                      title: 'Takip',
                      value: '$followCount',
                      onTap: () => context.go('/favorites'),
                    ),
                  ),
                  if (meta.flag(Flags.dealAlerts)) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: _QuickTile(
                        icon: LucideIcons.bellRing,
                        color: AppColors.flash,
                        title: 'Alarmlar',
                        onTap: () => context.push('/alerts'),
                      ),
                    ),
                  ],
                ],
              ),
            ],

            if (auth.isLoggedIn)
              SettingsGroup(
                title: 'Hesap',
                children: [
                  SettingsTile(
                    icon: LucideIcons.keyRound,
                    color: AppColors.info,
                    title: 'Şifre değiştir',
                    onTap: () => context.push('/change-password'),
                  ),
                  SettingsTile(
                    icon: LucideIcons.logOut,
                    color: AppColors.inkSoft,
                    title: 'Çıkış yap',
                    onTap: () async {
                      final ok = await confirmDialog(context, title: 'Çıkış yap', message: 'Hesabından çıkış yapılsın mı?', confirmLabel: 'Çıkış yap');
                      if (ok) await ref.read(authControllerProvider.notifier).logout();
                    },
                  ),
                  if (!auth.isAdmin)
                    SettingsTile(
                      icon: LucideIcons.trash2,
                      title: 'Hesabımı sil',
                      destructive: true,
                      onTap: () => showDeleteAccountDialog(context, ref),
                    ),
                ],
              ),

            const _Header('Görünüm'),
            const ThemeSelector(),

            if (!auth.isMerchant && meta.flag(Flags.dealAlerts))
              SettingsGroup(
                title: 'Bildirimler',
                children: [
                  SettingsTile(
                    icon: LucideIcons.bellRing,
                    color: AppColors.flash,
                    title: 'Fırsat alarmları',
                    subtitle: 'Hangi fırsatlarda haber vereceğimizi seç',
                    onTap: () => context.push('/alerts'),
                  ),
                ],
              ),

            SettingsGroup(
              title: 'Destek',
              children: [
                if (meta.flag(Flags.faq))
                  SettingsTile(
                    icon: LucideIcons.circleQuestionMark,
                    color: AppColors.info,
                    title: 'Sık sorulan sorular',
                    onTap: () => context.push(auth.isMerchant ? '/faq?audience=merchants' : '/faq'),
                  ),
                if (meta.supportWhatsapp != null)
                  SettingsTile(
                    icon: LucideIcons.messageCircle,
                    color: AppColors.success,
                    title: 'WhatsApp ile yaz',
                    external: true,
                    onTap: () => openWhatsApp(context, meta.supportWhatsapp!),
                  ),
                if (meta.supportPhone != null)
                  SettingsTile(
                    icon: LucideIcons.phone,
                    color: AppColors.success,
                    title: 'Bizi ara',
                    subtitle: formatPhone(meta.supportPhone!),
                    external: true,
                    onTap: () => callPhone(context, meta.supportPhone!),
                  ),
                if (meta.supportEmail != null)
                  SettingsTile(
                    icon: LucideIcons.mail,
                    color: AppColors.info,
                    title: 'E-posta gönder',
                    subtitle: meta.supportEmail!,
                    external: true,
                    onTap: () => sendEmail(context, meta.supportEmail!),
                  ),
              ],
            ),

            SettingsGroup(
              title: 'Yasal',
              children: [
                // Yönetim panelinden yönetilen metinler (sunucuya ulaşılamazsa sabit web sayfaları)
                if (meta.legalDocs.isNotEmpty)
                  for (final doc in meta.legalDocs)
                    SettingsTile(
                      icon: _legalIcon(doc.key),
                      color: AppColors.inkSoft,
                      title: doc.title,
                      external: !doc.inApp,
                      onTap: () => openLegal(context, meta, doc.key),
                    )
                else
                  for (final doc in LegalDoc.values)
                    SettingsTile(icon: doc.icon, color: AppColors.inkSoft, title: doc.title, external: true, onTap: () => openLegalDoc(context, doc)),
                if (meta.flag(Flags.privacyRequests))
                  SettingsTile(
                    icon: LucideIcons.shieldCheck,
                    color: AppColors.inkSoft,
                    title: 'KVKK başvurusu',
                    subtitle: 'Verilerine erişim, düzeltme veya silme talebi',
                    onTap: () => context.push('/privacy-request'),
                  ),
              ],
            ),
            const SizedBox(height: 28),
            Center(
              child: Text(
                'Hatay Esnafım · Sürüm ${kAppVersion.split('+').first}',
                style: TextStyle(fontSize: 12, color: AppColors.inkSoft, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 16),
            const Center(child: DeveloperCredit()),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 24, 4, 10),
    child: Text(
      text.toUpperCase(),
      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: AppColors.inkSoft),
    ),
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      border: Border.all(color: AppColors.line),
    ),
    clipBehavior: Clip.antiAlias,
    child: child,
  );
}

class _QuickTile extends StatelessWidget {
  const _QuickTile({required this.icon, required this.color, required this.title, required this.onTap, this.value});

  final IconData icon;
  final Color color;
  final String title;
  final String? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(AppRadius.sm)),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(height: 10),
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
            Text(value ?? 'Yönet', style: TextStyle(color: AppColors.inkSoft, fontSize: 12.5, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

/// Sistem / Açık / Koyu tema seçimi
class ThemeSelector extends ConsumerWidget {
  const ThemeSelector();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    return SizedBox(
      width: double.infinity,
      child: SegmentedButton<ThemeMode>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: ThemeMode.system, icon: Icon(LucideIcons.sunMoon), label: Text('Sistem')),
          ButtonSegment(value: ThemeMode.light, icon: Icon(LucideIcons.sun), label: Text('Açık')),
          ButtonSegment(value: ThemeMode.dark, icon: Icon(LucideIcons.moon), label: Text('Koyu')),
        ],
        selected: {mode},
        onSelectionChanged: (s) {
          Haptics.selection();
          ref.read(themeModeProvider.notifier).set(s.first);
        },
      ),
    );
  }
}

/// Hesap silme: uyarı + şifre doğrulaması. Esnafsa işletme ve tüm kampanyalar da silinir.
Future<void> showDeleteAccountDialog(BuildContext context, WidgetRef ref) async {
  final isMerchant = ref.read(authControllerProvider).isMerchant;
  final password = TextEditingController();
  final formKey = GlobalKey<FormState>();
  var busy = false;

  final deleted = await showDialog<bool>(
    context: context,
    builder:
        (ctx) => StatefulBuilder(
          builder:
              (ctx, setState) => AlertDialog(
                // Klavye açılınca içerik sığmıyordu (bottom overflow): diyalog kaydırılabilir olsun
                scrollable: true,
                icon: Icon(LucideIcons.triangleAlert, color: AppColors.danger, size: 40),
                title: const Text('Hesabın kalıcı olarak silinsin mi?'),
                content: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        isMerchant
                            ? 'Hesabınla birlikte işletmen, tüm kampanyaların ve görsellerin silinir. Bu işlem geri alınamaz.'
                            : 'Hesabın ve bilgilerin silinir. Bu işlem geri alınamaz.',
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: password,
                        obscureText: true,
                        autofocus: true,
                        decoration: const InputDecoration(labelText: 'Onaylamak için şifreniz'),
                        validator: (v) => (v == null || v.isEmpty) ? 'Şifreni gir' : null,
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(onPressed: busy ? null : () => Navigator.pop(ctx, false), child: const Text('Vazgeç')),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
                    onPressed:
                        busy
                            ? null
                            : () async {
                              if (!formKey.currentState!.validate()) return;
                              setState(() => busy = true);
                              try {
                                await ref.read(authControllerProvider.notifier).deleteAccount(password.text);
                                if (ctx.mounted) Navigator.pop(ctx, true);
                              } catch (e) {
                                setState(() => busy = false);
                                if (ctx.mounted) showSnack(ctx, ApiException.from(e).message, error: true);
                              }
                            },
                    child:
                        busy
                            ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.danger))
                            : const Text('Hesabımı sil'),
                  ),
                ],
              ),
        ),
  );

  // Not: controller burada dispose edilmez; diyalog yönlendirme sırasında kapanırken hâlâ kullanılıyor olabilir
  if (deleted == true && context.mounted) {
    context.go('/');
    showSnack(context, 'Hesabın silindi');
  }
}

IconData _legalIcon(String key) => switch (key) {
  'kvkk' => LucideIcons.shield,
  'gizlilik' => LucideIcons.shieldCheck,
  'kosullar' => LucideIcons.gavel,
  'hesap-silme' => LucideIcons.userX,
  _ => LucideIcons.fileText,
};

class ShopStatusChip extends StatelessWidget {
  const ShopStatusChip({super.key, required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      ShopStatus.approved => AppColors.success,
      ShopStatus.pending => AppColors.warning,
      _ => AppColors.danger,
    };
    return StatusChip(label: ShopStatus.label(status), color: color);
  }
}

/// "Esnaf mısın?" kartı: misafire ve müşteriye gösterilir → işletme başvurusu
class _MerchantCta extends StatelessWidget {
  const _MerchantCta({required this.trialDays});

  final int trialDays;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: AppColors.brandGradient,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        boxShadow: kSoftShadow,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.xl),
          onTap: () => context.push('/register-merchant'),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: const Icon(LucideIcons.store, color: Colors.white, size: 28),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Esnaf mısın?',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'İşletmeni ekle, kampanyalarını Hatay\'a duyur. İlk $trialDays gün ücretsiz.',
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.92)),
                      ),
                    ],
                  ),
                ),
                const Icon(LucideIcons.arrowRight, color: Colors.white),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

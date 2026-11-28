import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/app_theme.dart';
import '../../core/models/models.dart';
import '../../core/network/api_exception.dart';
import '../../core/utils/crash_reporter.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/launchers.dart';
import '../../core/utils/legal.dart';
import '../../core/widgets/common.dart';
import '../auth/auth_controller.dart';
import '../legal/legal_screens.dart';
import '../meta/meta.dart';

class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final meta = ref.watch(metaProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Hesabım')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!auth.isLoggedIn) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  children: [
                    const BrandMark(size: 60),
                    const SizedBox(height: 14),
                    Text('Hoş geldin!', style: theme.textTheme.titleLarge),
                    const SizedBox(height: 4),
                    const Text(
                      'Kampanyaları görmek için hesap gerekmez. Esnafsan giriş yaparak kendi panelini yönetebilirsin.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.inkSoft),
                    ),
                    const SizedBox(height: 18),
                    SizedBox(width: double.infinity, child: FilledButton(onPressed: () => context.push('/login'), child: const Text('Giriş Yap'))),
                    const SizedBox(height: 8),
                    SizedBox(width: double.infinity, child: OutlinedButton(onPressed: () => context.push('/register'), child: const Text('Kayıt Ol'))),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Container(
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Color(0xFF2A2F36), AppColors.ink]),
                borderRadius: BorderRadius.circular(AppRadius.lg),
                boxShadow: kSoftShadow,
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  onTap: () => context.push('/register-merchant'),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Row(
                      children: [
                        const BrandMark(size: 48, inverted: true),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Esnaf mısın?', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17)),
                              const SizedBox(height: 4),
                              Text(
                                'İşletmeni ekle, haftalık kampanyalarını Hatay\'a duyur. İlk ${meta.trialDays} gün ücretsiz.',
                                style: TextStyle(color: Colors.white.withValues(alpha: 0.9)),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.arrow_forward_rounded, color: Colors.white),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ] else ...[
            Card(
              child: ListTile(
                contentPadding: const EdgeInsets.all(16),
                leading: CircleAvatar(child: Text(auth.user!.name.isNotEmpty ? auth.user!.name[0].toUpperCase() : '?')),
                title: Text(auth.user!.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${auth.user!.email}\n${UserRole.label(auth.user!.role)}'),
                isThreeLine: true,
              ),
            ),
            if (auth.isMerchant && auth.shop != null) ...[
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.all(16),
                  leading: ShopAvatar(logoUrl: auth.shop!.logoUrl, radius: 24),
                  title: Row(
                    children: [
                      Flexible(child: Text(auth.shop!.name, style: const TextStyle(fontWeight: FontWeight.w700))),
                      if (auth.shop!.isVerified) ...[const SizedBox(width: 4), const VerifiedBadge(size: 16)],
                    ],
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Align(alignment: Alignment.centerLeft, child: ShopStatusChip(status: auth.shop!.status)),
                  ),
                  trailing: FilledButton(onPressed: () => context.go('/merchant/campaigns'), child: const Text('Esnaf Paneli')),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.lock_outline),
                    title: const Text('Şifre değiştir'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push('/change-password'),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.logout),
                    title: const Text('Çıkış yap'),
                    onTap: () async {
                      final ok = await confirmDialog(context, title: 'Çıkış yap', message: 'Hesabınızdan çıkış yapılsın mı?', confirmLabel: 'Çıkış yap');
                      if (ok) await ref.read(authControllerProvider.notifier).logout();
                    },
                  ),
                  if (!auth.isAdmin) ...[
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.delete_forever_outlined, color: AppColors.danger),
                      title: const Text('Hesabımı sil', style: TextStyle(color: AppColors.danger)),
                      onTap: () => showDeleteAccountDialog(context, ref),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SectionTitle('Destek'),
          Card(
            child: Column(
              children: [
                if (meta.flag(Flags.faq))
                  ListTile(
                    leading: const Icon(Icons.help_outline_rounded),
                    title: const Text('Sık sorulan sorular'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push(auth.isMerchant ? '/faq?audience=merchants' : '/faq'),
                  ),
                if (meta.supportPhone != null)
                  ListTile(
                    leading: const Icon(Icons.call_outlined),
                    title: const Text('Bizi arayın'),
                    subtitle: Text(formatPhone(meta.supportPhone!)),
                    onTap: () => callPhone(context, meta.supportPhone!),
                  ),
                if (meta.supportWhatsapp != null)
                  ListTile(
                    leading: const Icon(Icons.chat_outlined),
                    title: const Text('WhatsApp destek'),
                    onTap: () => openWhatsApp(context, meta.supportWhatsapp!),
                  ),
                if (meta.supportEmail != null)
                  ListTile(
                    leading: const Icon(Icons.email_outlined),
                    title: const Text('E-posta'),
                    subtitle: Text(meta.supportEmail!),
                    onTap: () => sendEmail(context, meta.supportEmail!),
                  ),
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: const Text('Hatay Mobil Esnafım'),
                  subtitle: Text('Sürüm ${kAppVersion.split('+').first} · Hatay\'ın yerel esnafı için kampanya platformu'),
                ),
              ],
            ),
          ),
          const SectionTitle('Yasal'),
          Card(
            child: Column(
              children: [
                // Yönetim panelinden yönetilen metinler (sunucuya ulaşılamazsa sabit web sayfaları)
                if (meta.legalDocs.isNotEmpty)
                  for (final (i, doc) in meta.legalDocs.indexed) ...[
                    if (i > 0) const Divider(height: 1),
                    ListTile(
                      leading: Icon(_legalIcon(doc.key)),
                      title: Text(doc.title),
                      trailing: Icon(doc.inApp ? Icons.chevron_right : Icons.open_in_new_rounded, size: doc.inApp ? 24 : 18),
                      onTap: () => openLegal(context, meta, doc.key),
                    ),
                  ]
                else
                  for (final (i, doc) in LegalDoc.values.indexed) ...[
                    if (i > 0) const Divider(height: 1),
                    ListTile(
                      leading: Icon(doc.icon),
                      title: Text(doc.title),
                      trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                      onTap: () => openLegalDoc(context, doc),
                    ),
                  ],
                if (meta.flag(Flags.privacyRequests)) ...[
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.privacy_tip_outlined),
                    title: const Text('KVKK başvurusu'),
                    subtitle: const Text('Verilerinize erişim, düzeltme veya silme talebi'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push('/privacy-request'),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 32),
          const Center(child: DeveloperCredit()),
          const SizedBox(height: 24),
        ],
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
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded, color: AppColors.danger, size: 40),
        title: const Text('Hesabınız kalıcı olarak silinsin mi?'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isMerchant
                    ? 'Hesabınızla birlikte işletmeniz, tüm kampanyalarınız ve görselleriniz silinir. Bu işlem geri alınamaz.'
                    : 'Hesabınız ve bilgileriniz silinir. Bu işlem geri alınamaz.',
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: password,
                obscureText: true,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Onaylamak için şifreniz'),
                validator: (v) => (v == null || v.isEmpty) ? 'Şifrenizi girin' : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: busy ? null : () => Navigator.pop(ctx, false), child: const Text('Vazgeç')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: busy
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
            child: busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Text('Hesabımı sil'),
          ),
        ],
      ),
    ),
  );

  // Not: controller burada dispose edilmez; diyalog yönlendirme sırasında kapanırken hâlâ kullanılıyor olabilir
  if (deleted == true && context.mounted) {
    context.go('/');
    showSnack(context, 'Hesabınız silindi');
  }
}

IconData _legalIcon(String key) => switch (key) {
      'kvkk' => Icons.shield_outlined,
      'gizlilik' => Icons.privacy_tip_outlined,
      'kosullar' => Icons.gavel_outlined,
      'hesap-silme' => Icons.person_remove_outlined,
      _ => Icons.description_outlined,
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

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/app_theme.dart';
import '../../core/models/models.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import '../../core/storage/prefs.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/launchers.dart';
import '../../core/utils/legal.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/markdown_lite.dart';
import '../../core/navigation/navigation.dart';
import '../auth/auth_controller.dart';
import '../meta/meta.dart';

// ===========================================================================
// Yönetim panelinden düzenlenen yasal metinler, SSS ve KVKK başvuruları
// ===========================================================================

typedef LegalText = ({String title, String? body, String? version, DateTime? updatedAt});

final legalDocProvider = FutureProvider.autoDispose.family<LegalText, String>((ref, key) async {
  final m = asMap(await ref.watch(apiProvider).rpc('get_legal', {'p_key': key}));
  return (title: '${m['title']}', body: str(m['body']), version: str(m['version']), updatedAt: parseDate(m['updatedAt']));
});

typedef FaqEntry = ({String id, String question, String answer});

final faqProvider = FutureProvider.autoDispose.family<List<FaqEntry>, String>((ref, audience) async {
  final list = asList(await ref.watch(apiProvider).rpc('get_faqs', {'p_audience': audience}));
  return [for (final f in list) (id: '${f['id']}', question: '${f['question']}', answer: '${f['answer']}')];
});

/// Yasal metin: uygulama içinde metin varsa onu, yoksa web sayfasını açar
Future<void> openLegal(BuildContext context, AppMeta meta, String key, {String? title}) async {
  final info = meta.legalDocs.where((d) => d.key == key).firstOrNull;
  if (info?.inApp ?? false) {
    await context.push('/legal/$key');
    return;
  }
  final web = LegalDoc.values.where((d) => d.path.endsWith('/$key.html')).firstOrNull;
  if (web != null) {
    if (context.mounted) await openLegalDoc(context, web);
  } else if (context.mounted) {
    await context.push('/legal/$key');
  }
}

class LegalDocScreen extends ConsumerWidget {
  const LegalDocScreen({super.key, required this.docKey});

  final String docKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(legalDocProvider(docKey));
    return Scaffold(
      appBar: AppBar(leading: const AppBackButton(fallback: '/account'), title: Text(async.value?.title ?? 'Yasal metin')),
      body: async.when(
        loading: () => const ListSkeleton(count: 10, height: 16),
        error: (e, _) => ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(legalDocProvider(docKey))),
        data: (d) {
          if (d.body == null || d.body!.trim().isEmpty) {
            return const EmptyView(icon: LucideIcons.fileText, title: 'Metin henüz yayınlanmadı');
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              if (d.updatedAt != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Text(
                    'Son güncelleme: ${formatDate(d.updatedAt!)}${d.version != null ? ' · Sürüm ${d.version}' : ''}',
                    style: TextStyle(color: AppColors.inkSoft, fontSize: 12.5),
                  ),
                ),
              MarkdownLite(d.body!),
            ],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Sık sorulan sorular
// ---------------------------------------------------------------------------

class FaqScreen extends ConsumerWidget {
  const FaqScreen({super.key, this.audience = 'customers'});

  /// customers | merchants
  final String audience;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(faqProvider(audience));
    final meta = ref.watch(metaProvider);
    return Scaffold(
      appBar: AppBar(leading: const AppBackButton(fallback: '/account'), title: const Text('Sık sorulan sorular')),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(faqProvider(audience).future),
        child: async.when(
          loading: () => const ListSkeleton(count: 6, height: 60),
          error: (e, _) => ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(faqProvider(audience))),
          data:
              (items) => ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 32),
                      child: EmptyView(icon: LucideIcons.circleQuestionMark, title: 'Henüz soru eklenmedi'),
                    ),
                  for (final f in items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Card(
                        clipBehavior: Clip.antiAlias,
                        child: Theme(
                          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                          child: ExpansionTile(
                            tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                            expandedCrossAxisAlignment: CrossAxisAlignment.start,
                            leading: Icon(LucideIcons.circleQuestionMark, color: AppColors.brand),
                            title: Text(f.question, style: const TextStyle(fontWeight: FontWeight.w800)),
                            children: [Text(f.answer, style: const TextStyle(height: 1.5))],
                          ),
                        ),
                      ),
                    ),
                  const SectionTitle('Cevabını bulamadın mı?'),
                  Card(
                    child: Column(
                      children: [
                        if (meta.supportWhatsapp != null)
                          ListTile(
                            leading: const Icon(LucideIcons.messageCircle),
                            title: const Text('WhatsApp destek'),
                            onTap: () => openWhatsApp(context, meta.supportWhatsapp!),
                          ),
                        if (meta.supportPhone != null)
                          ListTile(
                            leading: const Icon(LucideIcons.phone),
                            title: const Text('Bizi ara'),
                            subtitle: Text(formatPhone(meta.supportPhone!)),
                            onTap: () => callPhone(context, meta.supportPhone!),
                          ),
                        if (meta.supportEmail != null)
                          ListTile(
                            leading: const Icon(LucideIcons.mail),
                            title: const Text('E-posta'),
                            subtitle: Text(meta.supportEmail!),
                            onTap: () => sendEmail(context, meta.supportEmail!),
                          ),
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
// KVKK başvurusu (md. 11 hakları)
// ---------------------------------------------------------------------------

const _kinds = [
  ('access', 'Bilgi talebi (verilerim işleniyor mu?)'),
  ('export', 'Verilerimin bir kopyası'),
  ('deletion', 'Verilerimin silinmesi'),
  ('correction', 'Düzeltme'),
  ('objection', 'İtiraz'),
  ('other', 'Diğer'),
];

String _statusLabel(String s) => switch (s) {
  'open' => 'Alındı',
  'in_progress' => 'İşlemde',
  'completed' => 'Tamamlandı',
  'rejected' => 'Reddedildi',
  _ => s,
};

Color _statusColor(String s) => switch (s) {
  'completed' => AppColors.success,
  'rejected' => AppColors.danger,
  'in_progress' => AppColors.info,
  _ => AppColors.warning,
};

final myPrivacyRequestsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  return asList(await ref.watch(apiProvider).rpc('my_privacy_requests'));
});

class PrivacyRequestScreen extends ConsumerStatefulWidget {
  const PrivacyRequestScreen({super.key});

  @override
  ConsumerState<PrivacyRequestScreen> createState() => _PrivacyRequestScreenState();
}

class _PrivacyRequestScreenState extends ConsumerState<PrivacyRequestScreen> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _email;
  final _phone = TextEditingController();
  final _message = TextEditingController();
  String? _kind;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final user = ref.read(authControllerProvider).user;
    _name = TextEditingController(text: user?.name ?? '');
    _email = TextEditingController(text: user?.email ?? '');
    _phone.text = user?.phone ?? '';
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_kind == null) {
      setState(() => _error = 'Başvuru türünü seç');
      return;
    }
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(apiProvider).rpc('create_privacy_request', {
        'p_kind': _kind,
        'p_name': _name.text.trim(),
        'p_email': _email.text.trim(),
        'p_phone': _phone.text.trim().isEmpty ? null : _phone.text.trim(),
        'p_message': _message.text.trim().isEmpty ? null : _message.text.trim(),
        'p_client': ref.read(installIdProvider),
      });
      if (!mounted) return;
      ref.invalidate(myPrivacyRequestsProvider);
      _message.clear();
      setState(() => _kind = null);
      await showDialog<void>(
        context: context,
        builder:
            (ctx) => AlertDialog(
              icon: Icon(LucideIcons.mailCheck, size: 44, color: AppColors.success),
              title: const Text('Başvurun alındı'),
              content: const Text('En geç 30 gün içinde sonuçlanır, sana e-postayla bilgi veririz.', textAlign: TextAlign.center),
              actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Tamam'))],
            ),
      );
    } catch (e) {
      final err = ApiException.from(e);
      if (mounted) setState(() => _error = err.fieldErrors.values.firstOrNull ?? err.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loggedIn = ref.watch(authControllerProvider.select((a) => a.isLoggedIn));
    final meta = ref.watch(metaProvider);
    return Scaffold(
      appBar: AppBar(leading: const AppBackButton(fallback: '/account'), title: const Text('KVKK başvurusu')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              '6698 sayılı KVKK\'nın 11. maddesindeki haklarını bu formla kullanabilirsin. '
              'En geç 30 gün içinde yanıtlanır.',
              style: TextStyle(color: AppColors.inkSoft, height: 1.4),
            ),
            if (meta.legalDocs.any((d) => d.key == 'kvkk')) ...[
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => openLegal(context, meta, 'kvkk'),
                  icon: const Icon(LucideIcons.shield, size: 18),
                  label: const Text('KVKK Aydınlatma Metni'),
                ),
              ),
            ],
            const SectionTitle('Talebin'),
            Card(
              child: Column(
                children: [
                  for (final (key, label) in _kinds)
                    ListTile(
                      dense: true,
                      title: Text(label),
                      trailing: Icon(
                        _kind == key ? LucideIcons.circleDot : LucideIcons.circle,
                        color: _kind == key ? AppColors.brand : AppColors.inkSoft,
                      ),
                      onTap:
                          () => setState(() {
                            _kind = key;
                            _error = null;
                          }),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Ad soyad'),
              validator: (v) => (v ?? '').trim().length < 2 ? 'Ad soyad gir' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'E-posta', helperText: 'Yanıt bu adrese gönderilir'),
              validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim()) ? null : 'Geçerli bir e-posta gir',
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Telefon (isteğe bağlı)'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _message,
              minLines: 3,
              maxLines: 6,
              maxLength: 2000,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: const {'correction', 'objection', 'other'}.contains(_kind) ? 'Açıklama (zorunlu)' : 'Açıklama (isteğe bağlı)',
                alignLabelWithHint: true,
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_error!, style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600)),
              ),
            BusyButton(busy: _busy, onPressed: _submit, label: 'Başvuruyu gönder', icon: LucideIcons.send),
            if (loggedIn) ...[const SectionTitle('Başvurularım'), const _MyRequests()],
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

class _MyRequests extends ConsumerWidget {
  const _MyRequests();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(myPrivacyRequestsProvider);
    return async.when(
      loading: () => const Padding(padding: EdgeInsets.all(16), child: LoadingView()),
      error: (e, _) => Text(ApiException.from(e).message, style: TextStyle(color: AppColors.danger)),
      data: (list) {
        if (list.isEmpty) return Text('Henüz başvurun yok.', style: TextStyle(color: AppColors.inkSoft));
        return Column(
          children: [
            for (final r in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _kinds.firstWhere((k) => k.$1 == r['kind'], orElse: () => ('', '${r['kind']}')).$2,
                                style: const TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                            StatusChip(label: _statusLabel('${r['status']}'), color: _statusColor('${r['status']}')),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            if (parseDate(r['createdAt']) != null) 'Başvuru: ${formatDate(parseDate(r['createdAt'])!)}',
                            if (parseDate(r['dueAt']) != null && (r['status'] == 'open' || r['status'] == 'in_progress'))
                              'Son yanıt tarihi: ${formatDate(parseDate(r['dueAt'])!)}',
                          ].join(' · '),
                          style: TextStyle(color: AppColors.inkSoft, fontSize: 12.5),
                        ),
                        if (str(r['response']) != null) ...[
                          const SizedBox(height: 8),
                          Text('Yanıt: ${r['response']}', style: const TextStyle(height: 1.4)),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

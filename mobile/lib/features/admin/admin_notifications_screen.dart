import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/app_theme.dart';
import '../../core/models/models.dart';
import 'admin_providers.dart';
import '../../core/network/api_exception.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../meta/meta.dart';
import 'admin_shell.dart';

// ===========================================================================
// Push bildirim gönderimi (müşterilere / esnaflara / herkese)
// Backend: GET /admin/notifications/audience, GET|POST /admin/notifications
// ===========================================================================

/// Hedef kitle: push Edge Function'ındaki `audience` değerleri
enum PushAudience {
  customers('customers', 'Müşteriler', Icons.people_outline),
  merchants('merchants', 'Esnaflar', Icons.storefront_outlined),
  all('all', 'Herkes', Icons.groups_outlined);

  const PushAudience(this.key, this.label, this.icon);

  final String key;
  final String label;
  final IconData icon;

  static PushAudience from(String? key) => values.firstWhere((a) => a.key == key, orElse: () => all);
}

/// Bildirime dokunulunca uygulamada açılacak sayfa (mobil router yolları)
const _customerRoutes = [
  (null, 'Uygulama ana sayfası'),
  ('/shops', 'Esnaflar listesi'),
  ('/account', 'Hesabım'),
];
const _merchantRoutes = [
  (null, 'Uygulama ana sayfası'),
  ('/merchant/campaigns', 'Esnaf: Kampanyalarım'),
  ('/merchant/subscription', 'Esnaf: Abonelik'),
  ('/merchant/stats', 'Esnaf: İstatistikler'),
  ('/merchant/shop', 'Esnaf: İşletme bilgileri'),
];

String _routeLabel(String? route) =>
    [..._customerRoutes, ..._merchantRoutes].firstWhere((r) => r.$1 == route, orElse: () => (route, route ?? '')).$2;

class PushAudienceCounts {
  const PushAudienceCounts(this.m);

  final Map<String, dynamic> m;

  bool get configured => m['configured'] == true;
  int count(PushAudience a) => parseInt(m[a.key]);
}

class PushNotificationLog {
  const PushNotificationLog(this.m);

  final Map<String, dynamic> m;

  String get title => '${m['title']}';
  String get body => '${m['body']}';
  PushAudience get audience => PushAudience.from(str(m['audience']));
  String? get district => str(m['district']);
  String? get route => str(m['route']);
  int get targetCount => parseInt(m['targetCount']);
  int get successCount => parseInt(m['successCount']);
  int get failureCount => parseInt(m['failureCount']);
  String? get sentByName => str(m['sentByName']);
  DateTime? get createdAt => parseDate(m['createdAt']);

  static PushNotificationLog fromJson(Object? json) => PushNotificationLog(asMap(json));
}

final pushAudienceProvider = FutureProvider.autoDispose.family<PushAudienceCounts, String?>((ref, district) async {
  return PushAudienceCounts(await ref.watch(adminRepositoryProvider).pushAudience(district));
});

final pushHistoryProvider = FutureProvider.autoDispose.family<Paginated<PushNotificationLog>, int>((ref, page) async {
  final p = await ref.watch(adminRepositoryProvider).pushHistory(page);
  return Paginated(items: p.items.map(PushNotificationLog.fromJson).toList(), page: p.page, hasMore: p.hasMore, total: p.total);
});

class AdminNotificationsScreen extends ConsumerStatefulWidget {
  const AdminNotificationsScreen({super.key});

  @override
  ConsumerState<AdminNotificationsScreen> createState() => _AdminNotificationsScreenState();
}

class _AdminNotificationsScreenState extends ConsumerState<AdminNotificationsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _body = TextEditingController();
  PushAudience _audience = PushAudience.customers;
  String? _district;
  String? _route;
  bool _sending = false;
  int _page = 1;

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  List<(String?, String)> get _routeOptions => switch (_audience) {
        PushAudience.customers => _customerRoutes,
        PushAudience.merchants => _merchantRoutes,
        PushAudience.all => _customerRoutes,
      };

  void _setAudience(PushAudience a) => setState(() {
        _audience = a;
        if (!_routeOptions.any((r) => r.$1 == _route)) _route = null;
      });

  Future<void> _send(int recipients) async {
    if (!_formKey.currentState!.validate()) return;
    final meta = ref.read(metaProvider);
    final where = _district == null ? '' : ' (${meta.districtLabel(_district)})';
    final ok = await confirmDialog(
      context,
      title: 'Bildirim gönderilsin mi?',
      message: '"${_title.text.trim()}" bildirimi ${_audience.label.toLowerCase()}$where grubundaki '
          '$recipients cihaza gönderilecek. Bu işlem geri alınamaz.',
      confirmLabel: 'Gönder',
    );
    if (!ok || !mounted) return;

    setState(() => _sending = true);
    try {
      final m = await ref.read(adminRepositoryProvider).sendPush({
        'title': _title.text.trim(),
        'body': _body.text.trim(),
        'audience': _audience.key,
        'district': _district,
        'route': _route,
      });
      if (!mounted) return;
      final failed = parseInt(m['failureCount']);
      showSnack(
        context,
        'Gönderildi: ${parseInt(m['successCount'])} cihaz${failed > 0 ? ' · ulaşılamayan: $failed' : ''}',
      );
      _title.clear();
      _body.clear();
      setState(() => _page = 1);
      ref.invalidate(pushHistoryProvider);
      ref.invalidate(pushAudienceProvider);
    } catch (e) {
      if (mounted) showSnack(context, ApiException.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final compact = isAdminCompact(context);
    final wide = MediaQuery.sizeOf(context).width >= 1180;
    final pad = compact ? 12.0 : 20.0;

    return AdminPage(
      title: 'Bildirimler',
      actions: [
        IconButton(
          tooltip: 'Yenile',
          onPressed: () {
            ref.invalidate(pushHistoryProvider);
            ref.invalidate(pushAudienceProvider);
          },
          icon: const Icon(Icons.refresh),
        ),
      ],
      child: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 520, child: SingleChildScrollView(padding: EdgeInsets.all(pad), child: _composer())),
                const VerticalDivider(width: 1),
                Expanded(child: _history(scrollable: true)),
              ],
            )
          : ListView(
              padding: EdgeInsets.all(pad),
              children: [
                _composer(),
                const SizedBox(height: 24),
                const SectionTitle('Gönderim geçmişi'),
                _history(scrollable: false),
              ],
            ),
    );
  }

  // ---------------------------------------------------------------------------
  // Yeni bildirim formu
  // ---------------------------------------------------------------------------

  Widget _composer() {
    final meta = ref.watch(metaProvider);
    final countsAsync = ref.watch(pushAudienceProvider(_district));
    final counts = countsAsync.value;
    final recipients = counts?.count(_audience) ?? 0;

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (counts != null && !counts.configured)
            Card(
              color: AppColors.warning.withValues(alpha: 0.12),
              child: const Padding(
                padding: EdgeInsets.all(14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.warning_amber_rounded, color: AppColors.warning),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Firebase hizmet hesabı ayarlı değil; bildirim gönderilemez. '
                        'supabase secrets set FIREBASE_SERVICE_ACCOUNT=... komutuyla ekleyip push fonksiyonunu yeniden yükleyin.',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const Text('Kime gönderilsin?', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SegmentedButton<PushAudience>(
              showSelectedIcon: false,
              segments: [
                for (final a in PushAudience.values)
                  ButtonSegment(
                    value: a,
                    icon: Icon(a.icon),
                    label: Text(counts == null ? a.label : '${a.label} (${counts.count(a)})'),
                  ),
              ],
              selected: {_audience},
              onSelectionChanged: (s) => _setAudience(s.first),
            ),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String?>(
            initialValue: _district,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'İlçe',
              helperText: 'Müşteride uygulamada seçtiği ilçe, esnafta işletmesinin ilçesi esas alınır',
            ),
            items: [
              const DropdownMenuItem(value: null, child: Text('Tüm ilçeler')),
              for (final d in meta.districts) DropdownMenuItem(value: d.key, child: Text(d.label)),
            ],
            onChanged: (v) => setState(() => _district = v),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _title,
            maxLength: 65,
            decoration: const InputDecoration(labelText: 'Başlık', hintText: 'ör. Hafta sonu indirimleri başladı!'),
            validator: (v) => (v ?? '').trim().length < 2 ? 'Başlık girin' : null,
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: _body,
            maxLength: 240,
            minLines: 3,
            maxLines: 5,
            decoration: const InputDecoration(labelText: 'Mesaj', alignLabelWithHint: true),
            validator: (v) => (v ?? '').trim().length < 2 ? 'Mesaj girin' : null,
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String?>(
            key: ValueKey(_audience), // kitle değişince seçenekler yenilensin
            initialValue: _route,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Dokununca açılacak sayfa'),
            items: [for (final r in _routeOptions) DropdownMenuItem(value: r.$1, child: Text(r.$2))],
            onChanged: (v) => setState(() => _route = v),
          ),
          const SizedBox(height: 20),
          const Text('Önizleme', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          // Yalnızca önizleme kartı yazarken güncellenir (ekranın tamamı ve geçmiş listesi değil)
          ListenableBuilder(
            listenable: Listenable.merge([_title, _body]),
            builder: (_, _) => _Preview(title: _title.text.trim(), body: _body.text.trim()),
          ),
          const SizedBox(height: 20),
          BusyButton(
            busy: _sending,
            icon: Icons.send,
            label: countsAsync.isLoading ? 'Gönder' : 'Gönder · $recipients cihaz',
            onPressed: counts == null || !counts.configured || recipients == 0 ? null : () => _send(recipients),
          ),
          if (counts != null && counts.configured && recipients == 0)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Bu hedef kitlede bildirim izni vermiş kayıtlı cihaz yok.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.muted),
              ),
            ),
          if (countsAsync.hasError)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                ApiException.from(countsAsync.error!).message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.danger),
              ),
            ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Gönderim geçmişi
  // ---------------------------------------------------------------------------

  Widget _history({required bool scrollable}) {
    final async = ref.watch(pushHistoryProvider(_page));
    final meta = ref.watch(metaProvider);

    return async.when(
      loading: () => const Padding(padding: EdgeInsets.all(32), child: LoadingView()),
      error: (e, _) => ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(pushHistoryProvider(_page))),
      data: (page) {
        if (page.items.isEmpty) {
          return const EmptyView(
            icon: Icons.notifications_none,
            title: 'Henüz bildirim gönderilmedi',
            subtitle: 'Gönderdiğiniz bildirimler burada listelenir.',
          );
        }
        Widget card(PushNotificationLog n) => AdminListCard(
              leading: Icon(n.audience.icon),
              title: n.title,
              subtitle: [
                n.body,
                [
                  n.audience.label,
                  n.district == null ? 'Tüm ilçeler' : meta.districtLabel(n.district),
                  if (n.route != null) '→ ${_routeLabel(n.route)}',
                ].join(' · '),
              ].join('\n'),
              info: [
                StatusChip(
                  label: '${n.successCount}/${n.targetCount} ulaştı',
                  color: n.failureCount == 0 ? AppColors.success : AppColors.warning,
                ),
                if (n.createdAt != null)
                  Text(
                    '${formatDateTime(n.createdAt!)}${n.sentByName == null ? '' : ' · ${n.sentByName}'}',
                    style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
                  ),
              ],
            );
        final pager = PaginationBar(page: page.page, hasMore: page.hasMore, total: page.total, onPage: (p) => setState(() => _page = p));

        if (!scrollable) {
          return Column(children: [for (final n in page.items) Padding(padding: const EdgeInsets.only(bottom: 8), child: card(n)), pager]);
        }
        return Column(
          children: [
            Expanded(
              child: ListView.separated(
                padding: adminListPadding(context),
                itemCount: page.items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (_, i) => card(page.items[i]),
              ),
            ),
            pager,
          ],
        );
      },
    );
  }
}

/// Telefonda görüneceği hâle yakın bildirim önizlemesi
class _Preview extends StatelessWidget {
  const _Preview({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.brandSoft,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.asset('assets/images/app_icon.png', width: 36, height: 36),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Hatay Mobil Esnafım · şimdi', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                const SizedBox(height: 2),
                Text(
                  title.isEmpty ? 'Bildirim başlığı' : title,
                  style: TextStyle(fontWeight: FontWeight.w700, color: title.isEmpty ? AppColors.muted : null),
                ),
                Text(
                  body.isEmpty ? 'Bildirim mesajı burada görünecek' : body,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: body.isEmpty ? AppColors.muted : null),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

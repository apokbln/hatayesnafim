import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/app_theme.dart';
import '../../core/models/models.dart';
import '../../core/network/api_exception.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../account/account_screen.dart';
import '../meta/meta.dart';
import 'admin_providers.dart';
import 'admin_shell.dart';
import 'admin_shop_forms.dart';

String subscriptionLabel(SubscriptionInfo s) {
  if (s.endsAt == null) return 'Abonelik yok';
  if (s.isActive) return '${formatDate(s.endsAt!)} · ${s.daysLeft} gün';
  return 'Bitti: ${formatDate(s.endsAt!)}';
}

Color subscriptionColor(SubscriptionInfo s) {
  if (!s.isActive) return AppColors.danger;
  if (s.daysLeft <= 7) return AppColors.warning;
  return AppColors.success;
}

// ===========================================================================
// Esnaf listesi
// ===========================================================================

class AdminShopsScreen extends ConsumerStatefulWidget {
  const AdminShopsScreen({super.key, this.initialStatus, this.initialSubscription});

  final String? initialStatus;
  final String? initialSubscription;

  @override
  ConsumerState<AdminShopsScreen> createState() => _AdminShopsScreenState();
}

class _AdminShopsScreenState extends ConsumerState<AdminShopsScreen> {
  late String _status = widget.initialStatus ?? 'all';
  late String? _subscription = widget.initialSubscription;
  String? _district;
  String _q = '';
  int _page = 1;
  final _search = TextEditingController();

  @override
  void didUpdateWidget(covariant AdminShopsScreen old) {
    super.didUpdateWidget(old);
    // Genel bakıştan farklı bir filtreyle gelindiyse uygula
    if (old.initialStatus != widget.initialStatus || old.initialSubscription != widget.initialSubscription) {
      setState(() {
        _status = widget.initialStatus ?? 'all';
        _subscription = widget.initialSubscription;
        _page = 1;
      });
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _createShop() async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => const AdminShopFormDialog());
    if (body == null || !mounted) return;
    try {
      final result = await ref.read(adminRepositoryProvider).createShop(body);
      ref.invalidate(adminShopsProvider);
      ref.invalidate(adminDashboardProvider);
      if (!mounted) return;
      final owner = body['owner'] as Map<String, dynamic>;
      await showTempPasswordDialog(
        context,
        name: '${owner['name']}',
        email: '${owner['email']}',
        password: result.temporaryPassword,
        phone: (owner['phone'] as String?) ?? result.shop.whatsapp ?? result.shop.phone,
      );
      if (mounted) context.go('/shops/${result.shop.id}');
    } catch (e) {
      if (mounted) showSnack(context, ApiException.from(e).message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = ref.watch(metaProvider);
    final query = (status: _status == 'all' ? null : _status, subscription: _subscription, district: _district, q: _q, page: _page);
    final async = ref.watch(adminShopsProvider(query));

    return AdminPage(
      title: 'Esnaflar',
      actions: [
        if (isAdminCompact(context))
          IconButton(tooltip: 'Yeni esnaf', onPressed: _createShop, icon: const Icon(Icons.add_business))
        else ...[
          FilledButton.icon(onPressed: _createShop, icon: const Icon(Icons.add_business), label: const Text('Yeni esnaf')),
          const SizedBox(width: 8),
        ],
        IconButton(onPressed: () => ref.invalidate(adminShopsProvider), icon: const Icon(Icons.refresh)),
      ],
      filters: Wrap(
        spacing: 12,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          AdminSegmentScroller(
            child: SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'all', label: Text('Tümü')),
                ButtonSegment(value: ShopStatus.pending, label: Text('Bekleyen')),
                ButtonSegment(value: ShopStatus.approved, label: Text('Onaylı')),
                ButtonSegment(value: ShopStatus.rejected, label: Text('Reddedilen')),
                ButtonSegment(value: ShopStatus.suspended, label: Text('Askıda')),
              ],
              selected: {_status},
              onSelectionChanged: (s) => setState(() {
                _status = s.first;
                _page = 1;
              }),
            ),
          ),
          AdminFilterField(
            width: 230,
            child: DropdownButtonFormField<String?>(
              value: _subscription,
              isExpanded: true,
              isDense: true,
              decoration: const InputDecoration(labelText: 'Abonelik'),
              items: const [
                DropdownMenuItem(value: null, child: Text('Tümü')),
                DropdownMenuItem(value: 'active', child: Text('Aktif')),
                DropdownMenuItem(value: 'expiring', child: Text('7 gün içinde bitecek')),
                DropdownMenuItem(value: 'expired', child: Text('Süresi dolmuş')),
                DropdownMenuItem(value: 'none', child: Text('Hiç başlamamış')),
              ],
              onChanged: (v) => setState(() {
                _subscription = v;
                _page = 1;
              }),
            ),
          ),
          AdminFilterField(
            width: 180,
            child: DropdownButtonFormField<String?>(
              value: _district,
              isExpanded: true,
              isDense: true,
              decoration: const InputDecoration(labelText: 'İlçe'),
              items: [
                const DropdownMenuItem(value: null, child: Text('Tümü')),
                for (final d in meta.districts) DropdownMenuItem(value: d.key, child: Text(d.label)),
              ],
              onChanged: (v) => setState(() {
                _district = v;
                _page = 1;
              }),
            ),
          ),
          AdminFilterField(
            width: 240,
            child: TextField(
              controller: _search,
              decoration: const InputDecoration(labelText: 'İşletme adı', prefixIcon: Icon(Icons.search), isDense: true),
              onSubmitted: (v) => setState(() {
                _q = v.trim();
                _page = 1;
              }),
            ),
          ),
        ],
      ),
      child: async.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(adminShopsProvider(query))),
        data: (page) => Column(
          children: [
            Expanded(
              child: page.items.isEmpty
                  ? const EmptyView(icon: Icons.storefront_outlined, title: 'Kayıt bulunamadı')
                  : ListView.separated(
                      padding: adminListPadding(context),
                      itemCount: page.items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final s = page.items[i];
                        return AdminListCard(
                          leading: ShopAvatar(logoUrl: s.logoUrl, radius: 22),
                          title: s.name,
                          subtitle: '${meta.categoryLabel(s.category)} · ${meta.districtLabel(s.district)}'
                              '${s.owner != null ? '\n${s.owner!.name} · ${s.owner!.email} · ${formatPhone(s.owner!.phone ?? s.phone)}' : ''}',
                          info: [
                            ShopStatusChip(status: s.status),
                            Text(subscriptionLabel(s.subscription), style: TextStyle(fontSize: 12, color: subscriptionColor(s.subscription))),
                          ],
                          onTap: () => context.go('/shops/${s.id}'),
                        );
                      },
                    ),
            ),
            PaginationBar(page: page.page, hasMore: page.hasMore, total: page.total, onPage: (p) => setState(() => _page = p)),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
// Esnaf detayı + onay / red / askı / abonelik işlemleri
// ===========================================================================

class AdminShopDetailScreen extends ConsumerWidget {
  const AdminShopDetailScreen({super.key, required this.id});

  final String id;

  Future<void> _run(BuildContext context, WidgetRef ref, Future<void> Function() action, String success) async {
    try {
      await action();
      invalidateAdminShopData(ref, id);
      if (context.mounted) showSnack(context, success);
    } catch (e) {
      if (context.mounted) showSnack(context, ApiException.from(e).message, error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(adminShopDetailProvider(id));
    final meta = ref.watch(metaProvider);
    final repo = ref.read(adminRepositoryProvider);

    return AdminPage(
      title: 'Esnaf Detayı',
      backTo: '/shops',
      actions: [IconButton(onPressed: () => ref.invalidate(adminShopDetailProvider(id)), icon: const Icon(Icons.refresh))],
      child: async.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(adminShopDetailProvider(id))),
        data: (d) {
          final s = d.shop;
          final theme = Theme.of(context);

          Future<void> approve() async {
            final days = await promptText(
              context,
              title: 'İşletmeyi onayla',
              label: 'Ücretsiz deneme süresi (gün, 0 = yok)',
              initial: '${meta.trialDays}',
              confirmLabel: 'Onayla',
              keyboardType: TextInputType.number,
            );
            if (days == null || !context.mounted) return;
            await _run(context, ref, () => repo.approve(id, int.tryParse(days) ?? meta.trialDays), 'İşletme onaylandı');
          }

          Future<void> reject() async {
            final reason = await promptText(context, title: 'Başvuruyu reddet', label: 'Red sebebi (esnafa gösterilir)', confirmLabel: 'Reddet', minLength: 3, maxLines: 3);
            if (reason == null || !context.mounted) return;
            await _run(context, ref, () => repo.reject(id, reason), 'Başvuru reddedildi');
          }

          Future<void> suspend() async {
            final reason = await promptText(context, title: 'İşletmeyi askıya al', label: 'Sebep (esnafa gösterilir)', confirmLabel: 'Askıya al', minLength: 3, maxLines: 3);
            if (reason == null || !context.mounted) return;
            await _run(context, ref, () => repo.suspend(id, reason), 'İşletme askıya alındı, kampanyaları gizlendi');
          }

          Future<void> reactivate() async {
            final ok = await confirmDialog(context, title: 'Yeniden aktifleştir', message: '${s.name} tekrar yayına alınsın mı?');
            if (ok && context.mounted) await _run(context, ref, () => repo.reactivate(id), 'İşletme yeniden aktif');
          }

          Future<void> editShop() async {
            final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => AdminShopFormDialog(shop: s));
            if (body == null || !context.mounted) return;
            await _run(context, ref, () => repo.updateShop(id, body), 'İşletme bilgileri güncellendi');
          }

          Future<void> resetPassword() async {
            final owner = s.owner;
            if (owner == null) return;
            final ok = await confirmDialog(
              context,
              title: 'Geçici şifre ata',
              message: '${owner.name} için yeni bir geçici şifre üretilecek. Mevcut şifresi ve tüm oturumları geçersiz olacak.',
              confirmLabel: 'Şifre üret',
            );
            if (!ok || !context.mounted) return;
            try {
              final pwd = await repo.resetPassword(owner.id);
              if (!context.mounted) return;
              await showTempPasswordDialog(context, name: owner.name, email: owner.email, password: pwd, phone: owner.phone ?? s.whatsapp ?? s.phone);
            } catch (e) {
              if (context.mounted) showSnack(context, ApiException.from(e).message, error: true);
            }
          }

          Future<void> subscription() async {
            final result = await showDialog<_SubscriptionResult>(
              context: context,
              builder: (_) => _SubscriptionDialog(current: s.subscription, defaultAmount: meta.priceTry),
            );
            if (result == null || !context.mounted) return;
            await _run(
              context,
              ref,
              () => repo.updateSubscription(id, extendDays: result.extendDays, endsAt: result.endsAt, amount: result.amount, note: result.note),
              'Abonelik güncellendi',
            );
          }

          final compact = isAdminCompact(context);
          return SingleChildScrollView(
            padding: EdgeInsets.all(compact ? 12 : 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Başlık + işlemler
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ShopAvatar(logoUrl: s.logoUrl, radius: compact ? 24 : 30),
                    Text(s.name, style: (compact ? theme.textTheme.titleLarge : theme.textTheme.headlineSmall)?.copyWith(fontWeight: FontWeight.w800)),
                    ShopStatusChip(status: s.status),
                    if (!compact) const SizedBox(width: 12),
                    if (s.status == ShopStatus.pending || s.status == ShopStatus.rejected)
                      FilledButton.icon(onPressed: approve, icon: const Icon(Icons.check), label: const Text('Onayla')),
                    if (s.status == ShopStatus.pending)
                      OutlinedButton.icon(onPressed: reject, icon: const Icon(Icons.close), label: const Text('Reddet')),
                    if (s.status == ShopStatus.approved)
                      OutlinedButton.icon(onPressed: suspend, icon: const Icon(Icons.block), label: const Text('Askıya al')),
                    if (s.status == ShopStatus.suspended)
                      FilledButton.icon(onPressed: reactivate, icon: const Icon(Icons.play_arrow), label: const Text('Yeniden aktifleştir')),
                    OutlinedButton.icon(onPressed: editShop, icon: const Icon(Icons.edit_outlined), label: const Text('Bilgileri düzenle')),
                  ],
                ),
                if (s.statusReason != null) ...[
                  const SizedBox(height: 12),
                  Text('Not: ${s.statusReason}', style: const TextStyle(color: AppColors.danger)),
                ],
                const SizedBox(height: 20),
                Wrap(
                  spacing: 16,
                  runSpacing: 16,
                  children: [
                    _InfoCard(
                      title: 'İşletme bilgileri',
                      rows: [
                        ('Kategori', meta.categoryLabel(s.category)),
                        ('İlçe', meta.districtLabel(s.district)),
                        if (s.neighborhood != null) ('Mahalle', s.neighborhood!),
                        ('Adres', s.address),
                        ('Telefon', formatPhone(s.phone)),
                        if (s.whatsapp != null) ('WhatsApp', formatPhone(s.whatsapp!)),
                        if (s.description != null) ('Tanıtım', s.description!),
                        if (s.createdAt != null) ('Kayıt', formatDateTime(s.createdAt!)),
                      ],
                    ),
                    if (s.owner != null)
                      _InfoCard(
                        title: 'Hesap sahibi',
                        rows: [
                          ('Ad Soyad', s.owner!.name),
                          ('E-posta', s.owner!.email),
                          if (s.owner!.phone != null) ('Cep', formatPhone(s.owner!.phone!)),
                          ('Hesap', s.owner!.isActive ? 'Aktif' : 'Devre dışı'),
                        ],
                        footer: FilledButton.tonalIcon(onPressed: resetPassword, icon: const Icon(Icons.key), label: const Text('Geçici şifre ata')),
                      ),
                    _InfoCard(
                      title: 'Abonelik',
                      rows: [
                        ('Durum', s.subscription.isActive ? 'Aktif' : (s.subscription.neverStarted ? 'Başlamadı' : 'Süresi doldu')),
                        if (s.subscription.endsAt != null) ('Bitiş', formatDate(s.subscription.endsAt!)),
                        if (s.subscription.isActive) ('Kalan', '${s.subscription.daysLeft} gün'),
                        ('Kampanyalar', '${d.activeCampaigns} yayında / ${d.totalCampaigns} toplam'),
                      ],
                      footer: Wrap(
                        spacing: 8,
                        children: [
                          FilledButton.tonalIcon(onPressed: subscription, icon: const Icon(Icons.event_repeat), label: const Text('Süre ekle / ayarla')),
                          TextButton(onPressed: () => context.go('/campaigns?shopId=${s.id}'), child: const Text('Kampanyalarını gör')),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                Text('Ödeme / uzatma geçmişi', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                if (d.payments.isEmpty)
                  const Text('Kayıt yok', style: TextStyle(color: AppColors.muted))
                else
                  Card(
                    child: Column(
                      children: [
                        for (final p in d.payments)
                          ListTile(
                            leading: const Icon(Icons.receipt_long_outlined),
                            title: Text(p.amount > 0 ? formatPrice(p.amount) : 'Ücretsiz'),
                            subtitle: Text([
                              if (p.coveredFrom != null && p.coveredTo != null) '${formatDate(p.coveredFrom!)} → ${formatDate(p.coveredTo!)}',
                              if (p.note != null) p.note!,
                              if (compact && p.paidAt != null) formatDateTime(p.paidAt!),
                            ].join(' · ')),
                            trailing: !compact && p.paidAt != null ? Text(formatDateTime(p.paidAt!)) : null,
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.title, required this.rows, this.footer});

  final String title;
  final List<(String, String)> rows;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    // En fazla 380 px; telefonda ekran genişliğine sığar
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 380),
      child: SizedBox(
        width: double.infinity,
        child: Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              for (final r in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 92, child: Text(r.$1, style: const TextStyle(color: AppColors.muted))),
                      Expanded(child: SelectableText(r.$2)),
                    ],
                  ),
                ),
              if (footer != null) ...[const SizedBox(height: 12), footer!],
            ],
          ),
        ),
      ),
      ),
    );
  }
}

class _SubscriptionResult {
  const _SubscriptionResult({this.extendDays, this.endsAt, this.amount, this.note});

  final int? extendDays;
  final DateTime? endsAt;
  final double? amount;
  final String? note;
}

class _SubscriptionDialog extends StatefulWidget {
  const _SubscriptionDialog({required this.current, required this.defaultAmount});

  final SubscriptionInfo current;
  final double defaultAmount;

  @override
  State<_SubscriptionDialog> createState() => _SubscriptionDialogState();
}

class _SubscriptionDialogState extends State<_SubscriptionDialog> {
  String _mode = 'extend';
  final _days = TextEditingController(text: '30');
  late final _amount = TextEditingController(text: priceToInput(widget.defaultAmount > 0 ? widget.defaultAmount : null));
  final _note = TextEditingController();
  DateTime? _endsAt;

  @override
  void dispose() {
    _days.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  DateTime get _base {
    final now = DateTime.now();
    final end = widget.current.endsAt;
    return end != null && end.isAfter(now) ? end : now;
  }

  @override
  Widget build(BuildContext context) {
    final days = int.tryParse(_days.text) ?? 0;
    return AlertDialog(
      scrollable: true,
      insetPadding: isAdminCompact(context) ? const EdgeInsets.symmetric(horizontal: 16, vertical: 24) : null,
      title: const Text('Abonelik süresi'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Mevcut: ${subscriptionLabel(widget.current)}', style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: 14),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'extend', label: Text('Gün ekle')),
                ButtonSegment(value: 'date', label: Text('Tarih belirle')),
              ],
              selected: {_mode},
              onSelectionChanged: (s) => setState(() => _mode = s.first),
            ),
            const SizedBox(height: 14),
            if (_mode == 'extend') ...[
              TextField(
                controller: _days,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(labelText: 'Eklenecek gün'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                for (final n in [30, 90, 180, 365])
                  ActionChip(label: Text('$n gün'), onPressed: () => setState(() => _days.text = '$n')),
              ]),
              const SizedBox(height: 8),
              if (days > 0) Text('Yeni bitiş: ${formatDate(_base.add(Duration(days: days)))}', style: const TextStyle(fontWeight: FontWeight.w600)),
            ] else
              OutlinedButton.icon(
                icon: const Icon(Icons.event),
                label: Text(_endsAt == null ? 'Bitiş tarihi seç' : formatDate(_endsAt!)),
                onPressed: () async {
                  final now = DateTime.now();
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _endsAt ?? _base.add(const Duration(days: 30)),
                    firstDate: now.subtract(const Duration(days: 365)),
                    lastDate: now.add(const Duration(days: 3 * 365)),
                  );
                  if (picked != null) setState(() => _endsAt = DateTime(picked.year, picked.month, picked.day, 23, 59));
                },
              ),
            const SizedBox(height: 14),
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Alınan ödeme (₺, ücretsizse boş)', suffixText: '₺'),
            ),
            const SizedBox(height: 10),
            TextField(controller: _note, decoration: const InputDecoration(labelText: 'Not (ör. Havale, Elden)')),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
        FilledButton(
          onPressed: () {
            if (_mode == 'extend' && days <= 0) return;
            if (_mode == 'date' && _endsAt == null) return;
            Navigator.pop(
              context,
              _SubscriptionResult(
                extendDays: _mode == 'extend' ? days : null,
                endsAt: _mode == 'date' ? _endsAt : null,
                amount: parsePriceInput(_amount.text),
                note: _note.text.trim(),
              ),
            );
          },
          child: const Text('Kaydet'),
        ),
      ],
    );
  }
}

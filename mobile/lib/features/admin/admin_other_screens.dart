import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/app_theme.dart';
import '../../core/models/models.dart';
import '../../core/network/api_exception.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../auth/auth_controller.dart';
import '../meta/meta.dart';
import 'admin_providers.dart';
import 'admin_shell.dart';
import 'admin_shop_forms.dart';

// ===========================================================================
// Kampanya moderasyonu
// ===========================================================================

class AdminCampaignsScreen extends ConsumerStatefulWidget {
  const AdminCampaignsScreen({super.key, this.shopId});

  final String? shopId;

  @override
  ConsumerState<AdminCampaignsScreen> createState() => _AdminCampaignsScreenState();
}

class _AdminCampaignsScreenState extends ConsumerState<AdminCampaignsScreen> {
  String? _hidden;
  String? _status = 'active';
  String _q = '';
  int _page = 1;

  @override
  void didUpdateWidget(covariant AdminCampaignsScreen old) {
    super.didUpdateWidget(old);
    if (old.shopId != widget.shopId) setState(() => _page = 1);
  }

  Future<void> _run(Future<void> Function() action, String success) async {
    try {
      await action();
      ref.invalidate(adminCampaignsProvider);
      ref.invalidate(adminDashboardProvider);
      if (mounted) showSnack(context, success);
    } catch (e) {
      if (mounted) showSnack(context, ApiException.from(e).message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = ref.watch(metaProvider);
    final repo = ref.read(adminRepositoryProvider);
    final query = (shopId: widget.shopId, hidden: _hidden, status: _status, q: _q, page: _page);
    final async = ref.watch(adminCampaignsProvider(query));

    return AdminPage(
      title: widget.shopId == null ? 'Kampanyalar' : (isAdminCompact(context) ? 'Kampanyalar (işletme)' : 'Kampanyalar (tek işletme)'),
      actions: [
        if (widget.shopId != null)
          isAdminCompact(context)
              ? IconButton(tooltip: 'İşletme filtresini kaldır', onPressed: () => context.go('/campaigns'), icon: const Icon(Icons.filter_alt_off_outlined))
              : TextButton.icon(onPressed: () => context.go('/campaigns'), icon: const Icon(Icons.clear), label: const Text('Filtreyi kaldır')),
        IconButton(onPressed: () => ref.invalidate(adminCampaignsProvider), icon: const Icon(Icons.refresh)),
      ],
      filters: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          AdminFilterField(
            width: 180,
            child: DropdownButtonFormField<String?>(
              value: _status,
              isExpanded: true,
              isDense: true,
              decoration: const InputDecoration(labelText: 'Süre'),
              items: const [
                DropdownMenuItem(value: null, child: Text('Tümü')),
                DropdownMenuItem(value: 'active', child: Text('Devam eden')),
                DropdownMenuItem(value: 'expired', child: Text('Biten')),
              ],
              onChanged: (v) => setState(() {
                _status = v;
                _page = 1;
              }),
            ),
          ),
          AdminFilterField(
            width: 180,
            child: DropdownButtonFormField<String?>(
              value: _hidden,
              isExpanded: true,
              isDense: true,
              decoration: const InputDecoration(labelText: 'Görünürlük'),
              items: const [
                DropdownMenuItem(value: null, child: Text('Tümü')),
                DropdownMenuItem(value: 'false', child: Text('Görünür')),
                DropdownMenuItem(value: 'true', child: Text('Admin gizledi')),
              ],
              onChanged: (v) => setState(() {
                _hidden = v;
                _page = 1;
              }),
            ),
          ),
          AdminFilterField(
            width: 260,
            child: TextField(
              decoration: const InputDecoration(labelText: 'Başlıkta ara', prefixIcon: Icon(Icons.search), isDense: true),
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
        error: (e, _) => ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(adminCampaignsProvider(query))),
        data: (page) => Column(
          children: [
            Expanded(
              child: page.items.isEmpty
                  ? const EmptyView(icon: Icons.local_offer_outlined, title: 'Kampanya bulunamadı')
                  : ListView.separated(
                      padding: adminListPadding(context),
                      itemCount: page.items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final c = page.items[i];
                        return AdminListCard(
                          leading: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: SizedBox(width: 64, height: 64, child: AppNetworkImage(url: c.image?.url)),
                          ),
                          title: c.title,
                          subtitle: '${c.shop.name} · ${meta.districtLabel(c.shop.district)}\n'
                              '${formatShortDate(c.startsAt)} – ${formatDate(c.endsAt)}'
                              '${c.hasPrice ? ' · ${formatPrice(c.newPrice!)} (eski ${formatPrice(c.oldPrice!)})' : ''}'
                              ' · ${c.viewCount} görüntülenme',
                          info: [
                            StatusChip(
                              label: CampaignStatus.label(c.status),
                              color: c.status == CampaignStatus.active
                                  ? AppColors.success
                                  : c.status == CampaignStatus.hidden
                                      ? AppColors.danger
                                      : AppColors.muted,
                            ),
                          ],
                          actions: [
                            IconButton(
                              tooltip: c.isHiddenByAdmin ? 'Görünür yap' : 'Gizle',
                              icon: Icon(c.isHiddenByAdmin ? Icons.visibility : Icons.visibility_off_outlined),
                              onPressed: () => _run(
                                () => repo.hideCampaign(c.id, !c.isHiddenByAdmin),
                                c.isHiddenByAdmin ? 'Kampanya tekrar görünür' : 'Kampanya gizlendi',
                              ),
                            ),
                            IconButton(
                              tooltip: 'Sil',
                              icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                              onPressed: () async {
                                final ok = await confirmDialog(context,
                                    title: 'Kampanyayı sil', message: '"${c.title}" kalıcı olarak silinsin mi?', confirmLabel: 'Sil', destructive: true);
                                if (ok) await _run(() => repo.deleteCampaign(c.id), 'Kampanya silindi');
                              },
                            ),
                          ],
                          onTap: () => context.go('/shops/${c.shop.id}'),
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
// Kullanıcılar
// ===========================================================================

class AdminUsersScreen extends ConsumerStatefulWidget {
  const AdminUsersScreen({super.key});

  @override
  ConsumerState<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends ConsumerState<AdminUsersScreen> {
  String? _role;
  String _q = '';
  int _page = 1;

  @override
  Widget build(BuildContext context) {
    final query = (role: _role, q: _q, page: _page);
    final async = ref.watch(adminUsersProvider(query));
    final me = ref.watch(authControllerProvider).user;

    return AdminPage(
      title: 'Kullanıcılar',
      actions: [IconButton(onPressed: () => ref.invalidate(adminUsersProvider), icon: const Icon(Icons.refresh))],
      filters: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          AdminSegmentScroller(
            child: SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'all', label: Text('Tümü')),
                ButtonSegment(value: UserRole.customer, label: Text('Müşteri')),
                ButtonSegment(value: UserRole.merchant, label: Text('Esnaf')),
                ButtonSegment(value: UserRole.admin, label: Text('Admin')),
              ],
              selected: {_role ?? 'all'},
              onSelectionChanged: (s) => setState(() {
                _role = s.first == 'all' ? null : s.first;
                _page = 1;
              }),
            ),
          ),
          AdminFilterField(
            width: 280,
            child: TextField(
              decoration: const InputDecoration(labelText: 'Ad, e-posta veya telefon', prefixIcon: Icon(Icons.search), isDense: true),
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
        error: (e, _) => ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(adminUsersProvider(query))),
        data: (page) => Column(
          children: [
            Expanded(
              child: ListView.separated(
                padding: adminListPadding(context),
                itemCount: page.items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, i) {
                  final u = page.items[i];
                  return AdminListCard(
                    leading: CircleAvatar(child: Text(u.name.isNotEmpty ? u.name[0].toUpperCase() : '?')),
                    title: u.name,
                    subtitle: [
                      u.email,
                      if (u.phone != null) formatPhone(u.phone!),
                      if (u.createdAt != null) 'Kayıt: ${formatDate(u.createdAt!)}',
                      if (u.lastLoginAt != null) 'Son giriş: ${formatDateTime(u.lastLoginAt!)}',
                    ].join(' · '),
                    info: [
                      StatusChip(
                        label: UserRole.label(u.role),
                        color: u.isAdmin ? AppColors.danger : (u.isMerchant ? AppColors.info : AppColors.muted),
                      ),
                    ],
                    actions: [
                    if (u.id != me?.id)
                      IconButton(
                        tooltip: 'Geçici şifre ata',
                        icon: const Icon(Icons.key_outlined),
                        onPressed: () async {
                          final ok = await confirmDialog(context,
                              title: 'Geçici şifre ata',
                              message: '${u.name} için yeni bir geçici şifre üretilecek. Mevcut şifresi ve tüm oturumları geçersiz olacak.',
                              confirmLabel: 'Şifre üret');
                          if (!ok) return;
                          try {
                            final pwd = await ref.read(adminRepositoryProvider).resetPassword(u.id);
                            ref.invalidate(adminUsersProvider);
                            if (context.mounted) {
                              await showTempPasswordDialog(context, name: u.name, email: u.email, password: pwd, phone: u.phone);
                            }
                          } catch (e) {
                            if (context.mounted) showSnack(context, ApiException.from(e).message, error: true);
                          }
                        },
                      ),
                    Tooltip(
                      message: u.isActive ? 'Aktif' : 'Devre dışı',
                      child: Switch(
                        value: u.isActive,
                        onChanged: u.id == me?.id
                            ? null
                            : (v) async {
                                if (!v) {
                                  final ok = await confirmDialog(context,
                                      title: 'Hesabı devre dışı bırak',
                                      message: '${u.name} artık giriş yapamayacak ve tüm oturumları kapanacak.',
                                      confirmLabel: 'Devre dışı bırak',
                                      destructive: true);
                                  if (!ok) return;
                                }
                                try {
                                  await ref.read(adminRepositoryProvider).setUserActive(u.id, v);
                                  ref.invalidate(adminUsersProvider);
                                } catch (e) {
                                  if (context.mounted) showSnack(context, ApiException.from(e).message, error: true);
                                }
                              },
                      ),
                    ),
                    ],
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
// Ödemeler (manuel abonelik kayıtları)
// ===========================================================================

class AdminPaymentsScreen extends ConsumerStatefulWidget {
  const AdminPaymentsScreen({super.key});

  @override
  ConsumerState<AdminPaymentsScreen> createState() => _AdminPaymentsScreenState();
}

class _AdminPaymentsScreenState extends ConsumerState<AdminPaymentsScreen> {
  int _page = 1;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(adminPaymentsProvider(_page));
    return AdminPage(
      title: 'Ödemeler ve Uzatmalar',
      actions: [IconButton(onPressed: () => ref.invalidate(adminPaymentsProvider), icon: const Icon(Icons.refresh))],
      child: async.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(adminPaymentsProvider(_page))),
        data: (page) => Column(
          children: [
            Expanded(
              child: page.items.isEmpty
                  ? const EmptyView(
                      icon: Icons.receipt_long_outlined,
                      title: 'Henüz kayıt yok',
                      subtitle: 'Esnaf detayındaki "Süre ekle" ile yapılan uzatmalar burada listelenir.',
                    )
                  : ListView.separated(
                      padding: adminListPadding(context),
                      itemCount: page.items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final p = page.items[i];
                        return AdminListCard(
                          leading: const Icon(Icons.receipt_long_outlined),
                          title: '${p.shopName ?? 'İşletme'} · ${p.amount > 0 ? formatPrice(p.amount) : 'Ücretsiz'}',
                          subtitle: [
                            if (p.coveredFrom != null && p.coveredTo != null) '${formatDate(p.coveredFrom!)} → ${formatDate(p.coveredTo!)}',
                            if (p.note != null) p.note!,
                          ].join(' · '),
                          info: [if (p.paidAt != null) Text(formatDateTime(p.paidAt!), style: const TextStyle(fontSize: 12.5))],
                          onTap: p.shopId == null ? null : () => context.go('/shops/${p.shopId}'),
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
// Şikayetler (Google Play kullanıcı içeriği politikası: bildirimlerin incelenmesi)
// ===========================================================================

class AdminReportsScreen extends ConsumerStatefulWidget {
  const AdminReportsScreen({super.key});

  @override
  ConsumerState<AdminReportsScreen> createState() => _AdminReportsScreenState();
}

class _AdminReportsScreenState extends ConsumerState<AdminReportsScreen> {
  String? _status = 'open';
  int _page = 1;

  static const _statusLabels = {'open': 'Açık', 'resolved': 'Gereği yapıldı', 'dismissed': 'Haksız bulundu'};

  Future<void> _update(AdminReport r, String status, {bool hideCampaign = false, String success = 'Şikayet güncellendi'}) async {
    String? note;
    if (status != 'open') {
      note = await _askNote(context, status == 'dismissed' ? 'Haksız bulundu' : 'Gereği yapıldı');
      if (note == null) return; // vazgeçildi
    }
    try {
      await ref.read(adminRepositoryProvider).updateReport(r.id, status: status, adminNote: note, hideCampaign: hideCampaign);
      ref.invalidate(adminReportsProvider);
      ref.invalidate(adminDashboardProvider);
      if (hideCampaign) ref.invalidate(adminCampaignsProvider);
      if (mounted) showSnack(context, success);
    } catch (e) {
      if (mounted) showSnack(context, ApiException.from(e).message, error: true);
    }
  }

  /// İsteğe bağlı admin notu; null → vazgeçildi
  Future<String?> _askNote(BuildContext context, String title) {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: SizedBox(
          width: 400,
          child: TextField(
            controller: c,
            maxLength: 300,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Not (isteğe bağlı)', hintText: 'Ör. esnafla görüşüldü, fiyat düzeltildi'),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Kaydet')),
        ],
      ),
    );
    // Not: denetleyici, kapanış animasyonu sırasında hâlâ kullanıldığı için burada dispose edilmez
  }

  @override
  Widget build(BuildContext context) {
    final query = (status: _status, page: _page);
    final async = ref.watch(adminReportsProvider(query));

    return AdminPage(
      title: 'Şikayetler',
      actions: [IconButton(onPressed: () => ref.invalidate(adminReportsProvider), icon: const Icon(Icons.refresh))],
      filters: Align(
        alignment: Alignment.centerLeft,
        child: AdminFilterField(
          width: 220,
          child: DropdownButtonFormField<String?>(
            value: _status,
            isExpanded: true,
            isDense: true,
            decoration: const InputDecoration(labelText: 'Durum'),
            items: [
              const DropdownMenuItem(value: null, child: Text('Tümü')),
              for (final e in _statusLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) => setState(() {
              _status = v;
              _page = 1;
            }),
          ),
        ),
      ),
      child: async.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(adminReportsProvider(query))),
        data: (page) => Column(
          children: [
            Expanded(
              child: page.items.isEmpty
                  ? EmptyView(icon: Icons.flag_outlined, title: _status == 'open' ? 'Açık şikayet yok' : 'Şikayet bulunamadı')
                  : ListView.separated(
                      padding: adminListPadding(context),
                      itemCount: page.items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final r = page.items[i];
                        final isCampaign = r.campaignId != null;
                        final statusColor = switch (r.status) {
                          'open' => AppColors.danger,
                          'resolved' => AppColors.success,
                          _ => AppColors.muted,
                        };
                        return Card(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(isCampaign ? Icons.local_offer_outlined : Icons.storefront_outlined, color: AppColors.muted),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            isCampaign ? (r.campaignTitle ?? '(silinmiş kampanya)') : r.shopName,
                                            style: const TextStyle(fontWeight: FontWeight.w700),
                                          ),
                                          Text(
                                            isCampaign ? 'Kampanya · ${r.shopName}' : 'İşletme',
                                            style: const TextStyle(color: AppColors.muted, fontSize: 13),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    StatusChip(label: _statusLabels[r.status] ?? r.status, color: statusColor),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Text('Sebep: ${r.reasonLabel}', style: const TextStyle(fontWeight: FontWeight.w600)),
                                if (r.note != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text('"${r.note}"')),
                                const SizedBox(height: 4),
                                Text(
                                  '${r.reporterLabel}${r.createdAt != null ? ' · ${formatDateTime(r.createdAt!)}' : ''}',
                                  style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
                                ),
                                if (r.adminNote != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text('Yönetici notu: ${r.adminNote}', style: const TextStyle(fontSize: 12.5, fontStyle: FontStyle.italic)),
                                  ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 4,
                                  children: [
                                    TextButton.icon(
                                      onPressed: () => context.go('/shops/${r.shopId}'),
                                      icon: const Icon(Icons.open_in_new, size: 18),
                                      label: const Text('İşletmeye git'),
                                    ),
                                    if (r.status == 'open') ...[
                                      if (isCampaign)
                                        TextButton.icon(
                                          onPressed: () => _update(r, 'resolved', hideCampaign: true, success: 'Kampanya gizlendi, şikayet kapatıldı'),
                                          icon: const Icon(Icons.visibility_off_outlined, size: 18, color: AppColors.danger),
                                          label: const Text('Kampanyayı gizle', style: TextStyle(color: AppColors.danger)),
                                        ),
                                      TextButton.icon(
                                        onPressed: () => _update(r, 'resolved', success: 'Şikayet kapatıldı'),
                                        icon: const Icon(Icons.check, size: 18),
                                        label: const Text('Gereği yapıldı'),
                                      ),
                                      TextButton.icon(
                                        onPressed: () => _update(r, 'dismissed', success: 'Şikayet haksız olarak kapatıldı'),
                                        icon: const Icon(Icons.close, size: 18),
                                        label: const Text('Haksız'),
                                      ),
                                    ] else
                                      TextButton.icon(
                                        onPressed: () => _update(r, 'open', success: 'Şikayet yeniden açıldı'),
                                        icon: const Icon(Icons.undo, size: 18),
                                        label: const Text('Yeniden aç'),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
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
// Uygulama hataları (kendi çökme takibimiz)
// ===========================================================================

class AdminErrorsScreen extends ConsumerStatefulWidget {
  const AdminErrorsScreen({super.key});

  @override
  ConsumerState<AdminErrorsScreen> createState() => _AdminErrorsScreenState();
}

class _AdminErrorsScreenState extends ConsumerState<AdminErrorsScreen> {
  bool? _resolved = false;
  int _page = 1;

  Future<void> _run(Future<void> Function() action, String success) async {
    try {
      await action();
      ref.invalidate(adminClientErrorsProvider);
      ref.invalidate(adminDashboardProvider);
      if (mounted) showSnack(context, success);
    } catch (e) {
      if (mounted) showSnack(context, ApiException.from(e).message, error: true);
    }
  }

  void _showDetail(AdminClientError e) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Hata ayrıntısı'),
        content: SizedBox(
          width: 640,
          child: SelectableText(
            [
              e.message,
              if (e.context != null) '\nBağlam: ${e.context}',
              if (e.stack != null) '\n${e.stack}',
            ].join('\n'),
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
        ),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.copy),
            label: const Text('Kopyala'),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: '${e.message}\n${e.context ?? ''}\n${e.stack ?? ''}'));
              if (ctx.mounted) showSnack(ctx, 'Kopyalandı');
            },
          ),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Kapat')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final query = (resolved: _resolved, page: _page);
    final async = ref.watch(adminClientErrorsProvider(query));
    final repo = ref.read(adminRepositoryProvider);

    return AdminPage(
      title: 'Uygulama Hataları',
      actions: [
        IconButton(
          tooltip: 'Çözülmüşleri temizle',
          icon: const Icon(Icons.delete_sweep_outlined),
          onPressed: () async {
            final ok = await confirmDialog(context,
                title: 'Çözülmüş kayıtları sil', message: '"Çözüldü" olarak işaretlenen tüm hata kayıtları silinsin mi?', confirmLabel: 'Sil');
            if (ok) await _run(repo.deleteResolvedClientErrors, 'Çözülmüş kayıtlar silindi');
          },
        ),
        IconButton(onPressed: () => ref.invalidate(adminClientErrorsProvider), icon: const Icon(Icons.refresh)),
      ],
      filters: Align(
        alignment: Alignment.centerLeft,
        child: AdminFilterField(
          width: 220,
          child: DropdownButtonFormField<bool?>(
            value: _resolved,
            isExpanded: true,
            isDense: true,
            decoration: const InputDecoration(labelText: 'Durum'),
            items: const [
              DropdownMenuItem(value: false, child: Text('Açık')),
              DropdownMenuItem(value: true, child: Text('Çözüldü')),
              DropdownMenuItem(value: null, child: Text('Tümü')),
            ],
            onChanged: (v) => setState(() {
              _resolved = v;
              _page = 1;
            }),
          ),
        ),
      ),
      child: async.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(adminClientErrorsProvider(query))),
        data: (page) => Column(
          children: [
            Expanded(
              child: page.items.isEmpty
                  ? const EmptyView(
                      icon: Icons.verified_outlined,
                      title: 'Hata kaydı yok',
                      subtitle: 'Uygulamada yakalanmamış bir hata olursa burada görünür (geliştirme modundaki hatalar gönderilmez).',
                    )
                  : ListView.separated(
                      padding: adminListPadding(context),
                      itemCount: page.items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final e = page.items[i];
                        final firstLine = e.message.split('\n').first;
                        return AdminListCard(
                          leading: Icon(e.fatal ? Icons.error : Icons.bug_report_outlined, color: e.fatal ? AppColors.danger : AppColors.warning),
                          title: firstLine.length > 160 ? '${firstLine.substring(0, 160)}…' : firstLine,
                          subtitle: [
                            '${e.count} kez',
                            if (e.platform != null) e.platform!,
                            if (e.appVersion != null) 'v${e.appVersion}',
                            if (e.lastSeenAt != null) 'Son: ${formatDateTime(e.lastSeenAt!)}',
                          ].join(' · '),
                          info: [if (e.resolved) const StatusChip(label: 'Çözüldü', color: AppColors.success)],
                          actions: [
                            IconButton(
                              tooltip: e.resolved ? 'Tekrar aç' : 'Çözüldü olarak işaretle',
                              icon: Icon(e.resolved ? Icons.undo : Icons.check),
                              onPressed: () => _run(
                                () => repo.setClientErrorResolved(e.id, !e.resolved),
                                e.resolved ? 'Kayıt tekrar açıldı' : 'Çözüldü olarak işaretlendi',
                              ),
                            ),
                          ],
                          onTap: () => _showDetail(e),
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

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/app_theme.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import '../../core/storage/prefs.dart';
import '../../core/widgets/common.dart';
import '../meta/meta.dart';

/// Müşteri etkileşimleri: şikayet bildirimi + "Ara / WhatsApp" tıklama sayacı.
/// Sayaç sadece sayı tutar; kimin aradığı kaydedilmez.
class EngagementRepository {
  EngagementRepository(this._api, this._clientId);

  final Api _api;
  final String _clientId;

  Future<void> report({String? campaignId, String? shopId, required String reason, String? note}) => _api.rpc('create_report', {
    'p_campaign_id': campaignId,
    'p_shop_id': shopId,
    'p_reason': reason,
    'p_note': note == null || note.trim().isEmpty ? null : note.trim(),
    'p_client': _clientId,
  });

  /// Arka planda gönderilir; hata kullanıcıya hiç yansımaz.
  void track(String type, {required String shopId, String? campaignId}) {
    _api
        .rpc('track_event', {'p_type': type, 'p_shop_id': shopId, 'p_campaign_id': campaignId, 'p_client': _clientId})
        .then((_) {}, onError: (_) {});
  }
}

final engagementRepositoryProvider = Provider<EngagementRepository>(
  (ref) => EngagementRepository(ref.watch(apiProvider), ref.watch(installIdProvider)),
);

/// Şikayet sebebi simgeleri (sebepler yönetim panelinden yönetilir, metinler /meta ile gelir)
IconData reportReasonIcon(String key) => switch (key) {
  'misleading' => LucideIcons.badgePercent,
  'inappropriate' => LucideIcons.cameraOff,
  'fraud' => LucideIcons.shieldAlert,
  'wrong_info' => LucideIcons.mapPinOff,
  'closed' => LucideIcons.store,
  'other' => LucideIcons.ellipsis,
  _ => LucideIcons.octagonAlert,
};

/// Kampanya veya işletme şikayet formu (alt sayfa)
Future<void> showReportSheet(BuildContext context, {String? campaignId, String? shopId, required String subject}) {
  assert(campaignId != null || shopId != null);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: AppColors.surface,
    builder: (_) => _ReportSheet(campaignId: campaignId, shopId: shopId, subject: subject),
  );
}

class _ReportSheet extends ConsumerStatefulWidget {
  const _ReportSheet({this.campaignId, this.shopId, required this.subject});

  final String? campaignId;
  final String? shopId;
  final String subject;

  @override
  ConsumerState<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends ConsumerState<_ReportSheet> {
  final _note = TextEditingController();
  String? _reason;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_reason == null) {
      setState(() => _error = 'Bir sebep seç');
      return;
    }
    if (_reason == 'other' && _note.text.trim().length < 5) {
      setState(() => _error = '"Diğer" için kısa bir açıklama yazın');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(engagementRepositoryProvider)
          .report(
            campaignId: widget.campaignId,
            shopId: widget.campaignId == null ? widget.shopId : null,
            reason: _reason!,
            note: _note.text,
          );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(const SnackBar(content: Text('Teşekkürler! Bildirimini en kısa sürede inceleyeceğiz.')));
    } catch (e) {
      if (mounted) setState(() => _error = ApiException.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reasons = ref.watch(metaProvider.select((m) => m.reportReasons));
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Şikayet et', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
              const SizedBox(height: 4),
              Text(
                widget.subject,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.inkSoft),
              ),
              const SizedBox(height: 12),
              for (final r in reasons)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  dense: true,
                  leading: Icon(reportReasonIcon(r.key), color: AppColors.inkSoft),
                  title: Text(r.label),
                  trailing: Icon(
                    _reason == r.key ? LucideIcons.circleDot : LucideIcons.circle,
                    color: _reason == r.key ? AppColors.brand : AppColors.inkSoft,
                  ),
                  onTap:
                      () => setState(() {
                        _reason = r.key;
                        _error = null;
                      }),
                ),
              const SizedBox(height: 8),
              TextField(
                controller: _note,
                maxLength: 500,
                minLines: 2,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: _reason == 'other' ? 'Açıklama (zorunlu)' : 'Açıklama (isteğe bağlı)'),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(_error!, style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600)),
                ),
              Text(
                'Bildirimini ekibimiz inceler. Kimliğin işletmeyle paylaşılmaz.',
                style: TextStyle(fontSize: 12.5, color: AppColors.inkSoft),
              ),
              const SizedBox(height: 14),
              BusyButton(busy: _busy, onPressed: _submit, label: 'Gönder', icon: LucideIcons.flag),
            ],
          ),
        ),
      ),
    );
  }
}

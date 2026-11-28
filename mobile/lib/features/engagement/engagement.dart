import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/app_theme.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import '../../core/widgets/common.dart';

/// Müşteri etkileşimleri: şikayet bildirimi + "Ara / WhatsApp" tıklama sayacı.
/// Sayaç sadece sayı tutar; kimin aradığı kaydedilmez.
class EngagementRepository {
  EngagementRepository(this._api);

  final Api _api;

  Future<void> report({String? campaignId, String? shopId, required String reason, String? note}) => _api.post('/reports', body: {
        if (campaignId != null) 'campaignId': campaignId,
        if (shopId != null) 'shopId': shopId,
        'reason': reason,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      });

  /// Arka planda gönderilir; hata kullanıcıya hiç yansımaz.
  void track(String type, {required String shopId, String? campaignId}) {
    _api
        .post('/events', body: {'type': type, 'shopId': shopId, if (campaignId != null) 'campaignId': campaignId})
        .then((_) {}, onError: (_) {});
  }
}

final engagementRepositoryProvider = Provider<EngagementRepository>((ref) => EngagementRepository(ref.watch(apiProvider)));

/// Backend'deki REPORT_REASONS ile aynı anahtarlar
const reportReasons = [
  ('misleading', 'Yanıltıcı fiyat veya indirim', Icons.price_change_outlined),
  ('inappropriate', 'Uygunsuz içerik veya görsel', Icons.no_photography_outlined),
  ('fraud', 'Dolandırıcılık şüphesi', Icons.gpp_maybe_outlined),
  ('wrong_info', 'Yanlış adres veya iletişim bilgisi', Icons.wrong_location_outlined),
  ('closed', 'İşletme kapanmış', Icons.store_mall_directory_outlined),
  ('other', 'Diğer', Icons.more_horiz),
];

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
      setState(() => _error = 'Lütfen bir sebep seçin');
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
          .report(campaignId: widget.campaignId, shopId: widget.campaignId == null ? widget.shopId : null, reason: _reason!, note: _note.text);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(const SnackBar(content: Text('Bildiriminiz alındı. Teşekkürler, en kısa sürede inceleyeceğiz.')));
    } catch (e) {
      if (mounted) setState(() => _error = ApiException.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
              Text(widget.subject, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.inkSoft)),
              const SizedBox(height: 12),
              for (final r in reportReasons)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  dense: true,
                  leading: Icon(r.$3, color: AppColors.inkSoft),
                  title: Text(r.$2),
                  trailing: Icon(
                    _reason == r.$1 ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                    color: _reason == r.$1 ? AppColors.brand : AppColors.inkSoft,
                  ),
                  onTap: () => setState(() {
                    _reason = r.$1;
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
                  child: Text(_error!, style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600)),
                ),
              const Text(
                'Bildirimler yönetici tarafından incelenir. Kimliğiniz işletmeyle paylaşılmaz.',
                style: TextStyle(fontSize: 12.5, color: AppColors.inkSoft),
              ),
              const SizedBox(height: 14),
              BusyButton(busy: _busy, onPressed: _submit, label: 'Gönder', icon: Icons.flag_outlined),
            ],
          ),
        ),
      ),
    );
  }
}

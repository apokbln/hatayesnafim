import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../app/theme/app_theme.dart';
import '../../core/models/models.dart';
import '../../core/network/api_exception.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../../core/navigation/navigation.dart';
import '../meta/meta.dart';
import 'merchant_providers.dart';

/// Yeni kampanya (campaignId == null) veya düzenleme.
/// Listeden gelirken kampanya `initial` olarak verilir; doğrudan link ile açılırsa sunucudan yüklenir.
class CampaignFormScreen extends ConsumerWidget {
  const CampaignFormScreen({super.key, this.campaignId, this.initial});

  final String? campaignId;
  final Campaign? initial;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (campaignId == null || initial != null) return _CampaignForm(initial: initial);

    return ref
        .watch(myCampaignProvider(campaignId!))
        .when(
          loading: () => Scaffold(appBar: AppBar(leading: const AppBackButton()), body: const ListSkeleton(header: true, count: 5, height: 56)),
          error: (e, _) => Scaffold(appBar: AppBar(leading: const AppBackButton()), body: ErrorView(message: ApiException.from(e).message)),
          data: (c) => _CampaignForm(initial: c),
        );
  }
}

class _CampaignForm extends ConsumerStatefulWidget {
  const _CampaignForm({this.initial});

  final Campaign? initial;

  @override
  ConsumerState<_CampaignForm> createState() => _CampaignFormState();
}

class _CampaignFormState extends ConsumerState<_CampaignForm> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _title;
  late final TextEditingController _description;
  late final TextEditingController _oldPrice;
  late final TextEditingController _newPrice;
  late final TextEditingController _unit;
  late DateTime _startsAt;
  late DateTime _endsAt;
  late bool _isPublished;
  late final TextEditingController _stock;

  /// Anlık fırsat: saatlik süre, isteğe bağlı stok (türü sonradan değiştirilemez)
  late bool _isFlash;
  int _flashHours = 2;
  late bool _trackStock;
  ImageRef? _image;
  bool _uploading = false;
  bool _saving = false;

  bool get _isEdit => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final c = widget.initial;
    _title = TextEditingController(text: c?.title ?? '');
    _description = TextEditingController(text: c?.description ?? '');
    _oldPrice = TextEditingController(text: priceToInput(c?.oldPrice));
    _newPrice = TextEditingController(text: priceToInput(c?.newPrice));
    _unit = TextEditingController(text: c?.unit ?? '');
    _startsAt = c?.startsAt ?? DateTime.now();
    _endsAt = c?.endsAt ?? _endOfDay(DateTime.now().add(const Duration(days: 6)));
    _isPublished = c?.isPublished ?? true;
    _image = c?.image;
    _isFlash = c?.isFlash ?? false;
    _trackStock = c?.stockTotal != null;
    _stock = TextEditingController(text: c?.stockTotal?.toString() ?? '');
  }

  @override
  void dispose() {
    for (final ctrl in [_title, _description, _oldPrice, _newPrice, _unit, _stock]) {
      ctrl.dispose();
    }
    super.dispose();
  }

  DateTime _endOfDay(DateTime d) => DateTime(d.year, d.month, d.day, 23, 59);

  int get _maxDurationDays => ref.read(metaProvider).maxCampaignDays;

  DateTime get _maxEnd => _startsAt.add(Duration(days: _maxDurationDays));

  bool _picking = false;

  Future<void> _pickImage() async {
    if (_picking || _uploading) return; // galeri açılırken ikinci dokunuş
    _picking = true;
    XFile? file;
    try {
      file = await ImagePicker().pickImage(source: ImageSource.gallery, requestFullMetadata: false);
    } on PlatformException {
      if (mounted) showSnack(context, 'Fotoğraflar açılamadı. Telefon ayarlarından fotoğraf iznini kontrol et.', error: true);
      return;
    } finally {
      _picking = false;
    }
    if (file == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      final img = await ref.read(merchantRepositoryProvider).uploadCampaignImage(file);
      if (mounted) setState(() => _image = img);
    } catch (e) {
      if (mounted) showSnack(context, ApiException.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _pickStart() async {
    final now = DateTime.now();
    final first =
        _startsAt.isBefore(now) ? DateTime(_startsAt.year, _startsAt.month, _startsAt.day) : DateTime(now.year, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: _startsAt,
      firstDate: first,
      lastDate: now.add(const Duration(days: 60)),
      helpText: 'Başlangıç tarihi',
    );
    if (picked == null) return;
    setState(() {
      final isToday = DateUtils.isSameDay(picked, now);
      _startsAt = isToday ? now : DateTime(picked.year, picked.month, picked.day);
      if (!_endsAt.isAfter(_startsAt)) _endsAt = _endOfDay(_startsAt.add(const Duration(days: 6)));
      if (_endsAt.isAfter(_maxEnd)) _endsAt = _endOfDay(_maxEnd.subtract(const Duration(days: 1)));
    });
  }

  Future<void> _pickEnd() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _endsAt.isAfter(_maxEnd) ? _maxEnd : _endsAt,
      firstDate: DateTime(_startsAt.year, _startsAt.month, _startsAt.day),
      lastDate: _maxEnd,
      helpText: 'Bitiş tarihi',
    );
    if (picked != null) setState(() => _endsAt = _endOfDay(picked));
  }

  void _quickDuration(int days) {
    setState(() => _endsAt = _endOfDay(_startsAt.add(Duration(days: days - 1))));
  }

  String? _validatePrices() {
    final oldP = parsePriceInput(_oldPrice.text);
    final newP = parsePriceInput(_newPrice.text);
    if (_oldPrice.text.trim().isNotEmpty && oldP == null) return 'Eski fiyat geçerli bir sayı olmalı';
    if (_newPrice.text.trim().isNotEmpty && newP == null) return 'İndirimli fiyat geçerli bir sayı olmalı';
    if ((oldP == null) != (newP == null)) return 'Eski ve indirimli fiyatı birlikte gir (ya da ikisini de boş bırak)';
    if (oldP != null && newP != null && newP >= oldP) return 'İndirimli fiyat eski fiyattan düşük olmalı';
    return null;
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final priceError = _validatePrices();
    if (priceError != null) {
      showSnack(context, priceError, error: true);
      return;
    }
    if (!_isFlash && !_endsAt.isAfter(_startsAt)) {
      showSnack(context, 'Bitiş tarihi başlangıçtan sonra olmalı', error: true);
      return;
    }
    int? stock;
    if (_trackStock) {
      stock = int.tryParse(_stock.text.trim());
      if (stock == null || stock < 1 || stock > 100000) {
        showSnack(context, 'Stok adedi 1 ile 100.000 arasında olmalı', error: true);
        return;
      }
    }

    String? opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    final body = <String, dynamic>{
      'title': _title.text.trim(),
      'description': opt(_description),
      'oldPrice': parsePriceInput(_oldPrice.text),
      'newPrice': parsePriceInput(_newPrice.text),
      'unit': opt(_unit),
      'image': _image?.toJson(),
      // Anlık fırsatta süreyi sunucu belirler (hemen başlar, seçilen saat kadar sürer)
      if (!_isFlash) 'startsAt': _startsAt.toUtc().toIso8601String(),
      if (!_isFlash) 'endsAt': _endsAt.toUtc().toIso8601String(),
      if (_isFlash && !_isEdit) 'isFlash': true,
      if (_isFlash && !_isEdit) 'flashHours': _flashHours,
      'stockTotal': stock,
      'isPublished': _isPublished,
    };

    setState(() => _saving = true);
    try {
      final repo = ref.read(merchantRepositoryProvider);
      if (_isEdit) {
        await repo.updateCampaign(widget.initial!.id, body);
      } else {
        await repo.createCampaign(body);
      }
      if (!mounted) return;
      Haptics.light();
      final approval = ref.read(metaProvider).campaignApproval;
      showSnack(
        context,
        approval
            ? (_isEdit ? 'Kampanya kaydedildi. İçerik değiştiyse onaydan sonra yayına çıkar.' : 'Kampanya onaya gönderildi')
            : (_isEdit ? 'Kampanya güncellendi' : 'Kampanya oluşturuldu'),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) showSnack(context, ApiException.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const gap = SizedBox(height: 14);
    final days = _endsAt.difference(DateTime(_startsAt.year, _startsAt.month, _startsAt.day)).inHours ~/ 24 + 1;

    return Scaffold(
      appBar: AppBar(leading: const AppBackButton(), title: Text(_isEdit ? 'Kampanyayı düzenle' : 'Yeni kampanya')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            if (ref.watch(metaProvider.select((m) => m.campaignApproval))) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.info.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: AppColors.info.withValues(alpha: 0.25)),
                ),
                child: Row(
                  children: [
                    Icon(LucideIcons.clipboardCheck, color: AppColors.info),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Kampanyan kısa bir incelemeden sonra yayına çıkar; içeriği değiştirince tekrar incelenir.',
                        style: TextStyle(fontSize: 13.5),
                      ),
                    ),
                  ],
                ),
              ),
              gap,
            ],
            if (widget.initial?.isRejected ?? false) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.danger.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Text(
                  'Bu kampanya reddedildi${widget.initial!.moderationNote != null ? ': ${widget.initial!.moderationNote}' : ''}. Düzeltip kaydet.',
                  style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.w700),
                ),
              ),
              gap,
            ],
            // Tür: normal kampanya / anlık fırsat
            if (!_isEdit && ref.watch(metaProvider.select((m) => m.flag(Flags.flashDeals, audience: 'merchants')))) ...[
              _TypeSelector(
                isFlash: _isFlash,
                onChanged: (v) {
                  Haptics.selection();
                  setState(() {
                    _isFlash = v;
                    if (v) _trackStock = true;
                  });
                },
              ),
              const SizedBox(height: 16),
            ] else if (_isFlash) ...[
              Row(
                children: [
                  _FlashTag(),
                  const SizedBox(width: 8),
                  Text('Anlık fırsat · türü değiştirilemez', style: TextStyle(color: AppColors.inkSoft)),
                ],
              ),
              const SizedBox(height: 16),
            ],
            // Görsel
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Material(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: _uploading ? null : _pickImage,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (_image != null)
                        AppNetworkImage(url: _image!.url)
                      else
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(LucideIcons.imagePlus, size: 44),
                            SizedBox(height: 6),
                            Text('Kampanya görseli ekle'),
                            Text('(isteğe bağlı, önerilir)', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                          ],
                        ),
                      if (_uploading)
                        Container(color: Colors.black38, child: const Center(child: CircularProgressIndicator(color: Colors.white))),
                      if (_image != null && !_uploading)
                        Positioned(
                          top: 8,
                          right: 8,
                          child: Row(
                            children: [
                              IconButton.filledTonal(onPressed: _pickImage, icon: const Icon(LucideIcons.pencil)),
                              const SizedBox(width: 6),
                              IconButton.filledTonal(onPressed: () => setState(() => _image = null), icon: const Icon(LucideIcons.trash2)),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
            TextFormField(
              controller: _title,
              maxLength: 100,
              decoration: const InputDecoration(labelText: 'Kampanya başlığı', hintText: 'Örn: Künefe + çay 120 TL'),
              validator: (v) => (v?.trim().length ?? 0) < 3 ? 'Başlık en az 3 karakter olmalı' : null,
            ),
            const SizedBox(height: 6),
            TextFormField(
              controller: _description,
              maxLines: 4,
              maxLength: 1000,
              decoration: const InputDecoration(
                labelText: 'Açıklama (isteğe bağlı)',
                hintText: 'Koşullar, geçerli ürünler, stok bilgisi...',
              ),
            ),
            const SectionTitle('Fiyat (isteğe bağlı)'),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _oldPrice,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Eski fiyat', suffixText: '₺'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    controller: _newPrice,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'İndirimli fiyat', suffixText: '₺'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AppColors.info.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(12)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(LucideIcons.info, size: 18, color: AppColors.info),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Yasal kural: "Eski fiyat", indirimden önceki son 10 günde uyguladığın en düşük fiyat olmalı. '
                      'Meyve-sebze gibi çabuk bozulan ürünler ve hizmetlerde indirimden hemen önceki fiyat yazılır.',
                      style: TextStyle(fontSize: 12.5, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
            gap,
            TextFormField(
              controller: _unit,
              maxLength: 20,
              decoration: const InputDecoration(labelText: 'Birim (isteğe bağlı)', hintText: 'kg, adet, porsiyon'),
            ),
            if (_isFlash) ..._flashSection(theme) else ..._durationSection(theme, days, gap),
            const SectionTitle('Stok (isteğe bağlı)'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _trackStock,
              onChanged: (v) => setState(() => _trackStock = v),
              title: const Text('Stok adedi göster'),
              subtitle: const Text('Müşteri "Son 3 adet" gibi kalan miktarı görür. Kalanı listeden hızlıca güncelleyebilirsin.'),
            ),
            if (_trackStock) ...[
              const SizedBox(height: 6),
              TextFormField(
                controller: _stock,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Toplam adet',
                  suffixText: 'adet',
                  helperText:
                      _isEdit && widget.initial?.stockLeft != null
                          ? 'Şu an kalan: ${widget.initial!.stockLeft}'
                          : 'Gerçek stok gir; sahte stok yasaktır.',
                ),
              ),
            ],
            gap,
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _isPublished,
              onChanged: (v) => setState(() => _isPublished = v),
              title: const Text('Yayında'),
              subtitle: const Text('Kapalıysa kampanya taslak olarak kaydedilir, müşteriler görmez.'),
            ),
            const SizedBox(height: 16),
            BusyButton(
              busy: _saving,
              onPressed: _uploading ? null : _save,
              label: _isEdit ? 'Değişiklikleri kaydet' : (_isFlash ? 'Anlık fırsatı yayınla' : 'Kampanyayı yayınla'),
              icon: _isFlash ? LucideIcons.zap : LucideIcons.check,
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _flashSection(ThemeData theme) {
    final meta = ref.watch(metaProvider);
    if (_isEdit) {
      return [
        const SectionTitle('Süre'),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: AppColors.line),
          ),
          child: Row(
            children: [
              Icon(LucideIcons.timer, color: AppColors.flash),
              const SizedBox(width: 10),
              Expanded(child: Text('${formatDateTime(_endsAt)} saatinde sona erer')),
            ],
          ),
        ),
      ];
    }
    final max = meta.flashMaxHours;
    return [
      const SectionTitle('Ne kadar sürsün?'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final h in [1, 2, 3, 4, 6, 8, 12, 24].where((h) => h <= max))
            ChoiceChip(label: Text('$h saat'), selected: _flashHours == h, onSelected: (_) => setState(() => _flashHours = h)),
        ],
      ),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: AppColors.flash.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(AppRadius.md)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(LucideIcons.zap, size: 18, color: AppColors.flash),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Hemen yayına girer ve ${formatTime(DateTime.now().add(Duration(hours: _flashHours)))} itibarıyla biter. '
                'Bu fırsatları takip eden ve alarm kuran müşterilere bildirim gider. Günde en fazla ${meta.flashDailyLimit} anlık fırsat oluşturabilirsin.',
                style: const TextStyle(fontSize: 12.5, height: 1.4),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _durationSection(ThemeData theme, int days, Widget gap) {
    return [
      const SectionTitle('Süre'),
      Card(
        child: Column(
          children: [
            ListTile(
              leading: const Icon(LucideIcons.circlePlay),
              title: const Text('Başlangıç'),
              trailing: Text(formatDate(_startsAt), style: const TextStyle(fontWeight: FontWeight.w600)),
              onTap: _pickStart,
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(LucideIcons.circleStop),
              title: const Text('Bitiş'),
              subtitle: Text('$days gün sürecek'),
              trailing: Text(formatDate(_endsAt), style: const TextStyle(fontWeight: FontWeight.w600)),
              onTap: _pickEnd,
            ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        children: [
          ActionChip(label: const Text('1 hafta'), onPressed: () => _quickDuration(7)),
          ActionChip(label: const Text('2 hafta'), onPressed: () => _quickDuration(14)),
          ActionChip(label: const Text('1 ay'), onPressed: () => _quickDuration(30)),
        ],
      ),
      const SizedBox(height: 4),
      Text('Bir kampanya en fazla $_maxDurationDays gün sürebilir.', style: theme.textTheme.bodySmall?.copyWith(color: AppColors.muted)),
    ];
  }
}

/// Kampanya türü seçimi (yalnızca yeni kampanyada)
class _TypeSelector extends StatelessWidget {
  const _TypeSelector({required this.isFlash, required this.onChanged});

  final bool isFlash;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget option(bool flash, IconData icon, String title, String subtitle) {
      final selected = isFlash == flash;
      return Expanded(
        child: GestureDetector(
          onTap: () => onChanged(flash),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: selected ? (flash ? AppColors.flash : AppColors.brand) : AppColors.line, width: selected ? 2 : 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    gradient: flash ? AppColors.flashGradient : AppColors.brandGradient,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Icon(icon, color: Colors.white, size: 18),
                ),
                const SizedBox(height: 10),
                Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(subtitle, style: TextStyle(fontSize: 12, color: AppColors.inkSoft, height: 1.3)),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        option(false, LucideIcons.tag, 'Kampanya', 'Günlerce süren indirim'),
        const SizedBox(width: 10),
        option(true, LucideIcons.zap, 'Anlık fırsat', 'Birkaç saatlik, stoklu fırsat'),
      ],
    );
  }
}

class _FlashTag extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(gradient: AppColors.flashGradient, borderRadius: BorderRadius.circular(AppRadius.pill)),
    child: const Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(LucideIcons.zap, size: 13, color: Colors.white),
        SizedBox(width: 2),
        Text('ANLIK', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11)),
      ],
    ),
  );
}

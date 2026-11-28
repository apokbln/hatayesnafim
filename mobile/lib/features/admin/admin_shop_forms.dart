import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/utils/launchers.dart';
import '../../core/utils/validators.dart';
import '../../core/widgets/common.dart';
import '../meta/meta.dart';
import 'admin_shell.dart';

/// Admin: yeni esnaf açma (shop == null) veya işletme bilgilerini düzenleme.
/// Kaydet'e basınca API gövdesini döner:
///  - yeni:     { owner: {...}, shop: {...}, trialDays }
///  - düzenleme: { name, category, ... }
class AdminShopFormDialog extends ConsumerStatefulWidget {
  const AdminShopFormDialog({super.key, this.shop});

  final ManagedShop? shop;

  @override
  ConsumerState<AdminShopFormDialog> createState() => _AdminShopFormDialogState();
}

class _AdminShopFormDialogState extends ConsumerState<AdminShopFormDialog> {
  final _form = GlobalKey<FormState>();
  late final _ownerName = TextEditingController();
  late final _ownerEmail = TextEditingController();
  late final _ownerPhone = TextEditingController();
  late final _name = TextEditingController(text: widget.shop?.name ?? '');
  late final _neighborhood = TextEditingController(text: widget.shop?.neighborhood ?? '');
  late final _address = TextEditingController(text: widget.shop?.address ?? '');
  late final _phone = TextEditingController(text: widget.shop?.phone ?? '');
  late final _whatsapp = TextEditingController(text: widget.shop?.whatsapp ?? '');
  late final _description = TextEditingController(text: widget.shop?.description ?? '');
  late final _trialDays = TextEditingController(text: '${ref.read(metaProvider).trialDays}');
  late String? _category = widget.shop?.category;
  late String? _district = widget.shop?.district;

  bool get _isNew => widget.shop == null;

  @override
  void dispose() {
    for (final c in [_ownerName, _ownerEmail, _ownerPhone, _name, _neighborhood, _address, _phone, _whatsapp, _description, _trialDays]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  void _submit() {
    if (!_form.currentState!.validate()) return;
    final shop = <String, dynamic>{
      'name': _name.text.trim(),
      'category': _category,
      'district': _district,
      'address': _address.text.trim(),
      'phone': _phone.text.trim(),
    };
    if (_isNew) {
      // Yeni kayıtta boş alanlar hiç gönderilmez
      if (_opt(_neighborhood) != null) shop['neighborhood'] = _opt(_neighborhood);
      if (_opt(_whatsapp) != null) shop['whatsapp'] = _opt(_whatsapp);
      if (_opt(_description) != null) shop['description'] = _opt(_description);
      Navigator.pop(context, {
        'owner': {
          'name': _ownerName.text.trim(),
          'email': _ownerEmail.text.trim(),
          if (_opt(_ownerPhone) != null) 'phone': _opt(_ownerPhone),
        },
        'shop': shop,
        'trialDays': int.tryParse(_trialDays.text) ?? 0,
      });
    } else {
      // Düzenlemede boş alan = sil (null)
      shop['neighborhood'] = _opt(_neighborhood);
      shop['whatsapp'] = _opt(_whatsapp);
      shop['description'] = _opt(_description);
      Navigator.pop(context, shop);
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = ref.watch(metaProvider);
    const gap = SizedBox(height: 12);

    final compact = isAdminCompact(context);
    // Dar ekranda yan yana iki alan alt alta dizilir
    Widget pair(Widget a, Widget b) => compact
        ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, gap, b])
        : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)]);

    return AlertDialog(
      insetPadding: compact ? const EdgeInsets.symmetric(horizontal: 12, vertical: 20) : null,
      contentPadding: compact ? const EdgeInsets.fromLTRB(16, 16, 16, 0) : null,
      title: Text(_isNew ? 'Yeni esnaf ekle' : 'İşletme bilgilerini düzenle'),
      content: SizedBox(
        width: 520,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_isNew) ...[
                  const Text('Hesap sahibi', style: TextStyle(fontWeight: FontWeight.w700)),
                  gap,
                  TextFormField(controller: _ownerName, decoration: const InputDecoration(labelText: 'Ad Soyad'), validator: Validators.minLength(2, 'Ad soyad')),
                  gap,
                  TextFormField(controller: _ownerEmail, decoration: const InputDecoration(labelText: 'E-posta (giriş için)'), validator: Validators.email),
                  gap,
                  TextFormField(
                    controller: _ownerPhone,
                    decoration: const InputDecoration(labelText: 'Cep telefonu (isteğe bağlı)'),
                    validator: (v) => Validators.mobilePhone(v, optional: true),
                  ),
                  const SizedBox(height: 20),
                  const Text('İşletme', style: TextStyle(fontWeight: FontWeight.w700)),
                  gap,
                ],
                TextFormField(controller: _name, decoration: const InputDecoration(labelText: 'İşletme adı'), validator: Validators.minLength(2, 'İşletme adı')),
                gap,
                pair(
                  DropdownButtonFormField<String>(
                    value: _category,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Kategori'),
                    items: [for (final c in meta.categories) DropdownMenuItem(value: c.key, child: Text(c.label))],
                    onChanged: (v) => setState(() => _category = v),
                    validator: (v) => v == null ? 'Kategori seçin' : null,
                  ),
                  DropdownButtonFormField<String>(
                    value: _district,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'İlçe'),
                    items: [for (final d in meta.districts) DropdownMenuItem(value: d.key, child: Text(d.label))],
                    onChanged: (v) => setState(() => _district = v),
                    validator: (v) => v == null ? 'İlçe seçin' : null,
                  ),
                ),
                gap,
                TextFormField(controller: _neighborhood, decoration: const InputDecoration(labelText: 'Mahalle (isteğe bağlı)')),
                gap,
                TextFormField(controller: _address, maxLines: 2, decoration: const InputDecoration(labelText: 'Açık adres'), validator: Validators.minLength(10, 'Açık adres')),
                gap,
                pair(
                  TextFormField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'İşletme telefonu'),
                    validator: (v) => Validators.businessPhone(v),
                  ),
                  TextFormField(
                    controller: _whatsapp,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'WhatsApp (isteğe bağlı)'),
                    validator: (v) => Validators.businessPhone(v, optional: true),
                  ),
                ),
                gap,
                TextFormField(controller: _description, maxLines: 2, maxLength: 500, decoration: const InputDecoration(labelText: 'Kısa tanıtım (isteğe bağlı)')),
                if (_isNew) ...[
                  gap,
                  TextFormField(
                    controller: _trialDays,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(labelText: 'Ücretsiz deneme süresi (gün, 0 = yok)'),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'İşletme onaylı olarak açılır. Sistem geçici bir şifre üretir; esnaf ilk girişte kendi şifresini belirler.',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
        FilledButton(onPressed: _submit, child: Text(_isNew ? 'Esnafı oluştur' : 'Kaydet')),
      ],
    );
  }
}

/// Geçici şifreyi bir kez gösterir; kopyalama ve WhatsApp ile gönderme seçenekli.
Future<void> showTempPasswordDialog(
  BuildContext context, {
  required String name,
  required String email,
  required String password,
  String? phone,
}) {
  final message = 'Merhaba $name, Hatay Mobil Esnafım hesabınız hazır.\n'
      'E-posta: $email\n'
      'Geçici şifre: $password\n'
      'İlk girişte kendi şifrenizi belirlemeniz istenecek.';

  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      insetPadding: isAdminCompact(ctx) ? const EdgeInsets.symmetric(horizontal: 16, vertical: 24) : null,
      icon: const Icon(Icons.key, size: 40),
      title: const Text('Geçici şifre oluşturuldu'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('$name · $email'),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SelectableText(
                password,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: 2, fontFamily: 'monospace'),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Bu şifre bir daha gösterilmeyecek. Esnafa iletmeden bu pencereyi kapatmayın.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
      actions: [
        TextButton.icon(
          icon: const Icon(Icons.copy),
          label: const Text('Bilgileri kopyala'),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: message));
            if (ctx.mounted) showSnack(ctx, 'Kopyalandı');
          },
        ),
        if (phone != null && phone.isNotEmpty)
          TextButton.icon(
            icon: const Icon(Icons.chat_outlined),
            label: const Text('WhatsApp ile gönder'),
            onPressed: () => openWhatsApp(ctx, phone, text: message),
          ),
        FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Tamam, ilettim')),
      ],
    ),
  );
}

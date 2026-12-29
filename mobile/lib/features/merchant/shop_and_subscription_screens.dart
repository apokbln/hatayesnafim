import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../app/theme/app_theme.dart';
import '../../core/models/models.dart';
import '../../core/network/api_exception.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/launchers.dart';
import '../../core/utils/validators.dart';
import '../../core/widgets/common.dart';
import '../account/account_screen.dart';
import '../auth/auth_controller.dart';
import '../discovery/location_picker.dart';
import '../discovery/map_widgets.dart';
import '../meta/meta.dart';
import 'merchant_home.dart';
import 'merchant_providers.dart';

// ===========================================================================
// İşletmem (profil düzenleme)
// ===========================================================================

class ShopEditScreen extends ConsumerWidget {
  const ShopEditScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Admin onaylar / askıya alır / yeniden açarsa (veya not değişirse) işletme bilgilerini yeniden yükle
    ref.listen<AuthState>(authControllerProvider, (prev, next) {
      final a = prev?.shop;
      final b = next.shop;
      if (a?.status != b?.status || a?.statusReason != b?.statusReason || a?.name != b?.name) {
        ref.invalidate(merchantShopProvider);
      }
    });
    final async = ref.watch(merchantShopProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('İşletmem'), actions: const [MerchantMenuButton()]),
      body: async.when(
        loading: () => const ListSkeleton(header: true, count: 6, height: 56),
        error: (e, _) => ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(merchantShopProvider)),
        // key: durum veya admin notu değişince form yeni verilerle yeniden kurulur
        data: (shop) => _ShopForm(key: ValueKey('${shop.id}|${shop.status}|${shop.statusReason}'), shop: shop),
      ),
    );
  }
}

class _ShopForm extends ConsumerStatefulWidget {
  const _ShopForm({super.key, required this.shop});

  final ManagedShop shop;

  @override
  ConsumerState<_ShopForm> createState() => _ShopFormState();
}

class _ShopFormState extends ConsumerState<_ShopForm> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _neighborhood;
  late final TextEditingController _address;
  late final TextEditingController _phone;
  late final TextEditingController _whatsapp;
  late final TextEditingController _description;
  late String _category;
  late String _district;
  late ManagedShop _shop;
  bool _saving = false;
  bool _savingLocation = false;
  String? _uploading; // 'logo' | 'cover'

  /// Konum ayrı kaydedilir (formdaki diğer alanları beklemeden)
  Future<void> _setLocation({bool remove = false}) async {
    double? lat;
    double? lng;
    if (!remove) {
      final picked = await pickLocation(context, lat: _shop.lat, lng: _shop.lng);
      if (picked == null || !mounted) return;
      lat = picked.latitude;
      lng = picked.longitude;
    }
    setState(() => _savingLocation = true);
    try {
      final updated = await ref.read(merchantRepositoryProvider).updateShop({'lat': lat, 'lng': lng});
      if (!mounted) return;
      setState(() => _shop = updated);
      ref.invalidate(merchantVisibilityProvider);
      showSnack(context, remove ? 'Konum kaldırıldı' : 'Konum kaydedildi · artık haritada görünüyorsun');
    } catch (e) {
      if (mounted) showSnack(context, ApiException.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _savingLocation = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _shop = widget.shop;
    _name = TextEditingController(text: _shop.name);
    _neighborhood = TextEditingController(text: _shop.neighborhood ?? '');
    _address = TextEditingController(text: _shop.address);
    _phone = TextEditingController(text: _shop.phone);
    _whatsapp = TextEditingController(text: _shop.whatsapp ?? '');
    _description = TextEditingController(text: _shop.description ?? '');
    _category = _shop.category;
    _district = _shop.district;
  }

  @override
  void dispose() {
    for (final c in [_name, _neighborhood, _address, _phone, _whatsapp, _description]) {
      c.dispose();
    }
    super.dispose();
  }

  bool _picking = false;

  Future<void> _upload(String field) async {
    if (_picking || _uploading != null) return; // galeri açılırken ikinci dokunuş
    _picking = true;
    // Orijinal alınır (PNG logonun şeffaflığı korunur); küçültme + WebP yüklemeden önce yapılır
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
    setState(() => _uploading = field);
    try {
      final repo = ref.read(merchantRepositoryProvider);
      final updated = field == 'logo' ? await repo.uploadLogo(file) : await repo.uploadCover(file);
      if (!mounted) return;
      setState(() => _shop = updated);
      await ref.read(authControllerProvider.notifier).refreshMe();
      if (mounted) showSnack(context, field == 'logo' ? 'Logo güncellendi' : 'Kapak fotoğrafı güncellendi');
    } catch (e) {
      if (mounted) showSnack(context, ApiException.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _uploading = null);
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    String? opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    setState(() => _saving = true);
    try {
      final wasRejected = _shop.status == ShopStatus.rejected;
      final updated = await ref.read(merchantRepositoryProvider).updateShop({
        'name': _name.text.trim(),
        'category': _category,
        'district': _district,
        'neighborhood': opt(_neighborhood),
        'address': _address.text.trim(),
        'phone': _phone.text.trim(),
        'whatsapp': opt(_whatsapp),
        'description': opt(_description),
      });
      setState(() => _shop = updated);
      await ref.read(authControllerProvider.notifier).refreshMe();
      if (mounted) {
        showSnack(context, wasRejected ? 'Kaydedildi, başvurun tekrar incelemeye alındı' : 'İşletme bilgileri kaydedildi');
      }
    } catch (e) {
      if (mounted) showSnack(context, ApiException.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = ref.watch(metaProvider);
    final theme = Theme.of(context);
    const gap = SizedBox(height: 14);

    return Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          // Kapak + logo
          SizedBox(
            height: 210,
            child: Stack(
              children: [
                Positioned.fill(
                  bottom: 40,
                  child: InkWell(
                    onTap: _uploading != null ? null : () => _upload('cover'),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        AppNetworkImage(url: _shop.coverUrl, placeholderIcon: LucideIcons.image),
                        Positioned(
                          right: 12,
                          top: 12,
                          child: Chip(
                            avatar:
                                _uploading == 'cover'
                                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                                    : const Icon(LucideIcons.camera, size: 18),
                            label: const Text('Kapak'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: 16,
                  bottom: 0,
                  child: GestureDetector(
                    onTap: _uploading != null ? null : () => _upload('logo'),
                    child: Container(
                      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: AppColors.cream, width: 4)),
                      child: Stack(
                        children: [
                          ShopAvatar(logoUrl: _shop.logoUrl, radius: 44),
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: CircleAvatar(
                              radius: 15,
                              backgroundColor: theme.colorScheme.primary,
                              child:
                                  _uploading == 'logo'
                                      ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                      )
                                      : const Icon(LucideIcons.pencil, size: 15, color: Colors.white),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(right: 16, bottom: 6, child: ShopStatusChip(status: _shop.status)),
              ],
            ),
          ),
          if (_shop.statusReason != null && _shop.status != ShopStatus.approved)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Card(
                color: AppColors.danger.withValues(alpha: 0.08),
                child: Padding(padding: const EdgeInsets.all(12), child: Text('Admin notu: ${_shop.statusReason}')),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'İşletme adı'),
                  validator: Validators.minLength(2, 'İşletme adı'),
                ),
                gap,
                DropdownButtonFormField<String>(
                  initialValue: _category,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Kategori'),
                  items: [for (final c in meta.categories) DropdownMenuItem(value: c.key, child: Text(c.label))],
                  onChanged: (v) => setState(() => _category = v ?? _category),
                ),
                gap,
                DropdownButtonFormField<String>(
                  initialValue: _district,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'İlçe'),
                  items: [for (final d in meta.districts) DropdownMenuItem(value: d.key, child: Text(d.label))],
                  onChanged: (v) => setState(() => _district = v ?? _district),
                ),
                gap,
                TextFormField(controller: _neighborhood, decoration: const InputDecoration(labelText: 'Mahalle (isteğe bağlı)')),
                gap,
                TextFormField(
                  controller: _address,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Açık adres'),
                  validator: Validators.minLength(10, 'Açık adres'),
                ),
                gap,
                TextFormField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'İşletme telefonu'),
                  validator: (v) => Validators.businessPhone(v),
                ),
                gap,
                TextFormField(
                  controller: _whatsapp,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'WhatsApp (isteğe bağlı)'),
                  validator: (v) => Validators.businessPhone(v, optional: true),
                ),
                gap,
                TextFormField(
                  controller: _description,
                  maxLines: 3,
                  maxLength: 500,
                  decoration: const InputDecoration(labelText: 'Kısa tanıtım (isteğe bağlı)'),
                ),
                const SizedBox(height: 8),
                // ---- Harita konumu ----
                Text('Haritadaki konum', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(
                  'Müşteriler seni haritada ve "En yakın" sıralamasında bulur, yol tarifi alır.',
                  style: TextStyle(fontSize: 12.5, color: AppColors.inkSoft),
                ),
                const SizedBox(height: 10),
                if (_shop.hasLocation) ...[
                  MiniMap(lat: _shop.lat!, lng: _shop.lng!, height: 140, onTap: _savingLocation ? null : () => _setLocation()),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _savingLocation ? null : () => _setLocation(),
                          icon: const Icon(LucideIcons.mapPinPen),
                          label: const Text('Konumu değiştir'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: 'Konumu kaldır',
                        onPressed: _savingLocation ? null : () => _setLocation(remove: true),
                        icon: Icon(LucideIcons.trash2, color: AppColors.danger),
                      ),
                    ],
                  ),
                ] else
                  OutlinedButton.icon(
                    onPressed: _savingLocation ? null : () => _setLocation(),
                    icon:
                        _savingLocation
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : Icon(LucideIcons.mapPinPlus, color: AppColors.brand),
                    label: const Text('Konumunu haritada işaretle'),
                  ),
                const SizedBox(height: 20),
                BusyButton(busy: _saving, onPressed: _save, label: 'Kaydet', icon: LucideIcons.save),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ===========================================================================
// Abonelik
// ===========================================================================

class SubscriptionScreen extends ConsumerWidget {
  const SubscriptionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<AuthState>(authControllerProvider, (prev, next) {
      final a = prev?.shop;
      final b = next.shop;
      if (a?.subscription.endsAt != b?.subscription.endsAt || a?.status != b?.status) {
        ref.invalidate(merchantSubscriptionProvider);
        ref.invalidate(merchantPaymentsProvider);
        ref.invalidate(merchantStatsProvider);
      }
    });
    final async = ref.watch(merchantSubscriptionProvider);
    final payments = ref.watch(merchantPaymentsProvider);
    final shopName = ref.watch(authControllerProvider).shop?.name ?? '';
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Abonelik'), actions: const [MerchantMenuButton()]),
      body: async.when(
        loading: () => const ListSkeleton(header: true, count: 3, height: 64),
        error: (e, _) => ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(merchantSubscriptionProvider)),
        data: (sub) {
          final info = sub.info;
          final (color, icon, title) =
              info.isActive
                  ? (AppColors.success, LucideIcons.badgeCheck, 'Aboneliğin aktif')
                  : info.neverStarted
                  ? (AppColors.warning, LucideIcons.hourglass, 'Aboneliğin henüz başlamadı')
                  : (AppColors.danger, LucideIcons.circleAlert, 'Aboneliğinin süresi doldu');

          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(merchantSubscriptionProvider);
              ref.invalidate(merchantPaymentsProvider);
              ref.invalidate(merchantStatsProvider);
              await ref.read(authControllerProvider.notifier).refreshMe();
            },
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(AppRadius.xl),
                    border: Border.all(color: AppColors.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(AppRadius.md),
                            ),
                            child: Icon(icon, color: color),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                                if (info.endsAt != null)
                                  Text('Bitiş: ${formatDate(info.endsAt!)}', style: TextStyle(color: AppColors.inkSoft, fontSize: 13)),
                              ],
                            ),
                          ),
                          if (info.isActive)
                            Column(
                              children: [
                                Text(
                                  '${info.daysLeft}',
                                  style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900, color: color),
                                ),
                                Text('gün kaldı', style: TextStyle(fontSize: 11.5, color: AppColors.inkSoft)),
                              ],
                            ),
                        ],
                      ),
                      if (info.isActive) ...[
                        const SizedBox(height: 16),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                          child: LinearProgressIndicator(
                            value: (info.daysLeft / (sub.periodDays <= 0 ? 30 : sub.periodDays)).clamp(0.0, 1.0),
                            minHeight: 8,
                            color: info.daysLeft <= 3 ? AppColors.warning : color,
                            backgroundColor: AppColors.surfaceAlt,
                          ),
                        ),
                      ] else ...[
                        const SizedBox(height: 12),
                        Text(
                          'Kampanyaların şu an müşterilere gösterilmiyor. Uzatmak için bize ulaşman yeterli.',
                          style: TextStyle(color: AppColors.inkSoft, height: 1.4),
                        ),
                      ],
                    ],
                  ),
                ),
                // Google Play ödeme politikası: uygulama içinde ücret, ödeme yöntemi veya dışarıda ödemeye
                // yönlendirme yer almaz. Abonelik işlemleri uygulama dışında, yönetimle yürütülür.
                const SectionTitle('Destek'),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Abonelik ve hesabınla ilgili tüm soruların için bize ulaşabilirsin. '
                          'Abonelik süreniz yönetim tarafından güncellendiğinde burada görünür.',
                        ),
                        const SizedBox(height: 14),
                        if (sub.supportPhone != null)
                          FilledButton.icon(
                            onPressed: () => callPhone(context, sub.supportPhone!),
                            icon: const Icon(LucideIcons.phone),
                            label: Text('Ara: ${formatPhone(sub.supportPhone!)}'),
                          ),
                        if (sub.supportWhatsapp != null) ...[
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed:
                                () => openWhatsApp(
                                  context,
                                  sub.supportWhatsapp!,
                                  text: 'Merhaba, "$shopName" işletmem hakkında görüşmek istiyorum.',
                                ),
                            icon: const Icon(LucideIcons.messageCircle),
                            label: const Text('WhatsApp ile yaz'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SectionTitle('Abonelik geçmişi'),
                payments.when(
                  loading: () => const Padding(padding: EdgeInsets.all(16), child: LoadingView()),
                  error: (e, _) => Text(ApiException.from(e).message),
                  data:
                      (list) =>
                          list.isEmpty
                              ? Padding(
                                padding: EdgeInsets.all(8),
                                child: Text('Henüz kayıt yok.', style: TextStyle(color: AppColors.muted)),
                              )
                              : Card(
                                child: Column(
                                  children: [
                                    for (final p in list)
                                      ListTile(
                                        leading: const Icon(LucideIcons.calendarCheck),
                                        // Tutar gösterilmez (ödeme uygulama dışında)
                                        title: Text(
                                          p.coveredFrom != null && p.coveredTo != null
                                              ? '${formatShortDate(p.coveredFrom!)} – ${formatDate(p.coveredTo!)}'
                                              : 'Süre uzatma',
                                        ),
                                        trailing: p.paidAt != null ? Text(formatShortDate(p.paidAt!)) : null,
                                      ),
                                  ],
                                ),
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

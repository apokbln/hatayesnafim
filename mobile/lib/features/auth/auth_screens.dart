import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/app_theme.dart';
import '../../core/network/api_exception.dart';
import '../../core/utils/legal.dart';
import '../../core/utils/validators.dart';
import '../../core/widgets/common.dart';
import '../../core/navigation/navigation.dart';
import '../meta/meta.dart';
import 'auth_controller.dart';

/// Giriş/kayıt başarılı olunca formu sayfa yığınından tamamen çıkarıp hedefe gider.
/// (context.go yığını sıfırlar; böylece geri tuşu tekrar forma dönmez.)
void goAfterAuth(BuildContext context, WidgetRef ref) {
  final auth = ref.read(authControllerProvider);
  if (!auth.isLoggedIn) return; // ör. admin paneline admin olmayan biri girdi → oturum kapatıldı
  final target =
      auth.user?.mustChangePassword == true
          ? '/change-password'
          : auth.isMerchant
          ? '/merchant/campaigns'
          : auth.isAdmin
          ? '/'
          : '/account';
  context.go(target);
}

// ===========================================================================
// Giriş
// ===========================================================================

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key, this.title = 'Giriş yap', this.showRegisterLinks = true});

  final String title;
  final bool showRegisterLinks;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _obscure = true;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref.read(authControllerProvider.notifier).login(_email.text.trim(), _password.text);
      // Admin panelinde yönlendirmeyi admin router yapar; mobilde formu yığından çıkarıp hedefe git
      if (mounted && widget.showRegisterLinks) goAfterAuth(context, ref);
    } catch (e) {
      if (mounted) showSnack(context, ApiException.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(leading: const AppBackButton(fallback: '/account'), title: Text(widget.title)),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AuthHeader(title: 'Tekrar hoş geldin', subtitle: 'Hatay Mobil Esnafım hesabınla giriş yap'),
                  const SizedBox(height: 28),
                  TextFormField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(labelText: 'E-posta', prefixIcon: Icon(LucideIcons.mail)),
                    validator: Validators.email,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _password,
                    obscureText: _obscure,
                    autofillHints: const [AutofillHints.password],
                    onFieldSubmitted: (_) => _submit(),
                    decoration: InputDecoration(
                      labelText: 'Şifre',
                      prefixIcon: const Icon(LucideIcons.lock),
                      suffixIcon: IconButton(
                        icon: Icon(_obscure ? LucideIcons.eye : LucideIcons.eyeOff),
                        onPressed: () => setState(() => _obscure = !_obscure),
                      ),
                    ),
                    validator: Validators.required('Şifre zorunludur'),
                  ),
                  if (widget.showRegisterLinks)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => context.push('/forgot-password', extra: _email.text.trim()),
                        child: const Text('Şifremi unuttum'),
                      ),
                    )
                  else
                    const SizedBox(height: 24),
                  const SizedBox(height: 8),
                  BusyButton(busy: _busy, onPressed: _submit, label: 'Giriş yap'),
                  if (widget.showRegisterLinks) ...[
                    const SizedBox(height: 20),
                    TextButton(onPressed: () => context.pushReplacement('/register'), child: const Text('Hesabın yok mu? Kayıt ol')),
                    OutlinedButton.icon(
                      onPressed: () => context.pushReplacement('/register-merchant'),
                      icon: const Icon(LucideIcons.store),
                      label: const Text('İşletmeni ücretsiz ekle'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ===========================================================================
// Müşteri kaydı
// ===========================================================================

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_name, _email, _phone, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(authControllerProvider.notifier)
          .register(name: _name.text.trim(), email: _email.text.trim(), password: _password.text, phone: _phone.text.trim());
      if (mounted) {
        showSnack(context, 'Hesabın hazır, hoş geldin!');
        goAfterAuth(context, ref);
      }
    } catch (e) {
      if (mounted) showSnack(context, ApiException.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(leading: const AppBackButton(fallback: '/account'), title: const Text('Kayıt ol')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AuthHeader(
                title: 'Hesap oluştur',
                subtitle: 'Kampanyaları görmek için hesap gerekmez; hesabınla bilgilerini yönetirsin.',
                compact: true,
              ),
              const SizedBox(height: 22),
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Ad soyad'),
                validator: Validators.minLength(2, 'Ad soyad'),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'E-posta'),
                validator: Validators.email,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Cep telefonu (isteğe bağlı)', hintText: '05XX XXX XX XX'),
                validator: (v) => Validators.mobilePhone(v, optional: true),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _password,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Şifre (en az 8 karakter)'),
                validator: Validators.password,
              ),
              const SizedBox(height: 16),
              const LegalConsentField(),
              const SizedBox(height: 16),
              BusyButton(busy: _busy, onPressed: _submit, label: 'Kayıt ol'),
              const SizedBox(height: 12),
              TextButton(onPressed: () => context.pushReplacement('/login'), child: const Text('Zaten hesabın var mı? Giriş yap')),
            ],
          ),
        ),
      ),
    );
  }
}

// ===========================================================================
// Esnaf kaydı (hesap + işletme bilgileri → "Onay Bekliyor")
// ===========================================================================

class MerchantRegisterScreen extends ConsumerStatefulWidget {
  const MerchantRegisterScreen({super.key});

  @override
  ConsumerState<MerchantRegisterScreen> createState() => _MerchantRegisterScreenState();
}

class _MerchantRegisterScreenState extends ConsumerState<MerchantRegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _ownerName = TextEditingController();
  final _email = TextEditingController();
  final _mobile = TextEditingController();
  final _password = TextEditingController();
  final _shopName = TextEditingController();
  final _neighborhood = TextEditingController();
  final _address = TextEditingController();
  final _shopPhone = TextEditingController();
  final _whatsapp = TextEditingController();
  final _description = TextEditingController();
  String? _category;
  String? _district;
  bool _busy = false;

  /// Giriş yapmış müşteri: hesap bilgileri sorulmaz, aynı hesap esnaf hesabına dönüşür
  bool get _upgrading => ref.read(authControllerProvider).isLoggedIn;

  @override
  void initState() {
    super.initState();
    final phone = ref.read(authControllerProvider).user?.phone;
    if (phone != null) _mobile.text = phone;
  }

  @override
  void dispose() {
    for (final c in [_ownerName, _email, _mobile, _password, _shopName, _neighborhood, _address, _shopPhone, _whatsapp, _description]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) {
      showSnack(context, 'İşaretli alanları kontrol et', error: true);
      return;
    }
    setState(() => _busy = true);
    String? opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    final shop = {
      'name': _shopName.text.trim(),
      'category': _category,
      'district': _district,
      'address': _address.text.trim(),
      'phone': _shopPhone.text.trim(),
      if (opt(_neighborhood) != null) 'neighborhood': opt(_neighborhood),
      if (opt(_whatsapp) != null) 'whatsapp': opt(_whatsapp),
      if (opt(_description) != null) 'description': opt(_description),
    };
    try {
      final auth = ref.read(authControllerProvider.notifier);
      if (_upgrading) {
        await auth.becomeMerchant(shop, _mobile.text.trim());
      } else {
        await auth.registerMerchant({
          'name': _ownerName.text.trim(),
          'email': _email.text.trim(),
          'password': _password.text,
          'phone': _mobile.text.trim(),
        }, shop);
      }
      // "Hesap açma isteğiniz gönderildi" diyaloğu, yönlendirilen esnaf ekranında gösterilir
      if (mounted) goAfterAuth(context, ref);
    } catch (e) {
      if (mounted) showSnack(context, ApiException.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = ref.watch(metaProvider);
    final upgrading = ref.watch(authControllerProvider.select((a) => a.isLoggedIn));
    const gap = SizedBox(height: 14);

    return Scaffold(
      appBar: AppBar(leading: const AppBackButton(fallback: '/account'), title: const Text('İşletmeni ekle')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AuthHeader(
                title: 'İşletmeni ekle',
                subtitle: 'Kampanyalarını Hatay\'a duyur, yeni müşterilere ulaş.',
                icon: LucideIcons.store,
                compact: true,
              ),
              const SizedBox(height: 18),
              Card(
                color: AppColors.brandSoft,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    'Başvurun onaylanınca ${meta.trialDays} günlük ücretsiz deneme süren başlar. '
                    'Bu sürede kampanyalarını hemen yayınlayabilirsin.',
                  ),
                ),
              ),
              const SectionTitle('Hesap bilgileri'),
              if (upgrading) ...[
                Text(
                  'Başvurun mevcut hesabınla (${ref.read(authControllerProvider).user?.email ?? ''}) yapılacak. '
                  'Onaylanınca aynı e-posta ve şifreyle esnaf paneline girersin.',
                  style: TextStyle(color: AppColors.inkSoft, height: 1.4),
                ),
                gap,
              ] else ...[
                TextFormField(
                  controller: _ownerName,
                  decoration: const InputDecoration(labelText: 'Ad soyad'),
                  validator: Validators.minLength(2, 'Ad soyad'),
                ),
                gap,
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'E-posta (giriş için)'),
                  validator: Validators.email,
                ),
                gap,
              ],
              TextFormField(
                controller: _mobile,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Cep telefonu', hintText: '05XX XXX XX XX'),
                validator: (v) => Validators.mobilePhone(v),
              ),
              if (!upgrading) ...[
                gap,
                TextFormField(
                  controller: _password,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Şifre (en az 8 karakter)'),
                  validator: Validators.password,
                ),
              ],
              const SectionTitle('İşletme bilgileri'),
              TextFormField(
                controller: _shopName,
                decoration: const InputDecoration(labelText: 'İşletme adı'),
                validator: Validators.minLength(2, 'İşletme adı'),
              ),
              gap,
              DropdownButtonFormField<String>(
                initialValue: _category,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Kategori'),
                items: [for (final c in meta.categories) DropdownMenuItem(value: c.key, child: Text(c.label))],
                onChanged: (v) => setState(() => _category = v),
                validator: (v) => v == null ? 'Kategori seç' : null,
              ),
              gap,
              DropdownButtonFormField<String>(
                initialValue: _district,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'İlçe'),
                items: [for (final d in meta.districts) DropdownMenuItem(value: d.key, child: Text(d.label))],
                onChanged: (v) => setState(() => _district = v),
                validator: (v) => v == null ? 'İlçe seç' : null,
              ),
              gap,
              TextFormField(controller: _neighborhood, decoration: const InputDecoration(labelText: 'Mahalle (isteğe bağlı)')),
              gap,
              TextFormField(
                controller: _address,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Açık adres', hintText: 'Cadde, sokak, no, tarif...'),
                validator: Validators.minLength(10, 'Açık adres'),
              ),
              gap,
              TextFormField(
                controller: _shopPhone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'İşletme telefonu', hintText: '0326 XXX XX XX veya 05XX...'),
                validator: (v) => Validators.businessPhone(v),
              ),
              gap,
              TextFormField(
                controller: _whatsapp,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'WhatsApp numarası (isteğe bağlı)'),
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
              const LegalConsentField(merchant: true),
              const SizedBox(height: 16),
              BusyButton(busy: _busy, onPressed: _submit, label: 'Başvuruyu gönder', icon: LucideIcons.send),
              if (!upgrading) ...[
                const SizedBox(height: 12),
                TextButton(onPressed: () => context.pushReplacement('/login'), child: const Text('Zaten kayıtlı mısın? Giriş yap')),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ===========================================================================
// Şifremi unuttum: e-postaya gelen 6 haneli kodla yeni şifre belirleme
// ===========================================================================

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key, this.initialEmail});

  final String? initialEmail;

  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  static const _resendSeconds = 60;

  final _emailForm = GlobalKey<FormState>();
  final _resetForm = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.initialEmail ?? '');
  final _code = TextEditingController();
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  bool _codeSent = false;
  bool _busy = false;
  int _cooldown = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _email.dispose();
    _code.dispose();
    _new.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _cooldown = _resendSeconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _cooldown--);
      if (_cooldown <= 0) t.cancel();
    });
  }

  Future<void> _sendCode() async {
    if (!_emailForm.currentState!.validate()) return;
    ref.read(passwordRecoveryProvider.notifier).clearError();
    setState(() => _busy = true);
    try {
      await ref.read(authRepositoryProvider).forgotPassword(_email.text.trim());
      if (!mounted) return;
      setState(() => _codeSent = true);
      _startCooldown();
      showSnack(context, 'Bu e-postaya kayıtlı bir hesap varsa kod gönderildi');
    } catch (e) {
      if (mounted) showSnack(context, ApiException.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reset() async {
    if (!_resetForm.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref.read(authRepositoryProvider).resetPassword(email: _email.text.trim(), code: _code.text.trim(), newPassword: _new.text);
      if (!mounted) return;
      showSnack(context, 'Şifren yenilendi. Yeni şifrenle giriş yapabilirsin.');
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/login');
      }
    } catch (e) {
      if (mounted) showSnack(context, ApiException.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(leading: const AppBackButton(fallback: '/login'), title: const Text('Şifremi unuttum')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AuthHeader(title: 'Şifreni sıfırla', icon: LucideIcons.keyRound, compact: true),
                const SizedBox(height: 16),
                Text(
                  _codeSent
                      ? '${_email.text.trim()} adresine gönderilen e-postadaki bağlantıya bu telefonda dokunun '
                          've yeni şifreni belirle. İstersen e-postadaki 6 haneli kodu aşağıya da girebilirsin. '
                          'E-posta gelmediyse gereksiz (spam) klasörüne de bakın.'
                      : 'Hesabına kayıtlı e-posta adresini yaz, sana sıfırlama bağlantısı gönderelim.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge,
                ),
                const SizedBox(height: 24),
                const _RecoveryErrorBanner(),
                Form(
                  key: _emailForm,
                  child: TextFormField(
                    controller: _email,
                    enabled: !_codeSent,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(labelText: 'E-posta', prefixIcon: Icon(LucideIcons.mail)),
                    validator: Validators.email,
                    onFieldSubmitted: (_) => _codeSent ? null : _sendCode(),
                  ),
                ),
                const SizedBox(height: 16),
                if (!_codeSent)
                  BusyButton(busy: _busy, onPressed: _sendCode, label: 'Kodu gönder', icon: LucideIcons.send)
                else
                  Form(
                    key: _resetForm,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextFormField(
                          controller: _code,
                          keyboardType: TextInputType.number,
                          maxLength: 6,
                          autofillHints: const [AutofillHints.oneTimeCode],
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 22, letterSpacing: 8, fontWeight: FontWeight.w800),
                          decoration: const InputDecoration(labelText: 'Doğrulama kodu', counterText: ''),
                          validator: (v) => RegExp(r'^\d{6}$').hasMatch((v ?? '').trim()) ? null : '6 haneli kodu gir',
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _new,
                          obscureText: true,
                          autofillHints: const [AutofillHints.newPassword],
                          decoration: const InputDecoration(labelText: 'Yeni şifre (en az 8 karakter)'),
                          validator: Validators.password,
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _confirm,
                          obscureText: true,
                          decoration: const InputDecoration(labelText: 'Yeni şifre (tekrar)'),
                          validator: (v) => v != _new.text ? 'Şifreler eşleşmiyor' : null,
                        ),
                        const SizedBox(height: 20),
                        BusyButton(busy: _busy, onPressed: _reset, label: 'Şifreyi yenile', icon: LucideIcons.keyRound),
                        const SizedBox(height: 8),
                        Wrap(
                          alignment: WrapAlignment.center,
                          children: [
                            TextButton(
                              onPressed: _busy || _cooldown > 0 ? null : _sendCode,
                              child: Text(_cooldown > 0 ? 'Kodu tekrar gönder ($_cooldown sn)' : 'Kodu tekrar gönder'),
                            ),
                            TextButton(
                              onPressed:
                                  _busy
                                      ? null
                                      : () => setState(() {
                                        _codeSent = false;
                                        _code.clear();
                                      }),
                              child: const Text('E-postayı değiştir'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// E-postadaki bağlantı geçersiz / süresi dolmuşsa gösterilen uyarı
class _RecoveryErrorBanner extends ConsumerWidget {
  const _RecoveryErrorBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final error = ref.watch(passwordRecoveryProvider.select((r) => r.error));
    if (error == null) return const SizedBox.shrink();
    final color = Theme.of(context).colorScheme.error;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(LucideIcons.unlink, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(error, style: TextStyle(color: color, fontWeight: FontWeight.w600))),
        ],
      ),
    );
  }
}

// ===========================================================================
// Yeni şifre (e-postadaki sıfırlama bağlantısıyla açılır)
// ===========================================================================

class NewPasswordScreen extends ConsumerStatefulWidget {
  const NewPasswordScreen({super.key});

  @override
  ConsumerState<NewPasswordScreen> createState() => _NewPasswordScreenState();
}

class _NewPasswordScreenState extends ConsumerState<NewPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _new.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref.read(passwordRecoveryProvider.notifier).complete(_new.text);
      if (!mounted) return;
      showSnack(context, 'Şifren yenilendi. Yeni şifrenle giriş yapabilirsin.');
      context.go('/login');
    } catch (e) {
      if (mounted) showSnack(context, ApiException.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel() async {
    await ref.read(passwordRecoveryProvider.notifier).cancel();
    if (mounted) context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: false, // bağlantıyla gelen oturum yarım kalmasın: çıkış "Vazgeç" ile
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Yeni şifre'),
          automaticallyImplyLeading: false,
          actions: [TextButton(onPressed: _busy ? null : _cancel, child: const Text('Vazgeç'))],
        ),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(LucideIcons.keyRound, size: 56, color: theme.colorScheme.primary),
                    const SizedBox(height: 12),
                    Text(
                      'E-posta adresin doğrulandı. Şimdi yeni bir şifre belirle.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge,
                    ),
                    const SizedBox(height: 24),
                    TextFormField(
                      controller: _new,
                      obscureText: true,
                      autofocus: true,
                      autofillHints: const [AutofillHints.newPassword],
                      decoration: const InputDecoration(labelText: 'Yeni şifre (en az 8 karakter)', prefixIcon: Icon(LucideIcons.lock)),
                      validator: Validators.password,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _confirm,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: 'Yeni şifre (tekrar)', prefixIcon: Icon(LucideIcons.lock)),
                      validator: (v) => v != _new.text ? 'Şifreler eşleşmiyor' : null,
                      onFieldSubmitted: (_) => _save(),
                    ),
                    const SizedBox(height: 20),
                    BusyButton(busy: _busy, onPressed: _save, label: 'Şifreyi kaydet', icon: LucideIcons.check),
                    const SizedBox(height: 8),
                    const Text(
                      'Şifren değişince diğer cihazlardaki oturumların kapanır.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12.5),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ===========================================================================
// Şifre değiştirme (admin geçici şifre atadıysa zorunlu)
// ===========================================================================

class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key, this.leading});

  /// Yönetim panelinde dar ekranda menü butonu için
  final Widget? leading;

  @override
  ConsumerState<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit(bool forced) async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref.read(authControllerProvider.notifier).changePassword(_current.text, _new.text);
      if (!mounted) return;
      showSnack(context, 'Şifreniz değiştirildi');
      if (forced) {
        context.go(ref.read(authControllerProvider).isMerchant ? '/merchant/campaigns' : '/');
      } else if (context.canPop()) {
        context.pop();
      }
    } catch (e) {
      if (mounted) showSnack(context, ApiException.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final forced = ref.watch(authControllerProvider.select((a) => a.user?.mustChangePassword ?? false));

    return Scaffold(
      appBar: AppBar(
        title: Text(forced ? 'Yeni şifre belirle' : 'Şifre değiştir'),
        leading: widget.leading ?? (forced ? null : const AppBackButton(fallback: '/account')),
        automaticallyImplyLeading: !forced,
        actions: [
          if (forced) TextButton(onPressed: () => ref.read(authControllerProvider.notifier).logout(), child: const Text('Çıkış yap')),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (forced)
                    Card(
                      color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.5),
                      child: const Padding(
                        padding: EdgeInsets.all(14),
                        child: Text(
                          'Geçici şifreyle giriş yaptın. '
                          'Devam etmek için kendine yeni bir şifre belirle.',
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _current,
                    obscureText: true,
                    decoration: InputDecoration(labelText: forced ? 'Geçici şifre' : 'Mevcut şifre'),
                    validator: Validators.required('Bu alan zorunludur'),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _new,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'Yeni şifre (en az 8 karakter)'),
                    validator: (v) {
                      final base = Validators.password(v);
                      if (base != null) return base;
                      if (v == _current.text) return 'Yeni şifre eskisinden farklı olmalı';
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _confirm,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'Yeni şifre (tekrar)'),
                    validator: (v) => v != _new.text ? 'Şifreler eşleşmiyor' : null,
                  ),
                  const SizedBox(height: 24),
                  BusyButton(busy: _busy, onPressed: () => _submit(forced), label: 'Şifreyi kaydet', icon: LucideIcons.keyRound),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ===========================================================================
// Yasal onay: Kullanım Koşulları kabulü (zorunlu) + KVKK aydınlatması (bilgilendirme)
// KVKK gereği aydınlatma metni onaya bağlanmaz; ayrı bir bilgilendirme cümlesi olarak sunulur.
// ===========================================================================

class LegalConsentField extends StatelessWidget {
  const LegalConsentField({super.key, this.merchant = false});

  final bool merchant;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    InlineSpan link(String text, LegalDoc doc) => WidgetSpanLink(text: text, onTap: () => openLegalDoc(context, doc));

    return FormField<bool>(
      initialValue: false,
      validator: (v) => v == true ? null : 'Devam etmek için Kullanım Koşulları\'nı kabul etmelisin',
      builder:
          (state) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => state.didChange(!(state.value ?? false)),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Checkbox(value: state.value ?? false, onChanged: (v) => state.didChange(v ?? false)),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text.rich(
                          TextSpan(
                            style: theme.textTheme.bodyMedium,
                            children: [
                              link('Kullanım Koşulları', LegalDoc.terms),
                              TextSpan(
                                text:
                                    merchant
                                        ? '\'nı (esnaf üyelik ve kampanya kuralları dâhil) okudum, kabul ediyorum.'
                                        : '\'nı okudum, kabul ediyorum.',
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (state.hasError)
                Padding(
                  padding: const EdgeInsets.only(left: 12, top: 2),
                  child: Text(state.errorText!, style: TextStyle(color: theme.colorScheme.error, fontSize: 12.5)),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 4, 0),
                child: Text.rich(
                  TextSpan(
                    style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
                    children: [
                      const TextSpan(text: 'Verilerini nasıl koruduğumuzu '),
                      link('KVKK Aydınlatma Metni', LegalDoc.kvkk),
                      const TextSpan(text: ' ve '),
                      link('Gizlilik Politikası', LegalDoc.privacy),
                      const TextSpan(text: ' metinlerinde sade bir dille anlattık.'),
                    ],
                  ),
                ),
              ),
            ],
          ),
    );
  }
}

/// Metin içinde tıklanabilir bağlantı (TapGestureRecognizer yönetimi gerektirmez)
class WidgetSpanLink extends WidgetSpan {
  WidgetSpanLink({required String text, required VoidCallback onTap})
    : super(alignment: PlaceholderAlignment.baseline, baseline: TextBaseline.alphabetic, child: _LinkText(text: text, onTap: onTap));
}

class _LinkText extends StatelessWidget {
  const _LinkText({required this.text, required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style;
    return GestureDetector(
      onTap: onTap,
      child: Text(
        text,
        style: style.copyWith(
          color: Theme.of(context).colorScheme.primary,
          fontWeight: FontWeight.w700,
          decoration: TextDecoration.underline,
          decorationColor: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}

// ===========================================================================
// Güncel Kullanım Koşulları onay ekranı
// (yöneticinin açtığı esnaf hesapları ilk girişte / metinler güncellendiğinde)
// ===========================================================================

class AcceptTermsScreen extends ConsumerStatefulWidget {
  const AcceptTermsScreen({super.key});

  @override
  ConsumerState<AcceptTermsScreen> createState() => _AcceptTermsScreenState();
}

class _AcceptTermsScreenState extends ConsumerState<AcceptTermsScreen> {
  final _form = GlobalKey<FormState>();
  bool _busy = false;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref.read(authControllerProvider.notifier).acceptTerms();
      if (mounted) goAfterAuth(context, ref);
    } catch (e) {
      if (mounted) showSnack(context, ApiException.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMerchant = ref.watch(authControllerProvider).isMerchant;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Kullanım Koşulları'),
        automaticallyImplyLeading: false,
        actions: [TextButton(onPressed: () => ref.read(authControllerProvider.notifier).logout(), child: const Text('Çıkış yap'))],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(LucideIcons.gavel, size: 52, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(height: 12),
                  Text(
                    'Devam etmek için güncel koşulları onaylayın',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Hizmeti kullanabilmeniz için Kullanım Koşulları\'nı kabul etmeniz gerekiyor. '
                    'Metinleri aşağıdaki bağlantılardan okuyabilirsin.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  for (final doc in [LegalDoc.terms, LegalDoc.kvkk, LegalDoc.privacy])
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: Icon(doc.icon),
                        title: Text(doc.title),
                        trailing: const Icon(LucideIcons.externalLink, size: 18),
                        onTap: () => openLegalDoc(context, doc),
                      ),
                    ),
                  const SizedBox(height: 8),
                  LegalConsentField(merchant: isMerchant),
                  const SizedBox(height: 16),
                  BusyButton(busy: _busy, onPressed: _submit, label: 'Onayla ve devam et', icon: LucideIcons.check),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Giriş / kayıt ekranlarının üst kısmı: marka işareti (veya ikon) + başlık + açıklama
class AuthHeader extends StatelessWidget {
  const AuthHeader({super.key, required this.title, this.subtitle, this.icon, this.compact = false});

  final String title;
  final String? subtitle;
  final IconData? icon;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        if (icon == null)
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(28), boxShadow: kSoftShadow),
            child: BrandMark(size: compact ? 64 : 84),
          )
        else
          Container(
            width: compact ? 64 : 84,
            height: compact ? 64 : 84,
            decoration: BoxDecoration(gradient: AppColors.brandGradient, borderRadius: BorderRadius.circular(24), boxShadow: kSoftShadow),
            child: Icon(icon, color: Colors.white, size: compact ? 32 : 40),
          ),
        const SizedBox(height: 16),
        Text(title, textAlign: TextAlign.center, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
        if (subtitle != null) ...[
          const SizedBox(height: 6),
          Text(subtitle!, textAlign: TextAlign.center, style: TextStyle(color: AppColors.inkSoft, height: 1.4)),
        ],
      ],
    );
  }
}

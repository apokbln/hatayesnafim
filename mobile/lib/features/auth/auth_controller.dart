import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthChangeEvent, AuthException, GoTrueClient, OtpType, SignOutScope, UserAttributes;

import '../../core/config/env.dart';

import '../../core/models/models.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import '../../core/storage/token_storage.dart';

enum AuthStatus { unknown, guest, authenticated }

class AuthState {
  const AuthState._(this.status, this.user, this.shop);

  const AuthState.unknown() : this._(AuthStatus.unknown, null, null);
  const AuthState.guest() : this._(AuthStatus.guest, null, null);
  const AuthState.authenticated(AppUser user, ShopSummary? shop) : this._(AuthStatus.authenticated, user, shop);

  final AuthStatus status;
  final AppUser? user;
  final ShopSummary? shop;

  bool get isLoggedIn => status == AuthStatus.authenticated;
  bool get isMerchant => isLoggedIn && (user?.isMerchant ?? false);
  bool get isAdmin => isLoggedIn && (user?.isAdmin ?? false);

  // Değer eşitliği: sunucudan aynı oturum bilgisi tekrar geldiğinde (refreshMe, uygulamaya dönüş)
  // Riverpod dinleyicileri ve router yeniden çalışmaz.
  @override
  bool operator ==(Object other) => other is AuthState && other.status == status && other.user == user && other.shop == shop;

  @override
  int get hashCode => Object.hash(status, user, shop);
}

typedef AppSession = ({AppUser user, ShopSummary? shop});

class AuthRepository {
  AuthRepository(this._api, this._cache);

  final Api _api;
  final SessionCache _cache;

  GoTrueClient get _auth => _api.client.auth;

  Future<AppSession> _session(dynamic data) async {
    final m = asMap(data);
    final session = (user: AppUser.fromJson(m['user']), shop: ShopSummary.fromJson(m['shop']));
    await saveSession(session);
    return session;
  }

  Future<void> saveSession(AppSession s) => _cache.save({'user': s.user.toJson(), 'shop': s.shop?.toJson()});

  bool get hasSession => _auth.currentSession != null;

  Future<AppSession> login(String email, String password) async {
    try {
      await _auth.signInWithPassword(email: email.trim().toLowerCase(), password: password);
    } catch (e) {
      throw ApiException.from(e);
    }
    try {
      return await _session(await _api.rpc('get_me', {'p_login': true}));
    } catch (e) {
      await _signOutQuietly();
      rethrow;
    }
  }

  /// Kayıt sunucuda (Edge Function) yapılır; ardından normal giriş
  Future<AppSession> register(Map<String, dynamic> body) async {
    await _api.fn('account', {'action': 'register_customer', ...body});
    return login('${body['email']}', '${body['password']}');
  }

  Future<AppSession> registerMerchant(Map<String, dynamic> owner, Map<String, dynamic> shop) async {
    await _api.fn('account', {'action': 'register_merchant', 'owner': owner, 'shop': shop, 'acceptTerms': true});
    return login('${owner['email']}', '${owner['password']}');
  }

  /// Müşteri hesabıyla işletme başvurusu: aynı hesap esnaf hesabına dönüşür, işletme onay bekler
  Future<AppSession> becomeMerchant(Map<String, dynamic> shop, String phone) async {
    await _api.rpc('customer_become_merchant', {'p_shop': shop, 'p_phone': phone});
    return me();
  }

  /// Güncel Kullanım Koşulları'nı kabul et (yöneticinin açtığı hesaplar / metin güncellemesi)
  Future<AppSession> acceptTerms() async => _session(await _api.rpc('accept_terms'));

  Future<AppSession> me() async => _session(await _api.rpc('get_me'));

  /// Mevcut şifre doğrulanır, yeni şifre atanır; diğer cihazlardaki oturumlar kapanır.
  /// (Geçici şifre bayrağı veritabanı tetikleyicisiyle otomatik kalkar.)
  Future<AppSession> changePassword(String currentPassword, String newPassword) async {
    if (currentPassword == newPassword) {
      throw ApiException(
        'Yeni şifre mevcut şifreden farklı olmalı',
        code: 'VALIDATION_ERROR',
        statusCode: 400,
        fieldErrors: const {'newPassword': 'Yeni şifre mevcut şifreden farklı olmalı'},
      );
    }
    final email = _auth.currentUser?.email;
    if (email == null) throw ApiException('Oturum açmanız gerekiyor', code: 'AUTH_REQUIRED', statusCode: 401);
    try {
      await _auth.signInWithPassword(email: email, password: currentPassword);
    } catch (e) {
      final err = ApiException.from(e);
      if (err.code == 'invalid_credentials') {
        throw ApiException('Mevcut şifre hatalı', code: 'INVALID_PASSWORD', statusCode: 400);
      }
      throw err;
    }
    try {
      await _auth.updateUser(UserAttributes(password: newPassword));
      await _auth.signOut(scope: SignOutScope.others);
    } catch (e) {
      throw ApiException.from(e);
    }
    return me();
  }

  /// Şifremi unuttum: e-postaya bağlantı + 6 haneli kod gönderilir (hesap yoksa da aynı yanıt döner).
  ///  - Bağlantı ({{ .ConfirmationURL }}) uygulamayı `hatayesnafim://reset-password` ile açar → "Yeni şifre" ekranı.
  ///    (PKCE: bağlantı, isteğin yapıldığı cihazda açılmalıdır.)
  ///  - Kod ({{ .Token }}) başka bir cihazda e-postayı okuyanlar için yedek yoldur.
  Future<void> forgotPassword(String email) async {
    try {
      await _auth.resetPasswordForEmail(email.trim().toLowerCase(), redirectTo: kIsWeb ? null : Env.authRedirectUrl);
    } catch (e) {
      throw ApiException.from(e);
    }
  }

  /// E-postadaki bağlantıyla açılan kurtarma oturumunda yeni şifreyi kaydeder;
  /// ardından tüm cihazlardaki oturumlar kapanır ve kullanıcı yeni şifresiyle giriş yapar.
  Future<void> completeRecovery(String newPassword) async {
    try {
      await _auth.updateUser(UserAttributes(password: newPassword));
    } catch (e) {
      throw ApiException.from(e);
    }
    await _signOutQuietly(scope: SignOutScope.global);
    await _cache.clear();
  }

  Future<void> cancelRecovery() async {
    await _signOutQuietly();
    await _cache.clear();
  }

  /// Kod doğrulanır, yeni şifre atanır ve tüm cihazlardaki oturumlar kapanır (kullanıcı yeniden giriş yapar).
  ///
  /// Başarılı verifyOTP(recovery) bir `passwordRecovery` olayı yayınlar. Olay dinleyicilere eşzamansız
  /// ulaştığı için zamanlamaya güvenilmez: doğrulama başarılı olunca bir "yok say" hakkı açılır,
  /// kurtarma dinleyicisi gelen ilk olayda bu hakkı tüketir ve "Yeni şifre" ekranına yönlendirmez.
  Future<void> resetPassword({required String email, required String code, required String newPassword}) async {
    if (!RegExp(r'^\d{6}$').hasMatch(code.trim())) {
      throw ApiException('Kod 6 haneli olmalı', code: 'VALIDATION_ERROR', statusCode: 400);
    }
    // Olay, await'ten sonraki satırdan önce teslim edilebilir → işaret çağrıdan ÖNCE konur
    _ignoreNextRecoveryEvent = true;
    try {
      await _auth.verifyOTP(email: email.trim().toLowerCase(), token: code.trim(), type: OtpType.recovery);
    } catch (e) {
      _ignoreNextRecoveryEvent = false; // doğrulama başarısız → olay yayınlanmadı
      final err = ApiException.from(e);
      if (err.statusCode != null) throw ApiException('Kod hatalı veya süresi dolmuş', code: 'INVALID_RESET_CODE', statusCode: 400);
      throw err;
    }
    try {
      await _auth.updateUser(UserAttributes(password: newPassword));
    } catch (e) {
      await _signOutQuietly();
      throw ApiException.from(e);
    }
    await _signOutQuietly(scope: SignOutScope.global);
  }

  bool _ignoreNextRecoveryEvent = false;

  /// Kodla sıfırlamanın yayınladığı `passwordRecovery` olayı mı? (true ise hak tüketilir)
  bool consumeCodeRecoveryEvent() {
    final v = _ignoreNextRecoveryEvent;
    _ignoreNextRecoveryEvent = false;
    return v;
  }

  Future<void> deleteAccount(String password) async {
    await _api.fn('account', {'action': 'delete_account', 'password': password});
    await _signOutQuietly();
    await _cache.clear();
  }

  Future<void> logout() async {
    await _signOutQuietly();
    await _cache.clear();
  }

  Future<void> _signOutQuietly({SignOutScope scope = SignOutScope.local}) async {
    try {
      await _auth.signOut(scope: scope);
    } catch (_) {
      // Sunucuya ulaşılamasa da yerel oturum temizlenir
    }
  }
}

final authRepositoryProvider = Provider<AuthRepository>((ref) => AuthRepository(ref.watch(apiProvider), ref.watch(sessionCacheProvider)));

class AuthController extends Notifier<AuthState> {
  AuthRepository get _repo => ref.read(authRepositoryProvider);

  @override
  AuthState build() {
    // Refresh token geçersizleşirse (hesap kapatıldı, şifre sıfırlandı) misafir moda geç
    final sub = ref.watch(supabaseClientProvider).auth.onAuthStateChange.listen((data) {
      if (data.event == AuthChangeEvent.signedOut && ref.mounted && state.isLoggedIn) {
        ref.read(sessionCacheProvider).clear();
        state = const AuthState.guest();
      }
    }, onError: (_) {});
    ref.onDispose(sub.cancel);
    Future.microtask(_restore);
    return const AuthState.unknown();
  }

  /// Uygulama açılışı: kayıtlı oturum varsa önce önbellekten açar, sonra sunucudan doğrular.
  /// Açılış ekranının (logo + geliştirici bilgisi) en az bu kadar görünmesi için
  static const _minSplash = Duration(milliseconds: 1500);

  Future<void> _restore() async {
    final splashDone = Future<void>.delayed(_minSplash);

    if (!_repo.hasSession) {
      await splashDone;
      if (ref.mounted) state = const AuthState.guest();
      return;
    }

    // Önbellekteki oturum: sunucu cevabı gecikse de açılış ekranı süresi dolunca uygulama açılır
    final cached = await ref.read(sessionCacheProvider).read();
    final me = _repo.me();
    me.ignore(); // açılış süresi beklenirken hata gelirse "yakalanmamış hata" sayılmasın; aşağıda yine ele alınır

    await splashDone;
    if (!ref.mounted) return;
    if (cached != null && state.status == AuthStatus.unknown) {
      state = AuthState.authenticated(AppUser.fromJson(cached['user']), ShopSummary.fromJson(cached['shop']));
    }

    try {
      final s = await me;
      if (ref.mounted) state = AuthState.authenticated(s.user, s.shop);
    } on ApiException catch (e) {
      if (!ref.mounted) return;
      if (e.statusCode == 401 || e.statusCode == 403) {
        await _repo.logout();
        state = const AuthState.guest();
      } else if (cached == null) {
        state = const AuthState.guest(); // çevrimdışı ve önbellek yok
      }
    }
  }

  Future<void> login(String email, String password) async {
    final s = await _repo.login(email, password);
    state = AuthState.authenticated(s.user, s.shop);
  }

  Future<void> register({required String name, required String email, required String password, String? phone}) async {
    final s = await _repo.register({
      'name': name,
      'email': email,
      'password': password,
      if (phone != null && phone.isNotEmpty) 'phone': phone,
      'acceptTerms': true, // formdaki onay kutusu işaretlenmeden gönderilemez
    });
    state = AuthState.authenticated(s.user, s.shop);
  }

  Future<void> registerMerchant(Map<String, dynamic> owner, Map<String, dynamic> shop) async {
    final s = await _repo.registerMerchant(owner, shop);
    ref.read(registrationNoticeProvider.notifier).show();
    state = AuthState.authenticated(s.user, s.shop);
  }

  Future<void> becomeMerchant(Map<String, dynamic> shop, String phone) async {
    final s = await _repo.becomeMerchant(shop, phone);
    ref.read(registrationNoticeProvider.notifier).show();
    state = AuthState.authenticated(s.user, s.shop);
  }

  /// Esnaf onay durumu / abonelik değişikliklerini almak için.
  /// Aynı bilgi gelirse AuthState eşitliği sayesinde dinleyiciler tetiklenmez.
  Future<void> refreshMe() async {
    if (!state.isLoggedIn) return;
    try {
      final s = await _repo.me();
      if (ref.mounted) state = AuthState.authenticated(s.user, s.shop);
    } catch (_) {}
  }

  Future<void> changePassword(String currentPassword, String newPassword) async {
    final s = await _repo.changePassword(currentPassword, newPassword);
    state = AuthState.authenticated(s.user, s.shop);
  }

  Future<void> acceptTerms() async {
    final s = await _repo.acceptTerms();
    state = AuthState.authenticated(s.user, s.shop);
  }

  /// Hesabı ve (esnafsa) işletmeyi kalıcı olarak siler
  Future<void> deleteAccount(String password) async {
    await _repo.deleteAccount(password);
    state = const AuthState.guest();
  }

  Future<void> logout() async {
    await _repo.logout();
    state = const AuthState.guest();
  }
}

final authControllerProvider = NotifierProvider<AuthController, AuthState>(AuthController.new);

/// Esnaf kaydından hemen sonra "Hesap açma isteğiniz gönderildi" diyaloğunu bir kez göstermek için
class RegistrationNotice extends Notifier<bool> {
  @override
  bool build() => false;

  void show() => state = true;

  void consume() => state = false;
}

final registrationNoticeProvider = NotifierProvider<RegistrationNotice, bool>(RegistrationNotice.new);

// ---------------------------------------------------------------------------
// Şifre sıfırlama bağlantısı (deep link) ile açılan kurtarma oturumu
// ---------------------------------------------------------------------------

class RecoveryState {
  const RecoveryState({this.active = false, this.error});

  /// E-postadaki bağlantı doğrulandı: "Yeni şifre" ekranı gösterilmeli
  final bool active;

  /// Bağlantı geçersiz / süresi dolmuş
  final String? error;

  @override
  bool operator ==(Object other) => other is RecoveryState && other.active == active && other.error == error;

  @override
  int get hashCode => Object.hash(active, error);
}

class PasswordRecoveryController extends Notifier<RecoveryState> {
  @override
  RecoveryState build() {
    final sub = ref
        .watch(supabaseClientProvider)
        .auth
        .onAuthStateChange
        .listen(
          (data) {
            // Kodla sıfırlamada da aynı olay gelir; o akış kendi ekranında tamamlanır
            if (data.event == AuthChangeEvent.passwordRecovery) {
              if (ref.read(authRepositoryProvider).consumeCodeRecoveryEvent()) return;
              state = const RecoveryState(active: true);
            } else if (data.event == AuthChangeEvent.signedOut && state.active && !_completing) {
              // Kurtarma oturumu kapandı (başka yerden çıkış vb.) → oturumsuz "Yeni şifre" ekranında kalınmasın
              state = const RecoveryState();
            }
          },
          // Bağlantı açılırken oluşan hata (süresi dolmuş / başka cihazda istenmiş bağlantı)
          onError: (Object e) {
            if (e is! AuthException) return;
            final expired = e.statusCode == 'otp_expired' || e.code == 'access_denied' || e.message.contains('expired');
            state = RecoveryState(
              error:
                  expired
                      ? 'Bağlantının süresi dolmuş. Yeni bir bağlantı iste.'
                      : 'Bağlantı doğrulanamadı. Bağlantıyı isteği yaptığın telefonda aç ya da e-postadaki kodu kullan.',
            );
          },
        );
    ref.onDispose(sub.cancel);
    return const RecoveryState();
  }

  bool _completing = false;

  Future<void> complete(String newPassword) async {
    _completing = true; // kendi çıkışımız ekranı erken kapatmasın (başarı mesajı gösterilecek)
    try {
      await ref.read(authRepositoryProvider).completeRecovery(newPassword);
      state = const RecoveryState();
    } on ApiException catch (e) {
      if (e.code == 'SESSION_MISSING') state = const RecoveryState(); // oturum yok → girişe dön
      rethrow;
    } finally {
      _completing = false;
    }
  }

  Future<void> cancel() async {
    await ref.read(authRepositoryProvider).cancelRecovery();
    state = const RecoveryState();
  }

  void clearError() {
    if (state.error != null) state = const RecoveryState();
  }
}

final passwordRecoveryProvider = NotifierProvider<PasswordRecoveryController, RecoveryState>(PasswordRecoveryController.new);

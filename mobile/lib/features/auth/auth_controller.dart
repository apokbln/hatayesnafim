import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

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
}

typedef Session = ({AppUser user, ShopSummary? shop});

class AuthRepository {
  AuthRepository(this._api, this._storage);

  final Api _api;
  final TokenStorage _storage;

  Future<Session> _persist(dynamic data) async {
    final m = asMap(data);
    await _storage.saveTokens('${m['accessToken']}', '${m['refreshToken']}');
    final session = (user: AppUser.fromJson(m['user']), shop: ShopSummary.fromJson(m['shop']));
    await saveSession(session);
    return session;
  }

  Future<void> saveSession(Session s) =>
      _storage.saveSession({'user': s.user.toJson(), 'shop': s.shop?.toJson()});

  Future<Session> login(String email, String password) async =>
      _persist((await _api.post('/auth/login', body: {'email': email, 'password': password})).data);

  Future<Session> register(Map<String, dynamic> body) async =>
      _persist((await _api.post('/auth/register', body: body)).data);

  Future<Session> registerMerchant(Map<String, dynamic> owner, Map<String, dynamic> shop) async => _persist(
      (await _api.post('/auth/register-merchant', body: {'owner': owner, 'shop': shop, 'acceptTerms': true})).data);

  /// Güncel Kullanım Koşulları'nı kabul et (yöneticinin açtığı hesaplar / metin güncellemesi)
  Future<Session> acceptTerms() async {
    final m = asMap((await _api.post('/auth/me/accept-terms')).data);
    final session = (user: AppUser.fromJson(m['user']), shop: ShopSummary.fromJson(m['shop']));
    await saveSession(session);
    return session;
  }

  Future<Session> me() async {
    final m = asMap((await _api.get('/auth/me')).data);
    final session = (user: AppUser.fromJson(m['user']), shop: ShopSummary.fromJson(m['shop']));
    await saveSession(session);
    return session;
  }

  /// Şifre değişince sunucu yeni token çifti döner (diğer cihazlardaki oturumlar kapanır)
  Future<Session> changePassword(String currentPassword, String newPassword) async {
    final r = await _api.patch('/auth/me/password', body: {'currentPassword': currentPassword, 'newPassword': newPassword});
    final m = asMap(r.data);
    await _storage.saveTokens('${m['accessToken']}', '${m['refreshToken']}');
    return me();
  }

  /// Şifremi unuttum: e-postaya 6 haneli kod gönderilir (hesap yoksa da aynı yanıt döner)
  Future<void> forgotPassword(String email) => _api.post('/auth/forgot-password', body: {'email': email});

  Future<void> resetPassword({required String email, required String code, required String newPassword}) =>
      _api.post('/auth/reset-password', body: {'email': email, 'code': code, 'newPassword': newPassword});

  Future<void> deleteAccount(String password) async {
    await _api.post('/auth/me/delete', body: {'password': password});
    await _storage.clear();
  }

  Future<void> logout() async {
    try {
      await _api.post('/auth/logout');
    } catch (_) {
      // Sunucuya ulaşılamasa da yerelde çıkış yapılır
    }
    await _storage.clear();
  }
}

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(ref.watch(apiProvider), ref.watch(tokenStorageProvider)),
);

class AuthController extends Notifier<AuthState> {
  StreamSubscription<void>? _expiredSub;

  AuthRepository get _repo => ref.read(authRepositoryProvider);

  @override
  AuthState build() {
    final storage = ref.watch(tokenStorageProvider);
    _expiredSub = storage.onSessionExpired.listen((_) => state = const AuthState.guest());
    ref.onDispose(() => _expiredSub?.cancel());
    Future.microtask(_restore);
    return const AuthState.unknown();
  }

  /// Uygulama açılışı: kayıtlı oturum varsa önce önbellekten açar, sonra sunucudan doğrular.
  /// Açılış ekranının (logo + geliştirici bilgisi) en az bu kadar görünmesi için
  static const _minSplash = Duration(milliseconds: 1500);

  Future<void> _restore() async {
    final splashDone = Future<void>.delayed(_minSplash);
    final storage = ref.read(tokenStorageProvider);

    if (await storage.refreshToken == null) {
      await splashDone;
      if (ref.mounted) state = const AuthState.guest();
      return;
    }

    // Önbellekteki oturum: sunucu cevabı gecikse de açılış ekranı süresi dolunca uygulama açılır
    final cached = await storage.readSession();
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
        await storage.clear();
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

  /// Esnaf onay durumu / abonelik değişikliklerini almak için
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

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/models/models.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import '../../core/storage/prefs.dart';

// ===========================================================================
// Oturum tohumu: adil sıralamada "aynı oturumda sabit, oturumlar arasında dönen" sıra
// ===========================================================================

/// Uygulama açılışında üretilir. Uygulama 30 dakikadan uzun arka planda kalıp geri gelirse yenilenir
/// (yeni oturum = yeni adil sıra). Oturum içinde sayfalama ve yenileme aynı sırayı korur.
class SessionSeedController extends Notifier<String> {
  DateTime? _hiddenAt;

  static final _rand = Random();
  static String _generate() => '${DateTime.now().millisecondsSinceEpoch}-${_rand.nextInt(1 << 30)}';

  @override
  String build() {
    final listener = AppLifecycleListener(
      onHide: () => _hiddenAt = DateTime.now(),
      onShow: () {
        final hiddenAt = _hiddenAt;
        _hiddenAt = null;
        if (hiddenAt != null && DateTime.now().difference(hiddenAt) > const Duration(minutes: 30)) state = _generate();
      },
    );
    ref.onDispose(listener.dispose);
    return _generate();
  }
}

final sessionSeedProvider = NotifierProvider<SessionSeedController, String>(SessionSeedController.new);

// ===========================================================================
// Konum (isteğe bağlı): yalnızca kullanıcı "Yakınımdakiler" / "Konumum" dediğinde izin istenir
// ===========================================================================

enum LocationStatus { checking, unavailable, denied, deniedForever, granted }

class UserLocation {
  const UserLocation({required this.status, this.lat, this.lng, this.accuracy, this.approximate = false, this.loading = false});

  final LocationStatus status;
  final double? lat;
  final double? lng;

  /// Ölçümün hata payı (metre)
  final double? accuracy;

  /// Kullanıcı yalnızca "yaklaşık konum" izni verdi (sapma birkaç km olabilir)
  final bool approximate;
  final bool loading;

  bool get hasPosition => lat != null && lng != null;

  /// İlk kontrol bitti mi? (akış, gereksiz iki istek atmamak için bunu bekler)
  bool get ready => status != LocationStatus.checking;

  /// ~1 km hassasiyetli anahtar: küçük GPS oynamalarında akış yeniden yüklenmez
  String? get coarseKey => hasPosition ? '${lat!.toStringAsFixed(2)},${lng!.toStringAsFixed(2)}' : null;

  /// Hatay ve çevresinde mi? (sunucu da aynı sınırı uygular)
  bool get inRegion => hasPosition && lat! >= 35 && lat! <= 38 && lng! >= 34.5 && lng! <= 37.5;
}

class UserLocationController extends Notifier<UserLocation> {
  @override
  UserLocation build() {
    Future.microtask(_silentCheck);
    return const UserLocation(status: LocationStatus.checking);
  }

  Future<bool>? _pending;

  UserLocation _keep(LocationStatus status, {bool loading = false}) => UserLocation(
    status: status,
    lat: state.lat,
    lng: state.lng,
    accuracy: state.accuracy,
    approximate: state.approximate,
    loading: loading,
  );

  /// İzin daha önce verilmişse son bilinen konumu hemen gösterir, ardından güncel konumla değiştirir (izin penceresi açmaz)
  Future<void> _silentCheck() async {
    try {
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.always || perm == LocationPermission.whileInUse) {
        final last = await Geolocator.getLastKnownPosition().timeout(const Duration(seconds: 2), onTimeout: () => null);
        if (!ref.mounted) return;
        state = UserLocation(status: LocationStatus.granted, lat: last?.latitude, lng: last?.longitude, accuracy: last?.accuracy);
        unawaited(_fetch()); // son bilinen konum eski olabilir
        return;
      }
      if (ref.mounted) {
        state = UserLocation(status: perm == LocationPermission.deniedForever ? LocationStatus.deniedForever : LocationStatus.denied);
      }
    } catch (_) {
      if (ref.mounted) state = const UserLocation(status: LocationStatus.unavailable);
    }
  }

  /// Güncel konumu alır; aynı anda gelen istekler tek ölçümü paylaşır. Dönüş: yeni konum alındı mı?
  Future<bool> _fetch() => _pending ??= _measure().whenComplete(() => _pending = null);

  Future<bool> _measure() async {
    var approximate = false;
    Position? pos;
    try {
      approximate = await Geolocator.getLocationAccuracy() == LocationAccuracyStatus.reduced;
    } catch (_) {
      // Desteklenmeyen cihaz: tam konum varsayılır
    }
    try {
      pos = await _bestFix(approximate: approximate);
      // Kapalı alanda GPS yanıt vermeyebilir: baz istasyonu / Wi-Fi konumu
      pos ??= await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium, timeLimit: Duration(seconds: 8)),
      );
    } catch (_) {
      pos = null;
    }
    if (!ref.mounted) return false;
    if (pos == null) {
      state = _keep(LocationStatus.granted);
      return false;
    }
    state = UserLocation(
      status: LocationStatus.granted,
      lat: pos.latitude,
      lng: pos.longitude,
      accuracy: pos.accuracy,
      approximate: approximate,
    );
    return true;
  }

  /// Telefonun ilk verdiği konum eski veya kaba olabilir: kısa süre dinlenir, en hassas ölçüm seçilir.
  Future<Position?> _bestFix({required bool approximate}) async {
    Position? best;
    final done = Completer<void>();
    void finish() {
      if (!done.isCompleted) done.complete();
    }

    final timer = Timer(const Duration(seconds: 8), finish);
    final sub = Geolocator.getPositionStream(locationSettings: const LocationSettings(accuracy: LocationAccuracy.best)).listen(
      (p) {
        if (DateTime.now().difference(p.timestamp) > const Duration(minutes: 2)) return; // önbellekteki eski konum
        final b = best;
        if (b == null || p.accuracy <= b.accuracy) best = p;
        if (approximate || p.accuracy <= 25) finish();
      },
      onError: (Object _) => finish(),
      onDone: finish,
    );
    await done.future;
    timer.cancel();
    await sub.cancel();
    return best;
  }

  /// Kullanıcı isteğiyle: izin ister ve güncel konumu alır. Sonuç: yeni konum alındı mı?
  Future<bool> request() async {
    if (state.loading) return false;
    state = _keep(state.status, loading: true);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        state = _keep(LocationStatus.unavailable);
        return false;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        state = UserLocation(status: perm == LocationPermission.deniedForever ? LocationStatus.deniedForever : LocationStatus.denied);
        return false;
      }
      return await _fetch();
    } catch (_) {
      if (ref.mounted) state = _keep(LocationStatus.unavailable);
      return false;
    }
  }

  Future<void> openSettings() => Geolocator.openAppSettings();
}

final userLocationProvider = NotifierProvider<UserLocationController, UserLocation>(UserLocationController.new);

/// İki nokta arası mesafe (km)
double distanceKm(double lat1, double lng1, double lat2, double lng2) => Geolocator.distanceBetween(lat1, lng1, lat2, lng2) / 1000;

String formatDistance(double km) => km < 1 ? '${(km * 1000).round()} m' : '${km.toStringAsFixed(km < 10 ? 1 : 0).replaceAll('.', ',')} km';

// ===========================================================================
// Kategori ilgisi (cihazda): son gezinilen kategoriler sıralamada %10 ağırlık alır
// ===========================================================================

/// Durum tutmaz (widget yeniden çizdirmez); yalnızca akış isteği atılırken okunur.
class CategoryInterests {
  CategoryInterests(this._prefs) {
    try {
      final raw = jsonDecode(_prefs.getString(PrefKeys.interests) ?? '{}');
      if (raw is Map) raw.forEach((k, v) => _scores['$k'] = (v as num).toDouble());
    } catch (_) {}
  }

  final SharedPreferences _prefs;
  final Map<String, double> _scores = {};
  Timer? _save;

  /// Kampanya / işletme detayı açılınca: eski ilgiler yavaşça söner
  void bump(String? category) {
    if (category == null || category.isEmpty) return;
    _scores.updateAll((_, v) => v * 0.92);
    _scores.removeWhere((_, v) => v < 0.05);
    _scores[category] = (_scores[category] ?? 0) + 1;
    _save?.cancel();
    _save = Timer(const Duration(seconds: 2), () => _prefs.setString(PrefKeys.interests, jsonEncode(_scores)));
  }

  /// En çok ilgilenilen 3 kategori
  List<String> top([int n = 3]) {
    final entries = _scores.entries.where((e) => e.value >= 0.8).toList()..sort((a, b) => b.value.compareTo(a.value));
    return entries.take(n).map((e) => e.key).toList();
  }
}

final categoryInterestsProvider = Provider<CategoryInterests>((ref) => CategoryInterests(ref.watch(sharedPrefsProvider)));

// ===========================================================================
// Gösterim ölçümü: kart ekrana geldikçe işletme kimliği toplanır, toplu gönderilir
// ===========================================================================

/// Oturum içinde aynı işletme aynı görünümde bir kez sayılır (sunucu da günlük tekilleştirir).
/// İstekler 4 sn'de bir veya 25 işletmede bir toplu gönderilir; hata kullanıcıya yansımaz.
class ImpressionTracker {
  ImpressionTracker(this._api, this._clientId) {
    _lifecycle = AppLifecycleListener(onHide: flush);
  }

  final Api _api;
  final String _clientId;
  final Set<String> _seen = {};
  final Map<String, Set<String>> _pending = {};
  Timer? _timer;
  late final AppLifecycleListener _lifecycle;

  void seen(String shopId, {String? scope}) {
    if (shopId.isEmpty) return;
    final s = scope ?? '*';
    if (!_seen.add('$s|$shopId')) return;
    final set = _pending.putIfAbsent(s, () => {})..add(shopId);
    if (set.length >= 25) {
      flush();
    } else {
      _timer ??= Timer(const Duration(seconds: 4), flush);
    }
  }

  void flush() {
    _timer?.cancel();
    _timer = null;
    if (_pending.isEmpty) return;
    final batches = Map.of(_pending);
    _pending.clear();
    batches.forEach((scope, ids) {
      final list = ids.toList();
      for (var i = 0; i < list.length; i += 40) {
        _api
            .rpc('track_impressions', {
              'p_shop_ids': list.sublist(i, min(i + 40, list.length)),
              'p_scope': scope == '*' ? null : scope,
              'p_client': _clientId,
            })
            .then((_) {}, onError: (_) {});
      }
    });
  }

  void dispose() {
    flush();
    _lifecycle.dispose();
  }
}

final impressionTrackerProvider = Provider<ImpressionTracker>((ref) {
  final t = ImpressionTracker(ref.watch(apiProvider), ref.watch(installIdProvider));
  ref.onDispose(t.dispose);
  return t;
});

/// Çocuğu ilk kez ekrana geldiğinde (liste öğesi oluşturulduğunda) gösterim kaydeder.
/// Yeniden çizimde tekrar saymaz; ek bir dinleyici veya ölçüm maliyeti yoktur.
class ImpressionMarker extends ConsumerStatefulWidget {
  const ImpressionMarker({super.key, required this.shopId, required this.child, this.scope});

  final String shopId;
  final String? scope;
  final Widget child;

  @override
  ConsumerState<ImpressionMarker> createState() => _ImpressionMarkerState();
}

class _ImpressionMarkerState extends ConsumerState<ImpressionMarker> {
  @override
  void initState() {
    super.initState();
    ref.read(impressionTrackerProvider).seen(widget.shopId, scope: widget.scope);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

// ===========================================================================
// Kaydedilen kampanyalar (cihazda; üyelik gerekmez)
// ===========================================================================

/// Üye girişi varsa değişikliği hesaba da yazar (yeni telefonda geri gelsin diye).
/// Ulaşılamazsa eşitleme işareti silinir: sonraki açılışta telefondaki liste hesapla yeniden birleştirilir.
void _pushFavorite(Ref ref, String kind, String id, bool on) {
  final api = ref.read(apiProvider);
  if (api.client.auth.currentSession == null) return;
  final prefs = ref.read(sharedPrefsProvider);
  unawaited(() async {
    try {
      await api.rpc('set_favorite', {'p_kind': kind, 'p_id': id, 'p_on': on});
    } catch (_) {
      await prefs.remove(PrefKeys.favoritesUser);
    }
  }());
}

class SavedCampaignsController extends Notifier<List<String>> {
  static const max = 100;

  @override
  List<String> build() => ref.watch(sharedPrefsProvider).getStringList(PrefKeys.savedCampaigns) ?? const [];

  bool isSaved(String id) => state.contains(id);

  /// Kaydet / kaldır. Dönüş: yeni durum (kaydedildi mi?)
  bool toggle(String id) {
    final saved = state.contains(id);
    final next = saved ? (List.of(state)..remove(id)) : [id, ...state].take(max).toList();
    _persist(next);
    _pushFavorite(ref, 'campaign', id, !saved);
    return !saved;
  }

  /// Hesaptaki listeyle değiştirir (giriş sonrası eşitleme)
  void replace(List<String> ids) => _persist(ids.take(max).toList());

  /// Süresi dolan / yayından kalkan kampanyaları listeden çıkarır
  void prune(Set<String> stillPublic) {
    final next = state.where(stillPublic.contains).toList();
    if (next.length != state.length) _persist(next);
  }

  void _persist(List<String> next) {
    ref.read(sharedPrefsProvider).setStringList(PrefKeys.savedCampaigns, next);
    state = next;
  }
}

final savedCampaignsProvider = NotifierProvider<SavedCampaignsController, List<String>>(SavedCampaignsController.new);

/// Kaydedilenler ekranı: güncel bilgiler (ekran her açıldığında bir kez çekilir)
final savedCampaignsDataProvider = FutureProvider.autoDispose<List<Campaign>>((ref) async {
  final ids = ref.read(savedCampaignsProvider);
  if (ids.isEmpty) return const [];
  final data = await ref.read(apiProvider).rpc('list_campaigns_by_ids', {'p_ids': ids});
  final list = asList(data).map(Campaign.fromJson).toList();
  ref.read(savedCampaignsProvider.notifier).prune({for (final c in list) c.id});
  return list;
});

// ===========================================================================
// İşletme takibi (cihazda önbellek + sunucu; iyimser arayüz)
// ===========================================================================

class FollowResult {
  const FollowResult({required this.following, this.alertCreated = false});

  final bool following;

  /// İlk takipte "takip ettiklerim" bildirim alarmı otomatik açıldı mı?
  final bool alertCreated;
}

class FollowsController extends Notifier<Set<String>> {
  bool _synced = false;

  String get _client => ref.read(installIdProvider);

  @override
  Set<String> build() {
    final cached = ref.watch(sharedPrefsProvider).getStringList(PrefKeys.followedShops) ?? const [];
    Future.microtask(sync);
    return cached.toSet();
  }

  /// Sunucudaki listeyle eşitle (başka cihazdan değişmiş olabilir; uygulama açılışında bir kez)
  Future<void> sync({bool force = false}) async {
    if (_synced && !force) return;
    _synced = true;
    try {
      final data = await ref.read(apiProvider).rpc('my_follows', {'p_client': _client});
      if (!ref.mounted) return;
      _persist(asList(data).map((m) => '${m['id']}').toSet());
    } catch (_) {
      _synced = false;
    }
  }

  /// İyimser: arayüz hemen değişir, hata olursa geri alınır ve hata fırlatılır
  Future<FollowResult> toggle(String shopId) async {
    final follow = !state.contains(shopId);
    final before = state;
    _persist(follow ? {...state, shopId} : ({...state}..remove(shopId)));
    try {
      final m = asMap(await ref.read(apiProvider).rpc('follow_shop', {'p_shop_id': shopId, 'p_follow': follow, 'p_client': _client}));
      if (m['alertCreated'] == true) ref.invalidate(dealAlertsProvider);
      ref.invalidate(myFollowsProvider);
      _pushFavorite(ref, 'shop', shopId, follow);
      return FollowResult(following: follow, alertCreated: m['alertCreated'] == true);
    } catch (e) {
      if (ref.mounted) _persist(before);
      throw ApiException.from(e);
    }
  }

  void _persist(Set<String> next) {
    ref.read(sharedPrefsProvider).setStringList(PrefKeys.followedShops, next.toList());
    state = next;
  }
}

final followsProvider = NotifierProvider<FollowsController, Set<String>>(FollowsController.new);

final myFollowsProvider = FutureProvider.autoDispose<List<PublicShop>>((ref) async {
  final data = await ref.read(apiProvider).rpc('my_follows', {'p_client': ref.read(installIdProvider)});
  return asList(data).map(PublicShop.fromJson).toList();
});

// ===========================================================================
// Fırsat alarmları
// ===========================================================================

class DealAlertKind {
  static const follows = 'follows';
  static const flash = 'flash';
  static const category = 'category';
}

class DealAlert {
  const DealAlert({required this.id, required this.kind, this.district, this.category, this.minDiscount, this.isActive = true});

  final String id;
  final String kind;
  final String? district;
  final String? category;
  final int? minDiscount;
  final bool isActive;

  factory DealAlert.fromJson(Object? json) {
    final m = asMap(json);
    return DealAlert(
      id: str(m['id']) ?? '',
      kind: str(m['kind']) ?? DealAlertKind.category,
      district: str(m['district']),
      category: str(m['category']),
      minDiscount: m['minDiscount'] == null ? null : parseInt(m['minDiscount']),
      isActive: m['isActive'] != false,
    );
  }
}

class DealAlertsController extends AsyncNotifier<List<DealAlert>> {
  Api get _api => ref.read(apiProvider);
  String get _client => ref.read(installIdProvider);

  @override
  Future<List<DealAlert>> build() async => asList(await _api.rpc('list_alerts', {'p_client': _client})).map(DealAlert.fromJson).toList();

  Future<void> save(Map<String, dynamic> body) async {
    final saved = DealAlert.fromJson(await _api.rpc('save_alert', {'p_body': body, 'p_client': _client}));
    final list = [...?state.value];
    final i = list.indexWhere((a) => a.id == saved.id);
    i >= 0 ? list[i] = saved : list.add(saved);
    state = AsyncData(list);
  }

  /// Aç / kapat (iyimser)
  Future<void> setActive(DealAlert a, bool active) async {
    final before = state.value ?? const <DealAlert>[];
    state = AsyncData([
      for (final x in before)
        x.id == a.id
            ? DealAlert(id: x.id, kind: x.kind, district: x.district, category: x.category, minDiscount: x.minDiscount, isActive: active)
            : x,
    ]);
    try {
      await _api.rpc('save_alert', {
        'p_body': {'id': a.id, 'isActive': active},
        'p_client': _client,
      });
    } catch (e) {
      state = AsyncData(before);
      rethrow;
    }
  }

  Future<void> remove(String id) async {
    final before = state.value ?? const <DealAlert>[];
    state = AsyncData(before.where((a) => a.id != id).toList());
    try {
      await _api.rpc('delete_alert', {'p_id': id, 'p_client': _client});
    } catch (e) {
      state = AsyncData(before);
      rethrow;
    }
  }
}

final dealAlertsProvider = AsyncNotifierProvider<DealAlertsController, List<DealAlert>>(DealAlertsController.new);

// ===========================================================================
// Harita pinleri
// ===========================================================================

class MapPin {
  const MapPin({
    required this.shopId,
    required this.name,
    required this.category,
    required this.district,
    required this.lat,
    required this.lng,
    required this.campaignCount,
    this.slug,
    this.logoUrl,
    this.isVerified = false,
    this.maxDiscount,
    this.hasFlash = false,
    this.soonestEnd,
    this.top,
  });

  final String shopId;
  final String name;
  final String? slug;
  final String? logoUrl;
  final String category;
  final String district;
  final double lat;
  final double lng;
  final bool isVerified;
  final int campaignCount;
  final int? maxDiscount;
  final bool hasFlash;
  final DateTime? soonestEnd;
  final MapPinCampaign? top;

  factory MapPin.fromJson(Object? json) {
    final m = asMap(json);
    return MapPin(
      shopId: str(m['shopId']) ?? '',
      name: str(m['name']) ?? '',
      slug: str(m['slug']),
      logoUrl: str(m['logoUrl']),
      category: str(m['category']) ?? '',
      district: str(m['district']) ?? '',
      lat: parseDouble(m['lat']) ?? 0,
      lng: parseDouble(m['lng']) ?? 0,
      isVerified: m['isVerified'] == true,
      campaignCount: parseInt(m['campaignCount']),
      maxDiscount: m['maxDiscount'] == null ? null : parseInt(m['maxDiscount']),
      hasFlash: m['hasFlash'] == true,
      soonestEnd: parseDate(m['soonestEnd']),
      top: m['top'] == null ? null : MapPinCampaign.fromJson(m['top']),
    );
  }
}

class MapPinCampaign {
  const MapPinCampaign({
    required this.id,
    required this.title,
    required this.endsAt,
    this.imageUrl,
    this.oldPrice,
    this.newPrice,
    this.discountPercent,
    this.unit,
    this.isFlash = false,
    this.stockLeft,
  });

  final String id;
  final String title;
  final String? imageUrl;
  final double? oldPrice;
  final double? newPrice;
  final int? discountPercent;
  final String? unit;
  final DateTime endsAt;
  final bool isFlash;
  final int? stockLeft;

  factory MapPinCampaign.fromJson(Object? json) {
    final m = asMap(json);
    return MapPinCampaign(
      id: str(m['id']) ?? '',
      title: str(m['title']) ?? '',
      imageUrl: str(m['imageUrl']),
      oldPrice: parseDouble(m['oldPrice']),
      newPrice: parseDouble(m['newPrice']),
      discountPercent: m['discountPercent'] == null ? null : parseInt(m['discountPercent']),
      unit: str(m['unit']),
      endsAt: parseDate(m['endsAt']) ?? DateTime.now(),
      isFlash: m['isFlash'] == true,
      stockLeft: m['stockLeft'] == null ? null : parseInt(m['stockLeft']),
    );
  }
}

/// Tüm pinler bir kez çekilir (Hatay ölçeğinde küçük veri); filtreleme istemcide yapılır,
/// harita kaydırıldıkça istek atılmaz. 3 dakika önbellekte kalır.
final mapPinsProvider = FutureProvider.autoDispose<List<MapPin>>((ref) async {
  final link = ref.keepAlive();
  final timer = Timer(const Duration(minutes: 3), link.close);
  ref.onDispose(timer.cancel);
  final data = await ref.read(apiProvider).rpc('map_pins');
  return asList(data).map(MapPin.fromJson).toList();
});

// ===========================================================================
// Saniye saati: geri sayımlar tek bir zamanlayıcıyı paylaşır, yalnızca dinlenirken çalışır
// ===========================================================================

final secondTickerProvider = StreamProvider.autoDispose<DateTime>((ref) {
  return Stream<DateTime>.periodic(const Duration(seconds: 1), (_) => DateTime.now());
});

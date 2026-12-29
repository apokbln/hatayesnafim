import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart' hide Path;

import '../../app/theme/app_theme.dart';
import '../../core/config/env.dart';
import '../../core/network/api_exception.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../campaigns/campaign_providers.dart';
import '../campaigns/campaign_widgets.dart';
import '../meta/meta.dart';
import 'discovery_providers.dart';
import 'map_widgets.dart';
import 'permissions.dart';

/// Haritada fırsat keşfi (OpenStreetMap — ücretsiz, API anahtarı yok).
///
/// Performans: pinler tek istekte gelir ve filtreleme cihazda yapılır; harita kaydırılırken istek atılmaz
/// ve ekran yeniden çizilmez (kamera durumu FlutterMap'in kendi içinde). Seçim değişince yalnızca
/// pin katmanı ve alt kartlar yeniden çizilir.
class MapScreen extends ConsumerStatefulWidget {
  const MapScreen({super.key});

  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

enum _Ending { any, today, threeDays }

class _MapScreenState extends ConsumerState<MapScreen> {
  final _map = MapController();
  final _pages = PageController(viewportFraction: 0.88);
  final _selected = ValueNotifier<String?>(null);

  String? _category;
  int _minDiscount = 0;
  _Ending _ending = _Ending.any;
  bool _flashOnly = false;
  bool _mapReady = false;

  @override
  void initState() {
    super.initState();
    _category = ref.read(campaignFilterProvider).category;
  }

  @override
  void dispose() {
    _pages.dispose();
    _selected.dispose();
    _map.dispose();
    super.dispose();
  }

  List<MapPin> _filter(List<MapPin> pins, UserLocation loc) {
    final now = DateTime.now();
    final list =
        pins.where((p) {
          if (_category != null && p.category != _category) return false;
          if (_minDiscount > 0 && (p.maxDiscount ?? 0) < _minDiscount) return false;
          if (_flashOnly && !p.hasFlash) return false;
          final end = p.soonestEnd;
          if (_ending == _Ending.today && (end == null || end.difference(now).inHours >= 24)) return false;
          if (_ending == _Ending.threeDays && (end == null || end.difference(now).inHours >= 72)) return false;
          return true;
        }).toList();
    if (loc.inRegion) {
      double d(MapPin p) => distanceKm(loc.lat!, loc.lng!, p.lat, p.lng);
      list.sort((a, b) => d(a).compareTo(d(b)));
    } else {
      list.sort((a, b) => (b.maxDiscount ?? 0).compareTo(a.maxDiscount ?? 0));
    }
    return list;
  }

  void _select(List<MapPin> list, MapPin p, {bool fromPage = false}) {
    if (_selected.value == p.shopId && !fromPage) return;
    _selected.value = p.shopId;
    if (_mapReady) {
      final zoom = math.max(_map.camera.zoom, 14.0);
      _map.move(LatLng(p.lat, p.lng), zoom);
    }
    if (!fromPage) {
      final i = list.indexWhere((x) => x.shopId == p.shopId);
      if (i >= 0 && _pages.hasClients) {
        _pages.animateToPage(i, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
      }
    }
  }

  Future<void> _locate() async {
    Haptics.light();
    // Her dokunuşta güncel konum alınır (telefonda kayıtlı eski konum kullanılmaz)
    if (!await requestLocation(context, ref, fresh: true) || !mounted) return;
    final now = ref.read(userLocationProvider);
    if (_mapReady) _map.move(LatLng(now.lat!, now.lng!), now.approximate ? 13 : 16);
  }

  Future<void> _pickCategory() async {
    final categories = ref.read(metaProvider).categories;
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder:
          (ctx) => SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.paddingOf(ctx).bottom),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Kategori', style: Theme.of(ctx).textTheme.titleLarge),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 10,
                  children: [
                    ChoiceChip(label: const Text('Tümü'), selected: _category == null, onSelected: (_) => Navigator.pop(ctx, '')),
                    for (final c in categories)
                      ChoiceChip(
                        avatar: Icon(categoryIcon(c.key), size: 16),
                        label: Text(c.label),
                        selected: _category == c.key,
                        onSelected: (_) => Navigator.pop(ctx, c.key),
                      ),
                  ],
                ),
              ],
            ),
          ),
    );
    if (picked == null || !mounted) return;
    setState(() => _category = picked.isEmpty ? null : picked);
    _selected.value = null;
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(metaProvider.select((m) => m.flag(Flags.mapDiscovery)));
    if (!enabled) {
      return const Scaffold(body: EmptyView(icon: LucideIcons.map, title: 'Harita şu an kullanılamıyor'));
    }
    final async = ref.watch(mapPinsProvider);
    // Konum yalnızca ~1 km değişince listeyi yeniden sıralar
    ref.watch(userLocationProvider.select((l) => l.coarseKey));
    final loc = ref.read(userLocationProvider);
    final pins = async.value ?? const <MapPin>[];
    final list = _filter(pins, loc);
    final categoryLabel = _category == null ? 'Kategori' : ref.watch(metaProvider.select((m) => m.categoryLabel(_category)));
    final center = loc.inRegion ? LatLng(loc.lat!, loc.lng!) : const LatLng(Env.hatayCenterLat, Env.hatayCenterLng);

    return Scaffold(
      body: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: center,
              initialZoom: loc.inRegion ? 14 : 10.5,
              minZoom: 8,
              maxZoom: 18.5,
              backgroundColor: AppColors.surfaceAlt,
              cameraConstraint: CameraConstraint.containCenter(bounds: LatLngBounds(const LatLng(35.3, 35.3), const LatLng(37.4, 37.2))),
              interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
              onMapReady: () => _mapReady = true,
              onTap: (_, _) => _selected.value = null,
            ),
            children: [
              const AppTileLayer(),
              // Konum noktası her ölçümde güncellenir (liste yalnızca ~1 km değişince yeniden sıralanır)
              Consumer(
                builder: (_, ref, _) {
                  final me = ref.watch(userLocationProvider.select((l) => l.inRegion ? (l.lat!, l.lng!) : null));
                  return MarkerLayer(
                    markers: [
                      if (me != null) Marker(point: LatLng(me.$1, me.$2), width: 22, height: 22, child: const _MyLocationDot()),
                    ],
                  );
                },
              ),
              ValueListenableBuilder<String?>(
                valueListenable: _selected,
                builder:
                    (_, selected, _) => MarkerLayer(
                      markers: [
                        for (final p in list)
                          Marker(
                            key: ValueKey(p.shopId),
                            point: LatLng(p.lat, p.lng),
                            // Etiket genişliği değişken: kutu geniş, pin altta ortalı (ucu tam konumda)
                            width: 120,
                            height: p.shopId == selected ? 50 : 44,
                            alignment: Alignment.topCenter,
                            child: GestureDetector(
                              onTap: () {
                                Haptics.selection();
                                _select(list, p);
                              },
                              child: Align(alignment: Alignment.bottomCenter, child: _DealPin(pin: p, selected: p.shopId == selected)),
                            ),
                          ),
                      ],
                    ),
              ),
            ],
          ),
          const MapAttribution(alignment: Alignment.topRight),

          // ---- Üst: başlık + filtreler ----
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 22, 16, 10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      boxShadow: kLiftShadow,
                    ),
                    child: Row(
                      children: [
                        Icon(LucideIcons.map, color: AppColors.brand),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Haritada fırsatlar', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
                              Text(
                                async.isLoading
                                    ? 'Yükleniyor...'
                                    : '${list.length} işletmede aktif kampanya${loc.inRegion ? ' · yakından uzağa' : ''}',
                                style: TextStyle(fontSize: 12, color: AppColors.inkSoft),
                              ),
                            ],
                          ),
                        ),
                        if (async.isLoading) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                      ],
                    ),
                  ),
                ),
                SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      _FilterChip(icon: LucideIcons.layoutGrid, label: categoryLabel, active: _category != null, onTap: _pickCategory),
                      _FilterChip(
                        icon: LucideIcons.percent,
                        label: _minDiscount == 0 ? 'İndirim' : '%$_minDiscount ve üzeri',
                        active: _minDiscount > 0,
                        onTap: () {
                          Haptics.selection();
                          setState(
                            () =>
                                _minDiscount = switch (_minDiscount) {
                                  0 => 20,
                                  20 => 30,
                                  30 => 50,
                                  _ => 0,
                                },
                          );
                        },
                      ),
                      _FilterChip(
                        icon: LucideIcons.hourglass,
                        label: switch (_ending) {
                          _Ending.any => 'Bitiş',
                          _Ending.today => 'Bugün bitiyor',
                          _Ending.threeDays => '3 gün içinde',
                        },
                        active: _ending != _Ending.any,
                        onTap: () {
                          Haptics.selection();
                          setState(() => _ending = _Ending.values[(_ending.index + 1) % _Ending.values.length]);
                        },
                      ),
                      if (ref.watch(metaProvider.select((m) => m.flag(Flags.flashDeals))))
                        _FilterChip(
                          icon: LucideIcons.zap,
                          label: 'Anlık fırsat',
                          active: _flashOnly,
                          activeColor: AppColors.flash,
                          onTap: () {
                            Haptics.selection();
                            setState(() => _flashOnly = !_flashOnly);
                          },
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // ---- Konumum ----
          Positioned(
            right: 16,
            bottom: list.isEmpty ? 24 + MediaQuery.paddingOf(context).bottom : 196,
            child: Consumer(
              builder: (context, ref, _) {
                final loading = ref.watch(userLocationProvider.select((l) => l.loading));
                return FloatingActionButton.small(
                  heroTag: 'map-locate',
                  backgroundColor: AppColors.surface,
                  foregroundColor: AppColors.brand,
                  elevation: 3,
                  onPressed: loading ? null : _locate,
                  child:
                      loading
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(LucideIcons.locateFixed),
                );
              },
            ),
          ),

          // ---- Alt: kaydırılabilir işletme kartları ----
          if (async.hasError && pins.isEmpty)
            Positioned(
              left: 16,
              right: 16,
              bottom: 24,
              child: Material(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(AppRadius.lg),
                child: ListTile(
                  leading: Icon(LucideIcons.wifiOff, color: AppColors.danger),
                  title: Text(ApiException.from(async.error!).message),
                  trailing: TextButton(onPressed: () => ref.invalidate(mapPinsProvider), child: const Text('Tekrar')),
                ),
              ),
            )
          else if (list.isEmpty && !async.isLoading)
            Positioned(
              left: 16,
              right: 16,
              bottom: 24,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  boxShadow: kLiftShadow,
                ),
                child: Row(
                  children: [
                    Icon(LucideIcons.searchX, color: AppColors.inkSoft),
                    const SizedBox(width: 10),
                    const Expanded(child: Text('Bu filtrelerle haritada fırsat yok')),
                  ],
                ),
              ),
            )
          else if (list.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: 16,
              height: 168,
              child: PageView.builder(
                controller: _pages,
                itemCount: list.length,
                onPageChanged: (i) => _select(list, list[i], fromPage: true),
                itemBuilder:
                    (_, i) => Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: ImpressionMarker(shopId: list[i].shopId, child: _PinCard(pin: list[i])),
                    ),
              ),
            ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.icon, required this.label, required this.active, required this.onTap, this.activeColor});

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;
  final Color? activeColor;

  @override
  Widget build(BuildContext context) {
    final bg = active ? (activeColor ?? AppColors.ink) : AppColors.surface;
    // Koyu temada "ink" açık renktir: aktif çipte yazı zemin rengini alır (her iki temada okunur)
    final fg = active ? (activeColor != null ? Colors.white : AppColors.surface) : AppColors.ink;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: bg,
        elevation: 2,
        shadowColor: Colors.black26,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.pill),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: active ? fg : AppColors.brand),
                const SizedBox(width: 6),
                Text(label, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: fg)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Haritadaki fırsat pini: beyaz kapsül + koyu yazı (seçilince koyu kapsül). Anlık fırsat mor şimşekle ayrışır.
class _DealPin extends StatelessWidget {
  const _DealPin({required this.pin, required this.selected});

  final MapPin pin;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final flash = pin.hasFlash;
    final label = (pin.maxDiscount ?? 0) > 0 ? '%${pin.maxDiscount}' : (pin.campaignCount > 1 ? '${pin.campaignCount} fırsat' : 'Fırsat');
    final bg = selected ? AppColors.ink : AppColors.surface;
    final fg = selected ? (AppColors.isDark ? AppColors.cream : Colors.white) : AppColors.ink;
    final accent = flash ? AppColors.flash : AppColors.brand;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: EdgeInsets.symmetric(horizontal: selected ? 11 : 9, vertical: selected ? 7 : 5),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(AppRadius.pill),
            border: Border.all(color: selected ? bg : AppColors.line),
            boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 10, offset: Offset(0, 3))],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(flash ? LucideIcons.zap : LucideIcons.tag, size: selected ? 15 : 13, color: selected ? fg : accent),
              const SizedBox(width: 4),
              Text(label, style: TextStyle(color: fg, fontWeight: FontWeight.w800, fontSize: selected ? 13.5 : 12)),
            ],
          ),
        ),
        CustomPaint(size: const Size(10, 6), painter: _Tail(bg)),
      ],
    );
  }
}

class _Tail extends CustomPainter {
  const _Tail(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_Tail oldDelegate) => oldDelegate.color != color;
}

class _MyLocationDot extends StatelessWidget {
  const _MyLocationDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.info,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: [BoxShadow(color: AppColors.info.withValues(alpha: 0.35), blurRadius: 12, spreadRadius: 4)],
      ),
    );
  }
}

/// Alttaki işletme kartı: en iyi kampanya + uzaklık + yol tarifi
class _PinCard extends ConsumerWidget {
  const _PinCard({required this.pin});

  final MapPin pin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final top = pin.top;
    return Pressable(
      onTap: () {
        ref.read(categoryInterestsProvider).bump(pin.category);
        context.push(top != null ? '/campaign/${top.id}' : '/shop/${pin.shopId}');
      },
      child: Container(
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(AppRadius.lg), boxShadow: kLiftShadow),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            SizedBox(
              width: 116,
              height: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AppNetworkImage(url: top?.imageUrl ?? pin.logoUrl, placeholderIcon: categoryIcon(pin.category)),
                  if (top?.isFlash ?? false)
                    Positioned(
                      left: 6,
                      top: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                        decoration: BoxDecoration(gradient: AppColors.flashGradient, borderRadius: BorderRadius.circular(AppRadius.pill)),
                        child: const Icon(LucideIcons.zap, size: 13, color: Colors.white),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        ShopAvatar(logoUrl: pin.logoUrl, radius: 10),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            pin.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.inkSoft),
                          ),
                        ),
                        if (pin.isVerified) ...[const SizedBox(width: 3), const VerifiedBadge(size: 13)],
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      top?.title ?? '${pin.campaignCount} kampanya',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800, height: 1.2),
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        if (top?.newPrice != null)
                          Text(
                            formatPrice(top!.newPrice!),
                            style: TextStyle(color: AppColors.brand, fontWeight: FontWeight.w900, fontSize: 15),
                          )
                        else if ((top?.discountPercent ?? 0) > 0)
                          Text('%${top!.discountPercent} indirim', style: TextStyle(color: AppColors.brand, fontWeight: FontWeight.w900)),
                        const Spacer(),
                        Consumer(
                          builder: (context, ref, _) {
                            final key = ref.watch(userLocationProvider.select((l) => l.coarseKey));
                            if (key == null) return const SizedBox.shrink();
                            final l = ref.read(userLocationProvider);
                            return Text(
                              formatDistance(distanceKm(l.lat!, l.lng!, pin.lat, pin.lng)),
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.inkSoft),
                            );
                          },
                        ),
                        IconButton(
                          tooltip: 'Yol tarifi',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(LucideIcons.route, color: AppColors.info),
                          onPressed:
                              () => openShopDirections(context, ref, shopId: pin.shopId, lat: pin.lat, lng: pin.lng, label: pin.name),
                        ),
                      ],
                    ),
                    if (pin.campaignCount > 1)
                      Text('+${pin.campaignCount - 1} kampanya daha', style: TextStyle(fontSize: 11.5, color: AppColors.inkSoft)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

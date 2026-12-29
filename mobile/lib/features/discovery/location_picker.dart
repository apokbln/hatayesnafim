import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../app/theme/app_theme.dart';
import '../../core/config/env.dart';
import '../../core/widgets/common.dart';
import 'discovery_providers.dart';
import 'map_widgets.dart';
import 'permissions.dart';

/// Esnaf için konum seçici: pin ekranın ortasında sabittir, harita altında kaydırılır.
/// Onaylanınca haritanın merkezi döner. Kaydırma sırasında ekran yeniden çizilmez.
Future<LatLng?> pickLocation(BuildContext context, {double? lat, double? lng}) {
  return Navigator.of(
    context,
  ).push<LatLng>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => _LocationPickerScreen(lat: lat, lng: lng)));
}

class _LocationPickerScreen extends ConsumerStatefulWidget {
  const _LocationPickerScreen({this.lat, this.lng});

  final double? lat;
  final double? lng;

  @override
  ConsumerState<_LocationPickerScreen> createState() => _LocationPickerScreenState();
}

class _LocationPickerScreenState extends ConsumerState<_LocationPickerScreen> {
  final _map = MapController();
  bool _ready = false;

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  LatLng get _initial {
    if (widget.lat != null && widget.lng != null) return LatLng(widget.lat!, widget.lng!);
    final loc = ref.read(userLocationProvider);
    if (loc.inRegion) return LatLng(loc.lat!, loc.lng!);
    return const LatLng(Env.hatayCenterLat, Env.hatayCenterLng);
  }

  Future<void> _useMyLocation() async {
    Haptics.light();
    final ok = await requestLocation(
      context,
      ref,
      fresh: true,
      reason: 'Dükkanının konumunu hızlıca işaretlemek için telefonunun konumunu kullanalım.',
    );
    if (!ok || !mounted || !_ready) return;
    final loc = ref.read(userLocationProvider);
    _map.move(LatLng(loc.lat!, loc.lng!), 17.5);
    final accuracy = loc.accuracy ?? 0;
    if (!loc.approximate && accuracy > 30) {
      showSnack(context, 'Konumun yaklaşık ${accuracy.round()} m hata payıyla bulundu. Haritayı kaydırıp pini kapına getir.');
    }
  }

  void _confirm() {
    final c = _map.camera.center;
    if (c.latitude < 35 || c.latitude > 38 || c.longitude < 34.5 || c.longitude > 37.5) {
      showSnack(context, 'Seçilen nokta Hatay sınırları dışında görünüyor', error: true);
      return;
    }
    Haptics.medium();
    Navigator.pop(context, c);
  }

  @override
  Widget build(BuildContext context) {
    final hasInitial = widget.lat != null || ref.read(userLocationProvider).inRegion;
    return Scaffold(
      appBar: AppBar(title: const Text('İşletme konumu')),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: _initial,
              initialZoom: hasInitial ? 17 : 11,
              minZoom: 8,
              maxZoom: 19,
              backgroundColor: AppColors.surfaceAlt,
              interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
              onMapReady: () => _ready = true,
            ),
            children: const [AppTileLayer()],
          ),
          const MapAttribution(alignment: Alignment.topRight),
          // Sabit pin (ucu tam merkezde)
          IgnorePointer(child: Center(child: Transform.translate(offset: const Offset(0, -24), child: const ShopPin(size: 44)))),
          Positioned(
            left: 16,
            right: 16,
            top: 16,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(AppRadius.md),
                boxShadow: kLiftShadow,
              ),
              child: Row(
                children: [
                  Icon(LucideIcons.pointer, color: AppColors.brand),
                  const SizedBox(width: 10),
                  const Expanded(child: Text('Haritayı kaydırarak pini dükkanının girişine getir.')),
                ],
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 16 + MediaQuery.paddingOf(context).bottom,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: Consumer(
                    builder: (context, ref, _) {
                      final loading = ref.watch(userLocationProvider.select((l) => l.loading));
                      return FloatingActionButton.extended(
                        heroTag: 'pick-locate',
                        backgroundColor: AppColors.surface,
                        foregroundColor: AppColors.ink,
                        onPressed: loading ? null : _useMyLocation,
                        icon:
                            loading
                                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                                : Icon(LucideIcons.locateFixed, color: AppColors.brand),
                        label: const Text('Konumumu kullan'),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(onPressed: _confirm, icon: const Icon(LucideIcons.check), label: const Text('Bu konumu kaydet')),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

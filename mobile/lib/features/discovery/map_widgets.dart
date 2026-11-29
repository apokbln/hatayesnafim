import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart' as vmt;
import 'package:latlong2/latlong.dart' hide Path;

import '../../app/theme/app_theme.dart';
import '../../core/config/env.dart';

/// Harita stili (OpenFreeMap Positron / Dark): uygulama ömrü boyunca bir kez indirilir ve önbellekte kalır
final mapStyleProvider = FutureProvider.family<vmt.Style, bool>((ref, dark) async {
  ref.keepAlive();
  return vmt.StyleReader(uri: dark ? Env.mapStyleDark : Env.mapStyleLight).read();
});

/// Sade, Uber tarzı harita katmanı. Vektör döşemeler cihazda raster olarak çizilir (en akıcı mod)
/// ve dosya önbelleğinde tutulur. Stil yüklenemezse gri tonlu raster yedeğe düşer.
class AppTileLayer extends ConsumerWidget {
  const AppTileLayer({super.key});

  // Yedek raster: renkleri sönümlenmiş (arazi/doğa renkleri bastırılır) → sade görünüm
  static const _greyLight = ColorFilter.matrix(<double>[
    0.28, 0.55, 0.08, 0, 22, //
    0.28, 0.55, 0.08, 0, 22, //
    0.28, 0.55, 0.08, 0, 26, //
    0, 0, 0, 1, 0,
  ]);
  static const _greyDark = ColorFilter.matrix(<double>[
    -0.25, -0.5, -0.07, 0, 235, //
    -0.25, -0.5, -0.07, 0, 238, //
    -0.25, -0.5, -0.07, 0, 245, //
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = AppColors.isDark;
    final style = ref.watch(mapStyleProvider(dark));
    return style.when(
      data: (s) => vmt.VectorTileLayer(
        key: ValueKey(dark),
        theme: s.theme,
        sprites: s.sprites,
        tileProviders: s.providers,
        layerMode: vmt.VectorTileLayerMode.raster,
        maximumZoom: 19,
        fileCacheTtl: const Duration(days: 14),
      ),
      loading: () => const SizedBox.shrink(),
      error: (_, _) => ColorFiltered(
        colorFilter: dark ? _greyDark : _greyLight,
        child: TileLayer(
          urlTemplate: Env.mapTileUrl,
          userAgentPackageName: Env.mapUserAgent,
          maxNativeZoom: 19,
          tileBounds: LatLngBounds(const LatLng(34.0, 33.5), const LatLng(39.0, 38.5)),
        ),
      ),
    );
  }
}

/// Lisans gereği atıf (küçük, köşede)
class MapAttribution extends StatelessWidget {
  const MapAttribution({super.key, this.alignment = Alignment.bottomRight});

  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignment,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: DecoratedBox(
          decoration: BoxDecoration(color: AppColors.surface.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(6)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: Text(Env.mapAttribution, style: TextStyle(fontSize: 10, color: AppColors.inkSoft)),
          ),
        ),
      ),
    );
  }
}

/// İşletme konumu pini
class ShopPin extends StatelessWidget {
  const ShopPin({super.key, this.color, this.icon = LucideIcons.store, this.size = 40});

  final Color? color;
  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.brand;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: c,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 8, offset: Offset(0, 3))],
          ),
          child: Icon(icon, color: Colors.white, size: size * 0.5),
        ),
        CustomPaint(size: const Size(12, 7), painter: _PinTail(c)),
      ],
    );
  }
}

class _PinTail extends CustomPainter {
  const _PinTail(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path =
        Path()
          ..moveTo(0, 0)
          ..lineTo(size.width, 0)
          ..lineTo(size.width / 2, size.height)
          ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_PinTail oldDelegate) => oldDelegate.color != color;
}

/// Etkileşimsiz küçük harita (işletme profili). Dokununca [onTap] (ör. yol tarifi).
class MiniMap extends StatelessWidget {
  const MiniMap({super.key, required this.lat, required this.lng, this.height = 150, this.onTap});

  final double lat;
  final double lng;
  final double height;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final point = LatLng(lat, lng);
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            // Kaydırma jestleri sayfa kaydırmasıyla çakışmasın: harita etkileşimsiz
            IgnorePointer(
              child: FlutterMap(
                options: MapOptions(
                  initialCenter: point,
                  initialZoom: 15.5,
                  backgroundColor: AppColors.surfaceAlt,
                  interactionOptions: const InteractionOptions(flags: InteractiveFlag.none),
                ),
                children: [
                  const AppTileLayer(),
                  MarkerLayer(
                    markers: [Marker(point: point, width: 40, height: 48, alignment: Alignment.topCenter, child: const ShopPin())],
                  ),
                ],
              ),
            ),
            const MapAttribution(),
            if (onTap != null) Positioned.fill(child: Material(color: Colors.transparent, child: InkWell(onTap: onTap))),
          ],
        ),
      ),
    );
  }
}

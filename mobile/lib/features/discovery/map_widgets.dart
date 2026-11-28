import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;

import '../../app/theme/app_theme.dart';
import '../../core/config/env.dart';

/// Ücretsiz döşeme katmanı (varsayılan OpenStreetMap). Koyu temada tüm katmana TEK renk filtresi
/// uygulanır (her döşemeye ayrı ayrı değil) → ek maliyet yok.
class AppTileLayer extends StatelessWidget {
  const AppTileLayer({super.key});

  static const _darkMatrix = ColorFilter.matrix(<double>[
    -0.574, -1.43, -0.144, 0, 255, //
    -0.426, -0.43, -0.144, 0, 255, //
    -0.426, -1.43, 0.856, 0, 255, //
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    final layer = TileLayer(
      urlTemplate: Env.mapTileUrl,
      userAgentPackageName: Env.mapUserAgent,
      maxNativeZoom: 19,
      // Yalnızca Türkiye civarı: gereksiz döşeme isteği yok
      tileBounds: LatLngBounds(const LatLng(34.0, 33.5), const LatLng(39.0, 38.5)),
    );
    if (!AppColors.isDark) return layer;
    // Ters çevrilmiş renkler + hafif karartma: koyu temada göz yormaz
    return ColorFiltered(colorFilter: _darkMatrix, child: layer);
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
  const ShopPin({super.key, this.color, this.icon = Icons.storefront_rounded, this.size = 40});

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
    final path = Path()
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
                  MarkerLayer(markers: [
                    Marker(point: point, width: 40, height: 48, alignment: Alignment.topCenter, child: const ShopPin()),
                  ]),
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

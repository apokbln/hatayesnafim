import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../config/env.dart';
import '../utils/crash_reporter.dart';

/// Dokununca görseli tam ekran açar. Görsel yoksa [child] olduğu gibi gösterilir.
class FullImageOnTap extends StatelessWidget {
  const FullImageOnTap({super.key, required this.url, required this.child, this.label = 'Görsel'});

  final String? url;
  final Widget child;

  /// Ekran okuyucu için (ör. kampanya başlığı)
  final String label;

  @override
  Widget build(BuildContext context) {
    final resolved = resolveImageUrl(url);
    if (resolved == null) return child;
    return Semantics(
      button: true,
      label: '$label, tam ekran aç',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap:
            () => Navigator.of(context, rootNavigator: true).push(
              PageRouteBuilder<void>(
                opaque: false,
                barrierColor: Colors.black,
                transitionDuration: const Duration(milliseconds: 220),
                reverseTransitionDuration: const Duration(milliseconds: 160),
                pageBuilder: (_, _, _) => _ImageViewerScreen(url: resolved, label: label),
                transitionsBuilder: (_, animation, _, page) => FadeTransition(opacity: animation, child: page),
              ),
            ),
        child: child,
      ),
    );
  }
}

/// Tam ekran görsel: iki parmakla veya çift dokunarak yakınlaştırılır; aşağı kaydırınca, X ile veya geri tuşuyla kapanır.
class _ImageViewerScreen extends StatefulWidget {
  const _ImageViewerScreen({required this.url, required this.label});

  final String url;
  final String label;

  @override
  State<_ImageViewerScreen> createState() => _ImageViewerScreenState();
}

class _ImageViewerScreenState extends State<_ImageViewerScreen> with SingleTickerProviderStateMixin {
  static const _doubleTapScale = 2.5;

  final _transform = TransformationController();
  late final AnimationController _zoom;
  Animation<Matrix4>? _zoomTween;
  Offset _tapPosition = Offset.zero;
  int _maxPointers = 0;
  int _attempt = 0;

  bool get _zoomed => _transform.value.getMaxScaleOnAxis() > 1.05;

  @override
  void initState() {
    super.initState();
    _zoom = AnimationController(vsync: this, duration: const Duration(milliseconds: 220))..addListener(() {
      final tween = _zoomTween;
      if (tween != null) _transform.value = tween.value;
    });
  }

  @override
  void dispose() {
    _zoom.dispose();
    _transform.dispose();
    super.dispose();
  }

  Future<void> _retry() async {
    await CachedNetworkImage.evictFromCache(widget.url); // bozuk / yarım kalmış önbellek kopyası silinir
    if (mounted) setState(() => _attempt++);
  }

  void _toggleZoom() {
    final target = Matrix4.identity();
    if (!_zoomed) {
      // Dokunulan nokta yerinde kalacak şekilde yakınlaştır
      target
        ..setEntry(0, 0, _doubleTapScale)
        ..setEntry(1, 1, _doubleTapScale)
        ..setEntry(0, 3, -_tapPosition.dx * (_doubleTapScale - 1))
        ..setEntry(1, 3, -_tapPosition.dy * (_doubleTapScale - 1));
    }
    _zoomTween = Matrix4Tween(begin: _transform.value, end: target).animate(CurvedAnimation(parent: _zoom, curve: Curves.easeOutCubic));
    _zoom.forward(from: 0);
  }

  void _onInteractionEnd(ScaleEndDetails d) {
    if (d.pointerCount > 0) return; // diğer parmak hâlâ ekranda
    final v = d.velocity.pixelsPerSecond;
    // Yakınlaştırılmamışken tek parmakla aşağı hızlı kaydırma: kapat
    if (_maxPointers <= 1 && !_zoomed && v.dy > 500 && v.dy > v.dx.abs() * 1.5) Navigator.of(context).maybePop();
    _maxPointers = 0;
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              onDoubleTapDown: (d) => _tapPosition = d.localPosition,
              onDoubleTap: _toggleZoom,
              child: InteractiveViewer(
                transformationController: _transform,
                maxScale: 5,
                onInteractionStart: (d) {
                  _zoom.stop();
                  _maxPointers = d.pointerCount;
                },
                onInteractionUpdate: (d) {
                  if (d.pointerCount > _maxPointers) _maxPointers = d.pointerCount;
                },
                onInteractionEnd: _onInteractionEnd,
                child: _FullImage(key: ValueKey(_attempt), url: widget.url, label: widget.label, onRetry: _retry),
              ),
            ),
            Positioned(
              top: MediaQuery.paddingOf(context).top + 8,
              right: 12,
              child: Material(
                color: Colors.black54,
                shape: const CircleBorder(),
                child: IconButton(
                  tooltip: 'Kapat',
                  icon: const Icon(LucideIcons.x, color: Colors.white, size: 22),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sayfada zaten yüklenmiş görseli (aynı önbellek kaydı) anında gösterir; önbellekten açılamazsa doğrudan indirir.
class _FullImage extends StatelessWidget {
  const _FullImage({super.key, required this.url, required this.label, required this.onRetry});

  final String url;
  final String label;
  final VoidCallback onRetry;

  static const _loading = Center(child: CircularProgressIndicator(color: Colors.white70, strokeWidth: 2.5));

  @override
  Widget build(BuildContext context) {
    // AppNetworkImage ile aynı genişlik → aynı bellek kaydı, yeniden indirme / çözme yok
    final width = (MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context)).round();
    return CachedNetworkImage(
      imageUrl: url,
      memCacheWidth: width,
      fit: BoxFit.contain,
      width: double.infinity,
      height: double.infinity,
      fadeInDuration: const Duration(milliseconds: 120),
      placeholder: (_, _) => _loading,
      errorWidget: (_, _, error) {
        CrashReporter.report(error, null, context: 'Tam ekran görsel (önbellek)');
        return Image.network(
          url,
          fit: BoxFit.contain,
          width: double.infinity,
          height: double.infinity,
          semanticLabel: label,
          loadingBuilder: (_, child, progress) => progress == null ? child : _loading,
          errorBuilder: (_, error, stack) {
            CrashReporter.report(error, stack, context: 'Tam ekran görsel (indirme)');
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Görsel açılamadı', style: TextStyle(color: Colors.white70)),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white54)),
                    onPressed: onRetry,
                    child: const Text('Tekrar dene'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme/app_theme.dart';
import '../config/env.dart';

void showSnack(BuildContext context, String message, {bool error = false, SnackBarAction? action}) {
  final scheme = Theme.of(context).colorScheme;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(message), backgroundColor: error ? scheme.error : null, behavior: SnackBarBehavior.floating, action: action),
    );
}

/// Dokunsal geri bildirim (hafif, sistem ayarına saygılı)
class Haptics {
  static void light() => HapticFeedback.lightImpact();
  static void medium() => HapticFeedback.mediumImpact();
  static void selection() => HapticFeedback.selectionClick();
}

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Onayla',
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder:
        (ctx) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              style: TextButton.styleFrom(foregroundColor: AppColors.inkSoft),
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 44),
                backgroundColor: destructive ? Theme.of(ctx).colorScheme.error : null,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(confirmLabel),
            ),
          ],
        ),
  );
  return result ?? false;
}

/// Tek alanlı metin isteme diyaloğu (red sebebi, gün sayısı vb.)
Future<String?> promptText(
  BuildContext context, {
  required String title,
  required String label,
  String initial = '',
  String confirmLabel = 'Kaydet',
  int minLength = 1,
  TextInputType? keyboardType,
  int maxLines = 1,
}) {
  final controller = TextEditingController(text: initial);
  final formKey = GlobalKey<FormState>();
  return showDialog<String>(
    context: context,
    builder:
        (ctx) => AlertDialog(
          title: Text(title),
          content: Form(
            key: formKey,
            child: TextFormField(
              controller: controller,
              autofocus: true,
              keyboardType: keyboardType,
              maxLines: maxLines,
              decoration: InputDecoration(labelText: label),
              validator: (v) => (v?.trim().length ?? 0) < minLength ? 'En az $minLength karakter gir' : null,
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: () {
                if (formKey.currentState!.validate()) Navigator.pop(ctx, controller.text.trim());
              },
              child: Text(confirmLabel),
            ),
          ],
        ),
  ).whenComplete(controller.dispose);
}

class AppNetworkImage extends StatelessWidget {
  const AppNetworkImage({super.key, required this.url, this.fit = BoxFit.cover, this.placeholderIcon = LucideIcons.image});

  final String? url;
  final BoxFit fit;
  final IconData placeholderIcon;

  @override
  Widget build(BuildContext context) {
    final resolved = resolveImageUrl(url);
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.surfaceAlt, AppColors.skeletonHighlight],
        ),
      ),
      child: Center(child: Icon(placeholderIcon, size: 34, color: AppColors.inkSoft.withValues(alpha: 0.45))),
    );
    if (resolved == null) return placeholder;

    // Web (admin paneli): görsel tarayıcının <img> etiketiyle gösterilir; böylece başka porttan/alan adından
    // gelen görseller CORS kısıtlamasına takılmaz.
    if (kIsWeb) {
      return Image.network(
        resolved,
        fit: fit,
        webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
        loadingBuilder: (_, child, progress) => progress == null ? child : placeholder,
        errorBuilder: (_, _, _) => placeholder,
      );
    }

    // Görsel, gösterileceği boyuta göre (ekran yoğunluğu dahil) çözülür: 96 px'lik bir küçük resim için
    // 1600 px'lik fotoğrafın tamamı belleğe açılmaz → daha az bellek, kaydırırken takılma yok.
    return LayoutBuilder(
      builder: (context, constraints) {
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final w = constraints.maxWidth.isFinite ? (constraints.maxWidth * dpr).round() : null;
        final h = w == null && constraints.maxHeight.isFinite ? (constraints.maxHeight * dpr).round() : null;
        // Küçük ve kareye yakın alanlarda (liste satırı, harita kartı) 320 px küçük resim indirilir (~10 KB)
        final square =
            constraints.hasBoundedWidth &&
            constraints.hasBoundedHeight &&
            constraints.maxHeight > 0 &&
            (constraints.maxWidth / constraints.maxHeight - 1).abs() < 0.3;
        final thumb = square && fit == BoxFit.cover && (w ?? 9999) <= 360 ? thumbnailUrlFor(resolved) : null;
        if (thumb != null) {
          return CachedNetworkImage(
            imageUrl: thumb,
            fit: fit,
            memCacheWidth: w,
            fadeInDuration: const Duration(milliseconds: 220),
            placeholder: (_, _) => placeholder,
            // Küçük resim yoksa (ör. yarıda kalmış yükleme) asıl görsele düş
            errorWidget: (_, _, _) =>
                CachedNetworkImage(imageUrl: resolved, fit: fit, memCacheWidth: w, errorWidget: (_, _, _) => placeholder),
          );
        }
        return CachedNetworkImage(
          imageUrl: resolved,
          fit: fit,
          memCacheWidth: w,
          memCacheHeight: h,
          fadeInDuration: const Duration(milliseconds: 220),
          placeholder: (_, _) => placeholder,
          errorWidget: (_, _, _) => placeholder,
        );
      },
    );
  }
}

class ShopAvatar extends StatelessWidget {
  const ShopAvatar({super.key, required this.logoUrl, this.radius = 20, this.ring = false});

  final String? logoUrl;
  final double radius;

  /// Beyaz halka (fotoğraf üzerinde kullanılırken)
  final bool ring;

  @override
  Widget build(BuildContext context) {
    final avatar = ClipOval(
      child: SizedBox(width: radius * 2, height: radius * 2, child: AppNetworkImage(url: logoUrl, placeholderIcon: LucideIcons.store)),
    );
    if (!ring) return avatar;
    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(color: AppColors.surface, shape: BoxShape.circle, boxShadow: kSoftShadow),
      child: avatar,
    );
  }
}

class LoadingView extends StatelessWidget {
  const LoadingView({super.key});

  @override
  Widget build(BuildContext context) => const Center(child: CircularProgressIndicator(strokeWidth: 3));
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _IconBubble(icon: LucideIcons.wifiOff, color: AppColors.danger),
            const SizedBox(height: 18),
            Text('Bir sorun oluştu', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text(message, textAlign: TextAlign.center, style: TextStyle(color: AppColors.inkSoft)),
            if (onRetry != null) ...[
              const SizedBox(height: 18),
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 46)),
                onPressed: onRetry,
                icon: const Icon(LucideIcons.refreshCw),
                label: const Text('Tekrar dene'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class EmptyView extends StatelessWidget {
  const EmptyView({super.key, required this.icon, required this.title, this.subtitle, this.action});

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _IconBubble(icon: icon, color: AppColors.brand),
            const SizedBox(height: 18),
            Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800), textAlign: TextAlign.center),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(subtitle!, style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.inkSoft), textAlign: TextAlign.center),
            ],
            if (action != null) ...[const SizedBox(height: 18), action!],
          ],
        ),
      ),
    );
  }
}

class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.label, required this.color, this.icon});

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(AppRadius.pill)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 13, color: color), const SizedBox(width: 4)],
          Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 12)),
        ],
      ),
    );
  }
}

/// Bölüm başlığı
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 10),
      child: Row(
        children: [
          Expanded(child: Text(text, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// İkonlu bölüm başlığı (ana sayfa şeritleri)
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.iconColor,
    this.gradient,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(16, 22, 8, 12),
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color? iconColor;
  final Gradient? gradient;
  final Widget? trailing;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final color = iconColor ?? AppColors.brand;
    return Padding(
      padding: padding,
      child: Row(
        children: [
          if (icon != null) ...[
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                gradient: gradient,
                color: gradient == null ? color.withValues(alpha: 0.13) : null,
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              child: Icon(icon, size: 19, color: gradient == null ? color : Colors.white),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                if (subtitle != null)
                  Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: AppColors.inkSoft)),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Kaydet butonlarında yükleniyor göstergesi
class BusyButton extends StatelessWidget {
  const BusyButton({super.key, required this.busy, required this.onPressed, required this.label, this.icon});

  final bool busy;
  final VoidCallback? onPressed;
  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final child =
        busy
            // Yüklenirken buton devre dışı (açık gri zemin): çember marka renginde, iki temada da görünür
        ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.brand))
            : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 8)],
                Text(label),
              ],
            );
    return SizedBox(height: 52, width: double.infinity, child: FilledButton(onPressed: busy ? null : onPressed, child: child));
  }
}

class _IconBubble extends StatelessWidget {
  const _IconBubble({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 88,
      height: 88,
      decoration: BoxDecoration(
        gradient: RadialGradient(colors: [color.withValues(alpha: 0.18), color.withValues(alpha: 0.05)]),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: 40, color: color),
    );
  }
}

/// Marka işareti: uygulama ikonunun kendisi (assets/images/app_icon.png)
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 40, this.inverted = false});

  final double size;

  /// Eski kullanım için korunuyor; ikon zaten kendi zeminiyle geliyor
  final bool inverted;

  @override
  Widget build(BuildContext context) {
    return Image.asset('assets/images/app_icon.png', width: size, height: size, fit: BoxFit.contain, filterQuality: FilterQuality.medium);
  }
}

// ---------------------------------------------------------------------------
// İskelet (shimmer): bir grup iskelet kutusu TEK animasyonla parlar
// ---------------------------------------------------------------------------

/// İskelet grubunu saran parıltı efekti. İçindeki [Skeleton]'lar düz kutudur;
/// gradyan tek bir ShaderMask ile uygulanır → kutu sayısından bağımsız tek AnimationController.
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child});

  final Widget child;

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = AppColors.skeleton;
    final hi = AppColors.skeletonHighlight;
    return _ShimmerScope(
      child: AnimatedBuilder(
        animation: _c,
        // Çocuk ağacı bir kez kurulur; her karede yalnızca shader yeniden boyanır
        child: widget.child,
        builder: (context, child) {
          final t = _c.value * 2 - 0.5;
          return ShaderMask(
            blendMode: BlendMode.srcATop,
            shaderCallback:
                (bounds) => LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [base, hi, base],
                  stops: [(t - 0.3).clamp(0.0, 1.0), t.clamp(0.0, 1.0), (t + 0.3).clamp(0.0, 1.0)],
                ).createShader(bounds),
            child: child,
          );
        },
      ),
    );
  }
}

class _ShimmerScope extends InheritedWidget {
  const _ShimmerScope({required super.child});

  @override
  bool updateShouldNotify(_ShimmerScope oldWidget) => false;
}

/// Yüklenirken gösterilen gri kutu. Bir [Shimmer] içindeyse grubun parıltısını kullanır,
/// değilse kendi parıltısını oluşturur.
class Skeleton extends StatelessWidget {
  const Skeleton({super.key, this.width, this.height = 14, this.radius = 8});

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final box = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(color: AppColors.skeleton, borderRadius: BorderRadius.circular(radius)),
    );
    final inScope = context.getInheritedWidgetOfExactType<_ShimmerScope>() != null;
    return inScope ? box : Shimmer(child: box);
  }
}

// ---------------------------------------------------------------------------
// Dokunma efekti: basılı tutunca hafifçe küçülür (kartlar)
// ---------------------------------------------------------------------------

class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.onTap, this.onLongPress, this.scale = 0.975});

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  // Yalnızca AnimatedScale yeniden çizilir; çocuk ağacı sabit kalır
  final _pressed = ValueNotifier(false);

  @override
  void dispose() {
    _pressed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      onTapDown: widget.onTap == null ? null : (_) => _pressed.value = true,
      onTapUp: (_) => _pressed.value = false,
      onTapCancel: () => _pressed.value = false,
      child: ValueListenableBuilder<bool>(
        valueListenable: _pressed,
        child: widget.child,
        builder:
            (_, pressed, child) => AnimatedScale(
              scale: pressed ? widget.scale : 1,
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOut,
              child: child,
            ),
      ),
    );
  }
}

/// Fotoğraf üzerinde kullanılan yuvarlak yarı saydam buton (geri, paylaş, kaydet vb.)
class CircleIconButton extends StatelessWidget {
  const CircleIconButton({super.key, required this.icon, required this.onPressed, this.tooltip, this.color, this.size = 22});

  final IconData icon;
  final VoidCallback onPressed;
  final String? tooltip;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface.withValues(alpha: 0.92),
      shape: const CircleBorder(),
      elevation: 0,
      child: IconButton(tooltip: tooltip, icon: Icon(icon, color: color ?? AppColors.ink, size: size), onPressed: onPressed),
    );
  }
}

/// Küçük ikonlu etiket
class AppPill extends StatelessWidget {
  const AppPill({super.key, required this.label, this.icon, this.color, this.filled = false, this.small = false});

  final String label;
  final IconData? icon;
  final Color? color;
  final bool filled;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.ink;
    final fg = filled ? Colors.white : c;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: small ? 8 : 10, vertical: small ? 3.5 : 6),
      decoration: BoxDecoration(
        color: filled ? c : (color == null ? AppColors.surface : c.withValues(alpha: 0.12)),
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: color == null && !filled ? Border.all(color: AppColors.line) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: small ? 12 : 14, color: color == null && !filled ? AppColors.inkSoft : fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: small ? 11 : 12.5, fontWeight: FontWeight.w800, color: fg),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Geliştiren: KablanTech" rozeti. Logo siyah zeminli olduğu için koyu, yuvarlak köşeli bir kutuda gösterilir.
class DeveloperCredit extends StatelessWidget {
  const DeveloperCredit({super.key, this.logoHeight = 40, this.showLabel = true, this.labelColor});

  final double logoHeight;
  final bool showLabel;
  final Color? labelColor;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Geliştiren: KablanTech',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showLabel) ...[
            Text(
              'Geliştiren',
              style: TextStyle(fontSize: 11, color: labelColor ?? AppColors.inkSoft, fontWeight: FontWeight.w600, letterSpacing: 0.4),
            ),
            const SizedBox(height: 6),
          ],
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(AppRadius.md)),
            child: Image.asset(
              'assets/images/kablantech_logo.png',
              height: logoHeight,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.medium,
            ),
          ),
        ],
      ),
    );
  }
}

/// Yönetimin doğruladığı işletme rozeti (mavi tik)
class VerifiedBadge extends StatelessWidget {
  const VerifiedBadge({super.key, this.size = 16});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Doğrulanmış işletme',
      child: Icon(LucideIcons.badgeCheck, size: size, color: AppColors.info, semanticLabel: 'Doğrulanmış işletme'),
    );
  }
}

/// "Sponsorlu" / "Öne çıkan" etiketi — şeffaflık: ücretli vitrin her zaman etiketlenir
class FeaturedPill extends StatelessWidget {
  const FeaturedPill({super.key, required this.label, this.sponsored = false});

  final String label;
  final bool sponsored;

  @override
  Widget build(BuildContext context) {
    final color = sponsored ? AppColors.sponsored : AppColors.warning;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(AppRadius.pill)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(sponsored ? LucideIcons.megaphone : LucideIcons.star, size: 12, color: Colors.white),
          const SizedBox(width: 3),
          Text(label, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}

/// Genel liste iskeleti (yüklenirken boş ekran veya dönen çember yerine sayfanın şekli görünür)
class ListSkeleton extends StatelessWidget {
  const ListSkeleton({super.key, this.count = 5, this.height = 72, this.header = false});

  final int count;
  final double height;

  /// Üstte büyük bir blok (kapak / özet kartı)
  final bool header;

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          if (header) ...[const Skeleton(height: 150, radius: AppRadius.lg), const SizedBox(height: 16)],
          for (var i = 0; i < count; i++) ...[if (i > 0) const SizedBox(height: 10), Skeleton(height: height, radius: AppRadius.md)],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Alt menü (müşteri + esnaf): sade, markaya uygun, seçili sekmede yumuşak kapsül
// ---------------------------------------------------------------------------

class AppNavItem {
  const AppNavItem({required this.icon, required this.label, this.activeIcon});

  final IconData icon;

  /// Seçiliyken farklı (ör. dolu) ikon
  final IconData? activeIcon;
  final String label;
}

class AppBottomNav extends StatelessWidget {
  const AppBottomNav({super.key, required this.items, required this.index, required this.onTap});

  final List<AppNavItem> items;
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.line)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: _NavButton(
                    item: items[i],
                    selected: i == index,
                    onTap: () {
                      if (i != index) Haptics.selection();
                      onTap(i);
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({required this.item, required this.selected, required this.onTap});

  final AppNavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.brand : AppColors.inkSoft;
    return Semantics(
      selected: selected,
      button: true,
      label: item.label,
      child: InkResponse(
        onTap: onTap,
        radius: 36,
        highlightShape: BoxShape.rectangle,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              width: selected ? 52 : 40,
              height: 30,
              decoration: BoxDecoration(
                color: selected ? AppColors.brandSoft : Colors.transparent,
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
              child: Icon(selected ? (item.activeIcon ?? item.icon) : item.icon, size: 21, color: color),
            ),
            const SizedBox(height: 3),
            Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, height: 1.1, fontWeight: selected ? FontWeight.w800 : FontWeight.w600, color: selected ? AppColors.ink : AppColors.inkSoft),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Ayar listeleri: gruplu satırlar, renkli ikon kutuları (Hesabım, esnaf menüsü)
// ---------------------------------------------------------------------------

class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, this.title, required this.children});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) rows.add(Padding(padding: const EdgeInsets.only(left: 60), child: Divider(height: 1, color: AppColors.line)));
      rows.add(children[i]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
            child: Text(
              title!.toUpperCase(),
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.9, color: AppColors.inkSoft),
            ),
          ),
        Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: AppColors.line),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(children: rows),
        ),
      ],
    );
  }
}

class SettingsTile extends StatelessWidget {
  const SettingsTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.color,
    this.trailing,
    this.onTap,
    this.destructive = false,
    this.external = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  /// İkon kutusu rengi (varsayılan: marka)
  final Color? color;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool destructive;

  /// Uygulama dışında açılır (ok yerine dış bağlantı ikonu)
  final bool external;

  @override
  Widget build(BuildContext context) {
    final c = destructive ? AppColors.danger : (color ?? AppColors.brand);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
              child: Icon(icon, size: 18, color: c),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: destructive ? AppColors.danger : AppColors.ink)),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(subtitle!, style: TextStyle(fontSize: 12.5, color: AppColors.inkSoft, height: 1.3)),
                  ],
                ],
              ),
            ),
            if (trailing != null)
              trailing!
            else if (onTap != null && !destructive)
              Icon(external ? LucideIcons.externalLink : LucideIcons.chevronRight, size: external ? 16 : 18, color: AppColors.inkSoft),
          ],
        ),
      ),
    );
  }
}

/// Kapsül sekme çubuğu (segmented control görünümü): AppBar.bottom olarak kullanılır
class PillTabBar extends StatelessWidget implements PreferredSizeWidget {
  const PillTabBar({super.key, required this.tabs, this.scrollable = false});

  final List<String> tabs;
  final bool scrollable;

  @override
  Size get preferredSize => const Size.fromHeight(58);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Container(
        height: 44,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          border: Border.all(color: AppColors.line),
        ),
        child: TabBar(
          isScrollable: scrollable,
          tabAlignment: scrollable ? TabAlignment.start : TabAlignment.fill,
          labelPadding: scrollable ? const EdgeInsets.symmetric(horizontal: 16) : EdgeInsets.zero,
          tabs: [for (final t in tabs) Tab(height: 36, text: t)],
        ),
      ),
    );
  }
}

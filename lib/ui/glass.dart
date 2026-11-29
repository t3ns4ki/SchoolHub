import 'dart:ui' as ui;
import 'dart:io';
import 'package:material_ui/material_ui.dart';

/// Portable translucent surfaces, with optional user wallpaper beneath cards.
class GlassTheme extends ThemeExtension<GlassTheme> {
  final bool enabled, reduceTransparency;
  final String backgroundPath, effect;
  final double blur;
  const GlassTheme({
    this.enabled = false,
    this.reduceTransparency = false,
    this.backgroundPath = '',
    this.effect = 'blur',
    this.blur = 18,
  });

  static GlassTheme of(BuildContext context) =>
      Theme.of(context).extension<GlassTheme>() ?? const GlassTheme();

  @override
  GlassTheme copyWith({
    bool? enabled,
    bool? reduceTransparency,
    String? backgroundPath,
    String? effect,
    double? blur,
  }) => GlassTheme(
    enabled: enabled ?? this.enabled,
    reduceTransparency: reduceTransparency ?? this.reduceTransparency,
    backgroundPath: backgroundPath ?? this.backgroundPath,
    effect: effect ?? this.effect,
    blur: blur ?? this.blur,
  );

  @override
  GlassTheme lerp(covariant GlassTheme? other, double t) =>
      other == null || t < .5 ? this : other;

  @override
  bool operator ==(Object other) =>
      other is GlassTheme &&
      other.enabled == enabled &&
      other.reduceTransparency == reduceTransparency &&
      other.backgroundPath == backgroundPath &&
      other.effect == effect &&
      other.blur == blur;
  @override
  int get hashCode =>
      Object.hash(enabled, reduceTransparency, backgroundPath, effect, blur);
}

class GlassBackdrop extends StatelessWidget {
  final Widget child;
  const GlassBackdrop({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final glass = GlassTheme.of(context);
    if (!glass.enabled) return child;
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final black = scheme.surface.toARGB32() == 0xff000000;
    return BackdropGroup(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: black ? Colors.black : null,
          gradient: black
              ? null
              : LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: dark
                      ? const [
                          Color(0xff101624),
                          Color(0xff1c2036),
                          Color(0xff101b29),
                        ]
                      : const [
                          Color(0xffe4e9f8),
                          Color(0xfff4f5fb),
                          Color(0xffe5edf6),
                        ],
                ),
        ),
        child: Stack(
          children: [
            if (!black)
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(painter: _LightPainter(dark)),
                  ),
                ),
              ),
            if (glass.backgroundPath.isNotEmpty)
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: Image.file(
                      File(glass.backgroundPath),
                      key: const ValueKey('custom-background'),
                      fit: BoxFit.cover,
                      cacheWidth: 2048,
                      filterQuality: FilterQuality.high,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
            if (glass.backgroundPath.isNotEmpty)
              Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(
                    color: scheme.surface.withValues(alpha: dark ? .65 : .55),
                  ),
                ),
              ),
            child,
          ],
        ),
      ),
    );
  }
}

class _LightPainter extends CustomPainter {
  final bool dark;
  const _LightPainter(this.dark);
  @override
  void paint(Canvas canvas, Size size) {
    void glow(Offset center, double radius, Color color) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }

    glow(
      Offset(size.width * .12, size.height * .2),
      size.longestSide * .6,
      dark ? const Color(0x304b55a8) : const Color(0x88b9baf1),
    );
    glow(
      Offset(size.width * .92, size.height * .76),
      size.longestSide * .5,
      dark ? const Color(0x20387692) : const Color(0x709cd6e3),
    );
  }

  @override
  bool shouldRepaint(covariant _LightPainter oldDelegate) =>
      oldDelegate.dark != dark;
}

class GlassSurface extends StatelessWidget {
  final Widget child;
  final bool content;
  final Color? tint;
  final EdgeInsets margin;
  final double radius;
  const GlassSurface({
    super.key,
    required this.child,
    this.content = false,
    this.tint,
    this.margin = EdgeInsets.zero,
    this.radius = 28,
  });

  @override
  Widget build(BuildContext context) {
    final glass = GlassTheme.of(context);
    if (!glass.enabled) return child;
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final opaque =
        glass.reduceTransparency || MediaQuery.highContrastOf(context);
    final base = tint ?? (dark ? const Color(0xff202636) : Colors.white);
    final liquid = glass.effect == 'liquid';
    final wallpaper = glass.backgroundPath.isNotEmpty;
    final alpha = opaque
        ? 1.0
        : content
        ? (wallpaper
              ? (liquid ? (dark ? .70 : .70) : (dark ? .84 : .80))
              : (dark ? .93 : .87))
        : liquid
        ? (dark ? .52 : .44)
        : (dark ? .74 : .65);
    Widget pane = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(
              base,
              Colors.white,
              dark ? .025 : .12,
            )!.withValues(alpha: alpha),
            base.withValues(alpha: alpha),
          ],
        ),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: content ? .08 : .18)
              : Colors.white.withValues(alpha: .85),
        ),
      ),
      child: liquid && !opaque
          ? CustomPaint(
              foregroundPainter: _GlassHighlights(radius: radius, dark: dark),
              child: child,
            )
          : child,
    );
    if ((!content || wallpaper) && !opaque) {
      pane = BackdropFilter.grouped(
        filter: ui.ImageFilter.blur(
          sigmaX: glass.blur * (liquid ? .7 : 1),
          sigmaY: glass.blur * (liquid ? .7 : 1),
        ),
        child: pane,
      );
    }
    return Padding(
      padding: margin,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? .12 : .045),
              blurRadius: 22,
              offset: const Offset(0, 7),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: pane,
        ),
      ),
    );
  }
}

/// Highlights and a translucent rim for the optional Liquid Glass effect.
/// Uses Flutter drawing on both platforms, without Apple private APIs.
class _GlassHighlights extends CustomPainter {
  final double radius;
  final bool dark;
  const _GlassHighlights({required this.radius, required this.dark});
  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(.75);
    final shape = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    canvas.drawRRect(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: dark ? .42 : .85),
            Colors.white.withValues(alpha: .04),
            Colors.white.withValues(alpha: dark ? .18 : .5),
          ],
          stops: const [0, .6, 1],
        ).createShader(rect),
    );
    canvas.drawRRect(
      shape,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: dark ? .08 : .17),
            Colors.white.withValues(alpha: 0),
          ],
          stops: const [0, .32],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _GlassHighlights oldDelegate) =>
      oldDelegate.radius != radius || oldDelegate.dark != dark;
}

class SchoolHubAvatar extends StatelessWidget {
  final double size;
  const SchoolHubAvatar({super.key, this.size = 38});
  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: 'SchoolHub',
    child: Image.asset(
      'assets/branding/avatar.png',
      key: const ValueKey('schoolhub-avatar'),
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      isAntiAlias: true,
      // Reuse a sharp 512px decode for all avatars instead of a 38px thumbnail.
      // The source already has rounded corners and an alpha channel.
      cacheWidth: 512,
    ),
  );
}

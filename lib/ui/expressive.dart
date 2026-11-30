import 'dart:math' as math;
import 'package:flutter/physics.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

/// Separate from the persisted design key, so old Material You preferences
/// upgrade in place while Transparent keeps its own surfaces and typography.
class ExpressiveTheme extends ThemeExtension<ExpressiveTheme> {
  final bool enabled;
  const ExpressiveTheme({this.enabled = true});
  static bool of(BuildContext context) =>
      Theme.of(context).extension<ExpressiveTheme>()?.enabled ?? false;
  @override
  bool operator ==(Object other) =>
      other is ExpressiveTheme && other.enabled == enabled;
  @override
  int get hashCode => enabled.hashCode;
  @override
  ExpressiveTheme copyWith({bool? enabled}) =>
      ExpressiveTheme(enabled: enabled ?? this.enabled);
  @override
  ExpressiveTheme lerp(covariant ExpressiveTheme? other, double t) =>
      t < .5 ? this : other ?? this;
}

/// Material's spatial spring can overshoot. Use it for geometry, not opacity.
class ExpressiveSpringCurve extends Curve {
  final SpringSimulation _spring = SpringSimulation(
    Springs.expressiveDefaultSpatial,
    0,
    1,
    0,
  );
  @override
  double transformInternal(double t) => t == 1 ? 1 : _spring.x(t * .7);
}

ThemeData expressiveTheme(ThemeData base) {
  final c = base.colorScheme;
  final round = WidgetStateProperty.resolveWith<OutlinedBorder>(
    (states) => RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(
        states.contains(WidgetState.pressed) ? 12 : 28,
      ),
    ),
  );
  final buttons = ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(Size(48, 52)),
    padding: const WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: 24, vertical: 14),
    ),
    textStyle: const WidgetStatePropertyAll(
      TextStyle(
        fontFamily: 'Roboto',
        fontSize: 15,
        fontWeight: FontWeight.w700,
      ),
    ),
    shape: round,
    animationDuration: const Duration(milliseconds: 250),
  );
  return base.copyWith(
    textTheme: base.textTheme.copyWith(
      displayLarge: base.textTheme.displayLarge?.copyWith(
        fontSize: 64,
        fontWeight: FontWeight.w800,
        letterSpacing: -2,
      ),
      displayMedium: base.textTheme.displayMedium?.copyWith(
        fontSize: 52,
        fontWeight: FontWeight.w800,
        letterSpacing: -1.5,
      ),
      displaySmall: base.textTheme.displaySmall?.copyWith(
        fontSize: 42,
        fontWeight: FontWeight.w800,
        letterSpacing: -1.2,
      ),
      headlineLarge: base.textTheme.headlineLarge?.copyWith(
        fontSize: 38,
        fontWeight: FontWeight.w800,
        letterSpacing: -1.2,
      ),
      headlineMedium: base.textTheme.headlineMedium?.copyWith(
        fontSize: 30,
        fontWeight: FontWeight.w700,
        letterSpacing: -.6,
      ),
      titleLarge: base.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
      ),
      titleMedium: base.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w700,
      ),
      labelLarge: base.textTheme.labelLarge?.copyWith(
        fontWeight: FontWeight.w700,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: c.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(32),
          topRight: Radius.circular(12),
          bottomLeft: Radius.circular(12),
          bottomRight: Radius.circular(32),
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(style: buttons),
    outlinedButtonTheme: OutlinedButtonThemeData(style: buttons),
    elevatedButtonTheme: ElevatedButtonThemeData(
      variant: StyleVariant.material3Expressive,
      style: buttons,
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        shape: round,
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 12),
        ),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(
            fontFamily: 'Roboto',
            fontWeight: FontWeight.w700,
            fontSize: 14,
          ),
        ),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      variant: StyleVariant.material3Expressive,
      style: ButtonStyle(
        shape: round,
        sizeVariant: ButtonSizeVariant.small,
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: c.tertiaryContainer,
      foregroundColor: c.onTertiaryContainer,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      extendedTextStyle: const TextStyle(
        fontFamily: 'Roboto',
        fontSize: 16,
        fontWeight: FontWeight.w700,
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      side: BorderSide.none,
      backgroundColor: c.surfaceContainerHigh,
      selectedColor: c.secondaryContainer,
      labelStyle: base.textTheme.labelLarge?.copyWith(
        fontWeight: FontWeight.w600,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.surfaceContainer,
      elevation: 0,
      height: 76,
      indicatorColor: c.secondaryContainer,
      indicatorShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          color: s.contains(WidgetState.selected)
              ? c.onSecondaryContainer
              : c.onSurfaceVariant,
          fill: s.contains(WidgetState.selected) ? 1 : 0,
          weight: s.contains(WidgetState.selected) ? 700 : 400,
        ),
      ),
      labelTextStyle: WidgetStatePropertyAll(
        base.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: c.surfaceContainer,
      indicatorColor: c.secondaryContainer,
      indicatorShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
      ),
      selectedIconTheme: IconThemeData(
        color: c.onSecondaryContainer,
        fill: 1,
        weight: 700,
      ),
      selectedLabelTextStyle: base.textTheme.labelLarge?.copyWith(
        fontWeight: FontWeight.w700,
        color: c.onSurface,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surfaceContainerHighest,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide(color: c.primary, width: 2),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
    ),
    listTileTheme: ListTileThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      iconColor: c.primary,
    ),
    sliderTheme: base.sliderTheme.copyWith(trackHeight: 12),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(fontFamily: 'Roboto', fontWeight: FontWeight.w700),
        ),
      ),
    ),
  );
}

/// Opaque chrome hides the decorative layer behind navigation and toolbars.
class ExpressiveChrome extends StatelessWidget {
  final Widget child;
  final EdgeInsets margin;
  const ExpressiveChrome({
    super.key,
    required this.child,
    this.margin = EdgeInsets.zero,
  });
  @override
  Widget build(BuildContext context) => !ExpressiveTheme.of(context)
      ? child
      : Padding(
          padding: margin,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: ColoredBox(
              color: Theme.of(context).colorScheme.surfaceContainer,
              child: child,
            ),
          ),
        );
}

/// Four cached Material paths, painted behind the entire opaque content layer.
/// Only this repaint boundary changes, capped at 20fps; no blur or layout ticks.
class ExpressiveBackdrop extends StatefulWidget {
  final Widget child;
  const ExpressiveBackdrop({super.key, required this.child});
  @override
  State<ExpressiveBackdrop> createState() => _ExpressiveBackdropState();
}

class _ExpressiveBackdropState extends State<ExpressiveBackdrop>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 120),
  )..addListener(_frame);
  final phase = ValueNotifier<double>(0);
  int lastFrame = -100;
  bool active = true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void _frame() {
    final elapsed = controller.lastElapsedDuration?.inMilliseconds ?? 0;
    if (elapsed - lastFrame >= 50) {
      lastFrame = elapsed;
      phase.value = controller.value;
    }
  }

  void _configure() {
    final run =
        active &&
        ExpressiveTheme.of(context) &&
        !MediaQuery.highContrastOf(context) &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (run && !controller.isAnimating) {
      lastFrame = -100;
      controller.repeat();
    }
    if (!run) controller.stop();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _configure();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    active = state == AppLifecycleState.resumed;
    if (mounted) _configure();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    controller.dispose();
    phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!ExpressiveTheme.of(context)) return widget.child;
    final c = Theme.of(context).colorScheme;
    return ColoredBox(
      color: c.surface,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (!MediaQuery.highContrastOf(context))
            Positioned.fill(
              child: ExcludeSemantics(
                child: IgnorePointer(
                  key: const ValueKey('expressive-background'),
                  child: RepaintBoundary(
                    child: CustomPaint(
                      key: const ValueKey('expressive-shape-paint'),
                      painter: ExpressiveBackdropPainter(phase, c),
                    ),
                  ),
                ),
              ),
            ),
          widget.child,
        ],
      ),
    );
  }
}

class ExpressiveBackdropPainter extends CustomPainter {
  final ValueListenable<double> phase;
  final ColorScheme colors;
  Size? cachedSize;
  List<Path> paths = [];
  ExpressiveBackdropPainter(this.phase, this.colors) : super(repaint: phase);
  @override
  void paint(Canvas canvas, Size size) {
    final diameters = [
      math.min(size.width * .8, 620.0),
      math.min(size.width * .9, 560.0),
      math.min(size.width * .75, 480.0),
      math.min(size.width * .7, 420.0),
    ];
    if (cachedSize != size) {
      cachedSize = size;
      final shapes = [
        MaterialShapes.cookie9Sided,
        MaterialShapes.clover4Leaf,
        MaterialShapes.softBurst,
        MaterialShapes.pill,
      ];
      paths = [
        for (var i = 0; i < shapes.length; i++)
          MaterialShapeBorder(shape: shapes[i]).getOuterPath(
            Rect.fromCenter(
              center: Offset.zero,
              width: diameters[i],
              height: diameters[i],
            ),
          ),
      ];
    }
    final centers = [
      Offset(size.width * .06, size.height * .21),
      Offset(size.width * .99, size.height * .52),
      Offset(size.width * .36, size.height * .98),
      Offset(size.width * .75, size.height * .01),
    ];
    final palette = [
      colors.primary,
      colors.tertiary,
      colors.secondary,
      colors.primary,
    ];
    final opacity = colors.brightness == Brightness.dark ? .085 : .065;
    for (var i = 0; i < paths.length; i++) {
      canvas.save();
      canvas.translate(centers[i].dx, centers[i].dy);
      canvas.rotate((phase.value * math.pi * 2 * (i.isEven ? 1 : -1)) + i * .7);
      canvas.drawPath(
        paths[i],
        Paint()..color = palette[i].withValues(alpha: opacity),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant ExpressiveBackdropPainter old) =>
      old.colors != colors || old.phase != phase;
}

/// Decorative shape for a content highlight; it has no separate accessibility label.
class ExpressiveMedallion extends StatelessWidget {
  final IconData icon;
  final double size;
  const ExpressiveMedallion({super.key, required this.icon, this.size = 72});
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: c.secondaryContainer,
            shape: MaterialShapeBorder(
              shape: [
                MaterialShapes.cookie6Sided,
                MaterialShapes.flower,
                MaterialShapes.clover4Leaf,
                MaterialShapes.sunny,
                MaterialShapes.arch,
              ][icon.codePoint % 5],
            ),
          ),
          child: Icon(icon, size: size * .42, color: c.onSecondaryContainer),
        ),
      ),
    );
  }
}

class DesignChoice extends StatelessWidget {
  final String title, description;
  final IconData icon;
  final bool selected;
  final VoidCallback onSelected;
  const DesignChoice({
    super.key,
    required this.title,
    required this.description,
    required this.icon,
    required this.selected,
    required this.onSelected,
  });
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(selected ? 24 : 16);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? c.secondaryContainer : c.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: selected ? c.primary : c.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onSelected,
          borderRadius: radius,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(icon, color: c.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        description,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: c.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  selected ? Icons.check_circle_rounded : Icons.circle_outlined,
                  size: 20,
                  color: selected ? c.primary : c.outline,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

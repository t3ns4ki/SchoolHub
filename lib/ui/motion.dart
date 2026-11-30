import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'expressive.dart';

/// The official Material shape catalog and border morphing implementation.
/// The ticker exists only while real work is pending, and stops for reduced motion.
class ExpressiveLoader extends StatefulWidget {
  final double size;
  final bool animated;
  final String label;
  const ExpressiveLoader({
    super.key,
    this.size = 48,
    this.animated = true,
    this.label = 'Loading',
  });
  @override
  State<ExpressiveLoader> createState() => _ExpressiveLoaderState();
}

class _ExpressiveLoaderState extends State<ExpressiveLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4550),
  );
  static final shapes = [
    MaterialShapes.circle,
    MaterialShapes.oval,
    MaterialShapes.triangle,
    MaterialShapes.square,
    MaterialShapes.cookie6Sided,
    MaterialShapes.cookie9Sided,
    MaterialShapes.pill,
    MaterialShapes.clover4Leaf,
    MaterialShapes.flower,
    MaterialShapes.sunny,
  ];
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _configure();
  }

  @override
  void didUpdateWidget(covariant ExpressiveLoader oldWidget) {
    super.didUpdateWidget(oldWidget);
    _configure();
  }

  void _configure() {
    final animate =
        widget.animated &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (animate && !controller.isAnimating) {
      controller.repeat();
    }
    if (!animate) {
      controller.stop();
      controller.value = 0;
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.label,
    liveRegion: true,
    child: RepaintBoundary(
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: controller,
          builder: (context, _) {
            final progress = controller.value * shapes.length;
            final index = progress.floor() % shapes.length;
            final t = Curves.easeInOutCubic.transform(
              progress - progress.floor(),
            );
            final border = ShapeBorder.lerp(
              MaterialShapeBorder(shape: shapes[index]),
              MaterialShapeBorder(shape: shapes[(index + 1) % shapes.length]),
              t,
            )!;
            return Padding(
              padding: EdgeInsets.all(widget.size * .14),
              child: Transform.rotate(
                angle: progress * math.pi / 2,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    shape: border,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}

class PageEntrance extends StatefulWidget {
  final Widget child;
  const PageEntrance({super.key, required this.child});
  @override
  State<PageEntrance> createState() => _PageEntranceState();
}

class _PageEntranceState extends State<PageEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );
  bool started = false;
  int nextItem = 0;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    controller.duration = Duration(
      milliseconds: ExpressiveTheme.of(context) ? 700 : 520,
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.value = 1;
      started = true;
    } else if (!started) {
      started = true;
      controller.forward();
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _EntranceScope(
    state: this,
    child: FadeTransition(
      opacity: controller.drive(
        CurveTween(curve: const Interval(0, .65, curve: Curves.easeOut)),
      ),
      child: widget.child,
    ),
  );
}

class _EntranceScope extends InheritedWidget {
  final _PageEntranceState state;
  const _EntranceScope({required this.state, required super.child});
  @override
  bool updateShouldNotify(covariant _EntranceScope oldWidget) =>
      oldWidget.state != state;
}

/// Cards and headings receive small, capped stagger delays. Offscreen lists do
/// not keep a ticker alive and do not replay when scrolled back into view.
class MotionItem extends StatefulWidget {
  final Widget child;
  const MotionItem({super.key, required this.child});
  @override
  State<MotionItem> createState() => _MotionItemState();
}

class _MotionItemState extends State<MotionItem> {
  _PageEntranceState? scope;
  int order = 0;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = context
        .dependOnInheritedWidgetOfExactType<_EntranceScope>()
        ?.state;
    if (next != scope) {
      scope = next;
      order = next == null ? 0 : next.nextItem++;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (scope == null || MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    final progress = scope!.controller.drive(
      CurveTween(
        curve: Interval(
          math.min(order * .065, .32),
          1,
          curve: Curves.easeOutCubic,
        ),
      ),
    );
    final geometry = ExpressiveTheme.of(context)
        ? scope!.controller.drive(
            CurveTween(
              curve: Interval(
                math.min(order * .065, .32),
                1,
                curve: ExpressiveSpringCurve(),
              ),
            ),
          )
        : progress;
    return FadeTransition(
      opacity: progress,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, .055),
          end: Offset.zero,
        ).animate(geometry),
        child: ScaleTransition(
          scale: Tween(
            begin: ExpressiveTheme.of(context) ? .965 : 1.0,
            end: 1.0,
          ).animate(geometry),
          alignment: Alignment.topCenter,
          child: widget.child,
        ),
      ),
    );
  }
}

class StartupScreen extends StatelessWidget {
  const StartupScreen({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: expressiveTheme(
      ThemeData(
        extensions: const [ExpressiveTheme()],
        useMaterial3: true,
        fontFamily: 'Roboto',
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xff486b45),
          dynamicSchemeVariant: DynamicSchemeVariant.expressive,
        ),
      ),
    ),
    home: const Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExpressiveLoader(size: 72, label: 'SchoolHub'),
            SizedBox(height: 20),
            Text(
              'SchoolHub',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    ),
  );
}

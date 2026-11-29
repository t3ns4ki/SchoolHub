import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:schoolhub/core/store.dart';
import 'package:schoolhub/data/database.dart';
import 'package:schoolhub/main.dart';
import 'package:schoolhub/ui/expressive.dart';
import 'package:schoolhub/ui/shared.dart';

Widget scene({
  bool expressive = true,
  bool reducedMotion = false,
  VoidCallback? tap,
}) => MaterialApp(
  theme: ThemeData(extensions: [ExpressiveTheme(enabled: expressive)]),
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reducedMotion),
    child: ExpressiveBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Center(
          child: FilledButton(
            onPressed: tap ?? () {},
            child: const Text('Interact'),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets(
    'large background shapes rotate behind content and cannot intercept taps',
    (tester) async {
      var taps = 0;
      await tester.pumpWidget(scene(tap: () => taps++));
      await tester.pump();
      final paint =
          tester
                  .widget<CustomPaint>(
                    find.byKey(const ValueKey('expressive-shape-paint')),
                  )
                  .painter!
              as ExpressiveBackdropPainter;
      final before = paint.phase.value;
      await tester.pump(const Duration(seconds: 1));
      expect(paint.phase.value, greaterThan(before));
      final ignore = tester.widget<IgnorePointer>(
        find.byKey(const ValueKey('expressive-background')),
      );
      expect(ignore.ignoring, isTrue);
      await tester.tap(find.text('Interact'));
      await tester.pump();
      expect(taps, 1);
      expect(find.byType(BackdropFilter), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.binding.transientCallbackCount, 0);
    },
  );
  testWidgets(
    'background paint updates are bounded to twenty frames per second',
    (tester) async {
      await tester.pumpWidget(scene());
      await tester.pump();
      final paint =
          tester
                  .widget<CustomPaint>(
                    find.byKey(const ValueKey('expressive-shape-paint')),
                  )
                  .painter!
              as ExpressiveBackdropPainter;
      var notifications = 0;
      void frame() => notifications++;
      paint.phase.addListener(frame);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      paint.phase.removeListener(frame);
      expect(notifications, lessThanOrEqualTo(2));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'reduced motion keeps decorative shapes static and Transparent has none',
    (tester) async {
      await tester.pumpWidget(scene(reducedMotion: true));
      await tester.pumpAndSettle();
      final paint =
          tester
                  .widget<CustomPaint>(
                    find.byKey(const ValueKey('expressive-shape-paint')),
                  )
                  .painter!
              as ExpressiveBackdropPainter;
      final value = paint.phase.value;
      await tester.pump(const Duration(seconds: 3));
      expect(paint.phase.value, value);
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pumpWidget(scene(expressive: false));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('expressive-background')), findsNothing);
      expect(tester.binding.transientCallbackCount, 0);
    },
  );
  testWidgets('background stops when the application is paused', (
    tester,
  ) async {
    await tester.pumpWidget(scene());
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pumpAndSettle();
    expect(tester.binding.transientCallbackCount, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'Expressive changes components and cards remain opaque over the backdrop',
    (tester) async {
      final s = AppStore(const LocalDatabase('/unused'))..animations = false;
      addTearDown(s.dispose);
      await tester.pumpWidget(SchoolHub(store: s));
      await tester.pumpAndSettle();
      final theme = Theme.of(tester.element(find.byType(Scaffold).first));
      expect(theme.textTheme.headlineLarge!.fontWeight, FontWeight.w800);
      expect(
        theme.elevatedButtonTheme.variant,
        StyleVariant.material3Expressive,
      );
      expect(theme.iconButtonTheme.variant, StyleVariant.material3Expressive);
      expect(
        theme.filledButtonTheme.style!.shape!.resolve({WidgetState.pressed}),
        isNot(theme.filledButtonTheme.style!.shape!.resolve({})),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: const Scaffold(
            body: SectionCard(
              'Opaque',
              color: Color(0x44778899),
              child: Text('Readable content'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<Card>(find.byType(Card)).color!.a, 1);
    },
  );
}

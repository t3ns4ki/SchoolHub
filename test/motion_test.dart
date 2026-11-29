import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:schoolhub/ui/motion.dart';

void main() {
  testWidgets('loading shapes animate only while mounted', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: ExpressiveLoader(label: 'Importing diary')),
      ),
    );
    expect(find.bySemanticsLabel('Importing diary'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.takeException(), isNull);
  });
  testWidgets('reduced motion freezes the loader with no repeating ticker', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: ExpressiveLoader(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pump(const Duration(seconds: 3));
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.takeException(), isNull);
  });
  testWidgets('page content fades in and settles', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PageEntrance(child: MotionItem(child: Text('Grades'))),
        ),
      ),
    );
    final fades = find.descendant(
      of: find.byType(PageEntrance),
      matching: find.byType(FadeTransition),
    );
    expect(tester.widgetList<FadeTransition>(fades).first.opacity.value, 0);
    await tester.pumpAndSettle();
    for (final fade in tester.widgetList<FadeTransition>(fades)) {
      expect(fade.opacity.value, 1);
    }
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.takeException(), isNull);
  });
}

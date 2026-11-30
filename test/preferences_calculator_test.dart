import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:schoolhub/core/models.dart';
import 'package:schoolhub/core/store.dart';
import 'package:schoolhub/data/database.dart';
import 'package:schoolhub/main.dart';

class _UiStore extends AppStore {
  int saves = 0;
  _UiStore() : super(const LocalDatabase('/unused'));
  @override
  Future<void> persistSettings() async {
    saves++;
    notifyListeners();
  }
}

void main() {
  testWidgets(
    'Transparent is selectable and reduced transparency removes blur',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final s = _UiStore()
        ..animations = false
        ..theme = 'light';
      addTearDown(s.dispose);
      await tester.pumpWidget(SchoolHub(store: s));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav-settings')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Transparent'),
        350,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Transparent'));
      await tester.pumpAndSettle();
      expect(s.design, 'liquidGlass');
      expect(find.byType(BackdropFilter), findsWidgets);
      expect(find.byKey(const ValueKey('schoolhub-avatar')), findsWidgets);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('reduce-transparency')),
        250,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('reduce-transparency')));
      await tester.pumpAndSettle();
      expect(s.reduceTransparency, isTrue);
      expect(find.byType(BackdropFilter), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Material 3 Expressive'),
        -250,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Material 3 Expressive'));
      await tester.pumpAndSettle();
      expect(s.design, 'materialYou');
      expect(s.saves, 3);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('single SOCH maximum is independent and covers 5 through 100', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final j =
        jsonDecode(File('assets/demo.json').readAsStringSync())
            as Map<String, dynamic>;
    (j['marks'] as List).removeWhere((m) => m['kind'] == 'soch');
    final s = _UiStore()
      ..animations = false
      ..diary = Diary.parse(jsonEncode(j))
      ..source = 'demo';
    addTearDown(s.dispose);
    await tester.pumpWidget(SchoolHub(store: s));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-calculator')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(s.t('fo')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Slider>(find.byKey(const ValueKey('maximum-slider'))).value,
      10,
    );
    final slider = find.byKey(const ValueKey('required-maximum-slider'));
    await tester.scrollUntilVisible(
      slider,
      350,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(slider).min, 5);
    expect(tester.widget<Slider>(slider).max, 100);
    expect(find.text('26 / 30'), findsOneWidget);
    final rect = tester.getRect(slider);
    await tester.tapAt(Offset(rect.left + 1, rect.center.dy));
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(slider).value, 5);
    expect(find.text('5 / 5'), findsOneWidget);
    await tester.tapAt(Offset(rect.right - 1, rect.center.dy));
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(slider).value, 100);
    expect(find.text('86 / 100'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'one SOCH replaces the recorded mark and committing never double counts',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final data =
          jsonDecode(File('assets/demo.json').readAsStringSync())
              as Map<String, dynamic>;
      final subject = data['subjects'][0]['id'];
      data['marks'] = [
        for (final row in [('fo', 8, 10), ('sor', 12, 20), ('soch', 0, 20)])
          {
            'id': row.$1,
            'subject': subject,
            'kind': row.$1,
            'score': row.$2,
            'max': row.$3,
            'quarter': 2,
            'date': '2026-11-28T08:00:00+05:00',
            'comment': '',
          },
      ];
      final s = _UiStore()
        ..animations = false
        ..diary = Diary.parse(jsonEncode(data))
        ..source = 'demo';
      addTearDown(s.dispose);
      await tester.pumpWidget(SchoolHub(store: s));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav-calculator')));
      await tester.pumpAndSettle();
      expect(find.text('35.0%'), findsOneWidget);
      tester
          .widget<Slider>(find.byKey(const ValueKey('maximum-slider')))
          .onChanged!(20);
      await tester.pumpAndSettle();
      tester
          .widget<Slider>(find.byKey(const ValueKey('score-slider')))
          .onChanged!(20);
      await tester.pumpAndSettle();
      expect(find.text('20 / 20 × 50% = 50.0%'), findsOneWidget);
      expect(find.text('85.0%'), findsOneWidget);
      final commit = find.byKey(const ValueKey('commit-scenario'));
      await tester.ensureVisible(commit);
      await tester.pumpAndSettle();
      await tester.tap(commit);
      await tester.pumpAndSettle();
      expect(find.text('20 / 20 × 50% = 50.0%'), findsOneWidget);
      expect(find.text('85.0%'), findsOneWidget);
      expect(tester.widget<FilledButton>(commit).onPressed, isNull);
      expect(find.byType(InputChip), findsOneWidget);
      // Changing the same SOCH updates its single scenario slot.
      tester
          .widget<Slider>(find.byKey(const ValueKey('score-slider')))
          .onChanged!(10);
      await tester.pumpAndSettle();
      await tester.ensureVisible(commit);
      await tester.pumpAndSettle();
      await tester.tap(commit);
      await tester.pumpAndSettle();
      expect(find.text('10 / 20 × 50% = 25.0%'), findsOneWidget);
      expect(find.byType(InputChip), findsOneWidget);
      // FO is additive, but a committed candidate must not be included twice.
      await tester.ensureVisible(find.text(s.t('fo')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(s.t('fo')));
      await tester.pumpAndSettle();
      tester
          .widget<Slider>(find.byKey(const ValueKey('score-slider')))
          .onChanged!(5);
      await tester.pumpAndSettle();
      expect(find.text('13 / 20 × 25% = 16.3%'), findsOneWidget);
      await tester.ensureVisible(commit);
      await tester.pumpAndSettle();
      await tester.tap(commit);
      await tester.pumpAndSettle();
      expect(find.text('13 / 20 × 25% = 16.3%'), findsOneWidget);
      expect(tester.widget<FilledButton>(commit).onPressed, isNull);
      expect(
        s.diary!.marks.where((m) => m.kind == MarkKind.soch).single.score,
        0,
      );
      expect(s.diary!.marks.length, 3);
      expect(tester.takeException(), isNull);
    },
  );
}

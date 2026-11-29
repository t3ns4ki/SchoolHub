import 'dart:convert';
import 'dart:io';
import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:schoolhub/core/models.dart';
import 'package:schoolhub/core/store.dart';
import 'package:schoolhub/data/database.dart';
import 'package:schoolhub/ui/grades.dart';

void main() {
  testWidgets('grades shows 20 + 15 + 50, and SOCH filter stays at 50', (
    tester,
  ) async {
    await initializeDateFormatting('ru');
    tester.view.physicalSize = const Size(1000, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final data =
        jsonDecode(File('assets/demo.json').readAsStringSync())
            as Map<String, dynamic>;
    final id = data['subjects'][0]['id'];
    data['marks'] = [
      for (final row in [('fo', 8, 10), ('sor', 12, 20), ('soch', 20, 20)])
        {
          'id': row.$1,
          'subject': id,
          'kind': row.$1,
          'score': row.$2,
          'max': row.$3,
          'quarter': 2,
          'date': '2026-11-28T08:00:00+05:00',
          'comment': '',
        },
    ];
    final store = AppStore(const LocalDatabase('/unused'))
      ..diary = Diary.parse(jsonEncode(data))
      ..animations = false;
    addTearDown(store.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GradesPage(store: store)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('85.0%'), findsOneWidget);
    expect(find.text('8 / 10 × 25% = 20.0%'), findsOneWidget);
    expect(find.text('12 / 20 × 25% = 15.0%'), findsOneWidget);
    expect(find.text('20 / 20 × 50% = 50.0%'), findsOneWidget);
    expect(
      find.text('Сумма вкладов: 20.0 + 15.0 + 50.0 = 85.0%'),
      findsOneWidget,
    );
    await tester.tap(find.byType(DropdownButtonFormField<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('СОЧ').last);
    await tester.pumpAndSettle();
    expect(find.text('50.0%'), findsOneWidget);
    expect(find.text('20 / 20 × 50% = 50.0%'), findsOneWidget);
    expect(find.text('100.0%'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

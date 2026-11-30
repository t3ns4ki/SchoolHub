import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:schoolhub/core/models.dart';
import 'package:schoolhub/core/store.dart';
import 'package:schoolhub/data/android_database.dart';
import 'package:schoolhub/data/database.dart';
import 'package:schoolhub/data/desktop.dart';
import 'package:schoolhub/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final (family, asset) in [
      ('Roboto', 'assets/fonts/Roboto.ttf'),
      ('MaterialSymbols', 'assets/fonts/MaterialSymbolsRounded.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    }
  });
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          Desktop.channel,
          (call) async => call.method == 'appearance'
              ? <String, dynamic>{'sdkInt': 36}
              : null,
        );
  });

  test(
    'Android database transports Unicode, nulls and nested values',
    () async {
      final expected = {
        'kv': {'name': 'Қазақша', 'nil': null},
        'personal': {},
      };
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(Desktop.channel, (call) async {
            if (call.method == 'dataDirectory') return '/private/schoolhub';
            expect(call.method, 'database');
            expect(
              call.arguments['path'],
              '/private/schoolhub/schoolhub.sqlite3',
            );
            expect(call.arguments['operation'], 'put');
            expect(jsonDecode(call.arguments['arguments']), {
              'nested': [true, 20, null, 'СОЧ'],
            });
            return jsonEncode(expected);
          });
      expect(await AndroidDatabase.directory(), '/private/schoolhub');
      expect(
        await AndroidDatabase.run(
          '/private/schoolhub/schoolhub.sqlite3',
          'put',
          {
            'nested': [true, 20, null, 'СОЧ'],
          },
        ),
        expected,
      );
    },
  );
  test(
    'Android document export uses provider, desktop export still writes file',
    () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(Desktop.channel, (call) async {
            calls.add(call);
            return null;
          });
      await Desktop.writeText('content://documents/test.json', '{"note":"үй"}');
      expect(calls.single.method, 'writeDocument');
      expect(calls.single.arguments, {
        'uri': 'content://documents/test.json',
        'text': '{"note":"үй"}',
      });
      final temp = await Directory.systemTemp.createTemp('schoolhub-export-');
      addTearDown(() => temp.delete(recursive: true));
      final file = File('${temp.path}/export.json');
      await Desktop.writeText(file.path, '{"desktop":true}');
      expect(await file.readAsString(), '{"desktop":true}');
      expect(calls.length, 1);
    },
  );

  for (final width in [320.0, 360.0, 430.0]) {
    for (final design in ['materialYou', 'liquidGlass']) {
      testWidgets('Android six tabs and keyboard at $width $design', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetViewInsets);
        final store = AppStore(const LocalDatabase('/unused'))
          ..diary = Diary.parse(File('assets/demo.json').readAsStringSync())
          ..source = 'demo'
          ..language = width == 320
              ? 'kk'
              : width == 360
              ? 'ru'
              : 'en'
          ..design = design
          ..animations = false;
        addTearDown(store.dispose);
        await tester.pumpWidget(SchoolHub(store: store));
        await tester.pumpAndSettle();
        for (final page in [
          'schedule',
          'grades',
          'calculator',
          'tasks',
          'settings',
          'home',
        ]) {
          final destination = find.byKey(ValueKey('nav-$page'));
          expect(tester.getSize(destination).width, greaterThanOrEqualTo(48));
          await tester.tap(destination);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: page);
          if (page == 'tasks') {
            await tester.tap(find.byKey(const ValueKey('add-task')));
            await tester.pumpAndSettle();
            tester.view.viewInsets = const FakeViewPadding(bottom: 300);
            await tester.enterText(
              find.byKey(const ValueKey('task-title')),
              'Телефон тапсырмасы',
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            await tester.ensureVisible(find.text(store.t('cancel')).last);
            await tester.tap(find.text(store.t('cancel')).last);
            tester.view.resetViewInsets();
            await tester.pumpAndSettle();
          }
        }
        await tester.tap(find.byKey(const ValueKey('profile-open')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey('platform-login-bilimclass')),
        );
        await tester.tap(
          find.byKey(const ValueKey('platform-login-bilimclass')),
        );
        await tester.pumpAndSettle();
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        await tester.enterText(
          find.byKey(const ValueKey('bilim-login')),
          'synthetic',
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('bilim-password')),
        );
        await tester.enterText(
          find.byKey(const ValueKey('bilim-password')),
          'test-only',
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.text(store.t('cancel')).last);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('nav-settings')));
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .selectedIndex,
          0,
        );
        expect(tester.takeException(), isNull);
      }, variant: TargetPlatformVariant.only(TargetPlatform.android));
    }
  }
}

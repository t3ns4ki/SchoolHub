import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:schoolhub/core/models.dart';
import 'package:schoolhub/core/store.dart';
import 'package:schoolhub/data/database.dart';
import 'package:schoolhub/data/desktop.dart';
import 'package:schoolhub/main.dart';
import 'package:schoolhub/ui/bug_report.dart';
import 'support/native_stub.dart';

void main() {
  setUpAll(() async {
    for (final font in [
      ('Roboto', 'assets/fonts/Roboto.ttf'),
      ('MaterialSymbols', 'assets/fonts/MaterialSymbolsRounded.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(font.$1)..addFont(rootBundle.load(font.$2))).load();
    }
  });
  for (final options in [
    (320.0, 'ru', 'materialYou'),
    (380.0, 'kk', 'materialYou'),
    (1200.0, 'en', 'materialYou'),
    (320.0, 'en', 'liquidGlass'),
  ]) {
    testWidgets(
      'profile and support fit ${options.$1} ${options.$2} ${options.$3}, including a keyboard',
      (tester) async {
        tester.view.physicalSize = Size(options.$1, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetViewInsets);
        final native = NativeStub();
        final mails = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(Desktop.channel, (call) async {
              if (call.method == 'composeEmail') {
                mails.add(call.arguments['uri'] as String);
              }
              return native.call(call);
            });
        final s = AppStore(const LocalDatabase('/unused'))
          ..language = options.$2
          ..design = options.$3
          ..animations = false
          ..supportEmail = 'support@example.invalid';
        addTearDown(s.dispose);
        s.platformAccounts['kundelik'] = Diary.parse(
          jsonEncode({
            'schemaVersion': 1,
            'profile': {
              'name': 'Synthetic K pupil',
              'school': 'Synthetic school',
              'group': '9 A',
            },
          }),
        );
        s.platformAccounts['bilimclass'] = Diary.parse(
          jsonEncode({
            'schemaVersion': 1,
            'profile': {
              'name': 'Synthetic B pupil',
              'school': 'Synthetic school',
              'group': '9 B',
            },
          }),
        );
        final boundary = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: SchoolHub(store: s),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('profile-open')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('platform-card-kundelik')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('platform-card-bilimclass')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('connect-bilimclass')), findsNothing);
        expect(tester.takeException(), isNull);
        await snapshot(
          tester,
          boundary,
          'profile-${options.$1.toInt()}-${options.$2}-${options.$3}',
        );
        await tester.tap(find.byTooltip(s.t('close')));
        await tester.pumpAndSettle();
        unawaited(
          showBugReport(tester.element(find.byType(Scaffold).first), s),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey('bugDescription')),
        );
        await tester.enterText(
          find.byKey(const ValueKey('bugDescription')),
          'Synthetic UI issue & note',
        );
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          tester
              .widget<SwitchListTile>(
                find.byKey(const ValueKey('bug-diagnostics')),
              )
              .value,
          isFalse,
        );
        tester.view.resetViewInsets();
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await snapshot(
          tester,
          boundary,
          'support-${options.$1.toInt()}-${options.$2}-${options.$3}',
        );
        await tester.ensureVisible(find.byKey(const ValueKey('bug-send')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('bug-send')));
        await tester.pumpAndSettle();
        expect(mails, hasLength(1));
        final body = Uri.parse(mails.single).queryParameters['body']!;
        expect(body, contains('Synthetic UI issue & note'));
        expect(body, isNot(contains('Synthetic K pupil')));
        expect(body, isNot(contains('Synthetic school')));
        expect(tester.takeException(), isNull);
        await tester.tap(find.text(s.t('cancel')).last);
        await tester.pumpAndSettle();
      },
    );
  }
}

Future<void> snapshot(WidgetTester tester, GlobalKey key, String name) =>
    tester.runAsync(() async {
      final render =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await render.toImage(pixelRatio: 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      await Directory('build/screenshots').create(recursive: true);
      await File(
        'build/screenshots/$name.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
    });

import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:schoolhub/core/models.dart';
import 'package:schoolhub/core/store.dart';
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
      final loader = FontLoader(family)..addFont(rootBundle.load(asset));
      await loader.load();
    }
  });
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          Desktop.channel,
          (call) async =>
              call.method == 'appearance' ? <String, dynamic>{} : null,
        );
  });
  for (final (size, language, theme, design) in [
    (const Size(1440, 1000), 'ru', 'light', 'materialYou'),
    (const Size(1440, 1000), 'ru', 'light', 'liquidGlass'),
    (const Size(800, 900), 'kk', 'dark', 'materialYou'),
    (const Size(800, 900), 'kk', 'dark', 'liquidGlass'),
    (const Size(380, 720), 'en', 'amoled', 'materialYou'),
    (const Size(380, 720), 'en', 'amoled', 'liquidGlass'),
  ]) {
    testWidgets('all six pages fit ${size.width}px $language $theme $design', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = AppStore(const LocalDatabase('/unused'))
        ..diary = Diary.parse(File('assets/demo.json').readAsStringSync())
        ..source = 'demo'
        ..language = language
        ..theme = theme
        ..design = design
        ..animations = false;
      addTearDown(store.dispose);
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: SchoolHub(store: store),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (size.width == 1440 || size.width == 380) {
        await _screenshot(
          tester,
          boundary,
          'dashboard-${design == 'liquidGlass' ? 'transparent' : 'expressive'}-${size.width.toInt()}',
        );
      }
      for (final page in [
        'schedule',
        'grades',
        'calculator',
        'tasks',
        'settings',
        'home',
      ]) {
        await tester.tap(find.byKey(ValueKey('nav-$page')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: page);
        if (page == 'calculator') {
          final slider = find.byKey(const ValueKey('score-slider'));
          await tester.ensureVisible(slider);
          await tester.pumpAndSettle();
          await tester.drag(slider, const Offset(-60, 0));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (size.width == 1440) {
            await _screenshot(
              tester,
              boundary,
              'calculator-${design == 'liquidGlass' ? 'transparent' : design}',
            );
          }
        }
        if (page == 'tasks') {
          await tester.tap(find.byKey(const ValueKey('add-task')));
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(const ValueKey('task-title')),
            'Read one chapter',
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          await tester.tap(find.text(store.t('cancel')).last);
          await tester.pumpAndSettle();
        }
      }
    });
  }
  testWidgets('first run clearly offers demo and manual import', (
    tester,
  ) async {
    final store = AppStore(const LocalDatabase('/unused'))..animations = false;
    addTearDown(store.dispose);
    await tester.pumpWidget(SchoolHub(store: store));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('load-demo')), findsOneWidget);
    expect(find.text(store.t('apiBlocked')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _screenshot(
  WidgetTester tester,
  GlobalKey key,
  String name,
) async {
  await tester.runAsync(() async {
    await precacheImage(
      const ResizeImage(AssetImage('assets/branding/avatar.png'), width: 512),
      tester.element(find.byType(Scaffold).first),
    );
  });
  await tester.pump();
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory('build/screenshots').create(recursive: true);
    await File(
      'build/screenshots/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

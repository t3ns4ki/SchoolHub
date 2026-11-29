import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:schoolhub/core/models.dart';
import 'package:schoolhub/core/store.dart';
import 'package:schoolhub/data/database.dart';
import 'package:schoolhub/main.dart';

class _Store extends AppStore {
  _Store() : super(const LocalDatabase('/unused'));
  @override
  Future<void> persistSettings() async => notifyListeners();
}

void main() {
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
  testWidgets(
    'wallpaper works under both effects and reduced transparency removes blur',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final original = File('assets/branding/avatar.png').absolute;
      final store = _Store()
        ..diary = Diary.parse(File('assets/demo.json').readAsStringSync())
        ..source = 'demo'
        ..design = 'liquidGlass'
        ..theme = 'light'
        ..animations = false
        ..backgroundPath = original.path;
      addTearDown(store.dispose);
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await tester.runAsync(
        () => precacheImage(
          ResizeImage(FileImage(original), width: 2048),
          tester.element(find.byType(SizedBox).first),
        ),
      );
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: SchoolHub(store: store),
        ),
      );
      await tester.pumpAndSettle();
      final background = find.byKey(const ValueKey('custom-background'));
      expect(find.byKey(const ValueKey('custom-background')), findsOneWidget);
      expect(
        tester
            .widget<RawImage>(
              find.descendant(of: background, matching: find.byType(RawImage)),
            )
            .image,
        isNotNull,
      );
      expect(find.byType(BackdropFilter), findsWidgets);
      await screenshot(tester, boundary, 'background-blur');
      await tester.tap(find.byKey(const ValueKey('nav-settings')));
      await tester.pumpAndSettle();
      final effect = find.text('Liquid Glass');
      await tester.ensureVisible(effect);
      await tester.pumpAndSettle();
      await tester.tap(effect);
      await tester.pumpAndSettle();
      expect(store.glassEffect, 'liquid');
      await tester.tap(find.byKey(const ValueKey('nav-home')));
      await tester.pumpAndSettle();
      await screenshot(tester, boundary, 'background-liquid');
      await tester.tap(find.byKey(const ValueKey('nav-tasks')));
      await tester.pumpAndSettle();
      final taskSurface = find.byKey(
        ValueKey('task-surface-${store.tasks.first.id}'),
      );
      expect(
        find.descendant(of: taskSurface, matching: find.byType(BackdropFilter)),
        findsOneWidget,
      );
      await screenshot(tester, boundary, 'background-tasks');
      await tester.tap(find.byKey(const ValueKey('nav-settings')));
      await tester.pumpAndSettle();
      final reduce = find.byKey(const ValueKey('reduce-transparency'));
      await tester.ensureVisible(reduce);
      await tester.pumpAndSettle();
      await tester.tap(reduce);
      await tester.pumpAndSettle();
      expect(store.reduceTransparency, isTrue);
      expect(find.byType(BackdropFilter), findsNothing);
      final remove = find.byKey(const ValueKey('remove-background'));
      await tester.ensureVisible(remove);
      await tester.pumpAndSettle();
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(store.backgroundPath, isEmpty);
      expect(find.byKey(const ValueKey('custom-background')), findsNothing);
      expect(await tester.runAsync(original.exists), isTrue);
      await tester.ensureVisible(find.text('Material 3 Expressive'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Material 3 Expressive'));
      await tester.pumpAndSettle();
      expect(store.design, 'materialYou');
      expect(tester.takeException(), isNull);
    },
  );
}

Future<void> screenshot(WidgetTester tester, GlobalKey key, String name) async {
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory('build/screenshots').create(recursive: true);
    await File(
      'build/screenshots/$name.png',
    ).writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });
}

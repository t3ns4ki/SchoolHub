import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:schoolhub/core/store.dart';
import 'package:schoolhub/core/models.dart';
import 'package:schoolhub/data/bilimclass.dart';
import 'package:schoolhub/data/bilimclass_login_vault.dart';
import 'package:schoolhub/data/database.dart';
import 'package:schoolhub/main.dart';

class LoginStore extends AppStore {
  LoginStore() : super(const LocalDatabase('/unused'));
  bool reject = true, cancelled = false;
  Completer<void>? pending;
  String? submittedLogin, submittedPassword;
  bool? submittedRemember, submittedPasswordConsent;
  bool storageUnlocked = true;
  @override
  bool get canRemember => storageUnlocked;
  SavedBilimclassLogin? saved;
  Completer<SavedBilimclassLogin?>? savedRead;
  @override
  Future<SavedBilimclassLogin?> savedBilimclassLogin() async =>
      savedRead == null ? saved : await savedRead!.future;
  @override
  Future<void> forgetSavedBilimclassLogin() async {
    saved = null;
  }

  void replaceDiary(Diary diary) {
    this.diary = diary;
    source = 'bilimclass';
    sourcePath = 'synthetic-school:student:2026';
    notifyListeners();
  }

  @override
  Future<void> connectBilimclass(
    String login,
    String password, {
    bool rememberMe = false,
    bool rememberPassword = false,
  }) async {
    submittedRemember = rememberMe;
    submittedPasswordConsent = rememberPassword;
    submittedLogin = login;
    submittedPassword = password;
    if (pending != null) return pending!.future;
    if (reject) throw const BilimclassFailure('bilimBadLogin');
  }

  @override
  void cancelBilimclassLogin() {
    cancelled = true;
    if (pending != null && !pending!.isCompleted) {
      pending!.completeError(const BilimclassFailure('bilimCancelled'));
    }
    super.cancelBilimclassLogin();
  }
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
    'delayed autofill cannot override an editable consent choice or reveal a stored password',
    (tester) async {
      final gate = Completer<SavedBilimclassLogin?>();
      final store = LoginStore()
        ..animations = false
        ..reject = false
        ..savedRead = gate;
      addTearDown(store.dispose);
      tester.view.physicalSize = const Size(1200, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(SchoolHub(store: store));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('profile-open')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('platform-login-bilimclass')));
      await tester.pump(const Duration(milliseconds: 300));
      final remember = find.byKey(const ValueKey('remember-session'));
      expect(tester.widget<CheckboxListTile>(remember).onChanged, isNull);
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.visibility_outlined),
            )
            .onPressed,
        isNull,
      );
      gate.complete(
        const SavedBilimclassLogin(
          'synthetic-student',
          'synthetic-password',
          'synthetic-account',
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(remember).value, isTrue);
      expect(
        tester
            .widget<EditableText>(
              find.descendant(
                of: find.byKey(const ValueKey('bilim-password')),
                matching: find.byType(EditableText),
              ),
            )
            .obscureText,
        isTrue,
      );
      await tester.tap(remember);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('bilim-submit')));
      await tester.pumpAndSettle();
      expect(store.submittedRemember, isFalse);
      expect(store.submittedPasswordConsent, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'saving a password requires two explicit unchecked-by-default choices',
    (tester) async {
      final store = LoginStore()
        ..animations = false
        ..reject = false;
      addTearDown(store.dispose);
      tester.view.physicalSize = const Size(1200, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(SchoolHub(store: store));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('profile-open')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('platform-login-bilimclass')),
      );
      await tester.tap(find.byKey(const ValueKey('platform-login-bilimclass')));
      await tester.pumpAndSettle();
      final remember = find.byKey(const ValueKey('remember-session'));
      final passwordConsent = find.byKey(const ValueKey('remember-password'));
      expect(tester.widget<CheckboxListTile>(remember).value, isFalse);
      expect(passwordConsent, findsNothing);
      await tester.tap(remember);
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(passwordConsent).value, isFalse);
      await tester.tap(passwordConsent);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('bilim-login')),
        'synthetic-student',
      );
      await tester.enterText(
        find.byKey(const ValueKey('bilim-password')),
        'synthetic-password',
      );
      await tester.tap(find.byKey(const ValueKey('bilim-submit')));
      await tester.pumpAndSettle();
      expect(store.submittedRemember, isTrue);
      expect(store.submittedPasswordConsent, isTrue);
    },
  );
  testWidgets('changing account resets the calculator subject', (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final raw =
        jsonDecode(File('assets/demo.json').readAsStringSync())
            as Map<String, dynamic>;
    final store = LoginStore()
      ..diary = Diary.parse(jsonEncode(raw))
      ..source = 'demo'
      ..animations = false;
    addTearDown(store.dispose);
    await tester.pumpWidget(SchoolHub(store: store));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-calculator')));
    await tester.pumpAndSettle();
    final oldId = store.diary!.subjects.first.id;
    for (final row in raw['subjects'] as List) {
      row['id'] = 'new-${row['id']}';
    }
    for (final collection in ['marks', 'lessons', 'homework', 'events']) {
      for (final row in raw[collection] as List) {
        if (row['subject'] is String && (row['subject'] as String).isNotEmpty) {
          row['subject'] = 'new-${row['subject']}';
        }
      }
    }
    raw['finalMarks'] = {
      for (final e in (raw['finalMarks'] as Map? ?? {}).entries)
        'new-${e.key}': e.value,
    };
    store.replaceDiary(Diary.parse(jsonEncode(raw)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final dropdown = tester.widget<DropdownButtonFormField<String>>(
      find.byType(DropdownButtonFormField<String>).first,
    );
    expect(dropdown.initialValue, 'new-$oldId');
  });
  for (final design in ['materialYou', 'liquidGlass']) {
    testWidgets(
      'Windows narrow sign-in: password hidden, retry, cancellation $design',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        tester.view.physicalSize = const Size(380, 720);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final store = LoginStore()
          ..design = design
          ..animations = false
          ..language = 'en'
          ..saved = const SavedBilimclassLogin(
            'saved-student',
            'saved-password',
            'saved-account',
          );
        addTearDown(store.dispose);
        final boundary = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: SchoolHub(store: store),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('profile-open')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey('platform-login-bilimclass')),
        );
        await tester.tap(
          find.byKey(const ValueKey('platform-login-bilimclass')),
        );
        await tester.pumpAndSettle();
        final login = find.byKey(const ValueKey('bilim-login'));
        await tester.runAsync(() async {
          final render =
              boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await render.toImage(pixelRatio: 1);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory('build/screenshots').create(recursive: true);
          await File(
            'build/screenshots/bilimclass-login-$design.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
        final password = find.byKey(const ValueKey('bilim-password'));
        expect(
          tester
              .widget<EditableText>(
                find.descendant(
                  of: password,
                  matching: find.byType(EditableText),
                ),
              )
              .obscureText,
          isTrue,
        );
        expect(
          tester.widget<TextFormField>(login).controller!.text,
          'saved-student',
        );
        expect(
          tester.widget<TextFormField>(password).controller!.text,
          'saved-password',
        );
        final forget = find.byKey(const ValueKey('bilim-forget-saved'));
        await tester.ensureVisible(forget);
        await tester.tap(forget);
        await tester.pumpAndSettle();
        expect(store.saved, isNull);
        expect(
          tester.widget<TextFormField>(password).controller!.text,
          isEmpty,
        );
        expect(tester.widget<TextFormField>(login).controller!.text, isEmpty);
        expect(forget, findsNothing);
        await tester.enterText(login, 'local-student');
        await tester.enterText(password, 'local-only-password');
        await tester.tap(find.byKey(const ValueKey('bilim-submit')));
        await tester.pumpAndSettle();
        expect(store.submittedLogin, 'local-student');
        expect(store.submittedPassword, 'local-only-password');
        expect(find.text(store.t('bilimBadLogin')), findsOneWidget);
        expect(
          tester.widget<TextFormField>(password).controller!.text,
          isEmpty,
        );
        expect(tester.takeException(), isNull);
        store.reject = false;
        await tester.enterText(password, 'local-only-password');
        await tester.tap(find.byKey(const ValueKey('bilim-submit')));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        store.pending = Completer<void>();
        await tester.tap(find.byKey(const ValueKey('profile-open')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey('platform-login-bilimclass')),
        );
        await tester.tap(
          find.byKey(const ValueKey('platform-login-bilimclass')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(login, 'local-student');
        await tester.enterText(password, 'local-only-password');
        await tester.tap(find.byKey(const ValueKey('bilim-submit')));
        await tester.pump();
        await tester.tap(find.text(store.t('cancel')).last);
        await tester.pumpAndSettle();
        expect(store.cancelled, isTrue);
        expect(find.byType(AlertDialog), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:schoolhub/core/models.dart';
import 'package:schoolhub/core/store.dart';
import 'package:schoolhub/data/kundelik.dart';
import 'package:schoolhub/data/bilimclass_login_vault.dart';
import 'package:schoolhub/data/database.dart';
import 'package:schoolhub/main.dart';
import 'package:schoolhub/ui/grades.dart';
import 'package:schoolhub/ui/schedule.dart';

class KundelikLoginStore extends AppStore {
  KundelikLoginStore() : super(const LocalDatabase('/unused'));
  bool reject = true, cancelled = false, refreshed = false;
  SavedBilimclassLogin? saved;
  @override
  Future<SavedBilimclassLogin?> savedKundelikLogin() async => saved;
  @override
  Future<void> forgetSavedKundelikLogin() async {
    saved = null;
  }

  @override
  bool get kundelikConnected => source == 'kundelik';
  @override
  Future<void> refresh() async {
    refreshed = true;
  }

  @override
  Future<void> connectKundelik(
    String login,
    String password, {
    bool rememberMe = false,
    bool rememberPassword = false,
  }) async {
    if (reject) throw const KundelikFailure('kundelikBadLogin');
    diary = Diary.parse(
      jsonEncode({
        'schemaVersion': 1,
        'educationAvailable': false,
        'profile': {
          'name': 'Вымышленный профиль',
          'school': 'Күнделік',
          'group': '—',
        },
      }),
    );
    source = 'kundelik';
    sourcePath = '1001';
    notifyListeners();
  }

  @override
  void cancelKundelikLogin() {
    cancelled = true;
    super.cancelKundelikLogin();
  }
}

void main() {
  setUpAll(() async {
    for (final (family, asset) in [
      ('Roboto', 'assets/fonts/Roboto.ttf'),
      ('MaterialSymbols', 'assets/fonts/MaterialSymbolsRounded.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    }
  });
  for (final design in ['materialYou', 'liquidGlass']) {
    testWidgets('Kundelik login and profile fit 320px with $design', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = KundelikLoginStore()
        ..design = design
        ..animations = false;
      addTearDown(store.dispose);
      await tester.pumpWidget(SchoolHub(store: store));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('profile-open')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('platform-login-kundelik')),
      );
      await tester.tap(find.byKey(const ValueKey('platform-login-kundelik')));
      await tester.pumpAndSettle();
      final login = find.byKey(const ValueKey('kundelik-login'));
      final password = find.byKey(const ValueKey('kundelik-password'));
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
      await tester.ensureVisible(login);
      await tester.enterText(login, 'synthetic-student');
      await tester.ensureVisible(password);
      await tester.enterText(password, 'synthetic-password');
      await tester.tap(find.byKey(const ValueKey('kundelik-submit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('kundelik-error')), findsOneWidget);
      expect(find.text('synthetic-password'), findsNothing);
      expect(tester.takeException(), isNull);
      store.reject = false;
      await tester.ensureVisible(password);
      await tester.enterText(password, 'synthetic-password');
      await tester.tap(find.byKey(const ValueKey('kundelik-submit')));
      await tester.pumpAndSettle();
      expect(find.text('Вымышленный профиль'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('kundelik-profile-scope')),
        findsOneWidget,
      );
      expect(find.text('0.0%'), findsNothing);
      for (final page in [
        'schedule',
        'grades',
        'calculator',
        'tasks',
        'settings',
      ]) {
        await tester.tap(find.byKey(ValueKey('nav-$page')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: page);
      }
      expect(store.accountConnected, isFalse);
      await tester.tap(find.byTooltip(store.t('refresh')));
      await tester.pumpAndSettle();
      expect(store.refreshed, isTrue);
      expect(find.byType(AlertDialog), findsNothing);
    });
  }
  for (final language in ['ru', 'kk', 'en']) {
    testWidgets(
      'Kundelik educational records and unknown times remain readable at 320px in $language',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        tester.view.physicalSize = const Size(320, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final store = KundelikLoginStore()
          ..language = language
          ..animations = false
          ..source = 'kundelik'
          ..sourcePath = '1001'
          ..diary = Diary(
            name: 'Synthetic pupil',
            school: 'Synthetic school',
            group: '9 A',
            subjects: [Subject('5001', 'Алгебра', '', 0xff486b45)],
            marks: [],
            lessons: [],
            tasks: [],
            events: [],
            finalMarks: {},
            reportedAssessments: [
              ReportedAssessment(
                'raw-1',
                '5001',
                'Mark5',
                '5+',
                null,
                quarter: 2,
              ),
            ],
            untimedLessons: [
              UntimedLesson(
                'unknown-1',
                '5001',
                DateUtils.dateOnly(DateTime.now()),
                1,
              ),
            ],
          );
        addTearDown(store.dispose);
        await tester.pumpWidget(SchoolHub(store: store));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('kundelik-profile-scope')),
          findsNothing,
        );
        expect(find.textContaining(store.t('untilStart')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('nav-grades')));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('reported-assessments')),
          200,
          scrollable: find
              .descendant(
                of: find.byType(GradesPage),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(find.textContaining('Mark5 · 5+'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(const ValueKey('nav-schedule')));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.textContaining(store.t('lessonTimesUnavailable')).first,
          200,
          scrollable: find
              .descendant(
                of: find.byType(SchedulePage),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(
          find.textContaining(store.t('lessonTimesUnavailable')),
          findsWidgets,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}

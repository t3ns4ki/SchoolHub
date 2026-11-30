import 'support/native_stub.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolhub/core/calculator.dart';
import 'package:schoolhub/core/models.dart';
import 'package:schoolhub/core/store.dart';
import 'package:schoolhub/data/bilimclass.dart';
import 'package:schoolhub/data/database.dart';
import 'package:schoolhub/data/desktop.dart';

/// Synthetic responses follow the fields used by ValentinStars/bilimclass-api.
/// No captured account, token or school data is used.
class Fixture {
  bool fail = false, duplicate = false, missingMax = false;
  int user = 1, expired = 0;
  final requests = <(Uri, Map<String, String>, Map<String, dynamic>?)>[];
  Completer<void>? gate;
  BilimclassClient client() =>
      BilimclassClient(clock: () => DateTime(2026, 11, 28), transport: request);
  Future<Map<String, dynamic>> request(
    Uri uri,
    Map<String, String> headers,
    Map<String, dynamic>? body,
  ) async {
    requests.add((uri, {...headers}, body));
    if (uri.path.endsWith('/login')) {
      if (gate != null) await gate!.future;
      return {
        'success': true,
        'access_token': 'synthetic-access',
        'user_info': {
          'userId': user,
          'school_id': 2,
          'surname': 'Test',
          'firstname': 'Student',
          'chatToken': 'synthetic-chat',
          'group': {'id': 3, 'name': '9 A'},
          'studentInfo': {
            'studentGroupUuids': ['group-1', 'group-2'],
            'iin': 'not-to-be-stored',
          },
          'school': {
            'name': 'Test School',
            'eduYears': [
              {'eduYear': 2026, 'isCurrent': true},
            ],
          },
        },
      };
    }
    if (expired > 0) {
      expired--;
      throw const BilimclassFailure('bilimSessionExpired');
    }
    if (fail) throw const BilimclassFailure('bilimNetwork');
    dynamic data;
    if (uri.path.endsWith('/periods')) {
      data = {
        'periods': [
          {'period': 1, 'periodStart': '01.09.2026', 'periodEnd': '25.10.2026'},
          {'period': 2, 'periodStart': '01.11.2026', 'periodEnd': '25.12.2026'},
          {'period': 3, 'periodStart': '10.01.2027', 'periodEnd': '20.03.2027'},
        ],
      };
    } else if (uri.path.endsWith('/subjects')) {
      data = [
        {
          'subjectId': 4,
          'subjectName': 'Math',
          'schedules': [
            {'uuid': 'score-1', 'date': '24.11.2026'},
            if (duplicate) {'uuid': 'score-2', 'date': '25.11.2026'},
          ],
        },
      ];
    } else if (uri.path == '/diary/quarter') {
      data = uri.queryParameters['dateFrom']!.startsWith('2026-09')
          ? <String, dynamic>{}
          : {
              'score-1': {
                'formattedScore': {'mark': '8', if (!missingMax) 'markMax': 10},
                'sor': {
                  'mark': 12,
                  'markMax': 20,
                  'comment': 'Synthetic comment',
                },
                'soch': {'mark': 20, 'markMax': 20},
              },
              if (duplicate)
                'score-2': {
                  'soch': {'mark': 15, 'markMax': 20},
                },
            };
    } else if (uri.path.endsWith('/year')) {
      data = {
        'rows': [
          {
            'subjectName': 'Math',
            'attestations': {'quarter1': 4, 'quarter2': null},
          },
        ],
      };
    } else if (uri.path.endsWith('/weeks')) {
      data = {'weeks': [], 'week': '23.11.2026'};
    } else if (uri.path.endsWith('/diary')) {
      data = {
        'days': [
          {
            'date': '24.11.2026',
            'day': 'Tuesday',
            'subjects': [
              {
                'label': 'Math',
                'timeslot': '08:00 – 08:45',
                'teacherFio': 'Test Teacher',
                'cabinet': '101',
                'homeworkBody': '<p>Exercise &amp; practice</p>',
              },
            ],
          },
        ],
      };
    } else {
      throw StateError('Unexpected request: ${uri.path}');
    }
    return {'data': data};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(Desktop.channel, NativeStub().call),
  );

  test(
    'login, host-separated tokens, actual school year, 25/25/50, schedule and finals',
    () async {
      final f = Fixture();
      final api = f.client();
      addTearDown(api.close);
      await api.login(' student-test ', 'password-test');
      final diary = await api.refresh();
      expect(
        f.requests.first.$1.toString(),
        'https://api.bilimclass.kz/api/v2/os/login',
      );
      expect(f.requests.first.$3, {
        'login': 'student-test',
        'password': 'password-test',
      });
      expect(f.requests.first.$2.containsKey('Authorization'), isFalse);
      for (final (uri, headers, body) in f.requests.skip(1)) {
        expect(body, isNull);
        expect(
          headers['Authorization'],
          uri.host.startsWith('journal-service')
              ? 'Bearer synthetic-chat'
              : 'Bearer synthetic-access',
        );
        if (uri.host.startsWith('api.')) {
          expect(uri.queryParameters['eduYear'], '2026');
        }
      }
      expect(
        f.requests.where((r) => r.$1.queryParameters['period'] == '3'),
        isEmpty,
      );
      expect(diary.subjects, hasLength(1));
      expect(diary.subjects.single.teacher, 'Test Teacher');
      expect(
        diary.marks,
        hasLength(3),
      ); // Two group UUIDs do not duplicate marks.
      expect(diary.marks.every((m) => m.quarter == 2), isTrue);
      expect(diary.marks.singleWhere((m) => m.kind == MarkKind.soch).score, 20);
      expect(GradeCalculator.calculate(diary.marks, GradePolicy()).percent, 85);
      expect(diary.finalMarks.values.single['1'], 4);
      expect(diary.lessons.single.start, DateTime(2026, 11, 24, 8));
      expect(diary.tasks.single.title, 'Exercise & practice');
      expect(diary.toJson().toString(), isNot(contains('not-to-be-stored')));
    },
  );

  for (final (name, key) in [
    ('duplicate', 'bilimDuplicateSoch'),
    ('max', 'bilimResponse'),
  ]) {
    test('rejects $name instead of inventing marks or maxima', () async {
      final f = Fixture()
        ..duplicate = name == 'duplicate'
        ..missingMax = name == 'max';
      final api = f.client();
      addTearDown(api.close);
      await api.login('test', 'test');
      await expectLater(
        api.refresh(),
        throwsA(isA<BilimclassFailure>().having((e) => e.key, 'key', key)),
      );
    });
  }

  test(
    'atomic refresh, no SQLite credentials, offline restart, sign out removes private account tasks',
    () async {
      final temp = await Directory.systemTemp.createTemp(
        'schoolhub-bilim-test-',
      );
      addTearDown(() => temp.delete(recursive: true));
      final db = await LocalDatabase.open(directory: temp.path);
      final f = Fixture();
      final store = AppStore(db, bilimclassFactory: f.client);
      await store.init();
      await store.connectBilimclass('student-test', 'password-test');
      expect(store.bilimclassConnected, isTrue);
      expect(store.source, 'bilimclass');
      final persisted = jsonEncode(await db.load());
      for (final secret in [
        'student-test',
        'password-test',
        'synthetic-access',
        'synthetic-chat',
        'not-to-be-stored',
      ]) {
        expect(persisted, isNot(contains(secret)));
      }
      final old = jsonEncode(store.diary!.toJson());
      f.fail = true;
      await expectLater(
        store.connectBilimclass('test', 'test'),
        throwsA(isA<BilimclassFailure>()),
      );
      expect(jsonEncode(store.diary!.toJson()), old);
      expect(jsonEncode((await store.db.load())['kv']['diary']), old);
      final task = Task(
        'personal',
        '',
        'Personal task',
        DateTime(2026, 12, 1),
        personal: true,
      );
      await store.updateTask(task, done: true);
      store.dispose();
      final restarted = AppStore(db);
      await restarted.init();
      expect(restarted.source, 'bilimclass');
      expect(restarted.bilimclassConnected, isFalse);
      expect(restarted.diary, isNotNull);
      await expectLater(
        restarted.refresh(),
        throwsA(
          isA<BilimclassFailure>().having(
            (e) => e.key,
            'key',
            'bilimSessionExpired',
          ),
        ),
      );
      final owner = LocalDatabase.personalOwner(
        'bilimclass',
        restarted.sourcePath,
      );
      await restarted.disconnectBilimclass();
      expect(restarted.diary, isNull);
      expect(restarted.isDone('personal'), isFalse);
      expect((await restarted.db.load(owner: owner))['personal'], isEmpty);
      restarted.dispose();
    },
  );

  test('cancelled sign-in never replaces the existing diary', () async {
    final temp = await Directory.systemTemp.createTemp(
      'schoolhub-bilim-cancel-',
    );
    addTearDown(() => temp.delete(recursive: true));
    final db = await LocalDatabase.open(directory: temp.path);
    final f = Fixture()..gate = Completer<void>();
    final store = AppStore(db, bilimclassFactory: f.client);
    await store.init();
    final pending = store.connectBilimclass('test', 'test');
    final error = expectLater(pending, throwsA(isA<BilimclassFailure>()));
    store.cancelBilimclassLogin();
    f.gate!.complete();
    await error;
    expect(store.source, 'empty');
    expect((await db.load())['kv']['diary'], isNull);
    store.dispose();
  });
}

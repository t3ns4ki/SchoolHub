import 'support/kundelik_oauth_fixture.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolhub/core/calculator.dart';
import 'package:schoolhub/core/models.dart';
import 'package:schoolhub/data/kundelik.dart';

/// Entirely fictional examples following the downloaded official Swagger fields.
/// No account, response capture, cookie or token from a real user is used.
class EducationFixture {
  final paths = <Uri>[];
  final pauses = <Duration>[];
  int authorizations = 0, transient = 0;
  bool foreignMark = false,
      foreignGroup = false,
      foreignFinal = false,
      foreignWorkString = false,
      missingTimes = false,
      noMaximum = false,
      duplicateSoch = false,
      cancelled = false,
      semester = false,
      rateLimited = false;
  int? schoolZone = 5;
  int formativeMaximum = 10;
  KundelikClient client() => KundelikClient(
    registration: syntheticRegistration,
    codeProvider: (_) async => 'synthetic-code',
    transport: request,
    clock: () => DateTime(2026, 12, 1),
    pause: (duration) async {
      pauses.add(duration);
    },
  );
  Map<String, dynamic> get subject => {'id': 5001, 'name': 'Алгебра'};
  Map<String, dynamic> mark(int id, int work, String type, String value) => {
    'id': id,
    'person': foreignMark ? 9999 : 2001,
    'work': work,
    'lesson': 9102,
    'type': type,
    'value': value,
    'date': '2026-12-01T10:00:00',
  };
  Future<KundelikResponse> request(
    Uri uri,
    Map<String, String> headers,
    Map<String, dynamic>? body,
  ) async {
    paths.add(uri);
    expect(uri.scheme, 'https');
    expect(uri.host, 'api.kundelik.kz');
    expect(uri.userInfo, isEmpty);
    if (body != null) {
      authorizations++;
      expect(uri.path, '/v2/authorizations');
      expect(uri.query, isEmpty);
      expect(body['grant_type'], 'AuthorizationCode');
      expect(body.containsKey('password'), isFalse);
      return KundelikResponse(200, syntheticGrant());
    }
    expect(headers['Access-Token'], 'synthetic-kundelik-token');
    dynamic value;
    switch (uri.path) {
      case '/v2/users/me':
        value = {
          'id': 1001,
          'personId': 2001,
          'firstName': 'Synthetic',
          'lastName': 'Pupil',
          'roles': ['EduStudent'],
          'email': 'synthetic-private-contact@example.invalid',
          'phone': 'synthetic-private-phone',
          'birthday': 'synthetic-private-birthday',
        };
      case '/v2/users/me/edu-groups':
        value = [3001];
      case '/v2/users/me/schools':
        value = [4001];
      case '/v2/edu-groups':
        expect(uri.queryParametersAll['eduGroups'], ['3001']);
        value = [
          {
            'id': foreignGroup ? 9999 : 3001,
            'schoolID': 4001,
            'name': 'Synthetic 9 A',
            'studyyear': 2026,
            'status': 'Active',
            'type': 'Group',
            'journaltype': 'Criteria',
          },
        ];
      case '/v2/schools/4001':
        value = {
          'id': 4001,
          'name': 'Synthetic School',
          if (schoolZone != null) 'timeZone': schoolZone,
        };
      case '/v2/edu-groups/3001/subjects':
        if (transient > 0) {
          transient--;
          throw TimeoutException('synthetic-private-error');
        }
        if (rateLimited) {
          return const KundelikResponse(
            429,
            'synthetic-private-error',
            retryAfter: '60',
          );
        }
        value = [subject];
      case '/v2/edu-groups/3001/reporting-periods':
        value = [
          {
            'id': 6001,
            'start': '2026-09-01T00:00:00',
            'finish': '2026-10-25T00:00:00',
            'number': 0,
            'type': semester ? 'Semester' : 'Quarter',
            'name': 'Synthetic first period',
            'year': 2026,
          },
          {
            'id': 6002,
            'start': '2026-11-01T00:00:00',
            'finish': '2026-12-31T00:00:00',
            'number': 1,
            'type': semester ? 'Semester' : 'Quarter',
            'name': 'Synthetic second period',
            'year': 2026,
          },
        ];
      case '/v2/edu-groups/3001/timetables':
        value = {
          'Name': 'Synthetic bells',
          'Start': '2026-09-01T00:00:00',
          'Items': missingTimes
              ? []
              : [
                  {
                    'Id': 1,
                    'Start': '2000-01-01T08:30:00',
                    'Finish': '2000-01-01T09:15:00',
                    'LessonNumber': 1,
                    'DaysOfWeek': ['Tuesday'],
                  },
                ],
        };
      case '/v2/persons/2001/groups/3001/schedules':
        value = {
          'days': uri.queryParameters['startDate']!.startsWith('2026-09')
              ? []
              : [
                  {
                    'date': '2026-12-01T00:00:00',
                    'subjects': [subject],
                    'lessons': [
                      {
                        'id': 9102,
                        'date': '2026-12-01T00:00:00',
                        'number': 1,
                        'subjectId': 5001,
                        'status': cancelled ? 'Cancelled' : 'Initialised',
                        'place': '101',
                        if (!missingTimes) 'hours': '08:30–09:15',
                      },
                    ],
                    'works': [
                      {
                        'id': 8001,
                        'subjectId': 5001,
                        'lesson': 9102,
                        'eduGroup_str': foreignWorkString ? '9999' : '3001',
                        'markType': 'FormativeMark',
                        if (!noMaximum) 'maxMarkValue': formativeMaximum,
                        'tasks': [],
                      },
                      {
                        'id': 8003,
                        'subjectId': 5001,
                        'lesson': 9102,
                        'eduGroup': 3001,
                        'markType': 'Mark5',
                        'maxMarkValue': 5,
                        'tasks': [],
                      },
                    ],
                    'marks': [
                      mark(10001, 8001, 'FormativeMark', '8'),
                      mark(10002, 8003, 'Mark5', '5+'),
                    ],
                    'homeworks': [],
                  },
                ],
        };
      case '/v2/edu-group/3001/period/6001/criteria-marks-sections':
        value = [];
      case '/v2/edu-group/3001/period/6002/criteria-marks-sections':
        value = [
          {
            'id': 7001,
            'group': 3001,
            'period': 6002,
            'subject': subject,
            'type': 'TrainingProgram',
            'maxvalue': 20,
          },
          {
            'id': 7002,
            'group': 3001,
            'period': 6002,
            'subject': subject,
            'type': 'Period',
            'maxvalue': 20,
          },
        ];
      case '/v2/edu-group/3001/person/2001/criteria-marks':
        value = [
          {
            'subject': 5001,
            'personmarks': [
              {
                'person': 2001,
                'criteriamarks': [
                  {
                    'id': 11001,
                    'personid': 2001,
                    'section': 7001,
                    'value': 12,
                    'date': '2026-12-01T10:00:00',
                  },
                  {
                    'id': 11002,
                    'personid': 2001,
                    'section': 7002,
                    'value': 20,
                    'date': '2026-12-01T10:00:00',
                  },
                  if (duplicateSoch)
                    {
                      'id': 11003,
                      'personid': 2001,
                      'section': 7002,
                      'value': 19,
                      'date': '2026-12-01T11:00:00',
                    },
                ],
              },
            ],
          },
        ];
      case '/v2/edu-group/3001/person/2001/criteria-marks-totals-light':
        value = [
          {
            'SubjectId': 5001,
            'SubjectName': 'Алгебра',
            'FinalMarks': [
              {
                'Period': {'Id': 6002},
                'FinalMarks': [
                  {
                    'Student': {'PersonId': foreignFinal ? 9999 : 2001},
                    'Mark': {
                      'Type': 'Mark5',
                      'Value': 5,
                      'CreatedDate': '2026-12-01T10:00:00',
                    },
                  },
                ],
              },
            ],
          },
        ];
      case '/v2/users/me/school/4001/homeworks':
        value = {
          'subjects': [subject],
          'files': [
            {'id': 12001, 'pageUrl': 'https://files.example.invalid/task.pdf'},
          ],
          'works': [
            {
              'id': 8002,
              'subjectId': 5001,
              'lesson': 9102,
              'eduGroup': 3001,
              'text': 'Synthetic exercise 12',
              'targetDate': '2026-12-02T08:30:00',
              'files': [12001],
              'tasks': [
                {
                  'id': 13001,
                  'person': 2001,
                  'targetDate': '2026-12-02T08:30:00',
                },
              ],
            },
          ],
        };
      case '/v2/marks/values':
        value = noMaximum
            ? {}
            : {
                'formativemark': [
                  '0',
                  '1',
                  '2',
                  '3',
                  '4',
                  '5',
                  '6',
                  '7',
                  '8',
                  '9',
                  '10',
                ],
                'mark5': ['1', '2', '3', '4', '5'],
              };
      default:
        if (uri.path.startsWith('/v2/persons/2001/schools/4001/marks/')) {
          value = [
            mark(10001, 8001, 'FormativeMark', '8'),
            mark(10002, 8003, 'Mark5', '5+'),
          ];
        } else {
          throw StateError(
            'Undocumented/unexpected route in the isolated fixture',
          );
        }
    }
    return KundelikResponse(200, jsonEncode(value));
  }
}

void main() {
  test(
    'official schemas map real-shaped subjects, FO/SOR/SOCH, final marks, timetable and homework without invented rows',
    () async {
      final fixture = EducationFixture();
      final client = fixture.client();
      addTearDown(client.close);
      await client.login('synthetic-student', 'synthetic-password');
      final diary = await client.refresh();
      expect(diary.educationAvailable, isTrue);
      expect(diary.subjects.map((s) => s.name), ['Алгебра']);
      expect(diary.marks, hasLength(3));
      final result = GradeCalculator.calculate(diary.marks, GradePolicy());
      expect(result.components, [80.0, 60.0, 100.0]);
      expect(result.percent, 85);
      expect(result.categories.last.contribution, 50);
      expect(diary.finalMarks['5001']?['2'], 5);
      expect(
        diary.lessons.single.start.toUtc(),
        DateTime.utc(2026, 12, 1, 3, 30),
      );
      expect(
        diary.lessons.single.end.toUtc(),
        DateTime.utc(2026, 12, 1, 4, 15),
      );
      expect(diary.tasks.single.title, 'Synthetic exercise 12');
      expect(diary.tasks.single.attachments, [
        'https://files.example.invalid/task.pdf',
      ]);
      expect(diary.reportedAssessments.single.value, '5+');
      final encoded = jsonEncode(diary.toJson());
      for (final secret in [
        'synthetic-private-contact',
        'synthetic-private-phone',
        'synthetic-private-birthday',
        'synthetic-kundelik-token',
        'synthetic-password',
      ]) {
        expect(encoded, isNot(contains(secret)));
      }
      expect(fixture.paths.length, lessThan(30));
      expect(
        fixture.paths.any(
          (u) =>
              u.path.contains('/children') ||
              u.path.endsWith('/persons') ||
              u.path == '/v2/edu-group/3001/period/6002/criteria-marks',
        ),
        isFalse,
      );
    },
  );
  for (final variant in [
    'foreign mark',
    'foreign group',
    'foreign final',
    'foreign work string',
  ]) {
    test(
      '$variant cannot enter another account cache or trigger requests for a foreign identity',
      () async {
        final f = EducationFixture()
          ..foreignMark = variant == 'foreign mark'
          ..foreignGroup = variant == 'foreign group'
          ..foreignFinal = variant == 'foreign final'
          ..foreignWorkString = variant == 'foreign work string';
        final api = f.client();
        addTearDown(api.close);
        await api.login('synthetic', 'synthetic');
        await expectLater(api.refresh(), throwsA(isA<KundelikFailure>()));
        expect(f.paths.any((p) => p.path.contains('/9999')), isFalse);
      },
    );
  }
  test(
    'missing maxima preserve raw scores and never silently substitute 10 points',
    () async {
      final f = EducationFixture()..noMaximum = true;
      final api = f.client();
      addTearDown(api.close);
      await api.login('synthetic', 'synthetic');
      final diary = await api.refresh();
      expect(diary.marks.where((m) => m.kind == MarkKind.fo), isEmpty);
      expect(
        diary.reportedAssessments
            .where((m) => m.type == 'FormativeMark')
            .single
            .maximum,
        isNull,
      );
      expect(
        diary.reportedAssessments
            .where((m) => m.type == 'FormativeMark')
            .single
            .value,
        '8',
      );
    },
  );
  test(
    'authoritative formative maximum is used without forcing a ten-point scale',
    () async {
      final f = EducationFixture()..formativeMaximum = 20;
      final api = f.client();
      addTearDown(api.close);
      await api.login('synthetic', 'synthetic');
      final diary = await api.refresh();
      final fo = diary.marks.singleWhere((m) => m.kind == MarkKind.fo);
      expect(fo.max, 20);
      expect(fo.score, 8);
      expect(GradeCalculator.calculate(diary.marks, GradePolicy()).percent, 75);
    },
  );
  test(
    'semester grades remain visible without pretending they are quarters',
    () async {
      final f = EducationFixture()..semester = true;
      final api = f.client();
      addTearDown(api.close);
      await api.login('synthetic', 'synthetic');
      final diary = await api.refresh();
      expect(diary.marks, isEmpty);
      expect(diary.reportedAssessments.length, greaterThanOrEqualTo(4));
      expect(diary.reportedAssessments.every((m) => m.quarter == null), isTrue);
    },
  );
  test(
    'missing authoritative clock times are visible without a made-up 45 minute lesson',
    () async {
      final f = EducationFixture()..missingTimes = true;
      final api = f.client();
      addTearDown(api.close);
      await api.login('synthetic', 'synthetic');
      final diary = await api.refresh();
      expect(diary.lessons, isEmpty);
      expect(diary.untimedLessons.single.number, 1);
      expect(diary.untimedLessons.single.hours, isEmpty);
    },
  );
  test(
    'cancelled lessons are kept but excluded from upcoming lesson times',
    () async {
      final f = EducationFixture()..cancelled = true;
      final api = f.client();
      addTearDown(api.close);
      await api.login('synthetic', 'synthetic');
      final diary = await api.refresh();
      expect(diary.lessons, isEmpty);
      expect(diary.untimedLessons.single.cancelled, isTrue);
    },
  );
  test(
    'a transient GET is retried once but a 429 pause is respected without a loop',
    () async {
      final f = EducationFixture()..transient = 1;
      final api = f.client();
      addTearDown(api.close);
      await api.login('synthetic', 'synthetic');
      await api.refresh();
      expect(f.authorizations, 1);
      expect(
        f.pauses.where((d) => d == const Duration(seconds: 1)),
        hasLength(1),
      );
      final limited = EducationFixture()..rateLimited = true;
      final other = limited.client();
      addTearDown(other.close);
      await other.login('synthetic', 'synthetic');
      await expectLater(
        other.refresh(),
        throwsA(
          isA<KundelikFailure>().having(
            (e) => e.key,
            'key',
            'kundelikRateLimited',
          ),
        ),
      );
      final count = limited.paths.length;
      await expectLater(other.refresh(), throwsA(isA<KundelikFailure>()));
      expect(limited.paths, hasLength(count));
    },
  );
  test(
    'two distinct SOCH marks do not silently sum into a quarter result',
    () async {
      final f = EducationFixture()..duplicateSoch = true;
      final api = f.client();
      addTearDown(api.close);
      await api.login('synthetic', 'synthetic');
      await expectLater(api.refresh(), throwsA(isA<KundelikFailure>()));
    },
  );
}

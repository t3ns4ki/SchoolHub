import 'support/native_stub.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolhub/core/models.dart';
import 'package:schoolhub/core/store.dart';
import 'package:schoolhub/data/database.dart';
import 'package:schoolhub/data/desktop.dart';
import 'package:schoolhub/data/kundelik.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final fixture = File('assets/demo.json').readAsStringSync();
  late Directory temp;
  late LocalDatabase db;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('schoolhub-test-');
    db = await LocalDatabase.open(directory: temp.path);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(Desktop.channel, NativeStub().call);
  });
  tearDown(() async {
    await temp.delete(recursive: true);
  });
  test('valid snapshot round-trips all records', () {
    final diary = Diary.parse(fixture);
    expect(Diary.parse(jsonEncode(diary.toJson())).toJson(), diary.toJson());
    expect(diary.marks.length, 56);
    expect(diary.lessons.length, 50);
  });
  test(
    'malformed payloads, duplicate IDs, references, dates, links and points fail',
    () {
      final mutations = <void Function(Map<String, dynamic>)>[
        (j) => j['schemaVersion'] = 2,
        (j) => j['reportedAssessments'] = [
          {'id': 'raw', 'subject': 'missing', 'type': 'Mark5', 'value': '5'},
        ],
        (j) => j['reportedAssessments'] = [
          {
            'id': 'raw',
            'subject': '',
            'type': 'Mark5',
            'value': '5',
            'max': -1,
          },
        ],
        (j) => j['untimedLessons'] = [
          {
            'id': 'unknown',
            'subject': 'missing',
            'date': '2026-12-01T00:00:00',
            'number': 1,
          },
        ],
        (j) => j['untimedLessons'] = [
          {
            'id': 'unknown',
            'subject': j['subjects'][0]['id'],
            'date': '2026-12-01T00:00:00',
            'number': 1,
            'cancelled': 'yes',
          },
        ],
        (j) => j['educationAvailable'] = false,
        (j) => j['marks'][0]['score'] = 999,
        (j) => j['marks'][0]['max'] = 0,
        (j) => j['marks'][0]['quarter'] = 5,
        (j) => j['marks'][0]['kind'] = 'imaginary',
        (j) => j['marks'][0]['subject'] = 'missing',
        (j) => j['marks'][0]['date'] = '2026-02-30T12:00:00',
        (j) => j['marks'][1]['id'] = j['marks'][0]['id'],
        (j) => j['lessons'][0]['end'] = j['lessons'][0]['start'],
        (j) => j['homework'][0]['attachments'] = ['file:///etc/passwd'],
        (j) => j['homework'][0]['attachments'] = [
          'https://user:password@example.com/file',
        ],
        (j) => j['finalMarks']['algebra']['1'] = 9,
      ];
      for (final mutate in mutations) {
        final j = jsonDecode(fixture) as Map<String, dynamic>;
        mutate(j);
        expect(() => Diary.parse(jsonEncode(j)), throwsFormatException);
      }
      expect(
        () => Diary.parse(' ' * (5 * 1024 * 1024 + 1)),
        throwsFormatException,
      );
    },
  );
  test(
    'SQLite persists preferences, notes, completion and personal tasks across restart',
    () async {
      final store = AppStore(db);
      await store.init();
      final file = File('${temp.path}/input.json');
      await file.writeAsString(fixture);
      await store.importFile(file.path);
      final task = store.tasks.first;
      await store.updateTask(task, done: true, note: 'private');
      final personal = Task(
        'personal-test',
        '',
        'My assignment',
        DateTime(2026, 12, 1),
        personal: true,
      );
      await store.updateTask(personal, note: 'mine');
      store.language = 'kk';
      store.design = 'liquidGlass';
      store.reduceTransparency = true;
      await store.persistSettings();
      store.dispose();
      final restarted = AppStore(db);
      await restarted.init();
      expect(restarted.language, 'kk');
      expect(restarted.design, 'liquidGlass');
      expect(restarted.reduceTransparency, isTrue);
      expect(restarted.isDone(task.id), isTrue);
      expect(restarted.note(task.id), 'private');
      expect(restarted.tasks.any((t) => t.id == 'personal-test'), isTrue);
      await restarted.clear(cacheOnly: true);
      expect(restarted.diary, isNull);
      expect(restarted.tasks.single.id, 'personal-test');
      expect(restarted.language, 'kk');
      await restarted.clear();
      restarted.dispose();
      expect((await db.load())['personal'], isEmpty);
      expect((await db.load())['kv'], isEmpty);
    },
  );
  test(
    'failed re-import leaves last valid cache and local completion intact',
    () async {
      final store = AppStore(db);
      await store.init();
      final file = File('${temp.path}/input.json');
      await file.writeAsString(fixture);
      await store.importFile(file.path);
      await store.updateTask(store.tasks.first, done: true);
      await file.writeAsString('{bad json');
      await expectLater(store.refresh(), throwsFormatException);
      expect(store.diary!.marks.length, 56);
      expect(store.isDone(store.tasks.first.id), isTrue);
      expect(store.busy, isFalse);
      expect((await store.db.load())['kv']['diary']['marks'].length, 56);
      store.dispose();
    },
  );
  test(
    'duplicate quarter SOCH is rejected without changing saved diary',
    () async {
      final store = AppStore(db);
      await store.init();
      final file = File('${temp.path}/single-soch.json');
      await file.writeAsString(fixture);
      await store.importFile(file.path);
      final original = store.diary!.toJson();
      final data = jsonDecode(fixture) as Map<String, dynamic>;
      final soch =
          (data['marks'] as List).firstWhere((m) => m['kind'] == 'soch') as Map;
      (data['marks'] as List).add({...soch, 'id': 'second-soch'});
      await file.writeAsString(jsonEncode(data));
      await expectLater(store.refresh(), throwsFormatException);
      expect(store.diary!.toJson(), original);
      expect((await store.db.load())['kv']['diary'], original);
      final otherQuarter = Map<String, dynamic>.from(data);
      otherQuarter['marks'] = [
        ...Diary.parse(fixture).toJson()['marks'] as List,
        {
          ...soch,
          'id': 'other-quarter-soch',
          'quarter': soch['quarter'] == 1 ? 2 : 1,
        },
      ];
      expect(Diary.parse(jsonEncode(otherQuarter)).marks.length, 57);
      store.dispose();
    },
  );
  test('personal export contains no school snapshot or tokens', () async {
    final store = AppStore(db);
    await store.init();
    await store.updateTask(
      Task('personal-1', '', 'Read', DateTime(2026, 12, 1), personal: true),
      note: 'note',
    );
    final path = '${temp.path}/export.json';
    await store.exportPersonal(path);
    final j = jsonDecode(await File(path).readAsString()) as Map;
    expect(j['exportType'], 'schoolhub-personal');
    expect(j.containsKey('diary'), isFalse);
    expect(j['personal']['personal-1']['note'], 'note');
    store.dispose();
  });
  test('Kundelik refuses refresh before authentication', () async {
    await expectLater(
      KundelikClient().refresh(),
      throwsA(
        isA<KundelikFailure>().having(
          (e) => e.key,
          'key',
          'kundelikSessionExpired',
        ),
      ),
    );
  });
}

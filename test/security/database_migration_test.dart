import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3/open.dart' as loader;
import 'package:schoolhub/core/store.dart';
import 'package:schoolhub/data/database.dart';
import 'package:schoolhub/data/desktop.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    if (Platform.isLinux) {
      loader.open.overrideFor(
        loader.OperatingSystem.linux,
        () => DynamicLibrary.open('libsqlite3.so.0'),
      );
    }
    if (Platform.isWindows) {
      loader.open.overrideFor(
        loader.OperatingSystem.windows,
        () => DynamicLibrary.open(
          Platform.environment['SCHOOLHUB_SQLITE_TEST_LIBRARY']!,
        ),
      );
    }
  });
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp(
      'schoolhub-migration-security-',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(Desktop.channel, (_) async => null);
  });
  tearDown(() async => root.delete(recursive: true));
  test(
    'schema 1 migration preserves data without guessing personal task ownership',
    () async {
      final legacy = sqlite3.open('${root.path}/schoolhub.sqlite3');
      legacy.execute(
        'CREATE TABLE kv (key TEXT PRIMARY KEY,value TEXT NOT NULL)',
      );
      legacy.execute(
        "CREATE TABLE personal (id TEXT PRIMARY KEY,done INTEGER NOT NULL DEFAULT 0,note TEXT NOT NULL DEFAULT '',task TEXT)",
      );
      legacy.execute('INSERT INTO kv VALUES (?,?)', [
        'source',
        jsonEncode('bilimclass'),
      ]);
      legacy.execute('INSERT INTO kv VALUES (?,?)', [
        'sourcePath',
        jsonEncode('school:student:year'),
      ]);
      legacy.execute('INSERT INTO personal VALUES (?,?,?,?)', [
        'school-note',
        1,
        'Synthetic A note',
        null,
      ]);
      legacy.execute('INSERT INTO personal VALUES (?,?,?,?)', [
        'old-task',
        0,
        'Synthetic legacy task',
        '{"title":"Local legacy"}',
      ]);
      legacy.execute('PRAGMA user_version=1');
      legacy.dispose();
      final db = await LocalDatabase.open(directory: root.path);
      final account = (await db.load())['personal'] as Map;
      expect(account.keys, ['school-note']);
      final local = (await db.load(owner: 'local'))['personal'] as Map;
      expect(local.keys, ['old-task']);
      await LocalDatabase.open(directory: root.path);
      expect(
        ((await db.load())['personal'] as Map)['school-note']['note'],
        'Synthetic A note',
      );
    },
  );
  test(
    'SQL metacharacters in keys, owners and notes remain literal data',
    () async {
      final db = await LocalDatabase.open(directory: root.path);
      const literal = "'; DROP TABLE personal; --";
      await db.personal(literal, true, literal, {
        'title': literal,
      }, owner: literal);
      expect(
        ((await db.load(owner: literal))['personal'] as Map)[literal]['note'],
        literal,
      );
      expect((await db.load(owner: 'local'))['personal'], isEmpty);
      await db.deleteTask(literal, owner: literal);
      expect((await db.load(owner: literal))['personal'], isEmpty);
    },
  );
  test(
    'full clear removes orphaned managed backgrounds and keeps user originals',
    () async {
      final db = await LocalDatabase.open(directory: root.path);
      final folder = await Directory('${root.path}/backgrounds').create();
      final orphan = await File(
        '${folder.path}/schoolhub-bg-orphan.png',
      ).writeAsString('synthetic');
      final original = await File(
        '${root.path}/user-original.png',
      ).writeAsString('synthetic-original');
      final s = AppStore(db);
      addTearDown(s.dispose);
      await s.clear();
      expect(await orphan.exists(), isFalse);
      expect(await original.readAsString(), 'synthetic-original');
      if (Platform.isLinux) {
        expect((await root.stat()).mode & 0x1ff, 0x1c0);
        expect((await File(db.path).stat()).mode & 0x1ff, 0x180);
      }
    },
  );
}

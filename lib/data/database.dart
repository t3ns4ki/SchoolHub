import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3/open.dart' as sqlite_loader;
import 'android_database.dart';
import 'desktop.dart';

/// Each transaction runs off the UI isolate. SQLite serializes concurrent
/// writers; busy_timeout and atomic transactions preserve the previous snapshot.
class LocalDatabase {
  final String path;
  const LocalDatabase(this.path);
  static Future<LocalDatabase> open({String? directory}) async {
    final dir = Directory(
      directory ??
          (Platform.isAndroid || Platform.isWindows
              ? await Desktop.dataDirectory()
              : defaultDirectory()),
    );
    await dir.create(recursive: true);
    final db = LocalDatabase('${dir.path}/schoolhub.sqlite3');
    await db._run('init');
    if (Platform.isLinux) {
      await Process.run('chmod', ['700', dir.path]);
      await Process.run('chmod', ['600', db.path]);
    }
    return db;
  }

  static String defaultDirectory({
    Map<String, String>? environment,
    bool? windows,
  }) {
    final env = environment ?? Platform.environment;
    if (windows ?? Platform.isWindows) {
      final base = env['LOCALAPPDATA'];
      if (base == null || base.isEmpty) {
        throw StateError('LOCALAPPDATA is unavailable');
      }
      return '$base\\io.github.t3ns4ki.SchoolHub';
    }
    final data = env['XDG_DATA_HOME'];
    if (data != null && data.isNotEmpty) {
      return '$data/io.github.t3ns4ki.SchoolHub';
    }
    final home = env['HOME'];
    if (home == null || home.isEmpty) throw StateError('HOME is unavailable');
    return '$home/.local/share/io.github.t3ns4ki.SchoolHub';
  }

  Future<dynamic> _run(String op, [Map<String, dynamic> args = const {}]) {
    if (Platform.isAndroid) return AndroidDatabase.run(path, op, args);
    final dbPath = path;
    var windowsDll =
        '${File(Platform.resolvedExecutable).parent.path}/sqlite3.dll';
    // The test override is ignored in release builds; production loads the DLL
    // shipped beside SchoolHub.exe, never a DLL from the working directory.
    assert(() {
      windowsDll =
          Platform.environment['SCHOOLHUB_SQLITE_TEST_LIBRARY'] ?? windowsDll;
      return true;
    }());
    return Isolate.run(() {
      // Runtime images provide the ABI soname, not the SDK's development link.
      sqlite_loader.open.overrideFor(
        sqlite_loader.OperatingSystem.linux,
        () => DynamicLibrary.open('libsqlite3.so.0'),
      );
      sqlite_loader.open.overrideFor(
        sqlite_loader.OperatingSystem.windows,
        () => DynamicLibrary.open(windowsDll),
      );
      final db = sqlite3.open(dbPath);
      try {
        db.execute('PRAGMA busy_timeout=5000');
        db.execute('PRAGMA foreign_keys=ON');
        if (op == 'init') {
          db.execute('PRAGMA journal_mode=WAL');
          db.execute(
            'CREATE TABLE IF NOT EXISTS kv (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
          );
          db.execute(
            'CREATE TABLE IF NOT EXISTS personal (id TEXT PRIMARY KEY, done INTEGER NOT NULL DEFAULT 0, note TEXT NOT NULL DEFAULT \'\', task TEXT)',
          );
          db.execute('PRAGMA user_version=1');
          return null;
        }
        if (op == 'load') {
          return {
            'kv': {
              for (final r in db.select('SELECT * FROM kv'))
                r['key'] as String: jsonDecode(r['value'] as String),
            },
            'personal': {
              for (final r in db.select('SELECT * FROM personal'))
                r['id'] as String: {
                  'done': r['done'] == 1,
                  'note': r['note'],
                  'task': r['task'] == null
                      ? null
                      : jsonDecode(r['task'] as String),
                },
            },
          };
        }
        db.execute('BEGIN IMMEDIATE');
        try {
          if (op == 'put') {
            for (final e in args.entries) {
              db.execute('INSERT OR REPLACE INTO kv VALUES (?, ?)', [
                e.key,
                jsonEncode(e.value),
              ]);
            }
          } else if (op == 'personal') {
            db.execute(
              'INSERT INTO personal (id, done, note, task) VALUES (?, ?, ?, ?) ON CONFLICT(id) DO UPDATE SET done=excluded.done, note=excluded.note, task=excluded.task',
              [
                args['id'],
                args['done'] == true ? 1 : 0,
                args['note'],
                args['task'] == null ? null : jsonEncode(args['task']),
              ],
            );
          } else if (op == 'deleteTask') {
            db.execute('DELETE FROM personal WHERE id=? AND task IS NOT NULL', [
              args['id'],
            ]);
          } else if (op == 'snapshot') {
            db.execute('DELETE FROM personal WHERE task IS NULL');
            for (final e in args.entries) {
              db.execute('INSERT OR REPLACE INTO kv VALUES (?, ?)', [
                e.key,
                jsonEncode(e.value),
              ]);
            }
          } else if (op == 'clearCache') {
            db.execute(
              "DELETE FROM kv WHERE key IN ('diary', 'source', 'importedAt', 'sourcePath')",
            );
            db.execute('DELETE FROM personal WHERE task IS NULL');
          } else if (op == 'clear') {
            db.execute('DELETE FROM kv');
            db.execute('DELETE FROM personal');
          } else {
            throw ArgumentError('Unknown database operation');
          }
          db.execute('COMMIT');
        } catch (_) {
          db.execute('ROLLBACK');
          rethrow;
        }
        if (op == 'clear' || op == 'clearCache') {
          db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
          db.execute('VACUUM');
        }
        return null;
      } finally {
        db.dispose();
      }
    });
  }

  Future<Map<String, dynamic>> load() async =>
      Map<String, dynamic>.from(await _run('load') as Map);
  Future<void> put(Map<String, dynamic> values) async {
    await _run('put', values);
  }

  Future<void> snapshot(Map<String, dynamic> values) async {
    await _run('snapshot', values);
  }

  Future<void> personal(
    String id,
    bool done,
    String note,
    Map<String, dynamic>? task,
  ) async {
    await _run('personal', {
      'id': id,
      'done': done,
      'note': note,
      'task': task,
    });
  }

  Future<void> deleteTask(String id) async {
    await _run('deleteTask', {'id': id});
  }

  Future<void> clear({bool cacheOnly = false}) async {
    await _run(cacheOnly ? 'clearCache' : 'clear');
  }
}

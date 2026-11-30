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
    if (Platform.isLinux &&
        (await Process.run('chmod', ['700', dir.path])).exitCode != 0) {
      throw const FileSystemException(
        'Could not protect application directory',
      );
    }
    final db = LocalDatabase('${dir.path}/schoolhub.sqlite3');
    await db._run('init');
    if (Platform.isLinux &&
        (await Process.run('chmod', ['600', db.path])).exitCode != 0) {
      throw const FileSystemException('Could not protect application database');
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

  /// Personal data belongs to an authenticated identity, not to a school year.
  /// Demo/manual work uses the separate local workspace.
  static String personalOwner(Object? source, Object? sourcePath) {
    if (source != 'bilimclass' && source != 'kundelik') return 'local';
    if (sourcePath is! String || sourcePath.isEmpty) {
      throw StateError('Invalid cached account identity');
    }
    if (source == 'kundelik') return 'kundelik:$sourcePath';
    final parts = sourcePath.split(':');
    return 'bilimclass:${parts.length == 3 ? parts.take(2).join(':') : sourcePath}';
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
        db.execute('PRAGMA secure_delete=ON');
        String currentOwner() {
          final values = {
            for (final r in db.select(
              "SELECT key,value FROM kv WHERE key IN ('source','sourcePath')",
            ))
              r['key']: jsonDecode(r['value'] as String),
          };
          return personalOwner(values['source'], values['sourcePath']);
        }

        if (op == 'init') {
          db.execute('PRAGMA journal_mode=WAL');
          db.execute('BEGIN IMMEDIATE');
          try {
            if (db.select('PRAGMA user_version').first.values.first as int >
                3) {
              throw StateError('A newer database version is required');
            }
            db.execute(
              'CREATE TABLE IF NOT EXISTS kv (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
            );
            const columns =
                "owner TEXT NOT NULL, id TEXT NOT NULL, done INTEGER NOT NULL DEFAULT 0, note TEXT NOT NULL DEFAULT '', task TEXT, PRIMARY KEY(owner,id)";
            final old = db.select(
              "SELECT name FROM sqlite_master WHERE type='table' AND name='personal'",
            );
            if (old.isEmpty) {
              db.execute('CREATE TABLE personal ($columns)');
            } else if (!db
                .select('PRAGMA table_info(personal)')
                .any((r) => r['name'] == 'owner')) {
              db.execute('CREATE TABLE personal_scoped_migration ($columns)');
              // Legacy personal tasks have no provable account ownership. Keep
              // them in the local workspace, never guess a student's identity.
              db.execute(
                "INSERT INTO personal_scoped_migration(owner,id,done,note,task) SELECT CASE WHEN task IS NULL THEN ? ELSE 'local' END,id,done,note,task FROM personal",
                [currentOwner()],
              );
              db.execute('DROP TABLE personal');
              db.execute(
                'ALTER TABLE personal_scoped_migration RENAME TO personal',
              );
            }
            db.execute('PRAGMA user_version=3');
            db.execute('COMMIT');
          } catch (_) {
            db.execute('ROLLBACK');
            rethrow;
          }
          return null;
        }
        // Maintenance is separate from the commit contract: a later disk error
        // must never make the vault compensate a successfully committed login.
        if (op == 'compact') {
          db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
          db.execute('VACUUM');
          return null;
        }
        if (op == 'publicLoad') {
          return {
            'kv': {
              for (final row in db.select(
                "SELECT key,value FROM kv WHERE key IN ('settings','workspace','lastProvider')",
              ))
                row['key'] as String: jsonDecode(row['value'] as String),
            },
            'personal': <String, dynamic>{},
          };
        }
        if (op == 'hasPrivate') {
          return db
                  .select(
                    "SELECT 1 FROM kv WHERE key IN ('diary','sourcePath','notified') LIMIT 1",
                  )
                  .isNotEmpty ||
              db.select('SELECT 1 FROM personal LIMIT 1').isNotEmpty;
        }
        if (op == 'migrationDump') {
          final rows = db.select(
            'SELECT owner,id,done,note,task FROM personal',
          );
          if (rows.length > 20000) {
            throw const FormatException('Migration exceeds the record limit');
          }
          return {
            'kv': {
              for (final row in db.select('SELECT key,value FROM kv'))
                row['key'] as String: jsonDecode(row['value'] as String),
            },
            'personalRows': [
              for (final row in rows)
                {
                  'owner': row['owner'],
                  'id': row['id'],
                  'done': row['done'] == 1,
                  'note': row['note'],
                  'task': row['task'] == null
                      ? null
                      : jsonDecode(row['task'] as String),
                },
            ],
          };
        }
        if (op == 'clearMigrated') {
          db.execute('BEGIN IMMEDIATE');
          try {
            db.execute(
              "DELETE FROM kv WHERE key IN ('diary','source','sourcePath','importedAt','notified')",
            );
            db.execute('DELETE FROM personal');
            db.execute('COMMIT');
          } catch (_) {
            db.execute('ROLLBACK');
            rethrow;
          }
          return null;
        }
        if (op == 'load') {
          db.execute('BEGIN');
          try {
            final owner = args['owner'] as String? ?? currentOwner();
            final result = {
              'kv': {
                for (final r in db.select('SELECT * FROM kv ORDER BY key'))
                  r['key'] as String: jsonDecode(r['value'] as String),
              },
              'personal': {
                for (final r in db.select(
                  'SELECT * FROM personal WHERE owner=?',
                  [owner],
                ))
                  r['id'] as String: {
                    'done': r['done'] == 1,
                    'note': r['note'],
                    'task': r['task'] == null
                        ? null
                        : jsonDecode(r['task'] as String),
                  },
              },
            };
            db.execute('COMMIT');
            return result;
          } catch (_) {
            db.execute('ROLLBACK');
            rethrow;
          }
        }
        db.execute('BEGIN IMMEDIATE');
        try {
          final owner = args['owner'] as String? ?? currentOwner();
          if (op == 'put') {
            for (final e in args.entries) {
              db.execute('INSERT OR REPLACE INTO kv VALUES (?, ?)', [
                e.key,
                jsonEncode(e.value),
              ]);
            }
          } else if (op == 'personal') {
            db.execute(
              'INSERT INTO personal (owner, id, done, note, task) VALUES (?, ?, ?, ?, ?) ON CONFLICT(owner,id) DO UPDATE SET done=excluded.done, note=excluded.note, task=excluded.task',
              [
                owner,
                args['id'],
                args['done'] == true ? 1 : 0,
                args['note'],
                args['task'] == null ? null : jsonEncode(args['task']),
              ],
            );
          } else if (op == 'deleteTask') {
            db.execute(
              'DELETE FROM personal WHERE owner=? AND id=? AND task IS NOT NULL',
              [owner, args['id']],
            );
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
        return null;
      } finally {
        db.dispose();
      }
    });
  }

  Future<Map<String, dynamic>> publicData() async =>
      Map<String, dynamic>.from(await _run('publicLoad') as Map);
  Future<bool> hasPrivateData() async => await _run('hasPrivate') == true;
  Future<Map<String, dynamic>> privateMigrationData() async =>
      Map<String, dynamic>.from(await _run('migrationDump') as Map);
  Future<void> clearMigratedPrivateData() async {
    await _run('clearMigrated');
  }

  Future<Map<String, dynamic>> load({String? owner}) async =>
      Map<String, dynamic>.from(await _run('load', {'owner': ?owner}) as Map);
  Future<void> put(Map<String, dynamic> values) async {
    await _run('put', values);
  }

  Future<void> snapshot(Map<String, dynamic> values) async {
    await _run('snapshot', values);
  }

  Future<void> compact() async {
    await _run('compact');
  }

  Future<void> personal(
    String id,
    bool done,
    String note,
    Map<String, dynamic>? task, {
    String? owner,
  }) async {
    await _run('personal', {
      'id': id,
      'done': done,
      'note': note,
      'task': task,
      'owner': ?owner,
    });
  }

  Future<void> deleteTask(String id, {String? owner}) async {
    await _run('deleteTask', {'id': id, 'owner': ?owner});
  }

  Future<void> clear({bool cacheOnly = false}) async {
    await _run(cacheOnly ? 'clearCache' : 'clear');
  }
}

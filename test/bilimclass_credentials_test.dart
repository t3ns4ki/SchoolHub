import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolhub/core/store.dart';
import 'package:schoolhub/core/models.dart';
import 'package:schoolhub/data/bilimclass.dart';
import 'package:schoolhub/data/bilimclass_login_vault.dart';
import 'package:schoolhub/data/database.dart';
import 'package:schoolhub/data/desktop.dart';

import 'bilimclass_test.dart' show Fixture;

class MemoryVault extends TokenVault {
  String? value;
  bool failWrite = false, failClear = false;
  int writes = 0;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String token) async {
    if (failWrite) {
      throw PlatformException(code: 'SECRET_STORE', message: 'hidden-secret');
    }
    writes++;
    value = token;
  }

  @override
  Future<void> clear() async {
    if (failClear) throw PlatformException(code: 'SECRET_CLEAR');
    value = null;
  }
}

class FailingSnapshotDatabase extends LocalDatabase {
  bool fail = false;
  FailingSnapshotDatabase(super.path);
  @override
  Future<void> snapshot(Map<String, dynamic> values) {
    if (fail) throw StateError('Synthetic disk failure');
    return super.snapshot(values);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late LocalDatabase db;
  late MemoryVault backend;
  late BilimclassLoginVault vault;
  late Fixture fixture;
  final stores = <AppStore>[];

  AppStore create({
    LocalDatabase? database,
    BilimclassClient Function()? client,
  }) {
    final store = AppStore(
      database ?? db,
      bilimclassFactory: client ?? fixture.client,
      loginVault: vault,
    );
    stores.add(store);
    return store;
  }

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          Desktop.channel,
          (call) async =>
              call.method == 'appearance' ? <String, dynamic>{} : null,
        );
    temp = await Directory.systemTemp.createTemp('schoolhub-login-vault-');
    db = await LocalDatabase.open(directory: temp.path);
    backend = MemoryVault();
    vault = BilimclassLoginVault(backend: backend);
    fixture = Fixture();
  });
  tearDown(() async {
    for (final store in stores) {
      store.dispose();
    }
    stores.clear();
    await temp.delete(recursive: true);
  });

  test(
    'OS vault restores sign-in after restart; SQLite and exports contain no credentials',
    () async {
      final store = create();
      await store.init();
      await store.connectBilimclass(
        ' synthetic-student ',
        'synthetic-password',
      );
      final saved = (await vault.read())!;
      expect(saved.login, 'synthetic-student');
      expect(saved.password, 'synthetic-password');
      expect(backend.value, isNot(contains('synthetic-access')));
      expect(backend.value, isNot(contains('synthetic-chat')));
      final exported = '${temp.path}/personal.json';
      await store.exportPersonal(exported);
      final serialized =
          jsonEncode(await db.load()) + await File(exported).readAsString();
      for (final secret in [
        'synthetic-student',
        'synthetic-password',
        'synthetic-access',
        'synthetic-chat',
      ]) {
        expect(serialized, isNot(contains(secret)));
      }
      store.dispose();
      stores.remove(store);
      final restarted = create();
      await restarted.init();
      expect(restarted.bilimclassConnected, isFalse);
      fixture.requests.clear();
      await restarted.refresh();
      expect(restarted.bilimclassConnected, isTrue);
      expect(fixture.requests.first.$3, {
        'login': 'synthetic-student',
        'password': 'synthetic-password',
      });
      expect(
        backend.writes,
        1,
      ); // Re-authentication does not rewrite the secret.
      await restarted.updateTask(
        Task('personal', '', 'Read', DateTime(2026, 12, 1), personal: true),
        done: true,
      );
      await restarted.disconnectBilimclass();
      expect(await vault.read(), isNull);
      expect(restarted.diary, isNull);
      expect(restarted.isDone('personal'), isFalse);
      final privateProfile = await db.load(
        owner: LocalDatabase.personalOwner('bilimclass', saved.accountKey),
      );
      expect(privateProfile['personal']['personal']['done'], isTrue);
    },
  );

  test(
    'failed login/refresh never replaces the saved account or cached diary',
    () async {
      final store = create();
      await store.init();
      await store.connectBilimclass('original', 'original-password');
      final previous = backend.value;
      final cached = jsonEncode(await db.load());
      fixture.fail = true;
      await expectLater(
        store.connectBilimclass('other', 'never-save-this'),
        throwsA(isA<BilimclassFailure>()),
      );
      expect(backend.value, previous);
      expect(jsonEncode(await db.load()), cached);
      expect(store.bilimclassConnected, isTrue);
    },
  );

  test(
    'locked vault fails safely without plaintext fallback or cache replacement',
    () async {
      final store = create();
      await store.init();
      backend.failWrite = true;
      await expectLater(
        store.connectBilimclass('student', 'hidden-secret'),
        throwsA(
          isA<BilimclassFailure>().having(
            (e) => e.key,
            'key',
            'bilimSecureStorage',
          ),
        ),
      );
      expect(backend.value, isNull);
      expect(store.source, 'empty');
      expect((await db.load())['kv']['diary'], isNull);
      expect(
        store.errorText(const BilimclassFailure('bilimSecureStorage')),
        isNot(contains('hidden-secret')),
      );
    },
  );

  test('failed diary commit restores the previous vault entry', () async {
    final failing = FailingSnapshotDatabase(db.path);
    final store = create(database: failing);
    await store.init();
    await store.connectBilimclass('original', 'original-password');
    final previous = backend.value;
    final cached = jsonEncode(await db.load());
    fixture.user = 2;
    failing.fail = true;
    await expectLater(
      store.connectBilimclass('other', 'other-password'),
      throwsStateError,
    );
    expect(backend.value, previous);
    expect(jsonEncode(await db.load()), cached);
    expect(store.bilimclassConnected, isTrue);
  });

  test('logout does not claim deletion when the vault is locked', () async {
    final store = create();
    await store.init();
    await store.connectBilimclass('student', 'secret');
    backend.failClear = true;
    await expectLater(
      store.disconnectBilimclass(),
      throwsA(isA<BilimclassFailure>()),
    );
    expect(await vault.read(), isNotNull);
    expect(store.diary, isNotNull);
    expect(store.busy, isFalse);
    backend.failClear = false;
    await store.disconnectBilimclass();
    expect(await vault.read(), isNull);
  });

  test('cancelled network sign-in stores nothing', () async {
    fixture.gate = Completer<void>();
    final store = create();
    await store.init();
    final pending = store.connectBilimclass('student', 'secret');
    final check = expectLater(pending, throwsA(isA<BilimclassFailure>()));
    store.cancelBilimclassLogin();
    fixture.gate!.complete();
    await check;
    expect(backend.writes, 0);
    expect(store.diary, isNull);
  });

  test('saved sign-in never silently switches the cached account', () async {
    final store = create();
    await store.init();
    await store.connectBilimclass('student', 'secret');
    store.dispose();
    stores.remove(store);
    final cached = jsonEncode(await db.load());
    fixture.user = 2;
    final restarted = create();
    await restarted.init();
    await expectLater(
      restarted.refresh(),
      throwsA(
        isA<BilimclassFailure>().having(
          (e) => e.key,
          'key',
          'bilimAccountChanged',
        ),
      ),
    );
    expect(jsonEncode(await db.load()), cached);
    expect(restarted.bilimclassConnected, isFalse);
  });

  test(
    'expired live session re-authenticates once using the local vault',
    () async {
      bool expired = false;
      BilimclassClient client() => BilimclassClient(
        clock: () => DateTime(2026, 11, 28),
        transport: (uri, headers, body) async {
          if (expired && !uri.path.endsWith('/login')) {
            expired = false;
            throw const BilimclassFailure('bilimSessionExpired');
          }
          return fixture.request(uri, headers, body);
        },
      );
      final store = create(client: client);
      await store.init();
      await store.connectBilimclass('student', 'secret');
      expired = true;
      await Future<void>.delayed(const Duration(seconds: 10));
      await store.refresh();
      expect(
        fixture.requests.where((r) => r.$1.path.endsWith('/login')),
        hasLength(2),
      );
      expect(store.bilimclassConnected, isTrue);
    },
  );

  test(
    'legacy or malformed vault entries are not treated as passwords',
    () async {
      for (final raw in [
        'legacy-token',
        '{}',
        '{"type":"schoolhub.bilimclass.login","version":1,"login":3}',
      ]) {
        backend.value = raw;
        expect(await vault.read(), isNull);
      }
      await vault.clear();
      expect(backend.value, isNull);
    },
  );
}

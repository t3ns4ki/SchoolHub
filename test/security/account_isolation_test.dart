import '../support/native_stub.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolhub/core/models.dart';
import 'package:schoolhub/core/store.dart';
import 'package:schoolhub/data/bilimclass_login_vault.dart';
import 'package:schoolhub/data/database.dart';
import 'package:schoolhub/data/encrypted_vault.dart';
import 'package:schoolhub/data/desktop.dart';
import '../bilimclass_test.dart' show Fixture;
import '../bilimclass_credentials_test.dart' show MemoryVault;

class GatedVault extends EncryptedVault {
  Completer<void>? gate;
  final reached = Completer<void>();
  GatedVault(super.path, {super.keyStore}) : super(protector: _protect);
  static Future<void> _protect(String _, bool _) async {}
  @override
  Future<void> update(
    String provider,
    Set<String> roles,
    FutureOr<void> Function(Map<String, Map<String, dynamic>>) change,
  ) async {
    if (gate != null &&
        roles.contains('sessions') &&
        !roles.contains('credentials')) {
      if (!reached.isCompleted) reached.complete();
      await gate!.future;
    }
    await super.update(provider, roles, change);
  }
}

class MaintenanceFailureDatabase extends LocalDatabase {
  bool fail = false;
  MaintenanceFailureDatabase(super.path);
  @override
  Future<void> compact() async {
    if (fail) throw StateError('Synthetic maintenance failure');
    await super.compact();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late LocalDatabase db;
  late Fixture api;
  late BilimclassLoginVault vault;
  final stores = <AppStore>[];
  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(Desktop.channel, NativeStub().call);
    temp = await Directory.systemTemp.createTemp(
      'schoolhub-isolated-security-',
    );
    db = await LocalDatabase.open(directory: temp.path);
    api = Fixture();
    vault = BilimclassLoginVault(backend: MemoryVault());
  });
  tearDown(() async {
    for (final s in stores) {
      s.dispose();
    }
    stores.clear();
    await temp.delete(recursive: true);
  });
  AppStore create(LocalDatabase database, {EncryptedVault? encryptedVault}) {
    final s = AppStore(
      database,
      bilimclassFactory: api.client,
      loginVault: vault,
      encryptedVault: encryptedVault,
    );
    stores.add(s);
    return s;
  }

  test(
    'personal tasks are isolated between authenticated accounts and hidden after logout',
    () async {
      final s = create(db);
      await s.init();
      await s.connectBilimclass('fixture-a', 'fake-password-a');
      final task = Task(
        'shared-id',
        '',
        'Private task for account A',
        DateTime(2026, 12, 1),
        personal: true,
      );
      await s.updateTask(task, done: true, note: 'Private note A');
      api.user = 2;
      await s.connectBilimclass('fixture-b', 'fake-password-b');
      expect(s.tasks.any((t) => t.title == task.title), isFalse);
      expect(s.note(task.id), isEmpty);
      await s.updateTask(
        Task(
          'shared-id',
          '',
          'Private task B',
          DateTime(2026, 12, 2),
          personal: true,
        ),
        note: 'Private note B',
      );
      api.user = 1;
      await s.connectBilimclass('fixture-a', 'fake-password-a');
      expect(s.tasks.singleWhere((t) => t.id == task.id).title, task.title);
      expect(s.note(task.id), 'Private note A');
      await s.disconnectBilimclass();
      expect(s.tasks.any((t) => t.id == task.id), isFalse);
    },
  );

  test(
    'source changes withdraw account notifications and reset persisted IDs',
    () async {
      final calls = <String>[];
      final native = NativeStub();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(Desktop.channel, (call) async {
            if (call.method == 'clearNotifications') {
              calls.addAll((call.arguments['ids'] as List).cast<String>());
            }
            return native.call(call);
          });
      final s = create(db);
      await s.init();
      s.notified['synthetic-account-a-task'] = 'fake-date';
      await s.connectBilimclass('fixture-a', 'fake-password-a');
      expect(calls, contains('synthetic-account-a-task'));
      expect(s.notified, isEmpty);
      s.notified['synthetic-logout-task'] = 'fake-date';
      await s.disconnectBilimclass();
      expect(calls, contains('synthetic-logout-task'));
      expect(s.notified, isEmpty);
    },
  );

  test(
    'post-commit maintenance failure does not roll back the new vault account',
    () async {
      final database = MaintenanceFailureDatabase(db.path);
      final s = create(database);
      await s.init();
      await s.connectBilimclass('fixture-a', 'fake-password-a');
      api.user = 2;
      database.fail = true;
      await expectLater(
        s.connectBilimclass(
          'fixture-b',
          'fake-password-b',
          rememberMe: true,
          rememberPassword: true,
        ),
        throwsStateError,
      );
      expect(s.bilimclassConnected, isTrue);
      expect((await s.savedBilimclassLogin())!.accountKey, s.sourcePath);
      expect((await s.db.load())['kv']['sourcePath'], s.sourcePath);
      expect(s.sourcePath, contains(':2:'));
    },
  );

  test(
    'post-commit cleanup failure cannot keep a cleared live session running',
    () async {
      final database = MaintenanceFailureDatabase(db.path);
      final s = create(database);
      await s.init();
      await s.connectBilimclass('fixture-a', 'fake-password-a');
      database.fail = true;
      await expectLater(s.clear(), throwsStateError);
      expect(s.source, 'empty');
      expect(s.diary, isNull);
      expect(s.bilimclassConnected, isFalse);
      expect(await vault.read(), isNull);
      expect((await db.load())['kv']['diary'], isNull);
      await expectLater(s.refresh(), throwsA(isA<Exception>()));
    },
  );

  test(
    'source changes cannot race a pending authenticated refresh commit',
    () async {
      final gated = GatedVault('${temp.path}/data', keyStore: MemoryVault());
      final s = create(db, encryptedVault: gated);
      await s.init();
      await s.connectBilimclass('fixture-a', 'fake-password-a');
      await Future<void>.delayed(const Duration(seconds: 10));
      gated.gate = Completer<void>();
      final pending = s.refresh();
      await gated.reached.future;
      Object? rejected;
      try {
        await s.demo();
      } catch (e) {
        rejected = e;
      }
      gated.gate!.complete();
      await pending;
      expect(
        rejected,
        isNotNull,
        reason:
            'A source-changing action must be rejected or serialized during refresh',
      );
      expect(s.source, 'bilimclass');
      expect(
        jsonEncode((await s.db.load())['kv']['diary']),
        jsonEncode(s.diary!.toJson()),
      );
    },
  );
}

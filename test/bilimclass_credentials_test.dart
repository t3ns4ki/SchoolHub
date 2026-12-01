import 'support/kundelik_oauth_fixture.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolhub/core/store.dart';
import 'package:schoolhub/core/failures.dart';
import 'package:schoolhub/core/models.dart';
import 'package:schoolhub/data/bilimclass.dart';
import 'package:schoolhub/data/kundelik.dart';
import 'package:schoolhub/data/bilimclass_login_vault.dart';
import 'package:schoolhub/data/database.dart';
import 'package:schoolhub/data/desktop.dart';
import 'package:schoolhub/data/encrypted_vault.dart';
import 'package:schoolhub/data/workspace_database.dart';
import 'support/native_stub.dart';
import 'bilimclass_test.dart' show Fixture;
import 'kundelik_test.dart' show KundelikFixture;

class MemoryVault extends TokenVault {
  String? value;
  bool failWrite = false, failClear = false, failRead = false;
  int writes = 0;
  @override
  Future<String?> read() async {
    if (failRead) {
      throw PlatformException(code: "LOCKED", message: "synthetic-secret");
    }
    return value;
  }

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
  late MemoryVault keyBackend, legacyBackend;
  late Fixture bilim;
  late KundelikFixture kundelik;
  bool failCommit = false;
  final stores = <AppStore>[];
  AppStore create() {
    final s = AppStore(
      db,
      bilimclassFactory: bilim.client,
      kundelikFactory: kundelik.client,
      loginVault: BilimclassLoginVault(backend: legacyBackend),
      kundelikVault: KundelikLoginVault(backend: legacyBackend),
      encryptedVault: EncryptedVault(
        '${temp.path}/data',
        keyStore: keyBackend,
        protector: (path, directory) async {
          if (failCommit &&
              !directory &&
              (File(path).parent.uri.pathSegments
                          .where((s) => s.isNotEmpty)
                          .last ==
                      'bilimclass' ||
                  File(path).parent.uri.pathSegments
                          .where((s) => s.isNotEmpty)
                          .last ==
                      'kundelik')) {
            throw const VaultFailure('vaultWriteError');
          }
        },
      ),
    );
    stores.add(s);
    return s;
  }

  void retire(AppStore s) {
    s.dispose();
    stores.remove(s);
  }

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(Desktop.channel, NativeStub().call);
    temp = await Directory.systemTemp.createTemp(
      'schoolhub-encrypted-accounts-',
    );
    db = await LocalDatabase.open(directory: temp.path);
    keyBackend = MemoryVault();
    legacyBackend = MemoryVault();
    bilim = Fixture();
    kundelik = KundelikFixture();
    failCommit = false;
  });
  tearDown(() async {
    for (final s in stores) {
      s.dispose();
    }
    stores.clear();
    await temp.delete(recursive: true);
  });
  Future<void> login(
    AppStore s,
    String provider, {
    bool remember = false,
    bool password = false,
  }) => provider == 'kundelik'
      ? s.connectKundelik(
          'synthetic-student',
          'synthetic-password',
          rememberMe: remember,
          rememberPassword: password,
        )
      : s.connectBilimclass(
          'synthetic-student',
          'synthetic-password',
          rememberMe: remember,
          rememberPassword: password,
        );

  test(
    'corrupt Kundelik registration cannot block BilimClass restoration',
    () async {
      final s = create();
      await s.init();
      await login(s, 'bilimclass', remember: true);
      await s.vault!.update('kundelik', {'credentials'}, (roles) {
        roles['credentials']!['application'] = {'invalid': true};
      });
      retire(s);
      final restarted = create();
      await restarted.init();
      expect(restarted.bilimclassConnected, isTrue);
      expect(restarted.kundelikConfigured, isFalse);
      expect(restarted.securityError, 'vaultCorrupted');
    },
  );

  test(
    'official application registration is opt-in, encrypted, lockable and removable',
    () async {
      final s = create();
      await s.init();
      await s.configureKundelik(syntheticRegistration, save: true);
      expect(s.kundelikConfigured, isTrue);
      final stored = await s.vault!.read('kundelik', 'credentials');
      expect(
        stored['application']['clientSecret'],
        syntheticRegistration.clientSecret,
      );
      await for (final file in temp.list(recursive: true, followLinks: false)) {
        if (file is File) {
          final bytes = utf8.decode(
            await file.readAsBytes(),
            allowMalformed: true,
          );
          expect(bytes, isNot(contains(syntheticRegistration.clientSecret)));
        }
      }
      await s.lockStorage();
      expect(s.kundelikConfigured, isFalse);
      await s.unlockStorage();
      expect(s.kundelikConfigured, isTrue);
      await s.configureKundelik(null);
      expect(s.kundelikConfigured, isFalse);
      expect(
        (await s.vault!.read('kundelik', 'credentials'))['application'],
        isNull,
      );
      await s.configureKundelik(syntheticRegistration);
      retire(s);
      final restarted = create();
      await restarted.init();
      expect(restarted.kundelikConfigured, isFalse);
    },
  );

  for (final status in [503, 400]) {
    test(
      'Kundelik store cooldown preserves service diagnostics without repeating authentication: $status',
      () async {
        final s = create();
        await s.init();
        kundelik.reject = status;
        await expectLater(
          login(s, 'kundelik'),
          throwsA(
            isA<KundelikFailure>().having(
              (e) => e.diagnosticCode,
              'code',
              'K-AUTH-HTTP$status',
            ),
          ),
        );
        await expectLater(
          login(s, 'kundelik'),
          throwsA(
            isA<KundelikFailure>().having(
              (e) => e.key,
              'cooldown',
              status == 503 ? 'kundelikService' : 'kundelikRequestRejected',
            ),
          ),
        );
        expect(kundelik.authorizations, 1);
      },
    );
  }

  for (final provider in ['kundelik', 'bilimclass']) {
    test(
      '$provider persistence is opt-in; encrypted offline cache has no saved authentication by default',
      () async {
        final s = create();
        await s.init();
        await login(s, provider);
        expect(s.accountConnected, isTrue);
        expect(
          await (s.db as WorkspaceDatabase).savedSession(
            provider,
            s.sourcePath,
          ),
          isNull,
        );
        expect(
          await (s.db as WorkspaceDatabase).savedCredentials(
            provider,
            s.sourcePath,
          ),
          isNull,
        );
        retire(s);
        final restarted = create();
        await restarted.init();
        expect(restarted.diary, isNotNull);
        expect(restarted.accountConnected, isFalse);
        await expectLater(
          restarted.refresh(),
          throwsA(isA<SchoolLoginFailure>()),
        );
      },
    );
    test(
      '$provider restores an encrypted token without persisting or resending a password',
      () async {
        final s = create();
        await s.init();
        await login(s, provider, remember: true);
        final key = s.sourcePath;
        expect(
          await (s.db as WorkspaceDatabase).savedCredentials(provider, key),
          isNull,
        );
        final before = provider == 'kundelik'
            ? kundelik.authorizations
            : bilim.requests.where((r) => r.$1.path.endsWith('/login')).length;
        retire(s);
        final restarted = create();
        await restarted.init();
        expect(restarted.accountConnected, isTrue);
        await restarted.refresh();
        final after = provider == 'kundelik'
            ? kundelik.authorizations
            : bilim.requests.where((r) => r.$1.path.endsWith('/login')).length;
        expect(after, before);
        expect(keyBackend.writes, 1); // Only a DEK, not every refreshed token.
      },
    );
    test(
      '$provider password needs extra consent; files, OS backend and exports never contain plaintext secrets',
      () async {
        final s = create();
        await s.init();
        await login(s, provider, remember: true, password: true);
        final accountKey = s.sourcePath;
        final saved = await (s.db as WorkspaceDatabase).savedCredentials(
          provider,
          accountKey,
        );
        if (provider == 'kundelik') {
          expect(saved, isNull); // OAuth never persists a Kundelik password.
        } else {
          expect(saved!['password'], 'synthetic-password');
        }
        expect(keyBackend.value, isNot(contains('synthetic-password')));
        await s.exportPersonal('${temp.path}/export.json');
        await for (final file in temp.list(
          recursive: true,
          followLinks: false,
        )) {
          if (file is! File) continue;
          final content = utf8.decode(
            await file.readAsBytes(),
            allowMalformed: true,
          );
          for (final secret in [
            'synthetic-student',
            'synthetic-password',
            'synthetic-access',
            'synthetic-kundelik-token',
          ]) {
            expect(
              content,
              isNot(contains(secret)),
              reason: 'No plaintext secret in persisted application files',
            );
          }
        }
        await s.disconnectAccount();
        expect(
          await (s.db as WorkspaceDatabase).savedCredentials(
            provider,
            accountKey,
          ),
          isNull,
        );
        expect(
          await (s.db as WorkspaceDatabase).savedSession(provider, accountKey),
          isNull,
        );
        expect(s.diary, isNull);
      },
    );

    test(
      '$provider renews once using its supported saved credential',
      () async {
        if (provider == 'kundelik') kundelik.canRefresh = true;
        final s = create();
        await s.init();
        await login(s, provider, remember: true, password: true);
        retire(s);
        if (provider == 'kundelik') {
          kundelik.expired = 1;
        } else {
          bilim.expired = 1;
        }
        final restarted = create();
        await restarted.init();
        final before = provider == 'kundelik'
            ? kundelik.authorizations
            : bilim.requests.where((r) => r.$1.path.endsWith('/login')).length;
        await restarted.refresh();
        final after = provider == 'kundelik'
            ? kundelik.authorizations
            : bilim.requests.where((r) => r.$1.path.endsWith('/login')).length;
        expect(after, before + 1);
        expect(restarted.accountConnected, isTrue);
      },
    );
    test(
      '$provider keyring unavailable permits session-only login and rejects persistence before any provider request',
      () async {
        keyBackend.failRead = true;
        final s = create();
        await s.init();
        expect(s.canRemember, isFalse);
        await expectLater(
          login(s, provider, remember: true),
          throwsA(isA<VaultFailure>()),
        );
        expect(kundelik.requests, isEmpty);
        expect(bilim.requests, isEmpty);
        await login(s, provider);
        expect(s.accountConnected, isTrue);
        expect((await db.load())['kv']['diary'], isNull);
        retire(s);
        final restarted = create();
        await restarted.init();
        expect(restarted.diary, isNull);
      },
    );
    test(
      '$provider interrupted encrypted commit preserves previous account and authentication',
      () async {
        final s = create();
        await s.init();
        await login(s, provider, remember: true, password: true);
        final key = s.sourcePath;
        final previous = await (s.db as WorkspaceDatabase).savedCredentials(
          provider,
          key,
        );
        if (provider == 'kundelik') {
          kundelik.account = '1002';
        } else {
          bilim.user = 2;
        }
        failCommit = true;
        await expectLater(
          login(s, provider, remember: true, password: true),
          throwsA(isA<VaultFailure>()),
        );
        expect(s.sourcePath, key);
        expect(s.accountConnected, isTrue);
        expect(
          await (s.db as WorkspaceDatabase).savedCredentials(provider, key),
          previous,
        );
        failCommit = false;
        retire(s);
        final restarted = create();
        await restarted.init();
        expect(restarted.sourcePath, key);
      },
    );
    test(
      '$provider expired sessions do not authenticate silently without password consent',
      () async {
        final s = create();
        await s.init();
        await login(s, provider, remember: true);
        retire(s);
        if (provider == 'kundelik') {
          kundelik.expired = 1;
        } else {
          bilim.expired = 1;
        }
        final restarted = create();
        await restarted.init();
        final before = provider == 'kundelik'
            ? kundelik.authorizations
            : bilim.requests.where((r) => r.$1.path.endsWith('/login')).length;
        await expectLater(
          restarted.refresh(),
          throwsA(isA<SchoolLoginFailure>()),
        );
        final after = provider == 'kundelik'
            ? kundelik.authorizations
            : bilim.requests.where((r) => r.$1.path.endsWith('/login')).length;
        expect(after, before);
        expect(restarted.diary, isNotNull);
      },
    );
  }
  test(
    'provider switching, lock/unlock and logout keep both platform identities separate',
    () async {
      final s = create();
      await s.init();
      await login(s, 'kundelik', remember: true, password: true);
      final k = s.sourcePath;
      await s.updateTask(
        Task(
          'same-id',
          '',
          'Synthetic K task',
          DateTime(2026, 12, 1),
          personal: true,
        ),
        note: 'Private K',
      );
      await login(s, 'bilimclass', remember: true, password: true);
      expect(s.note('same-id'), isEmpty);
      await s.updateTask(
        Task(
          'same-id',
          '',
          'Synthetic B task',
          DateTime(2026, 12, 1),
          personal: true,
        ),
        note: 'Private B',
      );
      await s.selectPlatform('kundelik');
      expect(s.note('same-id'), 'Private K');
      expect(s.accountConnected, isTrue);
      await s.lockStorage();
      expect(s.diary, isNull);
      expect(s.personal, isEmpty);
      expect(s.accountConnected, isFalse);
      await s.unlockStorage();
      expect(s.source, 'kundelik');
      expect(s.note('same-id'), 'Private K');
      await s.disconnectAccount();
      expect(
        await (s.db as WorkspaceDatabase).savedCredentials('kundelik', k),
        isNull,
      );
      await s.selectPlatform('bilimclass');
      expect(s.note('same-id'), 'Private B');
      expect(s.accountConnected, isTrue);
      retire(s);
      final restarted = create();
      await restarted.init();
      expect(restarted.source, 'bilimclass');
      expect(restarted.note('same-id'), 'Private B');
    },
  );
  test(
    'old OS credentials migrate to verified ciphertext and the legacy slot is cleared',
    () async {
      await BilimclassLoginVault(backend: legacyBackend).saveWithCommit(
        const SavedBilimclassLogin(
          'legacy-fixture',
          'legacy-password',
          '2:1:2026',
        ),
        () async {},
      );
      final s = create();
      await s.init();
      final saved = await (s.db as WorkspaceDatabase).savedCredentials(
        'bilimclass',
        '2:1:2026',
      );
      expect(saved?['password'], 'legacy-password');
      expect(legacyBackend.value, isNull);
      expect(keyBackend.value, isNot(contains('legacy-password')));
    },
  );
  test(
    'cancellation during network login never writes credentials or replaces the diary',
    () async {
      bilim.gate = Completer<void>();
      final s = create();
      await s.init();
      final pending = login(s, 'bilimclass', remember: true, password: true);
      final check = expectLater(pending, throwsA(isA<BilimclassFailure>()));
      s.cancelBilimclassLogin();
      bilim.gate!.complete();
      await check;
      expect(s.diary, isNull);
      expect(await s.savedBilimclassLogin(), isNull);
    },
  );
  test(
    'forgotten login removes saved credentials and tokens without deleting the offline diary',
    () async {
      final s = create();
      await s.init();
      await login(s, 'bilimclass', remember: true, password: true);
      await s.forgetSavedBilimclassLogin();
      expect(await s.savedBilimclassLogin(), isNull);
      expect(s.diary, isNotNull);
      expect(
        await (s.db as WorkspaceDatabase).savedSession(
          'bilimclass',
          s.sourcePath,
        ),
        isNull,
      );
    },
  );
  test(
    'a restored Kundelik session cannot silently change its authenticated identity',
    () async {
      final s = create();
      await s.init();
      await login(s, 'bilimclass', remember: true);
      await login(s, 'kundelik', remember: true, password: true);
      final key = s.sourcePath;
      retire(s);
      kundelik.account = '1002';
      final restarted = create();
      await restarted.init();
      await expectLater(
        restarted.refresh(),
        throwsA(
          isA<SchoolLoginFailure>().having(
            (e) => e.key,
            'key',
            'kundelikAccountChanged',
          ),
        ),
      );
      expect(restarted.sourcePath, key);
      expect(restarted.diary, isNotNull);
      // The closed Kundelik client must not block the other platform.
      await restarted.selectPlatform('bilimclass');
      expect(restarted.bilimclassConnected, isTrue);
    },
  );
  test(
    'plaintext legacy school data migrates only after a complete verified encrypted copy',
    () async {
      final input =
          jsonDecode(await File('assets/demo.json').readAsString())
              as Map<String, dynamic>;
      await db.snapshot({
        'source': 'manual',
        'sourcePath': 'synthetic-import.json',
        'diary': input,
      });
      await db.personal(
        'legacy-local',
        true,
        'Synthetic private note',
        null,
        owner: 'local',
      );
      final s = create();
      await s.init();
      expect(s.diary, isNotNull);
      expect(s.note('legacy-local'), 'Synthetic private note');
      expect((await db.load())['kv']['diary'], isNull);
      expect((await db.load(owner: 'local'))['personal'], isEmpty);
      expect(await db.hasPrivateData(), isFalse);
      retire(s);
      final restarted = create();
      await restarted.init();
      expect(restarted.note('legacy-local'), 'Synthetic private note');
    },
  );
  test(
    'unavailable encryption backend preserves old migration data without showing it before unlock',
    () async {
      await db.snapshot({
        'source': 'manual',
        'sourcePath': 'synthetic-import.json',
        'diary': jsonDecode(await File('assets/demo.json').readAsString()),
      });
      keyBackend.failRead = true;
      final s = create();
      await s.init();
      expect(s.diary, isNull);
      expect(await db.hasPrivateData(), isTrue);
      keyBackend.failRead = false;
      await s.unlockStorage();
      expect(s.diary, isNotNull);
      expect(await db.hasPrivateData(), isFalse);
    },
  );
  test(
    'another window changing the active identity cannot bind an old client to the new cached account',
    () async {
      final first = create();
      await first.init();
      await login(first, 'kundelik', remember: true, password: true);
      final original = first.sourcePath;
      final second = create();
      await second.init();
      kundelik.account = '1002';
      await login(second, 'kundelik', remember: true, password: true);
      await first.selectPlatform('kundelik');
      expect(first.sourcePath, '1002');
      expect(first.sourcePath, isNot(original));
      expect(first.accountConnected, isTrue);
      await Future<void>.delayed(const Duration(seconds: 10));
      await first.refresh();
      expect(first.sourcePath, '1002');
      expect((await first.db.load())['kv']['sourcePath'], '1002');
    },
  );
}

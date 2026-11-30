import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolhub/data/desktop.dart';
import 'package:schoolhub/data/encrypted_vault.dart';

class KeyStoreFixture extends TokenVault {
  String? value;
  bool unavailable = false;
  int writes = 0;
  @override
  Future<String?> read() async {
    if (unavailable) throw StateError('synthetic-sensitive-native-error');
    return value;
  }

  @override
  Future<void> write(String token) async {
    if (unavailable) throw StateError('synthetic-sensitive-native-error');
    writes++;
    value = token;
  }

  @override
  Future<void> clear() async {
    if (unavailable) throw StateError('synthetic-sensitive-native-error');
    value = null;
  }
}

void main() {
  late Directory temp;
  late KeyStoreFixture backend;
  late EncryptedVault vault;
  bool failPointer = false, lockDuringWrite = false;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('schoolhub-cipher-fixture-');
    backend = KeyStoreFixture();
    failPointer = false;
    lockDuringWrite = false;
    vault = EncryptedVault(
      '${temp.path}/data',
      keyStore: backend,
      protector: (path, directory) async {
        if (failPointer &&
            !directory &&
            File(
                  path,
                ).parent.uri.pathSegments.where((s) => s.isNotEmpty).last ==
                'bilimclass') {
          throw const VaultFailure('vaultWriteError');
        }
        if (lockDuringWrite &&
            !directory &&
            File(path).uri.pathSegments.contains('bilimclass')) {
          lockDuringWrite = false;
          vault.lockNow();
        }
      },
    );
    await vault.unlock(create: true);
  });
  tearDown(() async {
    vault.lockNow();
    await temp.delete(recursive: true);
  });

  Future<void> save(String provider, String password) => vault.update(
    provider,
    EncryptedVault.roles,
    (values) {
      values['credentials']!.addAll({
        'accounts': {
          'synthetic-id': {'login': 'synthetic-student', 'password': password},
        },
      });
      values['sessions']!.addAll({
        'accounts': {
          'synthetic-id': {'token': 'synthetic-token'},
        },
      });
      values['cache']!.addAll({
        'name': 'Synthetic pupil',
        'marks': [7, 9],
      });
    },
  );

  test(
    'only ciphertext is persisted; the system backend contains the random key only',
    () async {
      await save('bilimclass', 'synthetic-password');
      expect(backend.value, isNot(contains('synthetic-password')));
      expect(backend.value, isNot(contains('synthetic-token')));
      final rawKey = (jsonDecode(backend.value!) as Map)['key'] as String;
      await for (final entry in temp.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entry is! File) continue;
        final text = utf8.decode(
          await entry.readAsBytes(),
          allowMalformed: true,
        );
        for (final forbidden in [
          'synthetic-password',
          'synthetic-token',
          'synthetic-student',
          'Synthetic pupil',
          rawKey,
        ]) {
          expect(
            text,
            isNot(contains(forbidden)),
            reason: entry.uri.pathSegments.last,
          );
        }
      }
      expect(
        (await vault.read('bilimclass', 'credentials'))['accounts'],
        isNotEmpty,
      );
    },
  );

  test(
    'lock releases access and unlock restores the same encrypted account without a master password',
    () async {
      await save('kundelik', 'synthetic-password');
      final native = backend.value;
      vault.lockNow();
      await expectLater(
        vault.read('kundelik', 'cache'),
        throwsA(isA<VaultFailure>()),
      );
      await vault.unlock();
      expect(
        (await vault.read('kundelik', 'cache'))['name'],
        'Synthetic pupil',
      );
      expect(backend.value, native);
    },
  );

  test(
    'all writes use fresh nonces, including repeated identical plaintext',
    () async {
      final nonces = <String>{};
      for (var i = 0; i < 5; i++) {
        await save('bilimclass', 'same-synthetic-password');
        final pointer =
            jsonDecode(
                  await File(
                    '${temp.path}/data/bilimclass/current.enc',
                  ).readAsString(),
                )
                as Map;
        expect(nonces.add(pointer['nonce'] as String), isTrue);
        for (final entry in Directory(
          '${temp.path}/data/bilimclass',
        ).listSync(recursive: true)) {
          if (entry is File && entry.path.endsWith('credentials.enc')) {
            expect(
              nonces.add(
                (jsonDecode(await entry.readAsString()) as Map)['nonce']
                    as String,
              ),
              isTrue,
            );
          }
        }
      }
    },
  );

  test(
    'tampered authenticated index is rejected without importing a profile',
    () async {
      await save('bilimclass', 'synthetic-password');
      final file = File('${temp.path}/data/bilimclass/current.enc');
      final value =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final cipher = base64Decode(value['ciphertext'] as String);
      cipher[0] ^= 1;
      value['ciphertext'] = base64Encode(cipher);
      await file.writeAsString(jsonEncode(value));
      await expectLater(
        vault.read('bilimclass', 'credentials'),
        throwsA(
          isA<VaultFailure>().having(
            (e) => e.key,
            'safe code',
            'vaultCorrupted',
          ),
        ),
      );
    },
  );

  test(
    'ciphertext copied between providers fails associated-data authentication',
    () async {
      await save('bilimclass', 'synthetic-password');
      final bytes = await File(
        '${temp.path}/data/bilimclass/current.enc',
      ).readAsBytes();
      await Directory('${temp.path}/data/kundelik').create();
      await File('${temp.path}/data/kundelik/current.enc').writeAsBytes(bytes);
      await expectLater(
        vault.read('kundelik', 'credentials'),
        throwsA(isA<VaultFailure>()),
      );
      expect(
        (await vault.read('bilimclass', 'cache'))['name'],
        'Synthetic pupil',
      );
    },
  );

  test(
    'a failure before pointer commit preserves credentials, session and cache together',
    () async {
      await save('bilimclass', 'original-synthetic-password');
      failPointer = true;
      await expectLater(
        save('bilimclass', 'replacement-synthetic-password'),
        throwsA(isA<VaultFailure>()),
      );
      failPointer = false;
      final credentials = await vault.read('bilimclass', 'credentials');
      expect(jsonEncode(credentials), contains('original-synthetic-password'));
      expect(
        jsonEncode(credentials),
        isNot(contains('replacement-synthetic-password')),
      );
    },
  );

  test(
    'locking during a pending update prevents a late secret commit',
    () async {
      await save('bilimclass', 'original-synthetic-password');
      lockDuringWrite = true;
      await expectLater(
        save('bilimclass', 'late-synthetic-password'),
        throwsA(isA<VaultFailure>()),
      );
      await vault.unlock();
      expect(
        jsonEncode(await vault.read('bilimclass', 'credentials')),
        contains('original-synthetic-password'),
      );
    },
  );

  test(
    'a missing or unavailable system key never replaces existing ciphertext with a new key',
    () async {
      await save('kundelik', 'synthetic-password');
      final previous = backend.value, writes = backend.writes;
      vault.lockNow();
      backend.value = null;
      await expectLater(
        vault.unlock(create: true),
        throwsA(isA<VaultFailure>()),
      );
      expect(backend.writes, writes);
      backend.value = previous;
      backend.unavailable = true;
      await expectLater(
        vault.unlock(create: true),
        throwsA(isA<VaultFailure>()),
      );
      expect(backend.writes, writes);
      backend.unavailable = false;
      await vault.unlock();
      expect(
        (await vault.read('kundelik', 'cache'))['name'],
        'Synthetic pupil',
      );
    },
  );
  test(
    'separate vault instances serialize read/modify/write and preserve both updates',
    () async {
      final second = EncryptedVault(
        vault.directory.path,
        keyStore: backend,
        protector: (_, _) async {},
      );
      await second.unlock();
      Future<void> increment(EncryptedVault target) =>
          target.update('local', {'cache'}, (values) async {
            final before = values['cache']!['counter'] as int? ?? 0;
            await Future<void>.delayed(const Duration(milliseconds: 5));
            values['cache']!['counter'] = before + 1;
          });
      await Future.wait([increment(vault), increment(second)]);
      expect((await vault.read('local', 'cache'))['counter'], 2);
      second.lockNow();
    },
  );
  test(
    'a linked provider directory is rejected without reading or changing its target',
    () async {
      final outside = await Directory('${temp.path}/outside').create();
      final sentinel = await File(
        '${outside.path}/sentinel',
      ).writeAsString('synthetic-original');
      await Link('${vault.directory.path}/kundelik').create(outside.path);
      await expectLater(
        vault.read('kundelik', 'cache'),
        throwsA(isA<VaultFailure>()),
      );
      await expectLater(
        save('kundelik', 'never-write-this'),
        throwsA(isA<VaultFailure>()),
      );
      expect(await sentinel.readAsString(), 'synthetic-original');
    },
    skip: Platform.isWindows
        ? 'Symlink creation requires unavailable Windows developer privileges'
        : false,
  );
  test(
    'reset deletes ciphertext and the protected key; an old instance cannot write with its stale key',
    () async {
      await save('kundelik', 'synthetic-password');
      final second = EncryptedVault(
        vault.directory.path,
        keyStore: backend,
        protector: (_, _) async {},
      );
      await second.unlock();
      await vault.reset();
      expect(backend.value, isNull);
      expect(
        await Directory('${vault.directory.path}/kundelik').exists(),
        isFalse,
      );
      await expectLater(
        second.update('local', {
          'cache',
        }, (values) => values['cache']!['stale'] = true),
        throwsA(isA<VaultFailure>()),
      );
      second.lockNow();
    },
  );
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import '../core/failures.dart';
import 'desktop.dart';
import 'safe_input.dart';

enum VaultState { unconfigured, locked, unlocked, unavailable, corrupted }

class VaultFailure extends AppFailure {
  const VaultFailure(super.key);
}

/// System stores protect this random encryption key, never account passwords.
class ProtectedKeyStore extends TokenVault {
  @override
  Future<String?> read() =>
      Desktop.channel.invokeMethod<String>('secretRead', {'slot': 'data-key'});
  @override
  Future<void> write(String token) => Desktop.channel.invokeMethod(
    'secretWrite',
    {'slot': 'data-key', 'token': token},
  );
  @override
  Future<void> clear() =>
      Desktop.channel.invokeMethod('secretClear', {'slot': 'data-key'});
}

typedef PrivatePathProtector =
    Future<void> Function(String path, bool directory);

String _vaultPath(String path) => Uri.file(
  Directory(path).absolute.path,
  windows: Platform.isWindows,
).normalizePath().toFilePath(windows: Platform.isWindows);

String _randomId() {
  final r = Random.secure();
  return List.generate(
    16,
    (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

Future<Uint8List> _encryptVault(
  Uint8List keyBytes,
  String aad,
  Map<String, dynamic> value,
) async {
  final key = SecretKeyData(keyBytes);
  try {
    final clear = Uint8List.fromList(utf8.encode(jsonEncode(value)));
    try {
      final algorithm = AesGcm.with256bits();
      final box = await algorithm.encrypt(
        clear,
        secretKey: key,
        nonce: algorithm.newNonce(),
        aad: utf8.encode(aad),
      );
      return Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'format': 'schoolhub-aead',
            'version': 1,
            'nonce': base64Encode(box.nonce),
            'ciphertext': base64Encode(box.cipherText),
            'tag': base64Encode(box.mac.bytes),
          }),
        ),
      );
    } finally {
      clear.fillRange(0, clear.length, 0);
    }
  } finally {
    key.destroy();
    keyBytes.fillRange(0, keyBytes.length, 0);
  }
}

Future<Map<String, dynamic>> _decryptVault(
  Uint8List keyBytes,
  String aad,
  Uint8List encrypted,
  int maximum,
) async {
  final key = SecretKeyData(keyBytes);
  try {
    final value = decodeBoundedJson(
      utf8.decode(encrypted),
      maximum: maximum * 2 + 4096,
      depthLimit: 8,
    );
    if (value is! Map ||
        value['format'] != 'schoolhub-aead' ||
        value['version'] != 1 ||
        value['nonce'] is! String ||
        value['ciphertext'] is! String ||
        value['tag'] is! String) {
      throw const VaultFailure('vaultCorrupted');
    }
    final nonce = base64Decode(value['nonce'] as String);
    final ciphertext = base64Decode(value['ciphertext'] as String);
    final tag = base64Decode(value['tag'] as String);
    if (nonce.length != 12 || tag.length != 16 || ciphertext.length > maximum) {
      throw const VaultFailure('vaultCorrupted');
    }
    final clear = Uint8List.fromList(
      await AesGcm.with256bits().decrypt(
        SecretBox(ciphertext, nonce: nonce, mac: Mac(tag)),
        secretKey: key,
        aad: utf8.encode(aad),
      ),
    );
    try {
      final decoded = decodeBoundedJson(utf8.decode(clear), maximum: maximum);
      if (decoded is! Map<String, dynamic>) {
        throw const VaultFailure('vaultCorrupted');
      }
      return decoded;
    } finally {
      clear.fillRange(0, clear.length, 0);
    }
  } finally {
    key.destroy();
    keyBytes.fillRange(0, keyBytes.length, 0);
  }
}

/// Authenticated, versioned local files. A generation is committed by replacing
/// one encrypted index only after every changed file has been read and verified.
/// No plaintext staging file exists. Unchanged ciphertext is copied as-is.
class EncryptedVault {
  static const providers = {'kundelik', 'bilimclass', 'local'};
  static const roles = {'credentials', 'sessions', 'cache'};
  static const maximumCache = 16 * 1024 * 1024;
  final Directory directory;
  final TokenVault keyStore;
  final PrivatePathProtector? protector;
  VaultState state = VaultState.unconfigured;
  bool? systemAvailable;
  bool cleanupPending = false;
  Uint8List? _key;
  String? _keyId;
  int _epoch = 0;
  // POSIX advisory locks can be process-scoped. Also serialize separate vault
  // instances in this isolate; the OS lock covers other SchoolHub processes.
  static final _queues = <String, Future<void>>{};
  bool get unlocked => state == VaultState.unlocked && _key != null;
  bool get hasEncryptedData => _keyId != null || state == VaultState.corrupted;
  EncryptedVault(String path, {TokenVault? keyStore, this.protector})
    : directory = Directory(_vaultPath(path)),
      keyStore = keyStore ?? ProtectedKeyStore();

  File get _metadata => File('${directory.path}/security/vault_metadata.json');
  int _limit(String role) => role == 'cache' ? maximumCache : 256 * 1024;
  String _aad(String provider, String role) =>
      'io.github.t3ns4ki.SchoolHub/vault/v1/$_keyId/$provider/$role';
  void _requireUnlocked() {
    if (!unlocked) throw const VaultFailure('vaultLocked');
  }

  void _validProvider(String provider) {
    if (!providers.contains(provider)) {
      throw const VaultFailure('vaultCorrupted');
    }
  }

  Future<T> _serial<T>(Future<T> Function() action) {
    final path = directory.path;
    final result = (_queues[path] ?? Future<void>.value()).then(
      (_) => action(),
    );
    final tail = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _queues[path] = tail;
    unawaited(
      tail.then((_) {
        if (identical(_queues[path], tail)) _queues.remove(path);
      }),
    );
    return result;
  }

  Future<void> _checkParents(String path) async {
    final root = directory.path;
    var current = Directory(_vaultPath(path));
    if (current.path != root &&
        !current.path.startsWith('$root${Platform.pathSeparator}')) {
      throw const VaultFailure('vaultCorrupted');
    }
    while (true) {
      final type = await FileSystemEntity.type(
        current.path,
        followLinks: false,
      );
      if (type != FileSystemEntityType.directory &&
          type != FileSystemEntityType.notFound) {
        throw const VaultFailure('vaultCorrupted');
      }
      if (current.path == root) break;
      current = current.parent;
    }
  }

  Future<void> _protect(String path, bool isDirectory) async {
    if (protector != null) {
      await protector!(path, isDirectory);
      return;
    }
    if (Platform.isLinux) {
      final result = await Process.run('/usr/bin/chmod', [
        isDirectory ? '700' : '600',
        path,
      ]);
      if (result.exitCode != 0) throw const VaultFailure('vaultWriteError');
    } else if (Platform.isWindows) {
      await Desktop.channel.invokeMethod('protectPrivatePath', {
        'path': path,
        'directory': isDirectory,
      });
    }
    // Android paths are inside Context.getFilesDir(), not shared/external storage.
  }

  Future<void> _privateDirectory(Directory target) async {
    await _checkParents(target.path);
    if (await FileSystemEntity.type(target.path, followLinks: false) ==
        FileSystemEntityType.link) {
      throw const VaultFailure('vaultCorrupted');
    }
    await target.create(recursive: true);
    await _protect(target.path, true);
  }

  Future<Uint8List?> _read(File file, int maximum) async {
    await _checkParents(file.parent.path);
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return null;
    if (type != FileSystemEntityType.file) {
      throw const VaultFailure('vaultCorrupted');
    }
    if ((await file.stat()).size > maximum) {
      throw const VaultFailure('vaultCorrupted');
    }
    return readBoundedBytes(file.openRead(), maximum: maximum);
  }

  Future<void> _atomic(File file, List<int> bytes, {int? epoch}) async {
    await _privateDirectory(file.parent);
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type != FileSystemEntityType.file &&
        type != FileSystemEntityType.notFound) {
      throw const VaultFailure('vaultCorrupted');
    }
    final temporary = File('${file.parent.path}/.${_randomId()}.tmp');
    await temporary.create(exclusive: true);
    bool renamed = false;
    try {
      await _protect(temporary.path, false);
      final handle = await temporary.open(mode: FileMode.writeOnly);
      try {
        await handle.writeFrom(bytes);
        await handle.flush();
      } finally {
        await handle.close();
      }
      if (epoch != null && (epoch != _epoch || !unlocked)) {
        throw const VaultFailure('vaultLocked');
      }
      await temporary.rename(file.path);
      renamed = true;
    } finally {
      if (!renamed) {
        try {
          if (await temporary.exists()) await temporary.delete();
        } catch (_) {}
      }
    }
  }

  Future<Map<String, dynamic>> _metadataValue() async {
    final bytes = await _read(_metadata, 16384);
    if (bytes == null) throw const VaultFailure('vaultCorrupted');
    final value = decodeBoundedJson(
      utf8.decode(bytes),
      maximum: 16384,
      depthLimit: 12,
    );
    if (value is! Map<String, dynamic> ||
        value['version'] != 1 ||
        value['mode'] != 'system' ||
        value['keyId'] is! String ||
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(value['keyId'] as String) ||
        value['check'] is! Map<String, dynamic>) {
      throw const VaultFailure('vaultCorrupted');
    }
    return value;
  }

  Future<T> _exclusive<T>(
    Future<T> Function() action, {
    bool checkKey = true,
  }) async {
    await _privateDirectory(directory);
    final lock = File('${directory.path}/security.lock');
    if (await FileSystemEntity.type(lock.path, followLinks: false) ==
        FileSystemEntityType.link) {
      throw const VaultFailure('vaultCorrupted');
    }
    final handle = await lock.open(mode: FileMode.append);
    bool locked = false;
    try {
      await _protect(lock.path, false);
      try {
        await handle.lock(FileLock.exclusive);
        locked = true;
      } on FileSystemException {
        throw const VaultFailure('vaultBusy');
      }
      if (checkKey) {
        _requireUnlocked();
        if ((await _metadataValue())['keyId'] != _keyId) {
          lockNow();
          throw const VaultFailure('vaultLocked');
        }
      }
      return await action();
    } finally {
      if (locked) await handle.unlock();
      await handle.close();
    }
  }

  Uint8List _keyCopy() {
    _requireUnlocked();
    return Uint8List.fromList(_key!);
  }

  Future<Uint8List> _seal(
    String provider,
    String role,
    Map<String, dynamic> value,
  ) async {
    final bytes = _keyCopy(), aad = _aad(provider, role), epoch = _epoch;
    try {
      final result = await Isolate.run(() => _encryptVault(bytes, aad, value));
      if (epoch != _epoch || !unlocked) throw const VaultFailure('vaultLocked');
      return result;
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
  }

  Future<Map<String, dynamic>> _open(
    String provider,
    String role,
    Uint8List encrypted,
    int maximum,
  ) async {
    final bytes = _keyCopy(), aad = _aad(provider, role), epoch = _epoch;
    try {
      final result = await Isolate.run(
        () => _decryptVault(bytes, aad, encrypted, maximum),
      );
      if (epoch != _epoch || !unlocked) throw const VaultFailure('vaultLocked');
      return result;
    } on VaultFailure {
      rethrow;
    } catch (_) {
      throw const VaultFailure('vaultCorrupted');
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
  }

  Future<String> _digest(List<int> value) async => (await Sha256().hash(
    value,
  )).bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  Future<void> inspect() => _serial(() async {
    if (unlocked) return;
    try {
      if (await _read(_metadata, 16384) == null) {
        state = VaultState.unconfigured;
        return;
      }
      _keyId = (await _metadataValue())['keyId'] as String;
      state = VaultState.locked;
    } catch (_) {
      state = VaultState.corrupted;
      throw const VaultFailure('vaultCorrupted');
    }
  });

  /// Never generate a replacement key for an existing encrypted vault.
  Future<void> unlock({bool create = false}) => _serial(
    () => _exclusive(() async {
      if (unlocked) return;
      final epoch = _epoch;
      Map<String, dynamic>? metadata;
      if (await _read(_metadata, 16384) != null) {
        metadata = await _metadataValue();
      }
      String? raw;
      try {
        raw = await keyStore.read().timeout(const Duration(seconds: 10));
        systemAvailable = true;
      } catch (_) {
        systemAvailable = false;
        state = VaultState.unavailable;
        throw const VaultFailure('vaultUnavailable');
      }
      if (raw == null && metadata != null) {
        state = VaultState.locked;
        throw const VaultFailure('vaultKeyMissing');
      }
      if (raw == null && !create) {
        state = VaultState.unconfigured;
        throw const VaultFailure('vaultNotConfigured');
      }
      if (raw == null) {
        // A damaged index must not cause existing ciphertext to be overwritten.
        for (final provider in providers) {
          if (await Directory('${directory.path}/$provider').exists()) {
            state = VaultState.corrupted;
            throw const VaultFailure('vaultCorrupted');
          }
        }
        final generated = await AesGcm.with256bits().newSecretKey();
        final bytes = Uint8List.fromList(await generated.extractBytes());
        final id = _randomId();
        try {
          raw = jsonEncode({
            'type': 'schoolhub.data-key',
            'version': 1,
            'keyId': id,
            'key': base64Encode(bytes),
          });
        } finally {
          bytes.fillRange(0, bytes.length, 0);
          generated.destroy();
        }
        try {
          await keyStore.write(raw);
          if (await keyStore.read() != raw) {
            throw const VaultFailure('vaultUnavailable');
          }
        } catch (_) {
          state = VaultState.unavailable;
          systemAvailable = false;
          throw const VaultFailure('vaultUnavailable');
        }
      }
      try {
        final value = decodeBoundedJson(raw, maximum: 4096, depthLimit: 6);
        if (value is! Map ||
            value['type'] != 'schoolhub.data-key' ||
            value['version'] != 1 ||
            value['keyId'] is! String ||
            !RegExp(r'^[0-9a-f]{32}$').hasMatch(value['keyId'] as String) ||
            value['key'] is! String) {
          throw const VaultFailure('vaultCorrupted');
        }
        final bytes = Uint8List.fromList(base64Decode(value['key'] as String));
        if (bytes.length != 32 ||
            (metadata != null && metadata['keyId'] != value['keyId'])) {
          bytes.fillRange(0, bytes.length, 0);
          throw const VaultFailure('vaultKeyMissing');
        }
        if (epoch != _epoch) {
          bytes.fillRange(0, bytes.length, 0);
          throw const VaultFailure('vaultLocked');
        }
        _key = bytes;
        _keyId = value['keyId'] as String;
        state = VaultState.unlocked;
        if (metadata == null) {
          final check = await _seal('security', 'check', {
            'check': 'SchoolHub local vault v1',
          });
          final next = {
            'version': 1,
            'mode': 'system',
            'keyId': _keyId,
            'check': jsonDecode(utf8.decode(check)),
          };
          await _atomic(_metadata, utf8.encode(jsonEncode(next)), epoch: epoch);
          metadata = await _metadataValue();
        }
        final check = await _open(
          'security',
          'check',
          Uint8List.fromList(utf8.encode(jsonEncode(metadata['check']))),
          1024,
        );
        if (check['check'] != 'SchoolHub local vault v1') {
          throw const VaultFailure('vaultCorrupted');
        }
      } catch (error) {
        lockNow();
        state = error is VaultFailure && error.key == 'vaultLocked'
            ? VaultState.locked
            : VaultState.corrupted;
        if (error is VaultFailure) rethrow;
        throw const VaultFailure('vaultCorrupted');
      }
    }, checkKey: false),
  );

  void lockNow() {
    _epoch++;
    _key?.fillRange(0, _key!.length, 0);
    _key = null;
    if (state == VaultState.unlocked) state = VaultState.locked;
  }

  Directory _provider(String provider) =>
      Directory('${directory.path}/$provider');
  Future<Map<String, dynamic>?> _pointer(String provider) async {
    final bytes = await _read(
      File('${_provider(provider).path}/current.enc'),
      32768,
    );
    if (bytes == null) return null;
    final pointer = await _open(provider, 'index', bytes, 16384);
    if (pointer['version'] != 1 ||
        pointer['generation'] is! String ||
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(pointer['generation'] as String) ||
        pointer['files'] is! Map<String, dynamic> ||
        (pointer['files'] as Map).keys.any((k) => !roles.contains(k))) {
      throw const VaultFailure('vaultCorrupted');
    }
    return pointer;
  }

  Future<Uint8List?> _roleBytes(
    String provider,
    String role,
    Map<String, dynamic>? pointer,
  ) async {
    if (pointer == null || !(pointer['files'] as Map).containsKey(role)) {
      return null;
    }
    final hash = (pointer['files'] as Map)[role];
    if (hash is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) {
      throw const VaultFailure('vaultCorrupted');
    }
    final generation = pointer['generation'] as String;
    final bytes = await _read(
      File('${_provider(provider).path}/$generation/$role.enc'),
      _limit(role) * 2 + 4096,
    );
    if (bytes == null || await _digest(bytes) != hash) {
      throw const VaultFailure('vaultCorrupted');
    }
    return bytes;
  }

  Future<Map<String, dynamic>> read(String provider, String role) => _serial(
    () => _exclusive(() async {
      _validProvider(provider);
      if (!roles.contains(role)) throw const VaultFailure('vaultCorrupted');
      final bytes = await _roleBytes(provider, role, await _pointer(provider));
      return bytes == null
          ? <String, dynamic>{}
          : _open(provider, role, bytes, _limit(role));
    }),
  );

  /// The callback receives only the roles it needs: updating task completion
  /// never decrypts passwords or session tokens.
  Future<void> update(
    String provider,
    Set<String> changedRoles,
    FutureOr<void> Function(Map<String, Map<String, dynamic>> values) change,
  ) => _serial(
    () => _exclusive(() async {
      _validProvider(provider);
      if (changedRoles.isEmpty || changedRoles.any((r) => !roles.contains(r))) {
        throw const VaultFailure('vaultCorrupted');
      }
      final previous = await _pointer(provider);
      final values = <String, Map<String, dynamic>>{};
      for (final role in changedRoles) {
        final bytes = await _roleBytes(provider, role, previous);
        values[role] = bytes == null
            ? {}
            : await _open(provider, role, bytes, _limit(role));
      }
      await change(values);
      final epoch = _epoch, id = _randomId();
      final folder = Directory('${_provider(provider).path}/$id');
      await _privateDirectory(_provider(provider));
      await _privateDirectory(folder);
      bool committed = false;
      try {
        final hashes = <String, String>{};
        for (final role in roles) {
          Uint8List? bytes;
          if (changedRoles.contains(role)) {
            final clear = Uint8List.fromList(
              utf8.encode(jsonEncode(values[role])),
            );
            try {
              if (clear.length > _limit(role)) {
                throw const VaultFailure('vaultTooLarge');
              }
            } finally {
              clear.fillRange(0, clear.length, 0);
            }
            bytes = await _seal(provider, role, values[role]!);
            final verified = await _open(provider, role, bytes, _limit(role));
            if (jsonEncode(verified) != jsonEncode(values[role])) {
              throw const VaultFailure('vaultCorrupted');
            }
          } else {
            bytes = await _roleBytes(provider, role, previous);
          }
          if (bytes != null) {
            await _atomic(File('${folder.path}/$role.enc'), bytes);
            final disk = await _read(
              File('${folder.path}/$role.enc'),
              _limit(role) * 2 + 4096,
            );
            if (disk == null || await _digest(disk) != await _digest(bytes)) {
              throw const VaultFailure('vaultWriteError');
            }
            hashes[role] = await _digest(bytes);
          }
        }
        if (epoch != _epoch || !unlocked) {
          throw const VaultFailure('vaultLocked');
        }
        final pointer = await _seal(provider, 'index', {
          'version': 1,
          'generation': id,
          'files': hashes,
        });
        await _atomic(
          File('${_provider(provider).path}/current.enc'),
          pointer,
          epoch: epoch,
        );
        committed = true;
      } finally {
        if (!committed && await folder.exists()) {
          await folder.delete(recursive: true);
        }
      }
      // Maintenance cannot undo a committed account or falsely trigger rollback.
      try {
        await for (final entry in _provider(
          provider,
        ).list(followLinks: false)) {
          if (entry is Directory &&
              _vaultPath(entry.path) != _vaultPath(folder.path) &&
              RegExp(r'^[0-9a-f]{32}$').hasMatch(
                entry.uri.pathSegments.where((s) => s.isNotEmpty).last,
              )) {
            await entry.delete(recursive: true);
          }
        }
        cleanupPending = false;
      } catch (_) {
        cleanupPending = true;
      }
    }),
  );

  /// Requires explicit UI confirmation. The OS key is removed first: on a
  /// backend failure existing files remain available instead of claiming erase.
  Future<void> reset() => _serial(
    () => _exclusive(() async {
      try {
        await keyStore.clear();
      } catch (_) {
        throw const VaultFailure('vaultUnavailable');
      }
      lockNow();
      for (final provider in providers) {
        final path = _provider(provider);
        if (await path.exists()) await path.delete(recursive: true);
      }
      if (await _metadata.exists()) await _metadata.delete();
      _keyId = null;
      state = VaultState.unconfigured;
    }, checkKey: false),
  );
}

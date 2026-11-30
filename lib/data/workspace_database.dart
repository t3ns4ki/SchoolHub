import 'dart:convert';
import '../core/models.dart';
import 'database.dart';
import 'encrypted_vault.dart';

/// Keeps the existing LocalDatabase contract for screens and tasks while moving
/// all private snapshots and personal records into authenticated encrypted files.
/// SQLite retains only non-confidential application settings.
class WorkspaceDatabase extends LocalDatabase {
  final LocalDatabase raw;
  final EncryptedVault vault;
  final _memory = <String, Map<String, dynamic>>{};
  final _forgetAfterUnlock = <String, Set<String>>{};
  String workspace = 'empty', identity = '';
  bool legacyPending = false;
  WorkspaceDatabase(this.raw, this.vault) : super(raw.path);
  static const _private = {
    'diary',
    'source',
    'sourcePath',
    'importedAt',
    'notified',
    'rememberSession',
    'rememberPassword',
  };
  static String providerOf(String source) =>
      source == 'kundelik' || source == 'bilimclass' ? source : 'local';
  static String _account(String source, String key) =>
      providerOf(source) == 'local' ? 'local' : key;
  static Map<String, dynamic> _map(dynamic value) {
    if (value == null) return {};
    if (value is! Map<String, dynamic>) {
      throw const VaultFailure('vaultCorrupted');
    }
    return value;
  }

  static Map<String, dynamic> _copy(Map<String, dynamic> value) =>
      jsonDecode(jsonEncode(value)) as Map<String, dynamic>;
  Future<Map<String, dynamic>> _cache(String provider) async => vault.unlocked
      ? vault.read(provider, 'cache')
      : _copy(_memory[provider] ?? {});
  Future<void> _changeCache(
    String provider,
    void Function(Map<String, dynamic>) change,
  ) async {
    if (vault.unlocked) {
      await vault.update(provider, {
        'cache',
      }, (values) => change(values['cache']!));
    } else {
      final next = _copy(_memory[provider] ?? {});
      change(next);
      _memory[provider] = next;
    }
  }

  void clearDecoded() {
    _memory.clear();
    _forgetAfterUnlock.clear();
    workspace = 'empty';
    identity = '';
  }

  @override
  Future<Map<String, dynamic>> load({String? owner}) async {
    final public = await raw.publicData();
    final actualOwner =
        owner ?? LocalDatabase.personalOwner(workspace, identity);
    final provider = actualOwner.startsWith('kundelik:')
        ? 'kundelik'
        : actualOwner.startsWith('bilimclass:')
        ? 'bilimclass'
        : 'local';
    final cache = await _cache(provider);
    final account = _account(workspace, identity);
    final record = _map(_map(cache['accounts'])[account]);
    final kv = owner == null ? _map(record['kv']) : <String, dynamic>{};
    return {
      'kv': {..._map(public['kv']), ...kv},
      'personal': _map(_map(cache['personal'])[actualOwner]),
    };
  }

  Future<void> select(String source) async {
    final provider = providerOf(source), cache = await _cache(provider);
    final active = cache['active'];
    if (active != null &&
        (active is! String || active.isEmpty || active.length > 512)) {
      throw const VaultFailure('vaultCorrupted');
    }
    final record = _map(_map(cache['accounts'])[active]);
    final kv = _map(record['kv']);
    workspace =
        kv['source'] as String? ?? (provider == 'local' ? source : 'empty');
    identity = kv['sourcePath'] as String? ?? '';
    await raw.put({'workspace': source});
  }

  @override
  Future<void> put(Map<String, dynamic> values) async {
    final public = <String, dynamic>{
      for (final e in values.entries)
        if (!_private.contains(e.key)) e.key: e.value,
    };
    if (public.isNotEmpty) await raw.put(public);
    final private = <String, dynamic>{
      for (final e in values.entries)
        if (_private.contains(e.key)) e.key: e.value,
    };
    if (private.isNotEmpty) {
      await _putFor(workspace, identity, private);
    }
  }

  Future<void> _putFor(
    String source,
    String key,
    Map<String, dynamic> values,
  ) => _changeCache(
    providerOf(source),
    (cache) => _apply(cache, source, key, values),
  );
  static void _apply(
    Map<String, dynamic> cache,
    String source,
    String key,
    Map<String, dynamic> values, {
    bool activate = false,
  }) {
    final account = _account(source, key);
    if (account.isEmpty || account.length > 512) {
      throw const VaultFailure('vaultCorrupted');
    }
    final accounts = _map(cache['accounts']);
    if (!accounts.containsKey(account) && accounts.length >= 20) {
      throw const VaultFailure('vaultTooLarge');
    }
    final record = _map(accounts[account]);
    final kv = {..._map(record['kv']), ...values};
    if (kv['diary'] != null) Diary.parse(jsonEncode(kv['diary']));
    record['kv'] = kv;
    accounts[account] = record;
    cache['accounts'] = accounts;
    cache['version'] = 1;
    if (activate) cache['active'] = account;
  }

  @override
  Future<void> snapshot(Map<String, dynamic> values) async {
    final source = values['source'] as String? ?? workspace;
    final key = values['sourcePath'] as String? ?? identity;
    await _changeCache(
      providerOf(source),
      (cache) => _apply(cache, source, key, values, activate: true),
    );
    workspace = source;
    identity = key;
    await raw.put({'workspace': source});
  }

  /// Credentials, tokens and the validated cache share one generation commit.
  Future<void> commitAccount(
    Map<String, dynamic> values, {
    required bool rememberSession,
    Map<String, dynamic>? session,
    String? login,
    String? password,
  }) async {
    final source = values['source'] as String,
        key = values['sourcePath'] as String;
    if (rememberSession && !vault.unlocked) {
      throw const VaultFailure('vaultUnavailable');
    }
    if (vault.unlocked) {
      await vault.update(source, EncryptedVault.roles, (roles) {
        _apply(roles['cache']!, source, key, {
          ...values,
          'rememberSession': rememberSession,
          'rememberPassword': password != null,
        }, activate: true);
        for (final role in ['sessions', 'credentials']) {
          final value = roles[role]!, accounts = _map(value['accounts']);
          accounts.remove(key);
          value['version'] = 1;
          if (role == 'sessions' && rememberSession && session != null) {
            accounts[key] = session;
          }
          if (role == 'credentials' &&
              rememberSession &&
              login != null &&
              password != null) {
            accounts[key] = {'login': login.trim(), 'password': password};
          }
          value['accounts'] = accounts;
        }
      });
    } else {
      await _putFor(source, key, {
        ...values,
        'rememberSession': false,
        'rememberPassword': false,
      });
      final cache = _memory[source]!;
      cache['active'] = key;
      (_forgetAfterUnlock[source] ??= {}).add(key);
    }
    workspace = source;
    identity = key;
    // A non-confidential preference is not part of the committed secret payload.
    try {
      await raw.put({'workspace': source});
    } catch (_) {}
  }

  Future<void> migrateCredentials(
    String provider,
    String key,
    String login,
    String password,
  ) async {
    await vault.update(provider, {'credentials'}, (roles) {
      final accounts = _map(roles['credentials']!['accounts']);
      accounts.putIfAbsent(key, () => {'login': login, 'password': password});
      roles['credentials']!['version'] = 1;
      roles['credentials']!['accounts'] = accounts;
    });
  }

  /// Only session data that the user chose not to remember is promoted here;
  /// passwords/tokens are never implicitly added by unlocking the OS store.
  Future<void> persistMemory() async {
    if (!vault.unlocked) throw const VaultFailure('vaultLocked');
    for (final provider in _memory.keys.toList()) {
      final memory = _copy(_memory[provider]!);
      await vault.update(provider, EncryptedVault.roles, (roles) {
        final cache = roles['cache']!;
        for (final section in ['accounts', 'personal']) {
          cache[section] = {..._map(cache[section]), ..._map(memory[section])};
        }
        if (memory.containsKey('active')) cache['active'] = memory['active'];
        for (final role in ['credentials', 'sessions']) {
          final accounts = _map(roles[role]!['accounts']);
          for (final key in _forgetAfterUnlock[provider] ?? <String>{}) {
            accounts.remove(key);
          }
          roles[role]!['accounts'] = accounts;
        }
      });
      _memory.remove(provider);
      _forgetAfterUnlock.remove(provider);
    }
  }

  Future<void> saveRefresh(
    String source,
    String key,
    Map<String, dynamic> values,
    Map<String, dynamic>? session,
  ) async {
    if (!vault.unlocked) {
      await _putFor(source, key, values);
      return;
    }
    await vault.update(source, {'cache', 'sessions'}, (roles) {
      final record = _map(_map(roles['cache']!['accounts'])[key]);
      final remembers = _map(record['kv'])['rememberSession'] == true;
      _apply(roles['cache']!, source, key, values);
      if (remembers && session != null) {
        final accounts = _map(roles['sessions']!['accounts']);
        accounts[key] = session;
        roles['sessions']!['accounts'] = accounts;
      }
    });
  }

  Future<Map<String, dynamic>?> savedSession(
    String provider,
    String key,
  ) async {
    if (!vault.unlocked) return null;
    final value = _map(
      (await vault.read(provider, 'sessions'))['accounts'],
    )[key];
    return value == null ? null : _map(value);
  }

  Future<void> forgetExpiredSession(String provider, String key) async {
    if (!vault.unlocked) return;
    await vault.update(provider, {'sessions'}, (roles) {
      _map(roles['sessions']!['accounts']).remove(key);
    });
  }

  Future<Map<String, dynamic>?> savedCredentials(
    String provider,
    String? key,
  ) async {
    if (!vault.unlocked) return null;
    key ??= (await _cache(provider))['active'] as String?;
    if (key == null) return null;
    final value = _map(
      (await vault.read(provider, 'credentials'))['accounts'],
    )[key];
    if (value == null) return null;
    final result = _map(value);
    if (result['login'] is! String ||
        result['password'] is! String ||
        (result['login'] as String).isEmpty ||
        (result['password'] as String).isEmpty) {
      throw const VaultFailure('vaultCorrupted');
    }
    return {...result, 'accountKey': key};
  }

  Future<void> forgetAuthentication(String provider, String? key) async {
    if (!vault.unlocked) throw const VaultFailure('vaultLocked');
    key ??= (await _cache(provider))['active'] as String?;
    if (key == null) return;
    final account = key;
    await vault.update(provider, EncryptedVault.roles, (roles) {
      for (final role in ['credentials', 'sessions']) {
        _map(roles[role]!['accounts']).remove(account);
      }
      final record = _map(_map(roles['cache']!['accounts'])[account]);
      final kv = _map(record['kv']);
      kv['rememberSession'] = false;
      kv['rememberPassword'] = false;
    });
  }

  Future<void> forgetAllAuthentication() async {
    if (!vault.unlocked) throw const VaultFailure('vaultLocked');
    for (final provider in ['kundelik', 'bilimclass']) {
      await vault.update(provider, EncryptedVault.roles, (roles) {
        roles['credentials']!.clear();
        roles['sessions']!.clear();
        for (final record in _map(roles['cache']!['accounts']).values) {
          final kv = _map(_map(record)['kv']);
          kv['rememberSession'] = false;
          kv['rememberPassword'] = false;
        }
      });
    }
  }

  Future<Map<String, dynamic>> providerView(String provider) async {
    final cache = await _cache(provider), key = cache['active'] as String?;
    final record = _map(_map(cache['accounts'])[key]);
    return {
      'key': key,
      'kv': _map(record['kv']),
      'personal': key == null
          ? <String, dynamic>{}
          : _map(
              _map(cache['personal'])[LocalDatabase.personalOwner(
                provider,
                key,
              )],
            ),
    };
  }

  @override
  Future<void> personal(
    String id,
    bool done,
    String note,
    Map<String, dynamic>? task, {
    String? owner,
  }) async {
    final actual = owner ?? LocalDatabase.personalOwner(workspace, identity);
    final provider = actual.startsWith('kundelik:')
        ? 'kundelik'
        : actual.startsWith('bilimclass:')
        ? 'bilimclass'
        : 'local';
    await _changeCache(provider, (cache) {
      final all = _map(cache['personal']), entries = _map(all[actual]);
      entries[id] = {'done': done, 'note': note, 'task': task};
      all[actual] = entries;
      cache['personal'] = all;
    });
  }

  @override
  Future<void> deleteTask(String id, {String? owner}) async {
    final actual = owner ?? LocalDatabase.personalOwner(workspace, identity);
    final provider = actual.startsWith('kundelik:')
        ? 'kundelik'
        : actual.startsWith('bilimclass:')
        ? 'bilimclass'
        : 'local';
    await _changeCache(
      provider,
      (cache) => _map(_map(cache['personal'])[actual]).remove(id),
    );
  }

  Future<void> disconnect(String provider, String key) async {
    if (!vault.unlocked && (vault.hasEncryptedData || legacyPending)) {
      throw const VaultFailure('vaultLocked');
    }
    if (vault.unlocked) {
      await vault.update(provider, EncryptedVault.roles, (roles) {
        _map(roles['credentials']!['accounts']).remove(key);
        _map(roles['sessions']!['accounts']).remove(key);
        _map(roles['cache']!['accounts']).remove(key);
        _map(
          roles['cache']!['personal'],
        ).remove(LocalDatabase.personalOwner(provider, key));
        final legacy = _map(roles['cache']!['legacyMigration']);
        if (_map(legacy['kv'])['sourcePath'] == key) {
          legacy['kv'] = <String, dynamic>{};
        }
        final rows = legacy['personalRows'] as List?;
        rows?.removeWhere(
          (r) => _map(r)['owner'] == LocalDatabase.personalOwner(provider, key),
        );
        if (roles['cache']!['active'] == key) roles['cache']!.remove('active');
      });
    }
    final cached = _memory[provider];
    if (cached != null) {
      _map(cached['accounts']).remove(key);
      _map(
        cached['personal'],
      ).remove(LocalDatabase.personalOwner(provider, key));
      if (cached['active'] == key) cached.remove('active');
    }
    if (workspace == provider && identity == key) {
      workspace = 'empty';
      identity = '';
    }
  }

  @override
  Future<void> clear({bool cacheOnly = false}) async {
    if (!cacheOnly) {
      if (vault.hasEncryptedData) await vault.reset();
      _memory.clear();
      _forgetAfterUnlock.clear();
      await raw.clear();
    } else {
      final provider = providerOf(workspace),
          account = _account(workspace, identity);
      await _changeCache(provider, (cache) {
        cache.remove('legacyMigration');
        _map(cache['accounts']).remove(account);
        final all = _map(cache['personal']);
        for (final entry in all.values) {
          _map(entry).removeWhere((_, v) => _map(v)['task'] == null);
        }
        cache['personal'] = all;
        if (cache['active'] == account) cache.remove('active');
      });
    }
    workspace = 'empty';
    identity = '';
  }

  @override
  Future<void> compact() => raw.compact();

  /// Copies all owners, verifies new ciphertext and only then erases the old
  /// private rows. Retrying an interrupted migration is idempotent.
  Future<void> migrateLegacy() async {
    legacyPending = await raw.hasPrivateData();
    if (!legacyPending || !vault.unlocked) return;
    final old = await raw.privateMigrationData(), kv = _map(old['kv']);
    final source = kv['source'] as String? ?? 'empty',
        key = kv['sourcePath'] as String? ?? '';
    final rows = old['personalRows'] as List;
    for (final provider in EncryptedVault.providers) {
      final chosen = rows.where((r) {
        final owner = (r as Map)['owner'] as String;
        return provider == 'local'
            ? owner == 'local'
            : owner.startsWith('$provider:');
      });
      if (chosen.isEmpty && providerOf(source) != provider) continue;
      await vault.update(provider, {'cache'}, (roles) {
        final cache = roles['cache']!;
        final previous = _map(_map(cache['accounts'])[_account(source, key)]);
        if (providerOf(source) == provider &&
            kv['diary'] != null &&
            previous.isEmpty) {
          _apply(cache, source, key, {
            for (final e in kv.entries)
              if (_private.contains(e.key)) e.key: e.value,
          }, activate: true);
        }
        // Preserve an interrupted migration's older copy without overwriting
        // newer edits already committed to the encrypted workspace.
        cache['legacyMigration'] = {
          'kv': providerOf(source) == provider
              ? {
                  for (final e in kv.entries)
                    if (_private.contains(e.key)) e.key: e.value,
                }
              : <String, dynamic>{},
          'personalRows': chosen.toList(),
        };
        final all = _map(cache['personal']);
        for (final raw in chosen) {
          final row = _map(raw), owner = row['owner'] as String;
          final items = _map(all[owner]);
          items.putIfAbsent(
            row['id'] as String,
            () => {
              'done': row['done'],
              'note': row['note'],
              'task': row['task'],
            },
          );
          all[owner] = items;
        }
        cache['personal'] = all;
      });
      final verified = await _cache(provider);
      final expected = {
        'kv': providerOf(source) == provider
            ? {
                for (final e in kv.entries)
                  if (_private.contains(e.key)) e.key: e.value,
              }
            : <String, dynamic>{},
        'personalRows': chosen.toList(),
      };
      if (jsonEncode(verified['legacyMigration']) != jsonEncode(expected)) {
        throw const VaultFailure('vaultMigrationError');
      }
      for (final raw in chosen) {
        final row = _map(raw);
        if (!_map(
          _map(verified['personal'])[row['owner']],
        ).containsKey(row['id'])) {
          throw const VaultFailure('vaultMigrationError');
        }
      }
    }
    await select(source);
    await raw.clearMigratedPrivateData();
    legacyPending = false;
    await raw.compact();
  }
}

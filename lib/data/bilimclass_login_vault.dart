import 'dart:convert';
import 'safe_input.dart';

import 'bilimclass.dart';
import 'kundelik.dart';
import 'desktop.dart';

class SavedBilimclassLogin {
  final String login, password, accountKey;
  const SavedBilimclassLogin(this.login, this.password, this.accountKey);
}

/// Uses the OS vault only. Credentials never enter the diary database/export.
class BilimclassLoginVault {
  final TokenVault _backend;
  final String provider;
  BilimclassLoginVault({TokenVault? backend, this.provider = 'bilimclass'})
    : _backend = backend ?? TokenVault();

  Future<T> _secure<T>(Future<T> Function() action) async {
    try {
      return await action();
    } catch (_) {
      // Native exceptions or malformed values must never expose a secret.
      if (provider == 'kundelik') {
        throw const KundelikFailure('kundelikSecureStorage');
      }
      throw const BilimclassFailure('bilimSecureStorage');
    }
  }

  Future<SavedBilimclassLogin?> read() async {
    final raw = await _secure(
      () => _backend.read().timeout(const Duration(seconds: 15)),
    );
    if (raw == null) return null;
    try {
      final value = decodeBoundedJson(raw, maximum: 16384, depthLimit: 8);
      if (value is! Map ||
          value['type'] != 'schoolhub.$provider.login' ||
          value['version'] != 1 ||
          value['login'] is! String ||
          value['password'] is! String ||
          value['accountKey'] is! String ||
          (value['login'] as String).trim().isEmpty ||
          (value['password'] as String).isEmpty ||
          (value['accountKey'] as String).isEmpty) {
        return null;
      }
      return SavedBilimclassLogin(
        value['login'] as String,
        value['password'] as String,
        value['accountKey'] as String,
      );
    } on FormatException {
      // Ignore a legacy token: it is not a saved login for this provider.
      return null;
    }
  }

  Future<void> clear() => _secure(_backend.clear);

  /// Restore the previous vault entry if committing the validated diary fails.
  Future<void> saveWithCommit(
    SavedBilimclassLogin login,
    Future<void> Function() commit,
  ) async {
    final previous = await _secure(
      () => _backend.read().timeout(const Duration(seconds: 15)),
    );
    final encoded = jsonEncode({
      'type': 'schoolhub.$provider.login',
      'version': 1,
      'login': login.login.trim(),
      'password': login.password,
      'accountKey': login.accountKey,
    });
    await _secure(() => _backend.write(encoded));
    try {
      await commit();
    } catch (_) {
      if (previous == null) {
        await clear();
      } else {
        await _secure(() => _backend.write(previous));
      }
      rethrow;
    }
  }
}

/// Shares the system vault, with a separate type tag to prevent cross-provider autofill.
class KundelikLoginVault extends BilimclassLoginVault {
  KundelikLoginVault({super.backend}) : super(provider: 'kundelik');
}

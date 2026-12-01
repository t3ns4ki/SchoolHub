import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../data/database.dart';
import '../data/encrypted_vault.dart';
import '../data/workspace_database.dart';
import '../data/desktop.dart';
import '../data/bilimclass.dart';
import '../data/kundelik.dart';
import '../data/kundelik_oauth.dart';
import '../data/source.dart';
import '../data/bilimclass_login_vault.dart';
import 'calculator.dart';
import 'app_info.dart';
import 'bug_report.dart';
import 'models.dart';
import 'strings.dart';
import 'failures.dart';
import '../data/safe_input.dart';

class AppStore extends ChangeNotifier with WidgetsBindingObserver {
  LocalDatabase db;
  final EncryptedVault? _providedVault;
  EncryptedVault? vault;
  WorkspaceDatabase get _workspace => db as WorkspaceDatabase;
  final _clients = <String, DiaryAccountClient>{};
  final platformAccounts = <String, Diary>{};
  String lastProvider = 'kundelik';
  String? securityError;
  String supportEmail = AppInfo.supportEmail;
  bool get canRemember => vault?.unlocked == true;
  bool get vaultLocked => vault?.hasEncryptedData == true && !canRemember;
  bool connectedTo(String provider) =>
      _clients[provider]?.authenticated ?? false;
  DiaryAccountClient? get _accountClient => _clients[source];
  set _accountClient(DiaryAccountClient? value) {
    if (value == null) {
      _clients.remove(source);
    } else {
      _clients[source] = value;
    }
  }

  Diary? diary;
  String source = 'empty', language = 'ru', theme = 'system', sourcePath = '';
  String design = 'materialYou';
  bool reduceTransparency = false;
  String backgroundPath = '', glassEffect = 'blur';
  double backgroundBlur = 18;
  int seed = 0xff486b45, syncMinutes = 0;
  bool animations = true,
      notifications = false,
      compact = false,
      portalAccent = false,
      busy = false;
  DateTime? importedAt;
  GradePolicy policy = GradePolicy();
  List<String> widgets = ['next', 'schedule', 'recent', 'tasks', 'upcoming'];
  Set<String> hidden = {};
  Map<String, dynamic> personal = {};
  Map<String, dynamic> notified = {};
  int? desktopAccent;
  bool? desktopDark;
  int? androidSdk;
  Timer? _timer;
  Future<void>? _notificationWork;
  bool _ticking = false, _clearing = false;
  int _settingsWriters = 0;
  Completer<void>? _settingsIdle;
  DateTime _lastRefreshAttempt = DateTime.fromMillisecondsSinceEpoch(0);
  final BilimclassClient Function() _bilimclassFactory;
  DiaryAccountClient? _connecting;
  late final KundelikClient Function() _kundelikFactory;
  KundelikRegistration? _kundelikRegistration;
  bool get kundelikConfigured => _kundelikRegistration != null;
  final KundelikLoginVault _kundelikVault;
  final BilimclassLoginVault _loginVault;
  bool _committingLogin = false;
  int _accountAttempt = 0;
  bool get canCancelBilimclassLogin => !_committingLogin;
  bool _disposed = false;
  String? syncError;
  SchoolLoginFailure? _syncFailure;
  String? get syncErrorText => syncError == null
      ? null
      : _syncFailure?.key == syncError
      ? errorText(_syncFailure!)
      : t(syncError!);
  KundelikFailure? _kundelikCooldownFailure;
  final _providerRetryAfter = <String, DateTime>{};
  bool get onlineSource => source == 'bilimclass' || source == 'kundelik';
  bool get accountConnected => _accountClient?.authenticated ?? false;
  bool get kundelikConnected => source == 'kundelik' && accountConnected;
  bool get canCancelKundelikLogin => !_committingLogin;
  BilimclassLoginVault _vaultFor(String provider) =>
      provider == 'kundelik' ? _kundelikVault : _loginVault;
  SchoolLoginFailure _providerFailure(String provider, String suffix) =>
      provider == 'kundelik'
      ? KundelikFailure('kundelik$suffix')
      : BilimclassFailure('bilim$suffix');
  void _checkProviderCooldown(String provider) {
    final until = _providerRetryAfter[provider];
    if (until != null && DateTime.now().isBefore(until)) {
      final prior = _kundelikCooldownFailure;
      if (provider == 'kundelik' &&
          prior != null &&
          const {
            'kundelikService',
            'kundelikRateLimited',
            'kundelikEndpoint',
            'kundelikRequestRejected',
            'kundelikResponse',
          }.contains(prior.key)) {
        throw KundelikFailure(
          prior.key,
          retryAfter: until.difference(DateTime.now()),
          httpStatus: prior.httpStatus,
          operation: prior.operation,
          apiProblem: prior.apiProblem,
        );
      }
      throw _providerFailure(provider, 'RateLimited');
    }
  }

  void _recordProviderFailure(Object error, String provider) {
    if (error is! SchoolLoginFailure) return;
    final suffix = error.key.replaceFirst(
      provider == 'kundelik' ? 'kundelik' : 'bilim',
      '',
    );
    final delay =
        error.retryAfter ??
        switch (suffix) {
          'BadLogin' => const Duration(seconds: 5),
          'Network' || 'Service' || 'Forbidden' => const Duration(seconds: 30),
          'Response' ||
          'Upgrade' ||
          'Endpoint' ||
          'RequestRejected' => const Duration(minutes: 1),
          _ => null,
        };
    if (delay == null) return;
    final next = DateTime.now().add(delay);
    if (_providerRetryAfter[provider] == null ||
        next.isAfter(_providerRetryAfter[provider]!)) {
      _providerRetryAfter[provider] = next;
      if (error is KundelikFailure) _kundelikCooldownFailure = error;
    }
  }

  bool get bilimclassConnected => source == 'bilimclass' && accountConnected;
  AppStore(
    this.db, {
    BilimclassClient Function()? bilimclassFactory,
    BilimclassLoginVault? loginVault,
    KundelikClient Function()? kundelikFactory,
    KundelikLoginVault? kundelikVault,
    EncryptedVault? encryptedVault,
  }) : _providedVault = encryptedVault,
       _bilimclassFactory = bilimclassFactory ?? BilimclassClient.new,
       _loginVault = loginVault ?? BilimclassLoginVault(),
       _kundelikVault = kundelikVault ?? KundelikLoginVault() {
    _kundelikFactory =
        kundelikFactory ??
        () => KundelikClient(
          registration: _kundelikRegistration,
          oauthFlow: KundelikOAuthFlow(Desktop.open),
        );
  }

  Future<void> _loadKundelikRegistration() async {
    if (!canRemember) return;
    final saved = (await vault!.read('kundelik', 'credentials'))['application'];
    if (saved != null) {
      _kundelikRegistration = KundelikRegistration.fromJson(
        Map<String, dynamic>.from(saved as Map),
      );
    }
  }

  Future<void> configureKundelik(
    KundelikRegistration? config, {
    bool save = false,
  }) async {
    if (busy) throw const VaultFailure('vaultBusy');
    config?.validate();
    if (save && !canRemember) throw const VaultFailure('vaultUnavailable');
    if (config == null && vaultLocked) throw const VaultFailure('vaultLocked');
    busy = true;
    notifyListeners();
    try {
      if (canRemember) {
        await vault!.update('kundelik', {'credentials'}, (roles) {
          roles['credentials']!.remove('application');
          if (save && config != null) {
            roles['credentials']!['application'] = config.toJson();
          }
        });
        final verified = (await vault!.read(
          'kundelik',
          'credentials',
        ))['application'];
        if (jsonEncode(verified) !=
            jsonEncode(save ? config?.toJson() : null)) {
          throw const VaultFailure('vaultMigrationError');
        }
      }
      _clients.remove('kundelik')?.close();
      _kundelikRegistration = config;
      _providerRetryAfter.remove('kundelik');
      _kundelikCooldownFailure = null;
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<SavedBilimclassLogin?> _savedLogin(String provider) async {
    final saved = await _workspace.savedCredentials(provider, null);
    return saved == null
        ? null
        : SavedBilimclassLogin(
            saved['login'] as String,
            saved['password'] as String,
            saved['accountKey'] as String,
          );
  }

  Future<(bool, bool)> persistenceChoices(String provider) async {
    if (db is! WorkspaceDatabase || !canRemember) return (false, false);
    final view = await _workspace.providerView(provider),
        kv = view['kv'] as Map;
    return (kv['rememberSession'] == true, kv['rememberPassword'] == true);
  }

  Future<SavedBilimclassLogin?> savedBilimclassLogin() =>
      _savedLogin('bilimclass');
  Future<SavedBilimclassLogin?> savedKundelikLogin() => _savedLogin('kundelik');
  Future<void> forgetSavedKundelikLogin() => _forgetLogin('kundelik');
  Future<void> forgetSavedBilimclassLogin() => _forgetLogin('bilimclass');
  Future<void> _forgetLogin(String provider) async {
    if (busy) throw const VaultFailure('vaultBusy');
    busy = true;
    notifyListeners();
    try {
      await _workspace.forgetAuthentication(provider, null);
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _prepareStorage() async {
    final raw = db;
    vault =
        _providedVault ??
        EncryptedVault(
          await Desktop.vaultDirectory('${File(raw.path).parent.path}/data'),
        );
    db = WorkspaceDatabase(raw, vault!);
    _workspace.legacyPending = await raw.hasPrivateData();
    try {
      await vault!.inspect();
      await vault!.unlock(create: true);
      await _workspace.migrateLegacy();
      await _migrateLegacyCredentials();
    } catch (error) {
      securityError = error is VaultFailure ? error.key : 'vaultUnavailable';
    }
    final public = (await raw.publicData())['kv'] as Map;
    lastProvider = public['lastProvider'] == 'bilimclass'
        ? 'bilimclass'
        : 'kundelik';
    try {
      await _workspace.select(public['workspace'] as String? ?? 'empty');
    } catch (_) {
      securityError = 'vaultCorrupted';
      vault!.lockNow();
      _workspace.clearDecoded();
    }
  }

  Future<void> _migrateLegacyCredentials() async {
    // Legacy entries were already explicitly saved by older SchoolHub versions.
    // Keep the old OS entry until the encrypted replacement is read back.
    for (final provider in ['kundelik', 'bilimclass']) {
      final legacy = _vaultFor(provider);
      final saved = await legacy.read();
      if (saved == null) continue;
      await _workspace.migrateCredentials(
        provider,
        saved.accountKey,
        saved.login,
        saved.password,
      );
      final verified = await _workspace.savedCredentials(
        provider,
        saved.accountKey,
      );
      if (verified?['login'] != saved.login ||
          verified?['password'] != saved.password) {
        throw const VaultFailure('vaultMigrationError');
      }
      await legacy.clear();
    }
  }

  Future<void> _restoreProviders() async {
    try {
      await _loadKundelikRegistration();
    } catch (_) {
      // A corrupt Kundelik registration must not prevent BilimClass restoration.
      _kundelikRegistration = null;
      securityError = 'vaultCorrupted';
    }
    platformAccounts.clear();
    for (final provider in ['kundelik', 'bilimclass']) {
      Map<String, dynamic> view;
      try {
        view = await _workspace.providerView(provider);
      } catch (_) {
        securityError = 'vaultCorrupted';
        continue;
      }
      final kv = view['kv'] as Map;
      if (kv['diary'] != null) {
        platformAccounts[provider] = Diary.parse(jsonEncode(kv['diary']));
      }
      final key = view['key'] as String?;
      final existing = _clients[provider];
      if (key != null &&
          existing?.authenticated == true &&
          existing!.accountKey == key) {
        continue;
      }
      _clients.remove(provider)?.close();
      if (key == null) continue;
      Map<String, dynamic>? saved;
      try {
        saved = await _workspace.savedSession(provider, key);
      } catch (_) {
        securityError = 'vaultCorrupted';
        continue;
      }
      if (saved == null) continue;
      final candidate = provider == 'kundelik'
          ? _kundelikFactory()
          : _bilimclassFactory();
      try {
        candidate.restoreSession(saved);
        if (candidate.accountKey != key) {
          throw const VaultFailure('vaultCorrupted');
        }
        _clients[provider] = candidate;
      } catch (error) {
        candidate.close();
        if (error is! KundelikFailure ||
            !{
              'kundelikRegistrationRequired',
              'kundelikSessionUpgrade',
              'kundelikScopeDenied',
            }.contains(error.key)) {
          securityError = 'vaultCorrupted';
        }
      }
    }
  }

  void _loadView(Map<String, dynamic> data) {
    final kv = data['kv'] as Map;
    diary = kv['diary'] == null ? null : Diary.parse(jsonEncode(kv['diary']));
    source = kv['source'] as String? ?? 'empty';
    sourcePath = kv['sourcePath'] as String? ?? '';
    importedAt = DateTime.tryParse(kv['importedAt'] as String? ?? '');
    personal = Map<String, dynamic>.from(data['personal'] as Map);
    notified = Map<String, dynamic>.from(kv['notified'] as Map? ?? {});
    syncError = null;
    _syncFailure = null;
  }

  Future<void> rememberPlatform(String provider) async {
    if (!{'kundelik', 'bilimclass'}.contains(provider)) {
      throw const VaultFailure('vaultCorrupted');
    }
    lastProvider = provider;
    if (db is WorkspaceDatabase) {
      await _workspace.raw.put({'lastProvider': provider});
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> selectPlatform(String provider) async {
    if (!{'kundelik', 'bilimclass'}.contains(provider)) {
      throw const VaultFailure('vaultCorrupted');
    }
    if (busy) throw const VaultFailure('vaultBusy');
    busy = true;
    notifyListeners();
    try {
      await _clearNotifications();
      await _workspace.select(provider);
      lastProvider = provider;
      await _workspace.raw.put({'lastProvider': provider});
      await _restoreProviders();
      _loadView(await db.load());
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> unlockStorage() async {
    if (busy) throw const VaultFailure('vaultBusy');
    busy = true;
    notifyListeners();
    try {
      await vault!.unlock(create: true);
      await _workspace.migrateLegacy();
      await _migrateLegacyCredentials();
      await _workspace.persistMemory();
      final public = (await _workspace.raw.publicData())['kv'] as Map;
      await _workspace.select(
        source == 'empty'
            ? public['workspace'] as String? ?? lastProvider
            : source,
      );
      await _restoreProviders();
      _loadView(await db.load());
      await _retireLegacyDocuments();
      securityError = null;
    } catch (error) {
      securityError = error is VaultFailure ? error.key : 'vaultUnavailable';
      rethrow;
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> lockStorage() async {
    if (busy) throw const VaultFailure('vaultBusy');
    busy = true;
    notifyListeners();
    try {
      await _clearNotifications();
      cancelBilimclassLogin();
      for (final client in _clients.values) {
        client.close();
      }
      _clients.clear();
      platformAccounts.clear();
      vault!.lockNow();
      _kundelikRegistration = null;
      _workspace.clearDecoded();
      diary = null;
      personal = {};
      notified = {};
      source = 'empty';
      sourcePath = '';
      importedAt = null;
      syncError = null;
      _syncFailure = null;
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> forgetAllSavedAuthentication() async {
    if (busy) throw const VaultFailure('vaultBusy');
    busy = true;
    notifyListeners();
    try {
      await _workspace.forgetAllAuthentication();
      _kundelikRegistration = null;
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  String errorText(Object error) {
    if (error is KundelikFailure && error.diagnosticCode != null) {
      return '${t(error.key)}\n${t('kundelikDiagnosticCode')}: ${error.diagnosticCode}';
    }
    if (error is AppFailure) return t(error.key);
    if (error is FormatException) return t('invalidData');
    if (error is FileSystemException) return t('localFileError');
    if (error is TimeoutException) return t('operationTimeout');
    if (Platform.isAndroid && error is PlatformException) {
      final key = switch (error.code) {
        'FILE_ACCESS' || 'FILE_PICKER' => 'androidFileAccess',
        'FILE_WRITE' => 'androidFileWrite',
        'NOTIFICATION_PERMISSION_DENIED' => 'androidNotifications',
        'STORAGE' || 'DATABASE' => 'androidStorage',
        'SECRET_ERROR' => 'androidSecret',
        _ => null,
      };
      if (key != null) return t(key);
    }
    return t('operationFailed');
  }

  String t(String key) => translate(key, language);
  List<Task> get tasks => [
    ...?diary?.tasks,
    ...personal.values
        .where((v) => v['task'] != null)
        .map(
          (v) => Task.personalFromJson(
            Map<String, dynamic>.from(v['task'] as Map),
          ),
        ),
  ]..sort((a, b) => a.due.compareTo(b.due));
  bool isDone(String id) => personal[id]?['done'] == true;
  String note(String id) => personal[id]?['note'] as String? ?? '';
  Future<void> init() async {
    await _prepareStorage();
    final data = await db.load();
    final kv = data['kv'] as Map;
    if (kv['diary'] != null) {
      diary = Diary.parse(jsonEncode(kv['diary']));
    }
    source = kv['source'] as String? ?? 'empty';
    sourcePath = kv['sourcePath'] as String? ?? '';
    importedAt = DateTime.tryParse(kv['importedAt'] as String? ?? '');
    personal = Map<String, dynamic>.from(data['personal'] as Map);
    notified = Map<String, dynamic>.from(kv['notified'] as Map? ?? {});
    final settings = kv['settings'] as Map? ?? {};
    final recipient = settings['supportEmail'];
    if (recipient is String && validSupportEmail(recipient)) {
      supportEmail = recipient;
    }
    language = settings['language'] as String? ?? 'ru';
    theme = settings['theme'] as String? ?? 'system';
    design = settings['design'] == 'liquidGlass'
        ? 'liquidGlass'
        : 'materialYou';
    reduceTransparency = settings['reduceTransparency'] as bool? ?? false;
    backgroundPath = settings['backgroundPath'] as String? ?? '';
    glassEffect = settings['glassEffect'] == 'liquid' ? 'liquid' : 'blur';
    backgroundBlur =
        (settings['backgroundBlur'] as num?)?.toDouble().clamp(5, 40) ?? 18;
    seed = settings['seed'] as int? ?? seed;
    syncMinutes = settings['syncMinutes'] as int? ?? 0;
    animations = settings['animations'] as bool? ?? true;
    notifications = settings['notifications'] as bool? ?? false;
    compact = settings['compact'] as bool? ?? false;
    portalAccent = settings['portalAccent'] as bool? ?? false;
    final order = (settings['widgets'] as List?)?.cast<String>();
    if (order != null &&
        order.length == widgets.length &&
        order.toSet().containsAll(widgets)) {
      widgets = order;
    }
    hidden = (settings['hidden'] as List? ?? []).cast<String>().toSet();
    try {
      policy = GradePolicy(
        weights:
            (settings['weights'] as List?)
                ?.map((n) => (n as num).toDouble())
                .toList() ??
            [25, 25, 50],
        thresholds:
            (settings['thresholds'] as List?)
                ?.map((n) => (n as num).toDouble())
                .toList() ??
            [40, 65, 85],
      );
    } catch (_) {
      policy = GradePolicy();
    }
    try {
      await _retireLegacyDocuments();
    } catch (_) {
      securityError = 'vaultMigrationError';
    }
    await _restoreProviders();
    WidgetsBinding.instance.addObserver(this);
    await readAppearance();
    Desktop.channel.setMethodCallHandler((call) async {
      if (call.method == 'appearanceChanged') {
        await readAppearance();
      }
    });
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => _tick());
    notifyListeners();
  }

  Future<void> _retireLegacyDocuments() async {
    if (!Platform.isAndroid ||
        !canRemember ||
        source != 'manual' ||
        diary == null) {
      return;
    }
    final original = await Desktop.documentSource(sourcePath);
    if (Uri.tryParse(original)?.scheme != 'content') return;
    // The verified encrypted snapshot exists before retiring old plaintext copies.
    await db.put({'sourcePath': original});
    sourcePath = original;
    await Desktop.activateDocument(original);
  }

  Future<void> readAppearance() async {
    try {
      final a = await Desktop.appearance();
      desktopDark = a['dark'] as bool?;
      androidSdk = a['sdkInt'] as int?;
      desktopAccent = a['accent'] as int?;
      notifyListeners();
    } on PlatformException {
      /* Optional portal: local palette remains available. */
    }
  }

  Future<void> persistSettings() async {
    if (_clearing) throw const BilimclassFailure('bilimBusy');
    if (_settingsWriters++ == 0) _settingsIdle = Completer<void>();
    try {
      await db.put({
        'settings': {
          'supportEmail': supportEmail,
          'language': language,
          'theme': theme,
          'design': design,
          'reduceTransparency': reduceTransparency,
          'backgroundPath': backgroundPath,
          'glassEffect': glassEffect,
          'backgroundBlur': backgroundBlur,
          'seed': seed,
          'syncMinutes': syncMinutes,
          'animations': animations,
          'notifications': notifications,
          'compact': compact,
          'portalAccent': portalAccent,
          'widgets': widgets,
          'hidden': hidden.toList(),
          'weights': policy.weights,
          'thresholds': policy.thresholds,
        },
      });
      if (!_disposed) notifyListeners();
    } finally {
      if (--_settingsWriters == 0) {
        _settingsIdle?.complete();
        _settingsIdle = null;
      }
    }
  }

  Future<void> setSupportEmail(String email) async {
    if (!validSupportEmail(email)) throw const AppFailure('bugConfigInvalid');
    final before = supportEmail;
    supportEmail = email;
    try {
      await persistSettings();
    } catch (_) {
      supportEmail = before;
      rethrow;
    }
  }

  void previewBackgroundBlur(double value) {
    backgroundBlur = value.clamp(5, 40);
    notifyListeners();
  }

  Future<void> setBackground(String path) async {
    if (busy) throw const BilimclassFailure('bilimBusy');
    busy = true;
    notifyListeners();
    try {
      await _setBackground(path);
    } finally {
      try {
        await Desktop.discardSelection(path);
      } finally {
        busy = false;
        if (!_disposed) notifyListeners();
      }
    }
  }

  Future<void> _setBackground(String path) async {
    final source = File(path);
    if (await source.length() > 20 * 1024 * 1024) {
      throw const InputFailure('backgroundTooLarge');
    }
    final bytes = await readBoundedFile(source, maximum: 20 * 1024 * 1024);
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? image;
    late final List<int> png;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      if (descriptor.width * descriptor.height > 32 * 1024 * 1024 ||
          descriptor.width > 8192 ||
          descriptor.height > 8192) {
        throw const InputFailure('backgroundTooLarge');
      }
      codec = await descriptor.instantiateCodec(
        targetWidth: descriptor.width > 2048 ? 2048 : descriptor.width,
      );
      image = (await codec.getNextFrame()).image;
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw const InputFailure('invalidBackground');
      png = data.buffer.asUint8List();
    } finally {
      image?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
    final folder = Directory('${File(db.path).parent.path}/backgrounds');
    await folder.create(recursive: true);
    final file = File(
      '${folder.path}/schoolhub-bg-${DateTime.now().microsecondsSinceEpoch}.png',
    );
    await file.writeAsBytes(png, flush: true);
    final previous = backgroundPath;
    backgroundPath = file.path;
    try {
      await persistSettings();
    } catch (_) {
      backgroundPath = previous;
      await file.delete();
      rethrow;
    }
    await _removeOwnedBackground(previous);
  }

  Future<void> clearBackground() async {
    if (busy) throw const BilimclassFailure('bilimBusy');
    busy = true;
    notifyListeners();
    try {
      await _clearBackground();
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _clearBackground() async {
    final previous = backgroundPath;
    backgroundPath = '';
    try {
      await persistSettings();
    } catch (_) {
      backgroundPath = previous;
      rethrow;
    }
    await _removeOwnedBackground(previous);
  }

  Future<void> _removeOwnedBackground(String path) async {
    if (path.isEmpty) return;
    final folder = Directory(
      '${File(db.path).parent.path}/backgrounds',
    ).absolute.path;
    final file = File(path).absolute;
    if (file.parent.path == folder &&
        file.uri.pathSegments.last.startsWith('schoolhub-bg-')) {
      if (await file.exists()) await file.delete();
    }
  }

  Future<void> _removeAllOwnedBackgrounds() async {
    final folder = Directory('${File(db.path).parent.path}/backgrounds');
    if (!await folder.exists()) return;
    await for (final entry in folder.list(followLinks: false)) {
      if (entry is File &&
          entry.uri.pathSegments.last.startsWith('schoolhub-bg-')) {
        await entry.delete();
      }
    }
  }

  Future<void> _finishCacheCleanup({bool backgrounds = false}) async {
    // Run every cleanup even if another fails, then surface the failure. The
    // committed source/session state is already authoritative at this point.
    await Future.wait<void>([
      db.compact(),
      Desktop.discardDocuments(),
      if (backgrounds) _removeAllOwnedBackgrounds(),
    ]);
  }

  Future<void> _clearNotifications() async {
    await _notificationWork;
    await Desktop.clearNotifications(notified.keys);
    notified = {};
    await db.put({'notified': notified});
  }

  Future<void> demo() async {
    if (busy) throw const BilimclassFailure('bilimBusy');
    busy = true;
    notifyListeners();
    try {
      await _demo();
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _demo() async {
    final raw = await rootBundle.loadString('assets/demo.json');
    final j = jsonDecode(raw) as Map<String, dynamic>;
    final today = DateUtils.dateOnly(DateTime.now());
    final monday = today.subtract(Duration(days: today.weekday - 1));
    final shift = monday.difference(DateTime(2026, 11, 23)).inDays;
    for (final collection in ['marks', 'lessons', 'homework', 'events']) {
      for (final row in j[collection] as List) {
        for (final key in ['date', 'start', 'end', 'due']) {
          if (row[key] != null) {
            row[key] = DateTime.parse(
              row[key] as String,
            ).add(Duration(days: shift)).toIso8601String();
          }
        }
      }
    }
    final parsed = Diary.parse(jsonEncode(j));
    final localPersonal = Map<String, dynamic>.from(
      (await db.load(owner: 'local'))['personal'] as Map,
    )..removeWhere((_, v) => v['task'] == null);
    await _clearNotifications();
    await db.snapshot({
      'diary': parsed.toJson(),
      'source': 'demo',
      'sourcePath': '',
      'importedAt': null,
    });
    diary = parsed;
    source = 'demo';
    sourcePath = '';
    importedAt = null;
    personal = localPersonal;
    notifyListeners();
    await _finishCacheCleanup();
  }

  Future<void> importFile(String path) async {
    if (busy) throw const BilimclassFailure('bilimBusy');
    busy = true;
    notifyListeners();
    try {
      await _importFile(path);
    } finally {
      try {
        await Desktop.discardSelection(path);
      } finally {
        busy = false;
        if (!_disposed) notifyListeners();
      }
    }
  }

  Future<void> _importFile(String path) async {
    path = await Desktop.documentSource(path);
    final raw = await Desktop.readSelectedText(path, maximum: 5 * 1024 * 1024);
    final parsed = await Isolate.run(() => Diary.parse(raw));
    final localPersonal = Map<String, dynamic>.from(
      (await db.load(owner: 'local'))['personal'] as Map,
    );
    final now = DateTime.now();
    // Personal completion is only retained when refreshing the exact same source.
    if (source == 'manual' &&
        await Desktop.sameDocument(path, sourcePath) &&
        diary?.name == parsed.name &&
        diary?.school == parsed.school &&
        diary?.group == parsed.group) {
      await db.put({
        'diary': parsed.toJson(),
        'sourcePath': path,
        'importedAt': now.toIso8601String(),
      });
    } else {
      await _clearNotifications();
      await db.snapshot({
        'diary': parsed.toJson(),
        'source': 'manual',
        'sourcePath': path,
        'importedAt': now.toIso8601String(),
      });
      localPersonal.removeWhere((key, value) => value['task'] == null);
    }
    personal = localPersonal;
    diary = parsed;
    source = 'manual';
    sourcePath = path;
    importedAt = now;
    await Desktop.activateDocument(path, retireLegacy: canRemember);
    notifyListeners();
    await db.compact();
  }

  Future<void> refresh() async {
    if (busy) {
      return;
    }
    if (source != 'manual' && !onlineSource) {
      throw AppFailure(source == 'demo' ? 'demoRefresh' : 'chooseSource');
    }
    if (onlineSource) _checkProviderCooldown(source);
    if (onlineSource &&
        DateTime.now().difference(_lastRefreshAttempt).inSeconds < 10) {
      throw _providerFailure(source, 'RateLimited');
    }
    busy = true;
    _lastRefreshAttempt = DateTime.now();
    notifyListeners();
    try {
      if (onlineSource) {
        final attempt = ++_accountAttempt;
        final (client, parsed) = await _refreshAccount(attempt).timeout(
          const Duration(seconds: 90),
          onTimeout: () {
            cancelBilimclassLogin();
            _closeAccount();
            throw _providerFailure(source, 'Network');
          },
        );
        if (_disposed || (_connecting != null && _connecting != client)) {
          client.close();
          throw _providerFailure(source, 'Cancelled');
        }
        final now = DateTime.now();
        await _workspace.saveRefresh(source, sourcePath, {
          'diary': parsed.toJson(),
          'importedAt': now.toIso8601String(),
        }, client.exportSession());
        _checkAccountAttempt(attempt);
        if (_accountClient != client) _accountClient?.close();
        _accountClient = client;
        _connecting = null;
        diary = parsed;
        platformAccounts[source] = parsed;
        importedAt = now;
        syncError = null;
        _syncFailure = null;
        return;
      }
      if (!(Platform.isAndroid &&
              Uri.tryParse(sourcePath)?.scheme == 'content') &&
          !await File(sourcePath).exists()) {
        throw const AppFailure('missingFile');
      }
      await _importFile(sourcePath);
    } on SchoolLoginFailure catch (error) {
      _recordProviderFailure(error, source);
      if (error.key.endsWith('SessionExpired')) _closeAccount();
      syncError = error.key;
      _syncFailure = error;
      rethrow;
    } finally {
      _connecting?.close();
      _connecting = null;
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  void _checkAccountAttempt(int attempt) {
    if (_disposed || attempt != _accountAttempt) {
      throw _providerFailure(source, 'Cancelled');
    }
  }

  Future<(DiaryAccountClient, Diary)> _refreshAccount(int attempt) async {
    if (_accountClient != null &&
        (!_accountClient!.authenticated ||
            _accountClient!.accountKey != sourcePath)) {
      _closeAccount();
    }
    final current = _accountClient;
    if (current != null && current.authenticated) {
      try {
        final parsed = await current.refresh();
        _checkAccountAttempt(attempt);
        return (current, parsed);
      } on SchoolLoginFailure catch (error) {
        _checkAccountAttempt(attempt);
        if (!error.key.endsWith('SessionExpired')) rethrow;
        _closeAccount();
        await _workspace.forgetExpiredSession(source, sourcePath);
      }
    }
    _checkAccountAttempt(attempt);
    if (source == 'kundelik') {
      throw const KundelikFailure('kundelikSessionExpired');
    }
    final saved = await _savedLogin(source);
    _checkAccountAttempt(attempt);
    if (saved == null || saved.accountKey != sourcePath) {
      throw _providerFailure(source, 'SessionExpired');
    }
    final candidate = source == 'kundelik'
        ? _kundelikFactory()
        : _bilimclassFactory();
    _connecting = candidate;
    try {
      await candidate.login(saved.login, saved.password);
      _checkAccountAttempt(attempt);
      if (candidate.accountKey != sourcePath) {
        throw _providerFailure(source, 'AccountChanged');
      }
      final parsed = await candidate.refresh();
      _checkAccountAttempt(attempt);
      if (_disposed || _connecting != candidate) {
        throw _providerFailure(source, 'Cancelled');
      }
      return (candidate, parsed);
    } catch (_) {
      candidate.close();
      rethrow;
    }
  }

  Future<void> connectBilimclass(
    String login,
    String password, {
    bool rememberMe = false,
    bool rememberPassword = false,
  }) => _connectAccount(
    'bilimclass',
    login,
    password,
    rememberMe: rememberMe,
    rememberPassword: rememberPassword,
  );

  Future<void> connectKundelik(
    String login,
    String password, {
    bool rememberMe = false,
    bool rememberPassword = false,
  }) => _connectAccount(
    'kundelik',
    '',
    '',
    rememberMe: rememberMe,
    rememberPassword: false,
  );

  Future<void> connectKundelikOfficial({bool rememberMe = false}) =>
      connectKundelik('', '', rememberMe: rememberMe);

  Future<void> _connectAccount(
    String provider,
    String login,
    String password, {
    required bool rememberMe,
    required bool rememberPassword,
  }) async {
    _checkProviderCooldown(provider);
    if (rememberPassword && !rememberMe) {
      throw const VaultFailure('vaultConsentRequired');
    }
    if (rememberMe && !canRemember) {
      throw const VaultFailure('vaultUnavailable');
    }
    if (busy) throw const BilimclassFailure('bilimBusy');
    busy = true;
    ++_accountAttempt;
    final candidate = provider == 'kundelik'
        ? _kundelikFactory()
        : _bilimclassFactory();
    _connecting = candidate;
    notifyListeners();
    try {
      // Session-only login does not require an OS keyring. Persistence always
      // requires an unlocked encryption key protected by the operating system.
      if (_disposed || _connecting != candidate) {
        throw _providerFailure(provider, 'Cancelled');
      }
      final parsed =
          await (() async {
            await candidate.login(login, password);
            return candidate.refresh();
          })().timeout(
            provider == 'kundelik'
                ? const Duration(minutes: 4)
                : const Duration(seconds: 90),
            onTimeout: () {
              candidate.close();
              throw _providerFailure(provider, 'Network');
            },
          );
      if (_connecting != candidate) {
        throw _providerFailure(provider, 'Cancelled');
      }
      final key = candidate.accountKey;
      final now = DateTime.now();
      final values = <String, dynamic>{
        'diary': parsed.toJson(),
        'source': provider,
        'sourcePath': key,
        'importedAt': now.toIso8601String(),
      };
      final nextPersonal = Map<String, dynamic>.from(
        (await db.load(
              owner: LocalDatabase.personalOwner(provider, key),
            ))['personal']
            as Map,
      );
      if (_disposed || _connecting != candidate) {
        throw _providerFailure(provider, 'Cancelled');
      }
      _committingLogin = true;
      notifyListeners();
      if (_disposed || _connecting != candidate) {
        throw _providerFailure(provider, 'Cancelled');
      }
      if (source != provider || sourcePath != key) await _clearNotifications();
      await _workspace.commitAccount(
        values,
        rememberSession: rememberMe,
        session: candidate.exportSession(),
        login: rememberPassword ? login : null,
        password: rememberPassword ? password : null,
      );
      if (source != provider || sourcePath != key) {
        nextPersonal.removeWhere((key, value) => value['task'] == null);
      }
      personal = nextPersonal;
      _clients[provider]?.close();
      _clients[provider] = candidate;
      platformAccounts[provider] = parsed;
      lastProvider = provider;
      _connecting = null;
      diary = parsed;
      source = provider;
      sourcePath = key;
      importedAt = now;
      syncError = null;
      _syncFailure = null;
      _lastRefreshAttempt = now;
      try {
        await _workspace.raw.put({'lastProvider': provider});
      } catch (_) {
        // A preference error cannot roll back the committed encrypted account.
        securityError = 'localFileError';
      }
      await _finishCacheCleanup();
    } catch (error) {
      _recordProviderFailure(error, provider);
      if (_clients[provider] != candidate) candidate.close();
      rethrow;
    } finally {
      _committingLogin = false;
      if (_connecting == candidate) _connecting = null;
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  void cancelKundelikLogin() => cancelBilimclassLogin();

  void cancelBilimclassLogin() {
    if (_committingLogin && !_disposed) return;
    ++_accountAttempt;
    _connecting?.close();
    _connecting = null;
  }

  void _closeAccount() {
    _accountClient?.close();
    _accountClient = null;
    syncError = null;
    _syncFailure = null;
  }

  Future<void> disconnectBilimclass() => disconnectAccount();

  Future<void> disconnectAccount() async {
    if (busy) throw const BilimclassFailure('bilimBusy');
    busy = true;
    notifyListeners();
    try {
      final localPersonal = Map<String, dynamic>.from(
        (await db.load(owner: 'local'))['personal'] as Map,
      )..removeWhere((_, v) => v['task'] == null);
      final provider = source, key = sourcePath;
      await _clearNotifications();
      await _workspace.disconnect(provider, key);
      _closeAccount();
      platformAccounts.remove(provider);
      diary = null;
      source = 'empty';
      sourcePath = '';
      importedAt = null;
      personal = localPersonal;
      await _finishCacheCleanup();
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> updateTask(Task task, {bool? done, String? note}) async {
    if (busy) throw const BilimclassFailure('bilimBusy');
    busy = true;
    try {
      await _updateTask(task, done: done, note: note);
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _updateTask(Task task, {bool? done, String? note}) async {
    final owner = LocalDatabase.personalOwner(source, sourcePath);
    final entry = {
      'done': done ?? isDone(task.id),
      'note': note ?? this.note(task.id),
      'task': task.personal ? task.toJson() : null,
    };
    await db.personal(
      task.id,
      entry['done'] as bool,
      entry['note'] as String,
      entry['task'] as Map<String, dynamic>?,
      owner: owner,
    );
    if (owner != LocalDatabase.personalOwner(source, sourcePath) || _disposed) {
      return;
    }
    personal[task.id] = entry;
    notifyListeners();
  }

  Future<void> deleteTask(Task task) async {
    if (busy) throw const BilimclassFailure('bilimBusy');
    busy = true;
    try {
      await _deleteTask(task);
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _deleteTask(Task task) async {
    if (!task.personal) {
      throw StateError('Read-only school task');
    }
    final owner = LocalDatabase.personalOwner(source, sourcePath);
    await db.deleteTask(task.id, owner: owner);
    if (owner != LocalDatabase.personalOwner(source, sourcePath) || _disposed) {
      return;
    }
    personal.remove(task.id);
    notifyListeners();
  }

  Future<void> exportPersonal(String path) async {
    await Desktop.writeText(
      path,
      const JsonEncoder.withIndent('  ').convert({
        'schemaVersion': 1,
        'exportType': 'schoolhub-personal',
        'exportedAt': DateTime.now().toIso8601String(),
        'personal': personal,
      }),
    );
  }

  Future<void> clear({bool cacheOnly = false}) async {
    if (busy) throw const BilimclassFailure('bilimBusy');
    busy = true;
    _clearing = true;
    notifyListeners();
    try {
      await _settingsIdle?.future;
      final localPersonal = cacheOnly
          ? Map<String, dynamic>.from(
              (await db.load(owner: 'local'))['personal'] as Map,
            )
          : <String, dynamic>{};
      // Keep local data if the OS cannot confirm deletion of saved credentials.
      if (!cacheOnly) {
        await _loginVault.clear();
        await _kundelikVault.clear();
      }
      await _clearNotifications();
      await db.clear(cacheOnly: cacheOnly);
      cancelBilimclassLogin();
      if (!cacheOnly) {
        for (final client in _clients.values) {
          client.close();
        }
        _clients.clear();
        platformAccounts.clear();
      } else {
        _closeAccount();
      }
      diary = null;
      source = 'empty';
      sourcePath = '';
      importedAt = null;
      localPersonal.removeWhere((key, value) => value['task'] == null);
      personal = localPersonal;
      if (!cacheOnly) {
        _kundelikRegistration = null;
        design = 'materialYou';
        reduceTransparency = false;
        backgroundPath = '';
        glassEffect = 'blur';
        backgroundBlur = 18;
        supportEmail = AppInfo.supportEmail;
        language = 'ru';
        theme = 'system';
        seed = 0xff486b45;
        syncMinutes = 0;
        animations = true;
        notifications = false;
        compact = false;
        portalAccent = false;
        widgets = ['next', 'schedule', 'recent', 'tasks', 'upcoming'];
        hidden = {};
        notified = {};
        policy = GradePolicy();
      }
      await _finishCacheCleanup(backgrounds: !cacheOnly);
    } finally {
      _clearing = false;
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _tick() async {
    if (_disposed || busy || _ticking) return;
    _ticking = true;
    try {
      await _tickOnce();
    } finally {
      _ticking = false;
    }
  }

  Future<void> _tickOnce() async {
    final now = DateTime.now();
    notifyListeners();
    if (syncMinutes > 0 &&
        (source == 'manual' ||
            (onlineSource &&
                !const {
                  'bilimBadLogin',
                  'bilimForbidden',
                  'bilimAccountChanged',
                  'bilimSecureStorage',
                  'bilimSessionExpired',
                  'bilimUpgrade',
                  'bilimResponse',
                  'bilimDuplicateSoch',
                  'kundelikRegistrationRequired',
                  'kundelikClientDenied',
                  'kundelikScopeDenied',
                  'kundelikSessionUpgrade',
                  'kundelikBadLogin',
                  'kundelikForbidden',
                  'kundelikAccountChanged',
                  'kundelikSecureStorage',
                  'kundelikSessionExpired',
                  'kundelikResponse',
                  'kundelikUpgradeSession',
                  'kundelikEndpoint',
                  'kundelikRequestRejected',
                }.contains(syncError))) &&
        now.difference(_lastRefreshAttempt).inMinutes >= syncMinutes) {
      try {
        await refresh();
      } catch (_) {
        /* Cache remains intact; manual refresh exposes the error. */
      }
    }
    if (notifications && !busy && !_disposed) {
      final work = _notifyTasks(now);
      _notificationWork = work;
      try {
        await work;
      } finally {
        _notificationWork = null;
      }
    }
  }

  Future<void> _notifyTasks(DateTime now) async {
    for (final task in tasks) {
      if (busy || _disposed) return;
      final remaining = task.due.difference(now);
      if (isDone(task.id) ||
          remaining.isNegative ||
          remaining > const Duration(days: 1) ||
          notified[task.id] == task.due.toIso8601String()) {
        continue;
      }
      try {
        await Desktop.notify(task.id, t('notificationTitle'), task.title);
        notified[task.id] = task.due.toIso8601String();
        await db.put({'notified': notified});
      } catch (_) {
        // No raw exception or task content is logged. Retry next minute.
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_tick());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _kundelikRegistration = null;
    cancelBilimclassLogin();
    for (final client in _clients.values) {
      client.close();
    }
    _clients.clear();
    vault?.lockNow();
    if (db is WorkspaceDatabase) _workspace.clearDecoded();
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    Desktop.channel.setMethodCallHandler(null);
    super.dispose();
  }
}

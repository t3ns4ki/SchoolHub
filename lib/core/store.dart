import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../data/database.dart';
import '../data/desktop.dart';
import '../data/bilimclass.dart';
import '../data/bilimclass_login_vault.dart';
import 'calculator.dart';
import 'models.dart';
import 'strings.dart';

class AppStore extends ChangeNotifier with WidgetsBindingObserver {
  final LocalDatabase db;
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
  DateTime _lastRefreshAttempt = DateTime.fromMillisecondsSinceEpoch(0);
  final BilimclassClient Function() _bilimclassFactory;
  BilimclassClient? _bilimclass, _connecting;
  final BilimclassLoginVault _loginVault;
  bool _committingLogin = false;
  int _bilimclassAttempt = 0;
  bool get canCancelBilimclassLogin => !_committingLogin;
  bool _disposed = false;
  String? syncError;
  bool get bilimclassConnected => _bilimclass?.authenticated ?? false;
  AppStore(
    this.db, {
    BilimclassClient Function()? bilimclassFactory,
    BilimclassLoginVault? loginVault,
  }) : _bilimclassFactory = bilimclassFactory ?? BilimclassClient.new,
       _loginVault = loginVault ?? BilimclassLoginVault();

  Future<SavedBilimclassLogin?> savedBilimclassLogin() => _loginVault.read();

  Future<void> forgetSavedBilimclassLogin() async {
    if (busy) throw const BilimclassFailure('bilimBusy');
    busy = true;
    notifyListeners();
    try {
      await _loginVault.clear();
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  String errorText(Object error) {
    if (error is BilimclassFailure) return t(error.key);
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
    return error.toString();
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
    await db.put({
      'settings': {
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
    notifyListeners();
  }

  void previewBackgroundBlur(double value) {
    backgroundBlur = value.clamp(5, 40);
    notifyListeners();
  }

  Future<void> setBackground(String path) async {
    final source = File(path);
    if (await source.length() > 20 * 1024 * 1024) {
      throw FormatException(t('backgroundTooLarge'));
    }
    final bytes = await source.readAsBytes();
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
        throw FormatException(t('backgroundTooLarge'));
      }
      codec = await descriptor.instantiateCodec(
        targetWidth: descriptor.width > 2048 ? 2048 : descriptor.width,
      );
      image = (await codec.getNextFrame()).image;
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw FormatException(t('invalidBackground'));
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
      try {
        if (await file.exists()) await file.delete();
      } on FileSystemException {
        /* Optional cleanup. */
      }
    }
  }

  Future<void> demo() async {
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
    await db.snapshot({
      'diary': parsed.toJson(),
      'source': 'demo',
      'sourcePath': '',
      'importedAt': null,
    });
    _closeBilimclass();
    diary = parsed;
    source = 'demo';
    sourcePath = '';
    importedAt = null;
    personal.removeWhere((key, value) => value['task'] == null);
    notifyListeners();
  }

  Future<void> importFile(String path) async {
    await Desktop.prepareFile(path);
    final file = File(path);
    if (await file.length() > 5 * 1024 * 1024) {
      throw const FormatException('File exceeds 5 MiB');
    }
    final raw = await file.readAsString();
    final parsed = await Isolate.run(() => Diary.parse(raw));
    final now = DateTime.now();
    // Personal completion is only retained when refreshing the exact same source.
    if (source == 'manual' &&
        path == sourcePath &&
        diary?.name == parsed.name &&
        diary?.school == parsed.school &&
        diary?.group == parsed.group) {
      await db.put({
        'diary': parsed.toJson(),
        'importedAt': now.toIso8601String(),
      });
    } else {
      await db.snapshot({
        'diary': parsed.toJson(),
        'source': 'manual',
        'sourcePath': path,
        'importedAt': now.toIso8601String(),
      });
      personal.removeWhere((key, value) => value['task'] == null);
    }
    _closeBilimclass();
    diary = parsed;
    source = 'manual';
    sourcePath = path;
    importedAt = now;
    await Desktop.activateDocument(path);
    notifyListeners();
  }

  Future<void> refresh() async {
    if (busy) {
      return;
    }
    if (source != 'manual' && source != 'bilimclass') {
      throw StateError(t(source == 'demo' ? 'demoRefresh' : 'chooseSource'));
    }
    if (source == 'bilimclass' &&
        DateTime.now().difference(_lastRefreshAttempt).inSeconds < 10) {
      throw const BilimclassFailure('bilimRateLimited');
    }
    busy = true;
    _lastRefreshAttempt = DateTime.now();
    notifyListeners();
    try {
      if (source == 'bilimclass') {
        final attempt = ++_bilimclassAttempt;
        final (client, parsed) = await _refreshBilimclass(attempt).timeout(
          const Duration(seconds: 90),
          onTimeout: () {
            cancelBilimclassLogin();
            _closeBilimclass();
            throw const BilimclassFailure('bilimNetwork');
          },
        );
        if (_disposed || (_connecting != null && _connecting != client)) {
          client.close();
          throw const BilimclassFailure('bilimCancelled');
        }
        final now = DateTime.now();
        await db.put({
          'diary': parsed.toJson(),
          'importedAt': now.toIso8601String(),
        });
        _checkBilimclassAttempt(attempt);
        if (_bilimclass != client) _bilimclass?.close();
        _bilimclass = client;
        _connecting = null;
        diary = parsed;
        importedAt = now;
        syncError = null;
        return;
      }
      if (!await File(sourcePath).exists()) {
        throw StateError(t('missingFile'));
      }
      await importFile(sourcePath);
    } on BilimclassFailure catch (error) {
      if (error.key == 'bilimSessionExpired') _closeBilimclass();
      syncError = error.key;
      rethrow;
    } finally {
      _connecting?.close();
      _connecting = null;
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  void _checkBilimclassAttempt(int attempt) {
    if (_disposed || attempt != _bilimclassAttempt) {
      throw const BilimclassFailure('bilimCancelled');
    }
  }

  Future<(BilimclassClient, Diary)> _refreshBilimclass(int attempt) async {
    final current = _bilimclass;
    if (current != null && current.authenticated) {
      try {
        final parsed = await current.refresh();
        _checkBilimclassAttempt(attempt);
        return (current, parsed);
      } on BilimclassFailure catch (error) {
        _checkBilimclassAttempt(attempt);
        if (error.key != 'bilimSessionExpired') rethrow;
        _closeBilimclass();
      }
    }
    _checkBilimclassAttempt(attempt);
    final saved = await _loginVault.read();
    _checkBilimclassAttempt(attempt);
    if (saved == null || saved.accountKey != sourcePath) {
      throw const BilimclassFailure('bilimSessionExpired');
    }
    final candidate = _bilimclassFactory();
    _connecting = candidate;
    try {
      await candidate.login(saved.login, saved.password);
      _checkBilimclassAttempt(attempt);
      if (candidate.accountKey != sourcePath) {
        throw const BilimclassFailure('bilimAccountChanged');
      }
      final parsed = await candidate.refresh();
      _checkBilimclassAttempt(attempt);
      if (_disposed || _connecting != candidate) {
        throw const BilimclassFailure('bilimCancelled');
      }
      return (candidate, parsed);
    } catch (_) {
      candidate.close();
      rethrow;
    }
  }

  /// Only the OS vault stores the password; API tokens remain session-only.
  Future<void> connectBilimclass(String login, String password) async {
    if (busy) throw const BilimclassFailure('bilimBusy');
    busy = true;
    ++_bilimclassAttempt;
    final candidate = _bilimclassFactory();
    _connecting = candidate;
    notifyListeners();
    try {
      final parsed =
          await (() async {
            await candidate.login(login, password);
            return candidate.refresh();
          })().timeout(
            const Duration(seconds: 90),
            onTimeout: () {
              candidate.close();
              throw const BilimclassFailure('bilimNetwork');
            },
          );
      if (_connecting != candidate) {
        throw const BilimclassFailure('bilimCancelled');
      }
      final key = candidate.accountKey;
      final now = DateTime.now();
      final values = <String, dynamic>{
        'diary': parsed.toJson(),
        'source': 'bilimclass',
        'sourcePath': key,
        'importedAt': now.toIso8601String(),
      };
      _committingLogin = true;
      notifyListeners();
      await _loginVault.saveWithCommit(
        SavedBilimclassLogin(login, password, key),
        () async {
          if (_disposed || _connecting != candidate) {
            throw const BilimclassFailure('bilimCancelled');
          }
          if (source == 'bilimclass' && sourcePath == key) {
            await db.put(values);
          } else {
            await db.snapshot(values);
          }
        },
      );
      if (source != 'bilimclass' || sourcePath != key) {
        personal.removeWhere((key, value) => value['task'] == null);
      }
      _bilimclass?.close();
      _bilimclass = candidate;
      _connecting = null;
      diary = parsed;
      source = 'bilimclass';
      sourcePath = key;
      importedAt = now;
      syncError = null;
      _lastRefreshAttempt = now;
    } catch (_) {
      candidate.close();
      rethrow;
    } finally {
      _committingLogin = false;
      if (_connecting == candidate) _connecting = null;
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  void cancelBilimclassLogin() {
    if (_committingLogin && !_disposed) return;
    ++_bilimclassAttempt;
    _connecting?.close();
    _connecting = null;
  }

  void _closeBilimclass() {
    _bilimclass?.close();
    _bilimclass = null;
    syncError = null;
  }

  Future<void> disconnectBilimclass() async {
    if (busy) throw const BilimclassFailure('bilimBusy');
    busy = true;
    notifyListeners();
    try {
      await _loginVault.clear();
      await db.clear(cacheOnly: true);
      _closeBilimclass();
      diary = null;
      source = 'empty';
      sourcePath = '';
      importedAt = null;
      personal.removeWhere((key, value) => value['task'] == null);
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> updateTask(Task task, {bool? done, String? note}) async {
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
    );
    personal[task.id] = entry;
    notifyListeners();
  }

  Future<void> deleteTask(Task task) async {
    if (!task.personal) {
      throw StateError('Read-only school task');
    }
    await db.deleteTask(task.id);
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
    notifyListeners();
    try {
      // Keep local data if the OS cannot confirm deletion of saved credentials.
      if (!cacheOnly) {
        await _loginVault.clear();
      }
      await db.clear(cacheOnly: cacheOnly);
      cancelBilimclassLogin();
      _closeBilimclass();
      diary = null;
      source = 'empty';
      sourcePath = '';
      importedAt = null;
      personal.removeWhere((key, value) => !cacheOnly || value['task'] == null);
      if (!cacheOnly) {
        design = 'materialYou';
        reduceTransparency = false;
        await _removeOwnedBackground(backgroundPath);
        backgroundPath = '';
        glassEffect = 'blur';
        backgroundBlur = 18;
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
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _tick() async {
    final now = DateTime.now();
    notifyListeners();
    if (syncMinutes > 0 &&
        (source == 'manual' ||
            (source == 'bilimclass' &&
                !const {
                  'bilimBadLogin',
                  'bilimForbidden',
                  'bilimAccountChanged',
                  'bilimSecureStorage',
                  'bilimSessionExpired',
                }.contains(syncError))) &&
        now.difference(_lastRefreshAttempt).inMinutes >= syncMinutes) {
      try {
        await refresh();
      } catch (_) {
        /* Cache remains intact; manual refresh exposes the error. */
      }
    }
    if (notifications) {
      for (final task in tasks) {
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
        } on PlatformException {
          /* Retry on next minute if the portal is unavailable. */
        }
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
    cancelBilimclassLogin();
    _closeBilimclass();
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    Desktop.channel.setMethodCallHandler(null);
    super.dispose();
  }
}

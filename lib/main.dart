import 'dart:io';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart'
    show LicenseRegistry, LicenseEntryWithLineBreaks, kReleaseMode;
import 'package:flutter/services.dart' show rootBundle, SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'core/store.dart';
import 'data/database.dart';
import 'data/encrypted_vault.dart';
import 'data/desktop.dart';
import 'data/bilimclass_login_vault.dart';
import 'core/models.dart';
import 'ui/shell.dart';
import 'ui/motion.dart';
import 'ui/glass.dart';
import 'ui/expressive.dart';

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isAndroid && kReleaseMode) arguments = const [];
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Roboto',
    ], await rootBundle.loadString('assets/fonts/Roboto-LICENSE.txt'));
    yield LicenseEntryWithLineBreaks([
      'Material Symbols',
    ], await rootBundle.loadString('assets/fonts/MaterialSymbols-LICENSE.txt'));
  });
  if (!Platform.isLinux && !Platform.isWindows && !Platform.isAndroid) {
    throw UnsupportedError('SchoolHub 0.2 supports Linux, Windows and Android');
  }
  runApp(const StartupScreen());
  try {
    if (arguments.contains('--self-test')) {
      await _selfTest(
        glass: arguments.contains('--glass'),
        checkVault: arguments.contains('--self-test-vault'),
        defaultDataDirectory: arguments.contains(
          '--self-test-use-default-data',
        ),
        reportPath: arguments
            .where((a) => a.startsWith('--self-test-report='))
            .firstOrNull
            ?.substring('--self-test-report='.length),
      );
      return;
    }
    final store = AppStore(await LocalDatabase.open());
    await store.init();
    runApp(SchoolHub(store: store));
  } catch (error) {
    if (arguments.contains('--self-test')) {
      stderr.writeln('SCHOOLHUB_SELF_TEST_FAILED: ${error.runtimeType}');
      exit(1);
    }
    runApp(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: SelectableText(
                'SchoolHub could not open local data.\n\nYour database has not been reset. Check directory permissions and available disk space.',
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A disposable diagnostic key, never used by normal application startup.
class _SelfTestKeys extends TokenVault {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String token) async {
    value = token;
  }

  @override
  Future<void> clear() async {
    value = null;
  }
}

/// Runs on the real Linux engine and uses an isolated temporary database.
/// It never replaces a user's diary or writes to the account token vault.
Future<void> _selfTest({
  bool glass = false,
  String? reportPath,
  bool defaultDataDirectory = false,
  bool checkVault = false,
}) async {
  final temporary = Platform.isAndroid
      ? Directory(
          (await Desktop.channel.invokeMethod<String>('cacheDirectory'))!,
        )
      : Directory.systemTemp;
  final temp = await temporary.createTemp('schoolhub-self-test-');
  final db = await LocalDatabase.open(
    directory: defaultDataDirectory ? null : temp.path,
  );
  if (defaultDataDirectory) {
    final initial = await db.load();
    if ((initial['kv'] as Map).isNotEmpty ||
        (initial['personal'] as Map).isNotEmpty) {
      throw StateError('Default-data self-test requires an empty test profile');
    }
  }
  if (checkVault) {
    if (Platform.environment['CI'] != 'true' ||
        await TokenVault().read() != null) {
      throw StateError(
        'Vault diagnostics require an empty disposable CI profile',
      );
    }
    final vault = BilimclassLoginVault();
    try {
      await vault.saveWithCommit(
        const SavedBilimclassLogin(
          'ci-synthetic',
          'synthetic-үй-password',
          'ci:account:2026',
        ),
        () async {},
      );
      final saved = await vault.read();
      if (saved?.login != 'ci-synthetic' ||
          saved?.password != 'synthetic-үй-password') {
        throw StateError('Native secure storage roundtrip failed');
      }
    } finally {
      await vault.clear();
    }
    if (await TokenVault().read() != null) {
      throw StateError('Native secure storage deletion failed');
    }
  }
  final TokenVault diagnosticKey = checkVault
      ? ProtectedKeyStore()
      : _SelfTestKeys();
  if (checkVault && await diagnosticKey.read() != null) {
    throw StateError(
      'Encryption diagnostics require an empty disposable key slot',
    );
  }
  final privateBase = await Desktop.vaultDirectory(
    Platform.isWindows
        ? '${await Desktop.dataDirectory()}/data'
        : '${temp.path}/data',
  );
  final cipherPath =
      '$privateBase/diagnostic-${DateTime.now().microsecondsSinceEpoch}';
  final store = AppStore(
    db,
    encryptedVault: EncryptedVault(cipherPath, keyStore: diagnosticKey),
  );
  await store.init();
  if (!store.canRemember) {
    throw StateError('Diagnostic encryption backend unavailable');
  }
  await store.demo();
  store.design = glass ? 'liquidGlass' : 'materialYou';
  if (glass) {
    var artwork =
        '${File(Platform.resolvedExecutable).parent.path}/data/flutter_assets/assets/branding/avatar.png';
    if (Platform.isAndroid) {
      final image = await rootBundle.load('assets/branding/avatar.png');
      final input = File('${temp.path}/avatar-input.png');
      await input.writeAsBytes(image.buffer.asUint8List());
      artwork = input.path;
    }
    await store.setBackground(artwork);
    store.glassEffect = 'liquid';
  }
  await store.persistSettings();
  final task = Task(
    'personal-self-test',
    '',
    'SchoolHub self-test',
    DateTime.now().add(const Duration(days: 1)),
    personal: true,
  );
  await store.updateTask(task, done: true, note: 'persistence check');
  final reloaded = AppStore(
    db,
    encryptedVault: EncryptedVault(cipherPath, keyStore: diagnosticKey),
  );
  await reloaded.init();
  if (!reloaded.isDone(task.id) ||
      reloaded.note(task.id) != 'persistence check' ||
      reloaded.diary == null ||
      reloaded.design != store.design ||
      reloaded.backgroundPath != store.backgroundPath ||
      reloaded.glassEffect != store.glassEffect) {
    throw StateError('Encrypted workspace persistence failed');
  }
  reloaded.dispose();
  final appearance = await Desktop.appearance();
  final windowIcon = await Desktop.iconInfo();
  final validIconName = Platform.isAndroid
      ? [
          'io.github.t3ns4ki.schoolhub',
          'io.github.t3ns4ki.schoolhub.debug',
        ].contains(windowIcon['name'])
      : windowIcon['name'] == 'io.github.t3ns4ki.SchoolHub';
  if (!validIconName || (windowIcon['sizes'] as List).isEmpty) {
    throw StateError('Native window icon is missing');
  }
  stdout.writeln(
    'SCHOOLHUB_SELF_TEST ${jsonEncode({'sqlite': 'passed', 'source': store.source, 'design': store.design, 'subjects': store.diary!.subjects.length, 'marks': store.diary!.marks.length, 'appearance': appearance, 'windowIcon': windowIcon, 'background': glass ? 'copied-and-persisted' : 'disabled', 'effect': store.glassEffect})}',
  );
  runApp(SchoolHub(store: store));
  Timer(const Duration(seconds: 20), () async {
    runApp(const SizedBox.shrink());
    await store.vault!.reset();
    store.dispose();
    await Directory(cipherPath).delete(recursive: true);
    await temp.delete(recursive: true);
    if (reportPath != null) {
      await File(reportPath).writeAsString(
        jsonEncode({
          'passed': true,
          'sqlite': 'passed',
          'windowIcon': windowIcon,
          'design': store.design,
          'defaultDataDirectory': defaultDataDirectory,
          'databasePath': db.path,
          if (checkVault) 'credentialsVault': 'passed',
        }),
        flush: true,
      );
    }
    stdout.writeln('SCHOOLHUB_SELF_TEST_EXIT_OK');
    exit(0);
  });
}

class SchoolHub extends StatelessWidget {
  final AppStore store;
  const SchoolHub({super.key, required this.store});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final accent = Color(
        store.portalAccent ? store.desktopAccent ?? store.seed : store.seed,
      );
      ThemeData theme(Brightness brightness) {
        var scheme = ColorScheme.fromSeed(
          seedColor: accent,
          brightness: brightness,
          dynamicSchemeVariant: store.design == 'liquidGlass'
              ? DynamicSchemeVariant.tonalSpot
              : DynamicSchemeVariant.expressive,
        );
        if (store.theme == 'amoled') {
          scheme = scheme.copyWith(
            surface: Colors.black,
            surfaceContainerLowest: Colors.black,
            surfaceContainerLow: const Color(0xff0b0d0a),
            surfaceContainer: const Color(0xff11140f),
            surfaceContainerHigh: const Color(0xff191c17),
          );
        }
        final base = ThemeData(
          extensions: [
            ExpressiveTheme(enabled: store.design != 'liquidGlass'),
            GlassTheme(
              enabled: store.design == 'liquidGlass',
              reduceTransparency: store.reduceTransparency,
              backgroundPath: store.backgroundPath,
              effect: store.glassEffect,
              blur: store.backgroundBlur,
            ),
          ],
          useMaterial3: true,
          colorScheme: scheme,
          fontFamily: 'Roboto',
          visualDensity: store.compact
              ? VisualDensity.compact
              : VisualDensity.standard,
          scaffoldBackgroundColor: scheme.surface,
          navigationBarTheme: store.design == 'liquidGlass'
              ? NavigationBarThemeData(
                  backgroundColor: Colors.transparent,
                  elevation: 0,
                  indicatorColor: scheme.primary.withValues(alpha: .14),
                )
              : null,
          navigationRailTheme: store.design == 'liquidGlass'
              ? NavigationRailThemeData(
                  indicatorColor: scheme.primary.withValues(alpha: .14),
                )
              : null,
          cardTheme: CardThemeData(
            elevation: 0,
            color: scheme.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
            ),
          ),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
          ),
          tooltipTheme: const TooltipThemeData(
            waitDuration: Duration(milliseconds: 400),
          ),
        );
        return store.design == 'liquidGlass' ? base : expressiveTheme(base);
      }

      final mode = store.theme == 'light'
          ? ThemeMode.light
          : ['dark', 'amoled'].contains(store.theme)
          ? ThemeMode.dark
          : store.desktopDark == null
          ? ThemeMode.system
          : store.desktopDark!
          ? ThemeMode.dark
          : ThemeMode.light;
      return MaterialApp(
        title: 'SchoolHub',
        debugShowCheckedModeBanner: false,
        theme: theme(Brightness.light),
        darkTheme: theme(Brightness.dark),
        themeMode: mode,
        themeAnimationDuration: store.animations
            ? const Duration(milliseconds: 250)
            : Duration.zero,
        locale: Locale(store.language),
        supportedLocales: const [Locale('ru'), Locale('kk'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations:
                !store.animations || MediaQuery.of(context).disableAnimations,
          ),
          child: Platform.isAndroid
              ? AnnotatedRegion<SystemUiOverlayStyle>(
                  value: SystemUiOverlayStyle(
                    statusBarColor: Colors.transparent,
                    statusBarIconBrightness:
                        Theme.of(context).brightness == Brightness.dark
                        ? Brightness.light
                        : Brightness.dark,
                    systemNavigationBarColor: (store.androidSdk ?? 36) < 26
                        ? Colors.black
                        : Colors.transparent,
                    systemNavigationBarIconBrightness:
                        (store.androidSdk ?? 36) < 26 ||
                            Theme.of(context).brightness == Brightness.dark
                        ? Brightness.light
                        : Brightness.dark,
                    systemNavigationBarContrastEnforced: false,
                  ),
                  child: child!,
                )
              : child!,
        ),
        home: AppShell(store: store),
      );
    },
  );
}

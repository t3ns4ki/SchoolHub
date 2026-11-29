import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolhub/core/models.dart';
import 'package:schoolhub/core/store.dart';
import 'package:schoolhub/data/kundelik.dart';
import 'package:schoolhub/data/bilimclass_login_vault.dart';
import 'package:schoolhub/data/database.dart';
import 'package:schoolhub/data/desktop.dart';
import 'bilimclass_credentials_test.dart'
    show MemoryVault, FailingSnapshotDatabase;
import 'bilimclass_http_test.dart' show Client, Response;
import 'bilimclass_test.dart' show Fixture;

class KundelikFixture {
  String account = '100000000000000001';
  int? reject;
  int expired = 0, authorizations = 0;
  Completer<KundelikResponse>? pending;
  final requests = <(Uri, Map<String, String>, Map<String, dynamic>?)>[];
  Future<KundelikResponse> request(
    Uri uri,
    Map<String, String> headers,
    Map<String, dynamic>? body,
  ) async {
    requests.add((uri, Map.of(headers), body == null ? null : Map.of(body)));
    if (body != null) {
      authorizations++;
      if (pending != null) return pending!.future;
      if (reject != null) {
        return KundelikResponse(reject!, 'synthetic-sensitive-error');
      }
      return const KundelikResponse(
        200,
        '{"accessToken":"synthetic-kundelik-token"}',
      );
    }
    if (expired > 0) {
      expired--;
      return const KundelikResponse(401, 'synthetic-sensitive-error');
    }
    return KundelikResponse(
      200,
      jsonEncode({
        'id_str': account,
        'id': 1,
        'firstName': 'Вымышленный',
        'lastName': 'Профиль',
        'email': 'discard-this@example.invalid',
        'phone': 'discard-this-number',
      }),
    );
  }

  KundelikClient client() => KundelikClient(transport: request);
}

class LockedVault extends MemoryVault {
  @override
  Future<String?> read() async => throw StateError('synthetic-private-error');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'KunAPIPy wire protocol uses HTTPS, a POST body and a self-profile only',
    () async {
      final f = KundelikFixture();
      final api = f.client();
      addTearDown(api.close);
      await api.login(' synthetic-student ', 'synthetic-password');
      final diary = await api.refresh();
      expect(api.accountKey, f.account);
      expect(diary.name, 'Профиль Вымышленный');
      expect(diary.subjects, isEmpty);
      expect(diary.marks, isEmpty);
      expect(diary.lessons, isEmpty);
      final auth = f.requests.first;
      expect(
        auth.$1.toString(),
        'https://api.kundelik.kz/v2/authorizations/bycredentials',
      );
      expect(auth.$1.query, isEmpty);
      expect(auth.$2.containsKey('Access-Token'), isFalse);
      expect(auth.$3!['username'], 'synthetic-student');
      expect(auth.$3!['password'], 'synthetic-password');
      expect(auth.$3!['scope'], 'CommonInfo');
      expect(auth.$3!['client_id'], isNotEmpty);
      expect(auth.$3!['client_secret'], isNotEmpty);
      for (final r in f.requests.skip(1)) {
        expect(r.$1.toString(), 'https://api.kundelik.kz/v2/users/me');
        expect(r.$2['Access-Token'], 'synthetic-kundelik-token');
        expect(r.$3, isNull);
      }
      expect(jsonEncode(diary.toJson()), isNot(contains('discard-this')));
    },
  );

  for (final (status, key) in [
    (400, 'BadLogin'),
    (401, 'BadLogin'),
    (403, 'Forbidden'),
    (422, 'BadLogin'),
    (429, 'RateLimited'),
    (500, 'Service'),
    (502, 'Service'),
    (503, 'Service'),
    (504, 'Service'),
    (302, 'Service'),
  ]) {
    test(
      'HTTP $status is sanitized and redirects never receive credentials',
      () async {
        final http = Client(
          Response(status, 'synthetic-password/token/private-url'),
        );
        await HttpOverrides.runZoned(() async {
          final api = KundelikClient();
          addTearDown(api.close);
          await expectLater(
            api.login('synthetic-student', 'synthetic-password'),
            throwsA(
              isA<KundelikFailure>().having(
                (e) => e.key,
                'key',
                'kundelik$key',
              ),
            ),
          );
        }, createHttpClient: (_) => http);
        expect(http.urls, [
          Uri.parse('https://api.kundelik.kz/v2/authorizations/bycredentials'),
        ]);
        expect(http.request.followRedirects, isFalse);
        expect(http.request.aborted, isTrue);
        expect(
          http.request.headers.values.containsKey('access-token'),
          isFalse,
        );
      },
    );
  }

  test(
    'malformed self-profile and oversized responses never create a session',
    () async {
      for (final profile in [
        {'id': 0, 'firstName': 'Test'},
        {'id': 1},
        {'id': 'https://unrelated.example/profile', 'firstName': 'Test'},
        {
          'id_str': '1001',
          'firstName': ['not-a-name'],
        },
      ]) {
        final api = KundelikClient(
          transport: (_, _, body) async => KundelikResponse(
            200,
            body == null
                ? jsonEncode(profile)
                : '{"accessToken":"synthetic-token"}',
          ),
        );
        addTearDown(api.close);
        await expectLater(
          api.login('student', 'password'),
          throwsA(isA<KundelikFailure>()),
        );
        expect(api.authenticated, isFalse);
      }
      final api = KundelikClient(
        transport: (_, _, _) async => KundelikResponse(
          200,
          jsonEncode({'accessToken': 'x' * (1024 * 1024)}),
        ),
      );
      addTearDown(api.close);
      await expectLater(
        api.login('student', 'password'),
        throwsA(isA<KundelikFailure>()),
      );
      expect(api.authenticated, isFalse);
    },
  );

  test(
    'changed live identity closes the session without importing the other profile',
    () async {
      final f = KundelikFixture();
      final api = f.client();
      addTearDown(api.close);
      await api.login('student', 'password');
      f.account = '1002';
      await expectLater(
        api.refresh(),
        throwsA(
          isA<KundelikFailure>().having(
            (e) => e.key,
            'key',
            'kundelikAccountChanged',
          ),
        ),
      );
      expect(api.authenticated, isFalse);
    },
  );

  test(
    'Retry-After is bounded and never triggers automatic retry loops',
    () async {
      var now = DateTime(2026, 11, 29), calls = 0;
      final api = KundelikClient(
        clock: () => now,
        transport: (_, _, _) async {
          calls++;
          return const KundelikResponse(429, '', retryAfter: '999999999');
        },
      );
      addTearDown(api.close);
      await expectLater(
        api.login('student', 'password'),
        throwsA(isA<KundelikFailure>()),
      );
      await expectLater(
        api.login('student', 'password'),
        throwsA(isA<KundelikFailure>()),
      );
      expect(calls, 1);
      now = now.add(const Duration(days: 1));
      await expectLater(
        api.login('student', 'password'),
        throwsA(isA<KundelikFailure>()),
      );
      expect(calls, 2);
    },
  );

  test(
    'invalid credentials, malformed JSON and unsafe header tokens fail closed',
    () async {
      final f = KundelikFixture();
      final api = f.client();
      addTearDown(api.close);
      for (final (login, password) in [
        ('', 'x'),
        ('student', ''),
        ('bad\nname', 'x'),
        ('x' * 513, 'password'),
        ('student', 'x' * 4097),
        ('student', '\u0000' * 4096),
      ]) {
        await expectLater(
          api.login(login, password),
          throwsA(isA<KundelikFailure>()),
        );
      }
      expect(f.requests, isEmpty);
      for (final body in [
        '<html>synthetic-sensitive-error</html>',
        '[]',
        '{"type":"authorizationFailed","description":"synthetic-password"}',
        '{"accessToken":"bad\\r\\nheader"}',
        jsonEncode({'accessToken': 'x' * 16385}),
        '${'[' * 40}0${']' * 40}',
      ]) {
        final malformed = KundelikClient(
          transport: (_, _, _) async => KundelikResponse(200, body),
        );
        addTearDown(malformed.close);
        await expectLater(
          malformed.login('student', 'password'),
          throwsA(
            isA<KundelikFailure>().having(
              (e) => e.toString(),
              'safe error',
              isNot(contains('synthetic-password')),
            ),
          ),
        );
        expect(malformed.authenticated, isFalse);
      }
    },
  );

  test(
    'transport exceptions and closure cannot expose secrets or revive a session',
    () async {
      final broken = KundelikClient(
        transport: (_, _, _) async => throw StateError('synthetic-password'),
      );
      addTearDown(broken.close);
      await expectLater(
        broken.login('student', 'password'),
        throwsA(
          isA<KundelikFailure>().having(
            (e) => e.toString(),
            'safe error',
            'kundelikNetwork',
          ),
        ),
      );
      final f = KundelikFixture()..pending = Completer<KundelikResponse>();
      final api = f.client();
      final pending = api.login('student', 'password');
      await Future<void>.delayed(Duration.zero);
      api.close();
      f.pending!.complete(
        const KundelikResponse(200, '{"accessToken":"late-token"}'),
      );
      await expectLater(pending, throwsA(isA<KundelikFailure>()));
      expect(api.authenticated, isFalse);
      expect(f.requests, hasLength(1));
    },
  );

  group('isolated account storage', () {
    late Directory temp;
    late LocalDatabase db;
    late MemoryVault backend;
    late KundelikLoginVault vault;
    late KundelikFixture f;
    final stores = <AppStore>[];
    AppStore create({LocalDatabase? database}) {
      final store = AppStore(
        database ?? db,
        kundelikFactory: f.client,
        kundelikVault: vault,
        loginVault: BilimclassLoginVault(backend: backend),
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
      temp = await Directory.systemTemp.createTemp('schoolhub-kundelik-');
      db = await LocalDatabase.open(directory: temp.path);
      backend = MemoryVault();
      vault = KundelikLoginVault(backend: backend);
      f = KundelikFixture();
    });
    tearDown(() async {
      for (final store in stores) {
        store.dispose();
      }
      stores.clear();
      await temp.delete(recursive: true);
    });

    test(
      'credentials stay in the OS vault, restart reconnects, sign-out clears them',
      () async {
        final s = create();
        await s.init();
        await s.connectKundelik('synthetic-student', 'synthetic-password');
        expect(s.source, 'kundelik');
        expect(s.kundelikConnected, isTrue);
        expect(s.bilimclassConnected, isFalse);
        expect((await vault.read())!.accountKey, f.account);
        expect(await s.savedBilimclassLogin(), isNull);
        expect(backend.value, isNot(contains('synthetic-kundelik-token')));
        await s.exportPersonal('${temp.path}/export.json');
        final data =
            jsonEncode(await db.load()) +
            await File('${temp.path}/export.json').readAsString();
        for (final secret in [
          'synthetic-student',
          'synthetic-password',
          'synthetic-kundelik-token',
          'discard-this',
        ]) {
          expect(data, isNot(contains(secret)));
        }
        s.dispose();
        stores.remove(s);
        final restarted = create();
        await restarted.init();
        expect(restarted.kundelikConnected, isFalse);
        await restarted.refresh();
        expect(restarted.kundelikConnected, isTrue);
        expect(f.authorizations, 2);
        await restarted.disconnectAccount();
        expect(await vault.read(), isNull);
        expect(restarted.diary, isNull);
        expect((await db.load())['kv'], isNot(contains('diary')));
      },
    );

    test('locked storage prevents any provider request', () async {
      final s = AppStore(
        db,
        kundelikFactory: f.client,
        kundelikVault: KundelikLoginVault(backend: LockedVault()),
      );
      stores.add(s);
      await s.init();
      await expectLater(
        s.connectKundelik('student', 'password'),
        throwsA(
          isA<KundelikFailure>().having(
            (e) => e.key,
            'key',
            'kundelikSecureStorage',
          ),
        ),
      );
      expect(f.requests, isEmpty);
      expect(s.diary, isNull);
    });

    test(
      'failed sign-out preserves the current account until vault deletion succeeds',
      () async {
        final s = create();
        await s.init();
        await s.connectKundelik('student', 'password');
        final before = jsonEncode(await db.load());
        backend.failClear = true;
        await expectLater(
          s.disconnectAccount(),
          throwsA(isA<KundelikFailure>()),
        );
        expect(s.kundelikConnected, isTrue);
        expect(jsonEncode(await db.load()), before);
        backend.failClear = false;
        await s.disconnectAccount();
        expect(s.diary, isNull);
        expect(await vault.read(), isNull);
      },
    );

    test(
      'failed Kundelik login keeps its cache and does not throttle BilimClass',
      () async {
        final bilim = Fixture();
        final s = AppStore(
          db,
          kundelikFactory: f.client,
          bilimclassFactory: bilim.client,
          kundelikVault: vault,
          loginVault: BilimclassLoginVault(backend: backend),
        );
        stores.add(s);
        await s.init();
        await s.connectKundelik('original', 'password');
        final previous = backend.value, before = jsonEncode(await db.load());
        f.reject = 401;
        await expectLater(
          s.connectKundelik('bad', 'wrong'),
          throwsA(isA<KundelikFailure>()),
        );
        expect(backend.value, previous);
        expect(jsonEncode(await db.load()), before);
        await s.connectBilimclass('synthetic-bilim', 'synthetic-password');
        expect(s.bilimclassConnected, isTrue);
        expect(s.kundelikConnected, isFalse);
        expect(await vault.read(), isNull);
        expect((await s.savedBilimclassLogin())!.login, 'synthetic-bilim');
      },
    );

    test('accounts and providers have distinct personal workspaces', () async {
      final s = create();
      await s.init();
      await s.connectKundelik('student-a', 'password-a');
      final a = f.account;
      await s.updateTask(
        Task('same-id', '', 'Private A', DateTime(2026, 12, 1), personal: true),
        note: 'Private A',
      );
      f.account = '1002';
      await s.connectKundelik('student-b', 'password-b');
      expect(s.personal, isEmpty);
      expect(s.tasks, isEmpty);
      f.account = a;
      await s.connectKundelik('student-a', 'password-a');
      expect(s.note('same-id'), 'Private A');
      expect(
        LocalDatabase.personalOwner('kundelik', '1001'),
        isNot(LocalDatabase.personalOwner('bilimclass', '1001')),
      );
      expect(await BilimclassLoginVault(backend: backend).read(), isNull);
      await BilimclassLoginVault(backend: backend).saveWithCommit(
        const SavedBilimclassLogin('synthetic-b', 'password-b', '1001'),
        () async {},
      );
      expect(await vault.read(), isNull);
    });

    test('failed sign-in and vault writes preserve the old account', () async {
      final s = create();
      await s.init();
      await s.connectKundelik('original', 'original-password');
      final previous = backend.value, data = jsonEncode(await db.load());
      backend.failWrite = true;
      f.account = '1002';
      await expectLater(
        s.connectKundelik('new', 'never-save-this'),
        throwsA(isA<KundelikFailure>()),
      );
      expect(backend.value, previous);
      expect(jsonEncode(await db.load()), data);
      expect(s.kundelikConnected, isTrue);
      expect(s.sourcePath, isNot('1002'));
    });

    test('database commit failure rolls back the saved credentials', () async {
      final broken = FailingSnapshotDatabase(db.path);
      final s = create(database: broken);
      await s.init();
      await s.connectKundelik('original', 'original-password');
      final previous = backend.value;
      broken.fail = true;
      f.account = '1002';
      await expectLater(
        s.connectKundelik('new', 'password-new'),
        throwsStateError,
      );
      expect(backend.value, previous);
      expect(s.sourcePath, isNot('1002'));
    });

    test(
      'saved sign-in cannot silently change the account after restart',
      () async {
        final s = create();
        await s.init();
        await s.connectKundelik('student', 'password');
        s.dispose();
        stores.remove(s);
        final before = jsonEncode(await db.load());
        f.account = '1002';
        final restarted = create();
        await restarted.init();
        await expectLater(
          restarted.refresh(),
          throwsA(
            isA<KundelikFailure>().having(
              (e) => e.key,
              'key',
              'kundelikAccountChanged',
            ),
          ),
        );
        expect(jsonEncode(await db.load()), before);
        expect(restarted.kundelikConnected, isFalse);
      },
    );

    test('an expired session reauthenticates exactly once', () async {
      final s = create();
      await s.init();
      await s.connectKundelik('student', 'password');
      f.expired = 1;
      await Future<void>.delayed(const Duration(seconds: 10));
      await s.refresh();
      expect(s.kundelikConnected, isTrue);
      expect(f.authorizations, 2);
    });

    test(
      'cancelling a late authorization never replaces the current diary',
      () async {
        final s = create();
        await s.init();
        await s.demo();
        final before = jsonEncode(await db.load());
        f.pending = Completer<KundelikResponse>();
        final pending = s.connectKundelik('student', 'password');
        await Future<void>.delayed(const Duration(milliseconds: 10));
        s.cancelKundelikLogin();
        f.pending!.complete(
          const KundelikResponse(200, '{"accessToken":"late-token"}'),
        );
        await expectLater(pending, throwsA(isA<KundelikFailure>()));
        expect(jsonEncode(await db.load()), before);
        expect(s.source, 'demo');
        expect(backend.value, isNull);
      },
    );
  });
}

import 'support/kundelik_oauth_fixture.dart';
import 'dart:io';
import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolhub/data/kundelik.dart';
import 'bilimclass_http_test.dart' show Client, Response;

class KundelikFixture {
  String account = '100000000000000001';
  int? reject;
  bool canRefresh = false;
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
      return KundelikResponse(
        200,
        syntheticGrant(account: account, refresh: canRefresh),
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

  KundelikClient client() => KundelikClient(
    registration: syntheticRegistration,
    codeProvider: (_) async => 'synthetic-code',
    transport: request,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Official OAuth protocol uses HTTPS, a POST body and a self-profile only',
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
      expect(auth.$1.toString(), 'https://api.kundelik.kz/v2/authorizations');
      expect(auth.$1.query, isEmpty);
      expect(auth.$2.containsKey('Access-Token'), isFalse);
      expect(auth.$3!['username'], isNull);
      expect(auth.$3!['password'], isNull);
      expect(auth.$3!['code'], 'synthetic-code');
      expect(auth.$3!['grant_type'], 'AuthorizationCode');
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
    (400, 'RequestRejected'),
    (401, 'ClientDenied'),
    (403, 'Forbidden'),
    (422, 'RequestRejected'),
    (429, 'RateLimited'),
    (500, 'Service'),
    (502, 'Service'),
    (503, 'Service'),
    (504, 'Service'),
    (302, 'Endpoint'),
    (404, 'Endpoint'),
    (405, 'Endpoint'),
    (410, 'Endpoint'),
    (418, 'RequestRejected'),
    (201, 'Response'),
  ]) {
    test(
      'HTTP $status is sanitized and redirects never receive credentials',
      () async {
        final http = Client(
          Response(status, 'synthetic-password/token/private-url'),
        );
        await HttpOverrides.runZoned(() async {
          final api = KundelikClient(
            registration: syntheticRegistration,
            codeProvider: (_) async => 'synthetic-code',
          );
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
          Uri.parse('https://api.kundelik.kz/v2/authorizations'),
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
          registration: syntheticRegistration,
          codeProvider: (_) async => 'synthetic-code',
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
        registration: syntheticRegistration,
        codeProvider: (_) async => 'synthetic-code',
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
        registration: syntheticRegistration,
        codeProvider: (_) async => 'synthetic-code',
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
    'user passwords are never transmitted; malformed JSON and unsafe tokens fail closed',
    () async {
      final f = KundelikFixture();
      final api = f.client();
      addTearDown(api.close);
      // The compatibility interface ignores user credentials entirely.
      await api.login(
        'synthetic-password-must-not-send',
        'synthetic-password-must-not-send',
      );
      expect(
        jsonEncode(f.requests.map((r) => r.$3).toList()),
        isNot(contains('must-not-send')),
      );
      for (final body in [
        '<html>synthetic-sensitive-error</html>',
        '[]',
        '{"type":"authorizationFailed","description":"synthetic-password"}',
        '{"accessToken":"bad\\r\\nheader"}',
        jsonEncode({'accessToken': 'x' * 16385}),
        '${'[' * 40}0${']' * 40}',
      ]) {
        final malformed = KundelikClient(
          registration: syntheticRegistration,
          codeProvider: (_) async => 'synthetic-code',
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
        registration: syntheticRegistration,
        codeProvider: (_) async => 'synthetic-code',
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
}

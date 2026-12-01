import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolhub/core/failures.dart';
import 'package:schoolhub/data/kundelik.dart';
import 'package:schoolhub/data/kundelik_oauth.dart';
import 'support/kundelik_oauth_fixture.dart';

Future<KundelikRegistration> registration() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return KundelikRegistration(
    syntheticRegistration.clientId,
    syntheticRegistration.clientSecret,
    Uri.parse('http://127.0.0.1:$port/schoolhub/callback'),
  );
}

Future<(int, String)> callback(
  Uri uri, {
  String method = 'GET',
  String? host,
}) async {
  final http = HttpClient();
  try {
    final req = await http.openUrl(method, uri);
    if (host != null) req.headers.set(HttpHeaders.hostHeader, host);
    final reply = await req.close();
    expect(reply.headers.value('cache-control'), 'no-store');
    return (reply.statusCode, await utf8.decoder.bind(reply).join());
  } finally {
    http.close(force: true);
  }
}

void main() {
  test(
    'no official registration means no network or password submission',
    () async {
      int requests = 0;
      final api = KundelikClient(
        transport: (_, _, _) async {
          requests++;
          return const KundelikResponse(500, '');
        },
      );
      addTearDown(api.close);
      await expectLater(
        api.login('synthetic-login', 'synthetic-password'),
        throwsA(
          isA<KundelikFailure>().having(
            (e) => e.key,
            'key',
            'kundelikRegistrationRequired',
          ),
        ),
      );
      expect(requests, 0);
    },
  );
  test(
    'OAuth uses minimum scopes, state and approved loopback; bad callbacks do not authorize',
    () async {
      final config = await registration();
      final flow = KundelikOAuthFlow((url) async {
        final authorization = Uri.parse(url),
            query = Uri.parse(url).queryParameters;
        expect(authorization.origin, 'https://login.kundelik.kz');
        expect(authorization.path, '/oauth2');
        expect(query['response_type'], 'code');
        expect(query['scope'], 'CommonInfo,EducationalInfo');
        expect(query.containsKey('client_secret'), isFalse);
        expect(query['state']!.length, greaterThanOrEqualTo(43));
        final good = config.redirectUri.replace(
          queryParameters: {
            'state': query['state']!,
            'code': 'synthetic-one-use-code',
          },
        );
        for (final invalid in [
          good.replace(
            queryParameters: {
              'state': 'wrong',
              'code': 'synthetic-private-code',
            },
          ),
          good.replace(path: '/other'),
          good.replace(
            query:
                'state=${query['state']}&state=duplicate&code=synthetic-private-code',
          ),
        ]) {
          final reply = await callback(invalid);
          expect(reply.$1, 400);
          expect(reply.$2, 'SchoolHub');
        }
        expect((await callback(good, host: 'unrelated.invalid')).$1, 400);
        expect((await callback(good, method: 'POST')).$1, 400);
        expect(await callback(good), (200, 'SchoolHub'));
      });
      addTearDown(flow.close);
      expect(await flow.authorize(config), 'synthetic-one-use-code');
    },
  );
  for (final (error, key) in [
    ('access_denied', 'kundelikAuthorizationDenied'),
    ('unauthorized_client', 'kundelikClientDenied'),
    ('invalid_scope', 'kundelikScopeDenied'),
  ]) {
    test('OAuth $error is safe and does not reflect server fields', () async {
      final config = await registration();
      final flow = KundelikOAuthFlow((url) async {
        final reply = await callback(
          config.redirectUri.replace(
            queryParameters: {
              'state': Uri.parse(url).queryParameters['state']!,
              'error': error,
              'error_description': 'synthetic-private-value',
            },
          ),
        );
        expect(reply.$2, 'SchoolHub');
      });
      addTearDown(flow.close);
      await expectLater(
        flow.authorize(config),
        throwsA(isA<AppFailure>().having((e) => e.key, 'safe key', key)),
      );
    });
  }
  test(
    'browser launcher failure, stalled launcher and cancellation are bounded',
    () async {
      final config = await registration();
      final broken = KundelikOAuthFlow(
        (_) async => throw StateError('synthetic-private-error'),
      );
      await expectLater(
        broken.authorize(config),
        throwsA(
          isA<AppFailure>().having(
            (e) => e.key,
            'key',
            'kundelikAuthorizationUnavailable',
          ),
        ),
      );
      broken.close();
      final stalled = KundelikOAuthFlow(
        (_) => Completer<void>().future,
        timeout: const Duration(milliseconds: 100),
      );
      await expectLater(
        stalled.authorize(config),
        throwsA(
          isA<AppFailure>().having(
            (e) => e.key,
            'key',
            'kundelikAuthorizationTimeout',
          ),
        ),
      );
      stalled.close();
      final opened = Completer<void>();
      final cancel = KundelikOAuthFlow((_) async {
        opened.complete();
      });
      final pending = cancel.authorize(config);
      final assertion = expectLater(
        pending,
        throwsA(
          isA<AppFailure>().having((e) => e.key, 'key', 'kundelikCancelled'),
        ),
      );
      await opened.future;
      cancel.close();
      await assertion;
    },
  );
  test(
    'registration rejects remote callbacks, embedded credentials and unsafe IDs',
    () {
      for (final uri in [
        'https://unrelated.invalid/callback',
        'http://localhost:24873/callback',
        'http://127.0.0.1:80/callback',
        'http://u@127.0.0.1:24873/callback',
        'http://127.0.0.1:24873/callback?x=y',
      ]) {
        expect(
          () => KundelikRegistration(
            syntheticRegistration.clientId,
            syntheticRegistration.clientSecret,
            Uri.parse(uri),
          ).validate(),
          throwsA(isA<AppFailure>()),
        );
      }
    },
  );
  test(
    'refresh token is renewed once, bound to original identity and never placed in URL',
    () async {
      int renewals = 0, profiles = 0;
      final api = KundelikClient(
        registration: syntheticRegistration,
        codeProvider: (_) async => 'synthetic-code',
        transport: (uri, headers, body) async {
          expect(uri.query, isEmpty);
          if (body != null) {
            expect(uri.path, '/v2/authorizations');
            if (body['grant_type'] == 'RefreshToken') {
              renewals++;
              expect(body['refreshToken'], 'synthetic-refresh-token');
            }
            return KundelikResponse(200, syntheticGrant(refresh: true));
          }
          if (++profiles == 2) {
            return const KundelikResponse(
              401,
              '{"type":"AuthorizationInvalidToken"}',
            );
          }
          return const KundelikResponse(
            200,
            '{"id":1001,"firstName":"Synthetic"}',
          );
        },
      );
      addTearDown(api.close);
      await api.login('', '');
      await api.refresh();
      expect(renewals, 1);
      expect(profiles, 3);
      final restored = KundelikClient(registration: syntheticRegistration);
      addTearDown(restored.close);
      restored.restoreSession(api.exportSession());
      expect(restored.accountKey, '1001');
      expect(
        () => restored.restoreSession({'provider': 'kundelik', 'version': 2}),
        throwsA(isA<KundelikFailure>()),
      );
    },
  );
  test(
    'missing educational consent never fetches a profile or creates a session',
    () async {
      int calls = 0;
      final api = KundelikClient(
        registration: syntheticRegistration,
        codeProvider: (_) async => 'synthetic-code',
        transport: (_, _, _) async {
          calls++;
          final grant = jsonDecode(syntheticGrant()) as Map<String, dynamic>;
          grant['scope'] = 'CommonInfo';
          return KundelikResponse(200, jsonEncode(grant));
        },
      );
      addTearDown(api.close);
      await expectLater(
        api.login('', ''),
        throwsA(
          isA<KundelikFailure>().having(
            (e) => e.key,
            'key',
            'kundelikScopeDenied',
          ),
        ),
      );
      expect(calls, 1);
      expect(api.authenticated, isFalse);
    },
  );
  test(
    'a rotated token belonging to another user is rejected before fetching that user',
    () async {
      int profiles = 0, exchanges = 0;
      final api = KundelikClient(
        registration: syntheticRegistration,
        codeProvider: (_) async => 'synthetic-code',
        transport: (_, _, body) async {
          if (body != null) {
            exchanges++;
            return KundelikResponse(
              200,
              syntheticGrant(
                account: exchanges == 1 ? '1001' : '9999',
                refresh: true,
              ),
            );
          }
          if (++profiles > 1) return const KundelikResponse(401, '');
          return const KundelikResponse(
            200,
            '{"id":1001,"firstName":"Synthetic"}',
          );
        },
      );
      addTearDown(api.close);
      await api.login('', '');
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
      expect(profiles, 2);
      expect(exchanges, 2);
    },
  );
  test(
    'rejected refresh expires the session with no browser or password fallback',
    () async {
      int profiles = 0, exchanges = 0, browsers = 0;
      final api = KundelikClient(
        registration: syntheticRegistration,
        codeProvider: (_) async {
          browsers++;
          return 'synthetic-code';
        },
        transport: (_, _, body) async {
          if (body != null) {
            if (++exchanges > 1) {
              return const KundelikResponse(
                401,
                '{"type":"AuthorizationInvalidToken"}',
              );
            }
            return KundelikResponse(200, syntheticGrant(refresh: true));
          }
          if (++profiles > 1) return const KundelikResponse(401, '');
          return const KundelikResponse(
            200,
            '{"id":1001,"firstName":"Synthetic"}',
          );
        },
      );
      addTearDown(api.close);
      await api.login('', '');
      await expectLater(
        api.refresh(),
        throwsA(
          isA<KundelikFailure>().having(
            (e) => e.key,
            'key',
            'kundelikSessionExpired',
          ),
        ),
      );
      expect(exchanges, 2);
      expect(browsers, 1);
      expect(api.authenticated, isFalse);
    },
  );
  for (final type in [
    'AuthorizationOutOfScope',
    'AuthorizationNotOwner',
    'ParameterInvalid',
    'ApiResourceUnavailable',
    'ApiRequestLimit',
  ]) {
    test('documented API error $type keeps safe distinctions', () async {
      final api = KundelikClient(
        registration: syntheticRegistration,
        codeProvider: (_) async => 'synthetic-code',
        transport: (_, _, _) async => KundelikResponse(
          403,
          jsonEncode({'type': type, 'description': 'synthetic-private-value'}),
        ),
      );
      addTearDown(api.close);
      final key = {
        'AuthorizationOutOfScope': 'ScopeDenied',
        'AuthorizationNotOwner': 'Forbidden',
        'ParameterInvalid': 'RequestRejected',
        'ApiResourceUnavailable': 'Endpoint',
        'ApiRequestLimit': 'RateLimited',
      }[type];
      await expectLater(
        api.login('', ''),
        throwsA(
          isA<KundelikFailure>().having(
            (e) => e.key,
            'safe key',
            'kundelik$key',
          ),
        ),
      );
    });
  }
}

import 'support/kundelik_oauth_fixture.dart';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolhub/core/store.dart';
import 'package:schoolhub/data/database.dart';
import 'package:schoolhub/data/kundelik.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'server backoff preserves the original status and operation without a second password request',
    () async {
      int requests = 0;
      final api = KundelikClient(
        registration: syntheticRegistration,
        codeProvider: (_) async => 'synthetic-code',
        transport: (uri, headers, body) async {
          requests++;
          return const KundelikResponse(
            503,
            'synthetic-private-password/token/body',
          );
        },
      );
      addTearDown(api.close);
      for (int attempt = 0; attempt < 2; attempt++) {
        await expectLater(
          api.login('synthetic', 'synthetic-private-password'),
          throwsA(
            isA<KundelikFailure>()
                .having((e) => e.key, 'reason', 'kundelikService')
                .having((e) => e.diagnosticCode, 'code', 'K-AUTH-HTTP503'),
          ),
        );
      }
      expect(requests, 1);
    },
  );
  test(
    'a failing self-membership call is not reported as an authentication failure',
    () async {
      final api = KundelikClient(
        registration: syntheticRegistration,
        codeProvider: (_) async => 'synthetic-code',
        transport: (uri, headers, body) async {
          if (body != null) {
            return KundelikResponse(200, syntheticGrant());
          }
          if (uri.path == '/v2/users/me') {
            return KundelikResponse(
              200,
              jsonEncode({
                'id': 1001,
                'personId': 2001,
                'roles': ['EduStudent'],
                'firstName': 'Synthetic',
              }),
            );
          }
          expect(uri.path, '/v2/users/me/edu-groups');
          return const KundelikResponse(500, 'synthetic-sensitive-body');
        },
        pause: (_) async {},
      );
      addTearDown(api.close);
      await api.login('synthetic', 'synthetic-password');
      await expectLater(
        api.refresh(),
        throwsA(
          isA<KundelikFailure>().having(
            (e) => e.diagnosticCode,
            'code',
            'K-MEMBERSHIPS-HTTP500',
          ),
        ),
      );
    },
  );
  test('HTTP 200 API errors receive only fixed error labels', () async {
    final api = KundelikClient(
      registration: syntheticRegistration,
      codeProvider: (_) async => 'synthetic-code',
      transport: (uri, headers, body) async => const KundelikResponse(
        200,
        '{"type":"apiServerError","description":"synthetic-private-error-body"}',
      ),
    );
    addTearDown(api.close);
    await expectLater(
      api.login('synthetic', 'synthetic-password'),
      throwsA(
        isA<KundelikFailure>().having(
          (e) => e.diagnosticCode,
          'code',
          'K-AUTH-HTTP200-API_SERVER',
        ),
      ),
    );
  });
  test(
    'localized diagnostics contain no URL, identity, credential or server body',
    () {
      final store = AppStore(const LocalDatabase('/unused'));
      addTearDown(store.dispose);
      for (final language in ['ru', 'kk', 'en']) {
        store.language = language;
        final message = store.errorText(
          const KundelikFailure(
            'kundelikEndpoint',
            httpStatus: 404,
            operation: KundelikOperation.bells,
          ),
        );
        expect(message, contains('K-BELLS-HTTP404'));
        expect(message, contains(store.t('kundelikDiagnosticCode')));
        for (final value in [
          'https://',
          'synthetic',
          'password',
          'token',
          '/v2/',
          '2001',
        ]) {
          expect(message, isNot(contains(value)));
        }
      }
      expect(
        const KundelikFailure(
          'kundelikResponse',
          httpStatus: 123456,
          operation: KundelikOperation.profile,
        ).diagnosticCode,
        'K-PROFILE-FORMAT',
      );
    },
  );
}

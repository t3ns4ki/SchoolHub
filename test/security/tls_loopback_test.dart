import '../support/kundelik_oauth_fixture.dart';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolhub/data/bilimclass.dart';
import 'package:schoolhub/data/kundelik.dart';
import 'package:schoolhub/data/source.dart';
import 'package:schoolhub/core/failures.dart';

class LoopbackHttp extends HttpOverrides {
  HttpClient real() => super.createHttpClient(null);
}

class LoopbackClient extends Fake implements HttpClient {
  final HttpClient delegate;
  final Uri loopback;
  final String host;
  LoopbackClient(this.delegate, this.loopback, this.host);
  @override
  set connectionTimeout(Duration? value) => delegate.connectionTimeout = value;
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    expect(url.host, host);
    return delegate.openUrl(method, loopback);
  }

  @override
  void close({bool force = false}) => delegate.close(force: force);
}

void main() {
  for (final provider in ['bilimclass', 'kundelik']) {
    test(
      '$provider self-signed loopback TLS is rejected before sending credentials',
      () async {
        final folder = await Directory.systemTemp.createTemp(
          'schoolhub-local-tls-',
        );
        HttpServer? server;
        DiaryAccountClient? api;
        try {
          final cert = '${folder.path}/test.crt';
          final key = '${folder.path}/test.key';
          final generated = await Process.run('openssl', [
            'req',
            '-x509',
            '-newkey',
            'rsa:2048',
            '-nodes',
            '-days',
            '1',
            '-subj',
            '/CN=localhost',
            '-keyout',
            key,
            '-out',
            cert,
          ]);
          expect(generated.exitCode, 0);
          final context = SecurityContext()
            ..useCertificateChain(cert)
            ..usePrivateKey(key);
          server = await HttpServer.bindSecure(
            InternetAddress.loopbackIPv4,
            0,
            context,
          );
          var requests = 0;
          final subscription = server.listen((request) {
            requests++;
            request.response.close();
          }, onError: (Object _) {});
          final transport = LoopbackClient(
            LoopbackHttp().real(),
            Uri.parse('https://127.0.0.1:${server.port}/'),
            provider == 'kundelik' ? 'api.kundelik.kz' : 'api.bilimclass.kz',
          );
          await HttpOverrides.runZoned(() async {
            api = provider == 'kundelik'
                ? KundelikClient(
                    registration: syntheticRegistration,
                    codeProvider: (_) async => 'synthetic-code',
                  )
                : BilimclassClient();
            await expectLater(
              api!.login('synthetic-login', 'synthetic-password'),
              throwsA(
                isA<SchoolLoginFailure>().having(
                  (e) => e.key,
                  'key',
                  provider == 'kundelik' ? 'kundelikNetwork' : 'bilimNetwork',
                ),
              ),
            );
          }, createHttpClient: (_) => transport);
          expect(requests, 0);
          await subscription.cancel();
        } finally {
          api?.close();
          await server?.close(force: true);
          await folder.delete(recursive: true);
        }
      },
      skip: Platform.isWindows
          ? 'Loopback TLS test uses OpenSSL on Linux CI; mock HTTP tests run on Windows.'
          : false,
    );
  }
}

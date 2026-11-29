import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolhub/data/bilimclass.dart';

class LoopbackHttp extends HttpOverrides {
  HttpClient real() => super.createHttpClient(null);
}

class LoopbackClient extends Fake implements HttpClient {
  final HttpClient delegate;
  final Uri loopback;
  LoopbackClient(this.delegate, this.loopback);
  @override
  set connectionTimeout(Duration? value) => delegate.connectionTimeout = value;
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    expect(url.host, 'api.bilimclass.kz');
    return delegate.openUrl(method, loopback);
  }

  @override
  void close({bool force = false}) => delegate.close(force: force);
}

void main() {
  test(
    'self-signed loopback TLS is rejected before sending credentials',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'schoolhub-local-tls-',
      );
      HttpServer? server;
      BilimclassClient? api;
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
        );
        await HttpOverrides.runZoned(() async {
          api = BilimclassClient();
          await expectLater(
            api!.login('synthetic-login', 'synthetic-password'),
            throwsA(
              isA<BilimclassFailure>().having(
                (e) => e.key,
                'key',
                'bilimNetwork',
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

import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

/// Every test is offline by default. Mock HTTP tests install an explicit nested
/// override; only the dedicated loopback TLS test may construct a real client.
class OfflineClient extends Fake implements HttpClient {
  @override
  set connectionTimeout(Duration? value) {}
  @override
  void close({bool force = false}) {}
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      throw StateError(
        'Live network is disabled in SchoolHub tests; use a mock API',
      );
}

Future<void> testExecutable(FutureOr<void> Function() testMain) =>
    HttpOverrides.runZoned(() async {
      await testMain();
    }, createHttpClient: (_) => OfflineClient());

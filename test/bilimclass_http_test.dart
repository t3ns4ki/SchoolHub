import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolhub/data/bilimclass.dart';

class Headers extends Fake implements HttpHeaders {
  final values = <String, String>{};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) =>
      values[name.toLowerCase()] = value.toString();
  @override
  String? value(String name) => values[name.toLowerCase()];
}

class Response extends Stream<List<int>> implements HttpClientResponse {
  @override
  final int statusCode;
  @override
  final Headers headers = Headers();
  @override
  final List<Cookie> cookies = [];
  final String body;
  Response(this.statusCode, this.body);
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream.value(utf8.encode(body)).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Request extends Fake implements HttpClientRequest {
  @override
  final Headers headers = Headers();
  @override
  bool followRedirects = true;
  final Response response;
  String? body;
  Request(this.response);
  bool aborted = false;
  @override
  void abort([Object? exception, StackTrace? stackTrace]) {
    aborted = true;
  }

  @override
  void write(Object? object) => body = object.toString();
  @override
  Future<HttpClientResponse> close() async => response;
}

class Client extends Fake implements HttpClient {
  final Request request;
  final urls = <Uri>[];
  Client(Response response) : request = Request(response);
  @override
  set connectionTimeout(Duration? value) {}
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    expect(method, 'POST');
    urls.add(url);
    return request;
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test(
    'session cookies stay in memory and only valid first-party cookies are reused',
    () async {
      final response =
          Response(
              200,
              jsonEncode({
                'access_token': 'synthetic-access',
                'user_info': {
                  'userId': 1,
                  'school_id': 2,
                  'firstname': 'Test',
                  'chatToken': 'synthetic-chat',
                  'group': {'id': 3, 'name': '9 A'},
                  'studentInfo': {'studentGroupUuid': 'group-1'},
                  'school': {
                    'name': 'Test School',
                    'eduYears': [
                      {'eduYear': 2026, 'isCurrent': true},
                    ],
                  },
                },
              }),
            )
            ..cookies.addAll([
              Cookie('session', 'first-party')
                ..domain = '.bilimclass.kz'
                ..path = '/api'
                ..secure = true,
              Cookie('other', 'not-forwarded')..domain = 'unrelated.example',
              Cookie('expired', 'not-forwarded')..maxAge = 0,
            ]);
      final http = Client(response);
      await HttpOverrides.runZoned(() async {
        final client = BilimclassClient(clock: () => DateTime(2026, 11, 28));
        await client.login('test', 'test');
        await client.login('test', 'test');
        expect(http.request.headers.values['cookie'], 'session=first-party');
        client.close();
        await expectLater(
          client.login('test', 'test'),
          throwsA(
            isA<BilimclassFailure>().having(
              (e) => e.key,
              'key',
              'bilimCancelled',
            ),
          ),
        );
        expect(http.urls, hasLength(2));
      }, createHttpClient: (_) => http);
    },
  );
  for (final (status, key) in [
    (401, 'bilimBadLogin'),
    (403, 'bilimForbidden'),
    (426, 'bilimUpgrade'),
    (429, 'bilimRateLimited'),
    (500, 'bilimService'),
    (302, 'bilimService'),
  ]) {
    test(
      'HTTP $status is safe, redirect is never followed, rate limit is respected',
      () async {
        final response =
            Response(status, '{"message":"sensitive-server-value"}')
              ..headers.values['location'] = 'https://unrelated.example/login'
              ..headers.values['retry-after'] = '30';
        final http = Client(response);
        await HttpOverrides.runZoned(() async {
          final client = BilimclassClient(clock: () => DateTime(2026, 11, 28));
          addTearDown(client.close);
          await expectLater(
            client.login('local-test', 'local-only-password'),
            throwsA(
              isA<BilimclassFailure>()
                  .having((e) => e.key, 'key', key)
                  .having(
                    (e) => e.toString(),
                    'no server body',
                    isNot(contains('sensitive-server-value')),
                  ),
            ),
          );
          expect(http.request.followRedirects, isFalse);
          expect(http.urls.single.host, 'api.bilimclass.kz');
          expect(
            jsonDecode(http.request.body!)['password'],
            'local-only-password',
          );
          if (status == 429) {
            await expectLater(
              client.login('local-test', 'local-only-password'),
              throwsA(isA<BilimclassFailure>()),
            );
            expect(http.urls, hasLength(1));
          }
        }, createHttpClient: (_) => http);
      },
    );
  }
  test('malformed JSON is reported without echoing the server body', () async {
    final http = Client(Response(200, 'not JSON: sensitive-server-value'));
    await HttpOverrides.runZoned(() async {
      final client = BilimclassClient();
      addTearDown(client.close);
      await expectLater(
        client.login('test', 'test'),
        throwsA(
          isA<BilimclassFailure>().having((e) => e.key, 'key', 'bilimResponse'),
        ),
      );
    }, createHttpClient: (_) => http);
  });
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolhub/core/models.dart';
import 'package:schoolhub/core/store.dart';
import 'package:schoolhub/data/bilimclass.dart';
import 'package:schoolhub/data/bilimclass_login_vault.dart';
import 'package:schoolhub/data/database.dart';
import 'package:schoolhub/data/desktop.dart';
import 'package:schoolhub/data/safe_input.dart';
import '../bilimclass_credentials_test.dart' show MemoryVault;
import '../bilimclass_http_test.dart' as http;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'parser limits depth before decoding untrusted JSON and handles escaped strings',
    () {
      final deep = '${'[' * 70}0${']' * 70}';
      expect(() => decodeBoundedJson(deep), throwsFormatException);
      expect(
        decodeBoundedJson(
          jsonEncode({'text': '[ { \\" quotation', 'ok': true}),
        ),
        isA<Map>(),
      );
      final raw =
          jsonDecode(File('assets/demo.json').readAsStringSync())
              as Map<String, dynamic>;
      final nested = StringBuffer(jsonEncode(raw)..toString());
      expect(
        () => Diary.parse('${'[' * 70}${nested.toString()}${']' * 70}'),
        throwsFormatException,
      );
    },
  );
  test('stream byte limits apply during read, not only before it', () async {
    await expectLater(
      readBoundedBytes(
        Stream.fromIterable([List.filled(6, 1), List.filled(6, 2)]),
        maximum: 10,
      ),
      throwsFormatException,
    );
    final controller = StreamController<List<int>>();
    var cancelled = false;
    controller.onCancel = () => cancelled = true;
    await expectLater(
      readBoundedBytes(
        controller.stream,
        maximum: 10,
        deadline: const Duration(milliseconds: 30),
      ),
      throwsA(isA<TimeoutException>()),
    );
    expect(cancelled, isTrue);
    await controller.close();
  });
  test(
    'user-facing errors never render JSON snippets, credentials or filesystem paths',
    () {
      final s = AppStore(const LocalDatabase('/unused'));
      addTearDown(s.dispose);
      const canary = 'SYNTHETIC_PRIVATE_CANARY';
      for (final error in [
        const FormatException('bad', '{"password":"$canary"}'),
        const FileSystemException('bad', '/private/$canary'),
        StateError(canary),
      ]) {
        expect(s.errorText(error), isNot(contains(canary)));
        expect(s.errorText(error), isNot(contains('/private/')));
      }
    },
  );
  test(
    'export refuses a symlink without overwriting its target',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'schoolhub-export-security-',
      );
      addTearDown(() => root.delete(recursive: true));
      final target = File('${root.path}/protected.txt');
      await target.writeAsString('sentinel');
      final link = Link('${root.path}/export.json');
      await link.create(target.path);
      await expectLater(
        Desktop.writeText(link.path, 'fake-export'),
        throwsA(isA<FileSystemException>()),
      );
      expect(await target.readAsString(), 'sentinel');
      final normal = File('${root.path}/normal.json');
      await normal.writeAsString('old');
      await Desktop.writeText(normal.path, 'new');
      expect(await normal.readAsString(), 'new');
      expect(
        (await root.list().toList()).where(
          (p) => p.path.contains('.schoolhub-export-'),
        ),
        isEmpty,
      );
      if (Platform.isLinux) expect((await normal.stat()).mode & 0x1ff, 0x180);
    },
    skip: Platform.isWindows
        ? 'Symlink creation needs extra Windows privileges; this test runs on Linux.'
        : false,
  );
  test('429 cooldown survives disposal of a failed candidate client', () async {
    var requests = 0;
    final s = AppStore(
      const LocalDatabase('/unused'),
      loginVault: BilimclassLoginVault(backend: MemoryVault()),
      bilimclassFactory: () => BilimclassClient(
        transport: (uri, headers, body) async {
          requests++;
          throw const BilimclassFailure(
            'bilimRateLimited',
            retryAfter: Duration(minutes: 5),
          );
        },
      ),
    );
    addTearDown(s.dispose);
    await expectLater(
      s.connectBilimclass('fake', 'fake'),
      throwsA(isA<BilimclassFailure>()),
    );
    await expectLater(
      s.connectBilimclass('fake', 'fake'),
      throwsA(
        isA<BilimclassFailure>().having(
          (e) => e.key,
          'key',
          'bilimRateLimited',
        ),
      ),
    );
    expect(requests, 1);
  });
  test(
    'Retry-After supports an HTTP date and is not shortened to fifteen minutes',
    () async {
      final now = DateTime.utc(2026, 11, 29, 12);
      final response = http.Response(429, '{"password":"SYNTHETIC_CANARY"}');
      response.headers.set(
        'retry-after',
        HttpDate.format(now.add(const Duration(hours: 1))),
      );
      final client = http.Client(response);
      await HttpOverrides.runZoned(() async {
        final api = BilimclassClient(clock: () => now);
        addTearDown(api.close);
        await expectLater(
          api.login('fake', 'fake'),
          throwsA(
            isA<BilimclassFailure>().having(
              (e) => e.retryAfter,
              'retryAfter',
              const Duration(hours: 1),
            ),
          ),
        );
        expect(client.request.aborted, isTrue);
      }, createHttpClient: (_) => client);
    },
  );
  for (final status in [401, 403, 429, 500, 502, 503, 504]) {
    test(
      'HTTP $status preserves a sanitized error and never follows a redirect',
      () async {
        final client = http.Client(
          http.Response(status, '{"password":"SYNTHETIC_CANARY"}'),
        );
        await HttpOverrides.runZoned(() async {
          final api = BilimclassClient();
          addTearDown(api.close);
          await expectLater(
            api.login('fake', 'fake'),
            throwsA(
              isA<BilimclassFailure>().having(
                (e) => e.toString(),
                'message',
                isNot(contains('SYNTHETIC_CANARY')),
              ),
            ),
          );
          expect(client.request.followRedirects, isFalse);
          expect(client.urls.single.host, 'api.bilimclass.kz');
          expect(client.urls.single.query, isEmpty);
        }, createHttpClient: (_) => client);
      },
    );
  }
}

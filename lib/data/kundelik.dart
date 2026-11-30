import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import '../core/app_info.dart';
import 'kundelik_diary.dart';
import '../core/failures.dart';
import '../core/models.dart';
import 'safe_input.dart';
import 'source.dart';

class KundelikFailure extends SchoolLoginFailure {
  const KundelikFailure(super.key, {super.retryAfter});
}

class KundelikResponse {
  final int status;
  final String body;
  final String? retryAfter;
  const KundelikResponse(this.status, this.body, {this.retryAfter});
}

typedef KundelikTransport =
    Future<KundelikResponse> Function(
      Uri uri,
      Map<String, String> headers,
      Map<String, dynamic>? body,
    );

/// Dart adaptation of Bs0Dd/KunAPIPy, commit 3dba3d3 (Unlicense).
/// Educational fields follow the official Partners API 2.0 schema. Only the
/// authenticated pupil's memberships and person-scoped records are requested.
/// No browser scraping, Python runtime, proxy server or third-party requests.
class KundelikClient implements DiaryAccountClient {
  // Public compatibility parameters published by KunAPIPy, not user secrets.
  // Deployments with their own registered client can override these at build time.
  static const _clientId = String.fromEnvironment(
    'SCHOOLHUB_KUNDELIK_CLIENT_ID',
    defaultValue: '387d44e3-e0c9-4265-a9e4-a4caaad5111c',
  );
  static const _clientSecret = String.fromEnvironment(
    'SCHOOLHUB_KUNDELIK_CLIENT_SECRET',
    defaultValue: '8a7d709c-fdbb-4047-b0ea-8947afe89d67',
  );
  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15);
  final KundelikTransport? transport;
  final DateTime Function() clock;
  String? _access, _account;
  bool _closed = false, _educationScope = false;
  int _received = 0;
  final Future<void> Function(Duration) pause;
  DateTime? _retryAfter;
  KundelikClient({
    this.transport,
    DateTime Function()? clock,
    Future<void> Function(Duration)? pause,
  }) : clock = clock ?? DateTime.now,
       pause = pause ?? Future<void>.delayed;

  @override
  bool get authenticated => !_closed && _access != null && _account != null;
  @override
  String get accountKey {
    if (!authenticated) throw const KundelikFailure('kundelikSessionExpired');
    return _account!;
  }

  KundelikFailure failure(String suffix, {Duration? delay}) =>
      KundelikFailure('kundelik$suffix', retryAfter: delay);

  Duration _delay(String? value, {int fallback = 60}) {
    var seconds = int.tryParse(value ?? '');
    if (seconds == null && value != null) {
      try {
        seconds = HttpDate.parse(value).difference(clock()).inSeconds;
      } on FormatException {
        /* Use a bounded fallback. */
      }
    }
    return Duration(seconds: (seconds ?? fallback).clamp(10, 86400));
  }

  Future<dynamic> _request({
    Map<String, dynamic>? body,
    String? path,
    Map<String, dynamic>? query,
  }) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        return await _requestOnce(body: body, path: path, query: query);
      } on KundelikFailure catch (error) {
        // Password submissions and HTTP errors are never automatically repeated.
        if (body != null ||
            attempt != 0 ||
            error.key != 'kundelikNetwork' ||
            _closed) {
          rethrow;
        }
        await pause(const Duration(seconds: 1));
      }
    }
    throw failure('Network');
  }

  Future<dynamic> _requestOnce({
    Map<String, dynamic>? body,
    String? path,
    Map<String, dynamic>? query,
  }) async {
    if (_closed) throw failure('Cancelled');
    if (_retryAfter != null && clock().isBefore(_retryAfter!)) {
      throw failure('RateLimited', delay: _retryAfter!.difference(clock()));
    }
    // Credentials have one fixed destination. Educational paths are constructed
    // from validated self-membership IDs; the authority never comes from input.
    final endpoint = body != null
        ? '/v2/authorizations/bycredentials'
        : path ?? '/v2/users/me';
    if (!endpoint.startsWith('/v2/') ||
        endpoint.contains('..') ||
        endpoint.contains(RegExp(r'[\x00-\x20]'))) {
      throw failure('Response');
    }
    final maximum = path == null ? 1024 * 1024 : 8 * 1024 * 1024;
    final uri = Uri.https(
      'api.kundelik.kz',
      endpoint,
      body == null ? query : null,
    );
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'User-Agent': 'SchoolHub/${AppInfo.build}',
      if (body == null && _access != null) 'Access-Token': _access!,
    };
    HttpClientRequest? active;
    bool succeeded = false, openingExpired = false;
    try {
      KundelikResponse result;
      if (transport != null) {
        result = await transport!(
          uri,
          headers,
          body,
        ).timeout(const Duration(seconds: 30));
      } else {
        final opening = _http.openUrl(body == null ? 'GET' : 'POST', uri);
        unawaited(
          opening.then<void>((r) {
            if (openingExpired || _closed) r.abort();
          }, onError: (Object _, StackTrace _) {}),
        );
        final request = await opening.timeout(
          const Duration(seconds: 15),
          onTimeout: () {
            openingExpired = true;
            throw TimeoutException('Connection deadline exceeded');
          },
        );
        active = request;
        if (_closed) throw failure('Cancelled');
        request.followRedirects = false;
        headers.forEach(request.headers.set);
        if (body != null) request.write(jsonEncode(body));
        final response = await request.close().timeout(
          const Duration(seconds: 15),
        );
        final status = response.statusCode;
        final retry = response.headers.value('retry-after');
        if (status == 200) {
          result = KundelikResponse(
            status,
            utf8.decode(await readBoundedBytes(response, maximum: maximum)),
            retryAfter: retry,
          );
        } else {
          // Error bodies may contain credentials or HTML; never decode or log them.
          await response.listen((_) {}).cancel();
          result = KundelikResponse(status, '', retryAfter: retry);
        }
      }
      if (_closed) throw failure('Cancelled');
      if (result.status != 200) {
        if (result.status == 429) {
          final delay = _delay(result.retryAfter);
          _retryAfter = clock().add(delay);
          throw failure('RateLimited', delay: delay);
        }
        if (body != null && [400, 401, 422].contains(result.status)) {
          throw failure('BadLogin');
        }
        if (result.status == 401) throw failure('SessionExpired');
        if (result.status == 403) throw failure('Forbidden');
        final delay = _delay(result.retryAfter, fallback: 30);
        _retryAfter = clock().add(delay);
        throw failure('Service', delay: delay);
      }
      final bytes = utf8.encode(result.body).length;
      _received += bytes;
      if (bytes > maximum || _received > 32 * 1024 * 1024) {
        throw failure('Response');
      }
      final raw = result.body;
      final decoded = bytes > 128 * 1024
          ? await Isolate.run(
              () => decodeBoundedJson(raw, maximum: maximum, depthLimit: 48),
            )
          : decodeBoundedJson(raw, maximum: maximum, depthLimit: 48);
      if (decoded is! Map<String, dynamic> && decoded is! List) {
        throw failure('Response');
      }
      if (decoded is Map<String, dynamic>) {
        final type = decoded['type'];
        if (type == 'authorizationFailed') {
          throw failure(body == null ? 'SessionExpired' : 'BadLogin');
        }
        if (type == 'apiServerError' || type == 'apiUnknownError') {
          throw failure('Service', delay: const Duration(seconds: 30));
        }
        if (type == 'parameterInvalid') throw failure('Response');
      }
      succeeded = true;
      return decoded;
    } on KundelikFailure {
      rethrow;
    } on FormatException {
      throw failure('Response');
    } on TimeoutException {
      throw failure('Network');
    } catch (_) {
      throw failure(_closed ? 'Cancelled' : 'Network');
    } finally {
      if (!succeeded) active?.abort();
    }
  }

  String _text(dynamic value, {bool required = false}) {
    if (value == null && !required) return '';
    if (value is! String ||
        value.length > 500 ||
        value.contains(RegExp(r'[\x00-\x1f\x7f]')) ||
        (required && value.trim().isEmpty)) {
      throw failure('Response');
    }
    return value.trim();
  }

  String _identity(Map<String, dynamic> user) {
    final value = user['id_str'] ?? user['id'];
    if (value is! String && value is! int) throw failure('Response');
    final id = value.toString();
    if (!RegExp(r'^[1-9][0-9]{0,19}$').hasMatch(id)) throw failure('Response');
    return id;
  }

  Diary _profile(Map<String, dynamic> user) {
    if (_identity(user) != _account) {
      close();
      throw failure('AccountChanged');
    }
    final name = [
      user['lastName'],
      user['firstName'],
      user['middleName'],
    ].map((v) => _text(v)).where((s) => s.isNotEmpty).join(' ');
    final label = name.isNotEmpty
        ? name
        : _text(user['shortName'], required: true);
    // A non-student or a profile without educational memberships stays explicitly
    // profile-only. Missing school data is never replaced with demonstration data.
    return Diary.parse(
      jsonEncode({
        'schemaVersion': 1,
        'profile': {'name': label, 'school': '—', 'group': '—'},
        'educationAvailable': false,
        'subjects': [],
        'marks': [],
        'lessons': [],
        'homework': [],
        'events': [],
      }),
    );
  }

  @override
  Future<void> login(String username, String password) async {
    if (username.trim().isEmpty ||
        username.length > 512 ||
        password.isEmpty ||
        password.length > 4096 ||
        utf8
                .encode(
                  jsonEncode({'username': username, 'password': password}),
                )
                .length >
            12000 ||
        username.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
      throw failure('BadLogin');
    }
    _access = null;
    _account = null;
    _received = 0;
    final result = await _request(
      body: {
        'client_id': _clientId, 'client_secret': _clientSecret,
        'username': username.trim(), 'password': password,
        // No messages, contact details, friends, files, wall or avatar scope.
        'scope': 'CommonInfo,EducationalInfo',
      },
    );
    if (result is! Map<String, dynamic>) throw failure('Response');
    final token = result['accessToken'];
    if (token is! String ||
        token.isEmpty ||
        token.length > 16384 ||
        token.codeUnits.any((c) => c < 33 || c > 126)) {
      throw failure('Response');
    }
    _access = token;
    try {
      final user = await _request();
      if (user is! Map<String, dynamic>) throw failure('Response');
      _account = _identity(user);
      _educationScope = true;
      _profile(user);
    } catch (_) {
      _access = null;
      _account = null;
      rethrow;
    }
  }

  @override
  Future<Diary> refresh() async {
    if (!authenticated) throw failure('SessionExpired');
    _received = 0;
    final user = await _request();
    if (user is! Map<String, dynamic>) throw failure('Response');
    final profile = _profile(user);
    if (user['personId_str'] == null && user['personId'] == null) {
      return profile;
    }
    if (!_educationScope) throw failure('UpgradeSession');
    return KundelikDiaryLoader(
      (path, [query]) async {
        await pause(const Duration(milliseconds: 400));
        return _request(path: path, query: query);
      },
      failure,
      clock(),
    ).load(user, profile);
  }

  @override
  Map<String, dynamic> exportSession() {
    if (!authenticated) throw failure('SessionExpired');
    return {
      'provider': 'kundelik',
      'version': 2,
      'educationScope': _educationScope,
      'accountKey': _account,
      'access': _access,
    };
  }

  @override
  void restoreSession(Map<String, dynamic> value) {
    if (_closed ||
        value['provider'] != 'kundelik' ||
        !{1, 2}.contains(value['version'])) {
      throw failure('Response');
    }
    final account = _identity({'id': value['accountKey']}),
        token = value['access'];
    if (token is! String ||
        token.isEmpty ||
        token.length > 16384 ||
        token.codeUnits.any((c) => c < 33 || c > 126)) {
      throw failure('Response');
    }
    _account = account;
    _educationScope = value['version'] == 2 && value['educationScope'] == true;
    _access = token;
  }

  @override
  void close() {
    _closed = true;
    _access = null;
    _account = null;
    _http.close(force: true);
  }
}

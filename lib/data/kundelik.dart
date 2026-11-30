import 'dart:async';
import 'dart:convert';
import 'dart:io';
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
/// Only authorization and the authenticated user's profile are implemented.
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
  bool _closed = false;
  DateTime? _retryAfter;
  KundelikClient({this.transport, DateTime Function()? clock})
    : clock = clock ?? DateTime.now;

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

  Future<Map<String, dynamic>> _request({Map<String, dynamic>? body}) async {
    if (_closed) throw failure('Cancelled');
    if (_retryAfter != null && clock().isBefore(_retryAfter!)) {
      throw failure('RateLimited', delay: _retryAfter!.difference(clock()));
    }
    // Both paths and the HTTPS authority are fixed, never taken from API input.
    final uri = Uri.https(
      'api.kundelik.kz',
      body == null ? '/v2/users/me' : '/v2/authorizations/bycredentials',
    );
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'User-Agent': 'SchoolHub/0.2',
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
            utf8.decode(await readBoundedBytes(response, maximum: 1024 * 1024)),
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
      final decoded = decodeBoundedJson(
        result.body,
        maximum: 1024 * 1024,
        depthLimit: 32,
      );
      if (decoded is! Map<String, dynamic>) throw failure('Response');
      final type = decoded['type'];
      if (type == 'authorizationFailed') {
        throw failure(body == null ? 'SessionExpired' : 'BadLogin');
      }
      if (type == 'apiServerError' || type == 'apiUnknownError') {
        throw failure('Service', delay: const Duration(seconds: 30));
      }
      if (type == 'parameterInvalid') throw failure('Response');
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
    // No invented grades, classes, timetables or homework. Only this self-profile
    // endpoint is consumed until their independent response schemas are supported.
    return Diary.parse(
      jsonEncode({
        'schemaVersion': 1,
        'profile': {'name': label, 'school': 'Күнделік', 'group': '—'},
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
    final result = await _request(
      body: {
        'client_id': _clientId, 'client_secret': _clientSecret,
        'username': username.trim(), 'password': password,
        // The profile integration does not request messages, files or relatives.
        'scope': 'CommonInfo',
      },
    );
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
      _account = _identity(user);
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
    return _profile(await _request());
  }

  @override
  Map<String, dynamic> exportSession() {
    if (!authenticated) throw failure('SessionExpired');
    return {
      'provider': 'kundelik',
      'version': 1,
      'accountKey': _account,
      'access': _access,
    };
  }

  @override
  void restoreSession(Map<String, dynamic> value) {
    if (_closed || value['provider'] != 'kundelik' || value['version'] != 1) {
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

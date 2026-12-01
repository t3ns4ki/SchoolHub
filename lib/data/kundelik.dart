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
import 'kundelik_oauth.dart';
export 'kundelik_oauth.dart' show KundelikRegistration;

enum KundelikOperation {
  auth,
  profile,
  memberships,
  groups,
  school,
  subjects,
  periods,
  bells,
  schedule,
  homework,
  marks,
  criteria,
  finals,
  scales,
  work,
  context,
  data,
}

enum KundelikApiProblem { server, unknown }

class KundelikFailure extends SchoolLoginFailure {
  final int? httpStatus;
  final KundelikOperation? operation;
  final KundelikApiProblem? apiProblem;
  const KundelikFailure(
    super.key, {
    super.retryAfter,
    this.httpStatus,
    this.operation,
    this.apiProblem,
  });

  // Codes contain enums and a bounded HTTP number, never URLs, IDs or bodies.
  String? get diagnosticCode {
    if (operation == null) return null;
    final status = httpStatus;
    final detail = status != null && status >= 100 && status <= 599
        ? 'HTTP$status'
        : switch (key) {
            'kundelikNetwork' => 'NETWORK',
            'kundelikResponse' => 'FORMAT',
            'kundelikRateLimited' => 'WAIT',
            'kundelikAccountChanged' => 'IDENTITY',
            'kundelikCancelled' => 'CANCEL',
            _ => 'LOCAL',
          };
    final api = switch (apiProblem) {
      KundelikApiProblem.server => '-API_SERVER',
      KundelikApiProblem.unknown => '-API_UNKNOWN',
      null => '',
    };
    return 'K-${operation!.name.toUpperCase()}-$detail$api';
  }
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

/// Independent SchoolHub client for the official Partners API 2.0.
/// Authorization uses the documented OAuth code/refresh exchange only.
class KundelikClient implements DiaryAccountClient {
  final KundelikRegistration? registration;
  final KundelikCodeProvider? codeProvider;
  final KundelikOAuthFlow? oauthFlow;
  String? _refreshToken;
  DateTime? _expiresAt;
  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15);
  final KundelikTransport? transport;
  final DateTime Function() clock;
  String? _access, _account;
  bool _closed = false, _educationScope = false;
  int _received = 0;
  final Future<void> Function(Duration) pause;
  DateTime? _retryAfter;
  KundelikFailure? _cooldownFailure;
  KundelikClient({
    this.transport,
    this.registration,
    this.codeProvider,
    this.oauthFlow,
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

  KundelikFailure failure(
    String suffix, {
    Duration? delay,
    int? status,
    KundelikOperation? operation,
    KundelikApiProblem? apiProblem,
  }) => KundelikFailure(
    'kundelik$suffix',
    retryAfter: delay,
    httpStatus: status,
    operation: operation,
    apiProblem: apiProblem,
  );

  KundelikOperation _operation(String? path, bool credentials) {
    if (credentials) return KundelikOperation.auth;
    if (path == null) return KundelikOperation.profile;
    if (path.endsWith('/context')) return KundelikOperation.context;
    if (path.contains('criteria-marks-totals')) return KundelikOperation.finals;
    if (path.contains('criteria-marks')) return KundelikOperation.criteria;
    if (path.endsWith('/marks/values')) return KundelikOperation.scales;
    if (path.contains('/marks/')) return KundelikOperation.marks;
    if (path.endsWith('/homeworks')) return KundelikOperation.homework;
    if (path.endsWith('/schedules')) return KundelikOperation.schedule;
    if (path.endsWith('/timetables')) return KundelikOperation.bells;
    if (path.endsWith('/reporting-periods')) return KundelikOperation.periods;
    if (path.endsWith('/subjects')) return KundelikOperation.subjects;
    if (path.startsWith('/v2/users/me/')) return KundelikOperation.memberships;
    if (path.startsWith('/v2/works/')) return KundelikOperation.work;
    if (path.startsWith('/v2/schools/')) return KundelikOperation.school;
    return KundelikOperation.groups;
  }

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
        // OAuth exchanges and HTTP errors are never automatically repeated.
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
    final operation = _operation(path, body != null);
    if (_closed) throw failure('Cancelled', operation: operation);
    if (_retryAfter != null && clock().isBefore(_retryAfter!)) {
      final prior = _cooldownFailure;
      throw KundelikFailure(
        prior?.key ?? 'kundelikRateLimited',
        retryAfter: _retryAfter!.difference(clock()),
        httpStatus: prior?.httpStatus,
        operation: prior?.operation ?? operation,
        apiProblem: prior?.apiProblem,
      );
    }
    // Credentials have one fixed destination. Educational paths are constructed
    // from validated self-membership IDs; the authority never comes from input.
    final endpoint = body != null
        ? '/v2/authorizations'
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
    int? receivedStatus;
    KundelikFailure fail(
      String suffix, {
      Duration? delay,
      KundelikApiProblem? apiProblem,
    }) => failure(
      suffix,
      delay: delay,
      status: receivedStatus,
      operation: operation,
      apiProblem: apiProblem,
    );
    KundelikFailure backoff(KundelikFailure error) {
      _retryAfter = clock().add(
        error.retryAfter ?? const Duration(seconds: 30),
      );
      _cooldownFailure = error;
      return error;
    }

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
        receivedStatus = status;
        final retry = response.headers.value('retry-after');
        if (status == 200) {
          result = KundelikResponse(
            status,
            utf8.decode(await readBoundedBytes(response, maximum: maximum)),
            retryAfter: retry,
          );
        } else {
          // Only a bounded, whitelisted error type is interpreted below. The
          // description and raw body are never exposed to UI, logs or reports.
          String errorBody = '';
          try {
            errorBody = utf8.decode(
              await readBoundedBytes(response, maximum: 16384),
            );
          } catch (_) {
            /* Keep the HTTP status even for HTML/oversized errors. */
          }
          result = KundelikResponse(status, errorBody, retryAfter: retry);
        }
      }
      receivedStatus = result.status;
      if (_closed) throw fail('Cancelled');
      final errorType = _errorType(result.body);
      final sessionExchange =
          body == null || body['grant_type'] == 'RefreshToken';
      if (result.status != 200 || errorType != null) {
        final reason = switch (errorType) {
          'authorizationoutofscope' => 'ScopeDenied',
          'authorizationinvalidtoken' ||
          'authorizationtokenrequired' ||
          'invalidtoken' ||
          'tokenrequired' =>
            sessionExchange ? 'SessionExpired' : 'ClientDenied',
          'authorizationnotowner' ||
          'authorizationownerforbidden' ||
          'authorizationsystemforbidden' => 'Forbidden',
          'apiresourceunavailable' || 'apimethodnotsupported' => 'Endpoint',
          'invalidrequest' ||
          'parameterinvalid' ||
          'apihttpsrequired' => 'RequestRejected',
          'authorizationfailed' =>
            sessionExchange ? 'SessionExpired' : 'ClientDenied',
          _ => null,
        };
        if (result.status == 429 || errorType == 'apirequestlimit') {
          final delay = _delay(result.retryAfter);
          throw backoff(fail('RateLimited', delay: delay));
        }
        if (errorType == 'apiservererror' || errorType == 'apiunknownerror') {
          throw backoff(
            fail(
              'Service',
              delay: _delay(result.retryAfter, fallback: 30),
              apiProblem: errorType == 'apiservererror'
                  ? KundelikApiProblem.server
                  : KundelikApiProblem.unknown,
            ),
          );
        }
        if (reason != null) throw fail(reason);
        if (result.status == 401 && !sessionExchange) {
          throw fail('ClientDenied');
        }
        if (result.status == 401) throw fail('SessionExpired');
        if (result.status == 403) throw fail('Forbidden');
        if ((result.status >= 300 && result.status < 400) ||
            {404, 405, 410}.contains(result.status)) {
          throw fail('Endpoint');
        }
        if (result.status >= 400 && result.status < 500) {
          throw fail('RequestRejected');
        }
        if (result.status < 500) throw fail('Response');
        final delay = _delay(result.retryAfter, fallback: 30);
        throw backoff(fail('Service', delay: delay));
      }
      final bytes = utf8.encode(result.body).length;
      _received += bytes;
      if (bytes > maximum || _received > 32 * 1024 * 1024) {
        throw fail('Response');
      }
      final raw = result.body;
      final decoded = bytes > 128 * 1024
          ? await Isolate.run(
              () => decodeBoundedJson(raw, maximum: maximum, depthLimit: 48),
            )
          : decodeBoundedJson(raw, maximum: maximum, depthLimit: 48);
      if (decoded is! Map<String, dynamic> && decoded is! List) {
        throw fail('Response');
      }
      succeeded = true;
      return decoded;
    } on KundelikFailure {
      rethrow;
    } on FormatException {
      throw fail('Response');
    } on TimeoutException {
      throw fail('Network');
    } catch (_) {
      throw fail(_closed ? 'Cancelled' : 'Network');
    } finally {
      if (!succeeded) active?.abort();
    }
  }

  String? _errorType(String raw) {
    if (raw.length > 16384) return null;
    try {
      final decoded = decodeBoundedJson(raw, maximum: 16384, depthLimit: 8);
      final type = decoded is Map ? decoded['type'] : null;
      if (type is! String || type.length > 80) return null;
      final normalized = type.toLowerCase();
      const known = {
        'authorizationoutofscope',
        'authorizationinvalidtoken',
        'authorizationtokenrequired',
        'invalidtoken',
        'tokenrequired',
        'authorizationnotowner',
        'authorizationownerforbidden',
        'authorizationsystemforbidden',
        'apiresourceunavailable',
        'apimethodnotsupported',
        'invalidrequest',
        'parameterinvalid',
        'apihttpsrequired',
        'authorizationfailed',
        'apirequestlimit',
        'apiservererror',
        'apiunknownerror',
      };
      return known.contains(normalized) ? normalized : null;
    } catch (_) {
      return null;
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

  KundelikRegistration _registration() {
    final value = registration;
    if (value == null) throw failure('RegistrationRequired');
    value.validate();
    return value;
  }

  /// Compatibility with DiaryAccountClient: no username/password is transmitted
  /// or used. User authentication happens exclusively on the provider's site.
  @override
  Future<void> login(String username, String password) async {
    final config = _registration();
    if (_closed) throw failure('Cancelled');
    _access = null;
    _account = null;
    _refreshToken = null;
    _received = 0;
    final provider = codeProvider ?? oauthFlow?.authorize;
    if (provider == null) throw failure('AuthorizationUnavailable');
    final code = await provider(config);
    if (_closed) throw failure('Cancelled');
    if (code.isEmpty ||
        code.length > 4096 ||
        code.codeUnits.any((c) => c < 33 || c > 126)) {
      throw failure('Response');
    }
    final response = await _request(
      body: {
        'code': code,
        'client_id': config.clientId,
        'client_secret': config.clientSecret,
        'grant_type': 'AuthorizationCode',
      },
    );
    _applyAuthorization(response);
    try {
      final user = await _request();
      if (user is! Map<String, dynamic> || _identity(user) != _account) {
        throw failure('AccountChanged');
      }
      _profile(user);
    } catch (_) {
      _access = null;
      _account = null;
      _refreshToken = null;
      rethrow;
    }
  }

  String _token(dynamic value) {
    if (value is! String ||
        value.isEmpty ||
        value.length > 16384 ||
        value.codeUnits.any((c) => c < 33 || c > 126)) {
      throw failure('Response');
    }
    return value;
  }

  void _applyAuthorization(dynamic raw, {String? expectedAccount}) {
    if (raw is! Map<String, dynamic>) throw failure('Response');
    final access = _token(raw['accessToken']);
    final account = _identity({'id': raw['user'], 'id_str': raw['user_str']});
    if (expectedAccount != null && expectedAccount != account) {
      throw failure('AccountChanged');
    }
    final scope = raw['scope'];
    if (scope is! String || scope.length > 4096) throw failure('ScopeDenied');
    final permissions = scope
        .split(',')
        .map((s) => s.trim().toLowerCase())
        .toSet();
    if (!permissions.containsAll({'commoninfo', 'educationalinfo'})) {
      throw failure('ScopeDenied');
    }
    final seconds = raw['expiresIn'];
    if (seconds != null &&
        (seconds is! int || seconds <= 0 || seconds > 366 * 86400)) {
      throw failure('Response');
    }
    final refresh = raw['refreshToken'] == null
        ? null
        : _token(raw['refreshToken']);
    _access = access;
    _account = account;
    _refreshToken = refresh;
    _educationScope = true;
    _expiresAt = seconds == null
        ? null
        : clock().add(Duration(seconds: seconds as int));
  }

  Future<void> _renew() async {
    final config = _registration(), refresh = _refreshToken, account = _account;
    if (refresh == null || account == null) throw failure('SessionExpired');
    try {
      final response = await _request(
        body: {
          'grant_type': 'RefreshToken',
          'refreshToken': refresh,
          'client_id': config.clientId,
          'client_secret': config.clientSecret,
        },
      );
      try {
        _applyAuthorization(response, expectedAccount: account);
      } catch (_) {
        close();
        rethrow;
      }
    } on KundelikFailure catch (error) {
      if ({
        'kundelikSessionExpired',
        'kundelikClientDenied',
        'kundelikScopeDenied',
        'kundelikForbidden',
      }.contains(error.key)) {
        close();
      }
      rethrow;
    }
  }

  @override
  Future<Diary> refresh() async {
    if (!authenticated) throw failure('SessionExpired');
    _received = 0;
    bool renewed = false;
    if (_expiresAt != null && !clock().isBefore(_expiresAt!)) {
      await _renew();
      renewed = true;
    }
    dynamic user;
    try {
      user = await _request();
    } on KundelikFailure catch (error) {
      if (error.key != 'kundelikSessionExpired' ||
          renewed ||
          _refreshToken == null) {
        rethrow;
      }
      await _renew();
      user = await _request();
    }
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
      (suffix) => failure(suffix, operation: KundelikOperation.data),
      clock(),
    ).load(user, profile);
  }

  @override
  Map<String, dynamic> exportSession() {
    if (!authenticated) throw failure('SessionExpired');
    return {
      'provider': 'kundelik',
      'version': 3,
      'clientId': _registration().clientId,
      'refresh': _refreshToken,
      'expiresAt': _expiresAt?.toIso8601String(),
      'educationScope': _educationScope,
      'accountKey': _account,
      'access': _access,
    };
  }

  @override
  void restoreSession(Map<String, dynamic> value) {
    if (_closed || value['provider'] != 'kundelik' || value['version'] != 3) {
      throw failure('SessionUpgrade');
    }
    if (value['clientId'] != _registration().clientId) {
      throw failure('SessionUpgrade');
    }
    final account = _identity({'id': value['accountKey']}),
        token = value['access'];
    if (token is! String ||
        token.isEmpty ||
        token.length > 16384 ||
        token.codeUnits.any((c) => c < 33 || c > 126)) {
      throw failure('Response');
    }
    final educationScope = value['educationScope'] == true;
    if (!educationScope) throw failure('ScopeDenied');
    final refreshToken = value['refresh'] == null
        ? null
        : _token(value['refresh']);
    final expiry = value['expiresAt'];
    if (expiry != null &&
        (expiry is! String || DateTime.tryParse(expiry) == null)) {
      throw failure('Response');
    }
    _expiresAt = expiry == null ? null : DateTime.parse(expiry as String);
    _account = account;
    _educationScope = educationScope;
    _refreshToken = refreshToken;
    _access = token;
  }

  @override
  void close() {
    _closed = true;
    _access = null;
    _account = null;
    _refreshToken = null;
    _expiresAt = null;
    oauthFlow?.close();
    _http.close(force: true);
  }
}

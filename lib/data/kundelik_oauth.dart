import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import '../core/failures.dart';

/// No registration is supplied in distributed SchoolHub binaries. These must be
/// the operator's own credentials and an explicitly approved native redirect.
class KundelikRegistration {
  final String clientId, clientSecret;
  final Uri redirectUri;
  const KundelikRegistration(
    this.clientId,
    this.clientSecret,
    this.redirectUri,
  );
  static final _uuid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );
  void validate() {
    if (!_uuid.hasMatch(clientId) ||
        !_uuid.hasMatch(clientSecret) ||
        redirectUri.scheme != 'http' ||
        redirectUri.host != '127.0.0.1' ||
        !redirectUri.hasPort ||
        redirectUri.port < 1024 ||
        redirectUri.port > 65535 ||
        redirectUri.userInfo.isNotEmpty ||
        redirectUri.hasQuery ||
        redirectUri.hasFragment ||
        !RegExp(r'^/[a-zA-Z0-9/_-]{1,120}$').hasMatch(redirectUri.path)) {
      throw const AppFailure('kundelikRegistrationInvalid');
    }
  }

  Map<String, dynamic> toJson() => {
    'clientId': clientId,
    'clientSecret': clientSecret,
    'redirectUri': redirectUri.toString(),
  };
  factory KundelikRegistration.fromJson(Map<String, dynamic> value) {
    if (value['clientId'] is! String ||
        value['clientSecret'] is! String ||
        value['redirectUri'] is! String) {
      throw const AppFailure('kundelikRegistrationInvalid');
    }
    final registration = KundelikRegistration(
      value['clientId'] as String,
      value['clientSecret'] as String,
      Uri.parse(value['redirectUri'] as String),
    );
    registration.validate();
    return registration;
  }
}

typedef KundelikCodeProvider =
    Future<String> Function(KundelikRegistration registration);

/// Documented code flow; local callback contains a one-use code, never a token
/// or password. The provider must approve this exact loopback URI first.
class KundelikOAuthFlow {
  final Future<void> Function(String) open;
  final Duration timeout;
  HttpServer? _server;
  Completer<String>? _pending;
  bool _closed = false;
  KundelikOAuthFlow(this.open, {this.timeout = const Duration(minutes: 3)});
  Future<String> authorize(KundelikRegistration registration) async {
    registration.validate();
    if (_closed) throw const AppFailure('kundelikCancelled');
    if (_pending != null) throw const AppFailure('kundelikBusy');
    final random = Random.secure();
    final bytes = Uint8List.fromList(
      List.generate(32, (_) => random.nextInt(256)),
    );
    final state = base64UrlEncode(bytes).replaceAll('=', '');
    bytes.fillRange(0, bytes.length, 0);
    final pending = Completer<String>();
    _pending = pending;
    final result = pending.future;
    // Cancellation/bind/browser errors can happen before the caller awaits.
    unawaited(result.then<void>((_) {}, onError: (Object _, StackTrace _) {}));
    final timer = Timer(timeout, () {
      if (!pending.isCompleted) {
        pending.completeError(const AppFailure('kundelikAuthorizationTimeout'));
      }
    });
    HttpServer? server;
    try {
      server = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        registration.redirectUri.port,
        shared: false,
      );
      if (_closed) throw const AppFailure('kundelikCancelled');
      _server = server;
      server.idleTimeout = const Duration(seconds: 10);
      int callbacks = 0;
      server.listen(
        (request) async {
          String? acceptedCode;
          AppFailure? acceptedError;
          try {
            request.response.headers.set('Cache-Control', 'no-store');
            request.response.headers.set(
              'Content-Security-Policy',
              "default-src 'none'; frame-ancestors 'none'; base-uri 'none'",
            );
            request.response.headers.set('Referrer-Policy', 'no-referrer');
            request.response.headers.set('X-Frame-Options', 'DENY');
            if (++callbacks > 20 ||
                request.method != 'GET' ||
                request.headers.value(HttpHeaders.hostHeader) !=
                    '127.0.0.1:${registration.redirectUri.port}' ||
                request.uri.path != registration.redirectUri.path ||
                request.uri.toString().length > 8192 ||
                pending.isCompleted ||
                _closed) {
              request.response.statusCode = HttpStatus.badRequest;
            } else {
              final parameters = request.uri.queryParametersAll;
              final received = parameters['state'];
              if (received == null ||
                  received.length != 1 ||
                  !_equal(state, received.single)) {
                request.response.statusCode = HttpStatus.badRequest;
              } else if (parameters['error'] != null) {
                final error = parameters['error'];
                final key = error?.length != 1
                    ? 'kundelikRequestRejected'
                    : switch (error!.single) {
                        'access_denied' => 'kundelikAuthorizationDenied',
                        'unauthorized_client' => 'kundelikClientDenied',
                        'invalid_scope' => 'kundelikScopeDenied',
                        _ => 'kundelikRequestRejected',
                      };
                acceptedError = AppFailure(key);
              } else {
                final code = parameters['code'];
                if (code == null ||
                    code.length != 1 ||
                    code.single.isEmpty ||
                    code.single.length > 4096 ||
                    code.single.codeUnits.any((c) => c < 33 || c > 126)) {
                  request.response.statusCode = HttpStatus.badRequest;
                } else {
                  acceptedCode = code.single;
                }
              }
            }
            // No callback parameter, identity, code or token is reflected.
            request.response.headers.contentType = ContentType.text;
            request.response.write('SchoolHub');
            await request.response.close();
            if (!pending.isCompleted) {
              if (acceptedError != null) pending.completeError(acceptedError);
              if (acceptedCode != null) pending.complete(acceptedCode);
            }
          } catch (_) {
            request.response.close();
          }
        },
        onError: (Object _) {
          if (!pending.isCompleted) {
            pending.completeError(const AppFailure('kundelikNetwork'));
          }
        },
      );
      final uri = Uri.https('login.kundelik.kz', '/oauth2', {
        'response_type': 'code',
        'client_id': registration.clientId,
        'scope': 'CommonInfo,EducationalInfo',
        'redirect_uri': registration.redirectUri.toString(),
        'state': state,
      });
      if (!pending.isCompleted) {
        // A stalled browser launcher must not prevent timeout/cancellation.
        unawaited(
          Future<void>.sync(() => open(uri.toString())).then<void>(
            (_) {},
            onError: (Object _, StackTrace _) {
              if (!pending.isCompleted) {
                pending.completeError(
                  const AppFailure('kundelikAuthorizationUnavailable'),
                );
              }
            },
          ),
        );
      }
      return await result;
    } on AppFailure {
      rethrow;
    } catch (_) {
      throw const AppFailure('kundelikAuthorizationUnavailable');
    } finally {
      timer.cancel();
      await server?.close(force: true);
      _server = null;
      _pending = null;
    }
  }

  static bool _equal(String expected, String actual) {
    if (actual.length != expected.length) return false;
    int difference = 0;
    for (int i = 0; i < expected.length; i++) {
      difference |= expected.codeUnitAt(i) ^ actual.codeUnitAt(i);
    }
    return difference == 0;
  }

  void close() {
    _closed = true;
    final pending = _pending;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(const AppFailure('kundelikCancelled'));
    }
    _server?.close(force: true);
  }
}

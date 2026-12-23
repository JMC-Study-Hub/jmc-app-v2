import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kDebugMode, listEquals;

import 'json_client.dart';
import 'protected_reading_format.dart';

const localCoursesHost = protectedReadingLocalHost;

typedef DebugLocalRoute = ({
  String path,
  String method,
  String? query,
  bool bearer,
  bool body,
});

bool isLocalMtpAuthRoute(DebugLocalRoute route) {
  if (route.query != null) return false;
  const auth = '/wp-json/jmc-mobile/v1/auth';
  return switch ((route.method, route.path, route.bearer, route.body)) {
    ('GET', '$auth/login/options', false, false) ||
    ('POST', '$auth/login', false, true) ||
    ('GET', '$auth/me', true, false) ||
    ('POST', '$auth/refresh', false, true) ||
    ('POST', '$auth/logout', true, false) => true,
    _ => false,
  };
}

/// TLS still sees jmc-dev.local while TCP connects to the Android end of
/// ADB reverse. Each request validates the certificate and pins the peer leaf.
final class DebugLocalHttpsTransport {
  factory DebugLocalHttpsTransport({
    required Uint8List certificate,
    Set<String> authorizedPaths = const {},
    Set<DebugLocalRoute> authorizedRoutes = const {},
    bool richReadingEnabled = false,
    bool Function(DebugLocalRoute)? dynamicRoute,
  }) {
    if (!kDebugMode) {
      throw UnsupportedError('Controlled local HTTPS requires a debug build.');
    }
    return DebugLocalHttpsTransport._(
      Uint8List.fromList(certificate),
      Set.unmodifiable({
        ...authorizedRoutes,
        for (final path in authorizedPaths)
          (path: path, method: 'GET', query: null, bearer: false, body: false),
      }),
      richReadingEnabled,
      dynamicRoute,
    );
  }

  DebugLocalHttpsTransport._(
    this._certificate,
    this._paths,
    this._richReadingEnabled,
    this._dynamicRoute,
  );

  final Uint8List _certificate;
  final Set<DebugLocalRoute> _paths;
  final bool _richReadingEnabled;
  final bool Function(DebugLocalRoute)? _dynamicRoute;
  static const _timeout = Duration(seconds: 8);
  late final _context = _isolatedTrust();
  late final _json = JsonClient(connectionFactory: _connectHttp);

  SecurityContext _isolatedTrust() {
    final lines = RegExp(
      '.{1,64}',
    ).allMatches(base64Encode(_certificate)).map((part) => part[0]).join('\n');
    final pem =
        '-----BEGIN CERTIFICATE-----\n$lines\n-----END CERTIFICATE-----\n';
    return SecurityContext(withTrustedRoots: false)
      ..setTrustedCertificatesBytes(ascii.encode(pem));
  }

  Future<void> verifyHttps() async {
    final connection = await _connectLoopback();
    final socket = await connection.socket;
    socket.destroy();
  }

  Future<Object?> get(
    Uri uri, {
    void Function(int status, Duration elapsed)? onResponse,
  }) {
    _checkRequest('GET', uri);
    return _json.get(uri, onResponse: onResponse);
  }

  Future<JsonResponse> getResponse(
    Uri uri, {
    void Function(int status, Duration elapsed)? onResponse,
  }) {
    _checkRequest('GET', uri);
    return _json.getResponse(uri, onResponse: onResponse);
  }

  Future<JsonResponse> requestResponse(
    String method,
    Uri uri, {
    Map<String, Object?>? body,
    String? bearer,
    bool localMtpAuth = false,
    void Function(int status, Duration elapsed)? onResponse,
  }) {
    _checkRequest(method, uri, hasBody: body != null, bearer: bearer);
    if (localMtpAuth &&
        !isLocalMtpAuthRoute((
          method: method,
          path: uri.path,
          query: uri.hasQuery ? uri.query : null,
          bearer: bearer != null,
          body: body != null,
        ))) {
      throw ArgumentError('Invalid LocalWP MTP authentication route.');
    }
    return _json.requestResponse(
      method,
      uri,
      successStatus:
          method == 'POST' &&
              const {
                '/wp-json/jmc-mobile/v1/auth/register',
                '/wp-json/jmc-mobile/v1/auth/google/register',
              }.contains(uri.path)
          ? HttpStatus.created
          : HttpStatus.ok,
      body: body,
      bearer: bearer,
      headers: localMtpAuth ? const {'X-JMC-MTP-Lab': '1'} : const {},
      onResponse: onResponse,
    );
  }

  Future<JsonResponse> postExactJsonResponse(
    Uri uri, {
    required String exactBody,
    required String bearer,
  }) {
    _checkRequest('POST', uri, hasBody: true, bearer: bearer);
    final bytes = utf8.encode(exactBody);
    if (bytes.isEmpty || bytes.length > 65536) {
      throw ArgumentError('Invalid controlled JSON body length.');
    }
    return _json.postExactJsonResponse(uri, bytes: bytes, bearer: bearer);
  }

  Future<JsonResponse> getProtectedReading(
    Uri uri, {
    required String bearer,
    String? imageKey,
    void Function(int status, Duration elapsed)? onResponse,
  }) {
    _checkRequest('GET', uri, bearer: bearer);
    if (!_richReadingEnabled || !isProtectedReadingLessonPath(uri.path)) {
      throw ArgumentError(
        'Rich reading is outside the controlled lesson scope.',
      );
    }
    return _json.getProtectedReading(
      uri,
      bearer: bearer,
      imageKey: imageKey,
      onResponse: onResponse,
    );
  }

  bool _matchesUri(DebugLocalRoute route, Uri uri) =>
      route.path == uri.path &&
      route.query == (uri.hasQuery ? uri.query : null);

  void _checkRequest(
    String method,
    Uri uri, {
    bool hasBody = false,
    String? bearer,
  }) {
    if (uri.scheme != 'https' ||
        uri.host != localCoursesHost ||
        uri.port != 443 ||
        uri.authority.contains('@') ||
        uri.hasFragment ||
        (bearer != null && !RegExp(r'^[a-f0-9]{64}$').hasMatch(bearer)) ||
        !(_paths.any(
              (route) =>
                  _matchesUri(route, uri) &&
                  route.method == method &&
                  route.bearer == (bearer != null) &&
                  route.body == hasBody,
            ) ||
            _dynamicRoute?.call((
                  path: uri.path,
                  method: method,
                  query: uri.hasQuery ? uri.query : null,
                  bearer: bearer != null,
                  body: hasBody,
                )) ==
                true)) {
      throw ArgumentError(
        'URL is outside the controlled local HTTPS allowlist.',
      );
    }
  }

  Future<ConnectionTask<Socket>> _connectHttp(
    Uri uri,
    String? proxyHost,
    int? proxyPort,
  ) {
    if (!_paths.any((route) => _matchesUri(route, uri)) &&
        !['GET', 'POST'].any(
          (method) =>
              _dynamicRoute?.call((
                    path: uri.path,
                    method: method,
                    query: uri.hasQuery ? uri.query : null,
                    bearer: true,
                    body: method == 'POST',
                  )) ==
                  true ||
              (method == 'POST' &&
                  _dynamicRoute?.call((
                        path: uri.path,
                        method: 'POST',
                        query: uri.hasQuery ? uri.query : null,
                        bearer: true,
                        body: false,
                      )) ==
                      true) ||
              (method == 'GET' &&
                  _dynamicRoute?.call((
                        path: uri.path,
                        method: 'GET',
                        query: uri.hasQuery ? uri.query : null,
                        bearer: false,
                        body: false,
                      )) ==
                      true),
        )) {
      throw ArgumentError(
        'URL is outside the controlled local HTTPS allowlist.',
      );
    }
    if (proxyHost != null || proxyPort != null) {
      throw StateError('Controlled local HTTPS does not use a proxy.');
    }
    return _connectLoopback();
  }

  Future<ConnectionTask<Socket>> _connectLoopback() async {
    final context = _context;
    final task = await Socket.startConnect(InternetAddress.loopbackIPv4, 443);
    Socket? rawSocket;
    var cancelled = false;

    void cancel() {
      cancelled = true;
      rawSocket?.destroy();
      task.cancel();
    }

    final secured = task.socket
        .then<Socket>((socket) async {
          rawSocket = socket;
          try {
            if (cancelled) throw const SocketException('Connection cancelled.');
            final secure = await SecureSocket.secure(
              socket,
              host: localCoursesHost,
              context: context,
            );
            if (cancelled ||
                !listEquals(secure.peerCertificate?.der, _certificate)) {
              secure.destroy();
              throw const HandshakeException(
                'Local HTTPS certificate did not match.',
              );
            }
            return secure;
          } catch (_) {
            socket.destroy();
            rethrow;
          }
        })
        .timeout(
          _timeout,
          onTimeout: () {
            cancel();
            throw TimeoutException(
              'Timed out connecting through ADB reverse.',
              _timeout,
            );
          },
        );

    return ConnectionTask.fromSocket(secured, cancel);
  }
}

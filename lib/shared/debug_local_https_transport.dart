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

/// TLS still sees jmc-dev.local while TCP connects to the Android end of
/// ADB reverse. Each request validates the certificate and pins the peer leaf.
final class DebugLocalHttpsTransport {
  factory DebugLocalHttpsTransport({
    required Uint8List certificate,
    Set<String> authorizedPaths = const {},
    Set<DebugLocalRoute> authorizedRoutes = const {},
    bool richReadingEnabled = false,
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
    );
  }

  DebugLocalHttpsTransport._(
    this._certificate,
    this._paths,
    this._richReadingEnabled,
  );

  final Uint8List _certificate;
  final Set<DebugLocalRoute> _paths;
  final bool _richReadingEnabled;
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
    void Function(int status, Duration elapsed)? onResponse,
  }) {
    _checkRequest(method, uri, body: body, bearer: bearer);
    return _json.requestResponse(
      method,
      uri,
      body: body,
      bearer: bearer,
      onResponse: onResponse,
    );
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
    Map<String, Object?>? body,
    String? bearer,
  }) {
    if (uri.scheme != 'https' ||
        uri.host != localCoursesHost ||
        uri.port != 443 ||
        uri.authority.contains('@') ||
        uri.hasFragment ||
        (bearer != null && !RegExp(r'^[a-f0-9]{64}$').hasMatch(bearer)) ||
        !_paths.any(
          (route) =>
              _matchesUri(route, uri) &&
              route.method == method &&
              route.bearer == (bearer != null) &&
              route.body == (body != null),
        )) {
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
    if (!_paths.any((route) => _matchesUri(route, uri))) {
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

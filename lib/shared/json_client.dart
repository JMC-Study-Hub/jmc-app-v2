import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

typedef JsonResponse = ({int status, Object? payload});

typedef JsonRequest =
    Future<JsonResponse> Function(
      String method,
      Uri uri, {
      Map<String, Object?>? body,
      String? bearer,
      void Function(int status, Duration elapsed)? onResponse,
    });

class JsonHttpException extends HttpException {
  JsonHttpException(this.status, {required Uri uri, this.retryAfter})
    : super('Catalogue returned HTTP $status', uri: uri);

  final int status;
  final String? retryAfter;
}

class JsonClient {
  const JsonClient({this.connectionFactory});

  final Future<ConnectionTask<Socket>> Function(
    Uri uri,
    String? proxyHost,
    int? proxyPort,
  )?
  connectionFactory;

  static const maxResponseBytes = 1024 * 1024;
  static const maxImageBytes = 2 * 1024 * 1024;

  Future<Uint8List> getPublicImage(Uri uri) {
    if (uri.scheme != 'https' ||
        !uri.hasAuthority ||
        uri.authority.contains('@')) {
      throw ArgumentError('Public images require HTTPS.');
    }
    return _withClient((client) async {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      request.persistentConnection = false;
      request.headers.set(HttpHeaders.acceptHeader, 'image/*');
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw JsonHttpException(response.statusCode, uri: uri);
      }
      const formats = {
        'image/avif',
        'image/gif',
        'image/jpeg',
        'image/png',
        'image/webp',
      };
      if (!formats.contains(response.headers.contentType?.mimeType)) {
        throw const FormatException('Unexpected public image content type');
      }
      return _readBytes(response, maxImageBytes, 'Image');
    });
  }

  Future<Object?> get(
    Uri uri, {
    void Function(int status, Duration elapsed)? onResponse,
  }) async => (await _get(uri, onResponse: onResponse)).payload;

  Future<JsonResponse> getResponse(
    Uri uri, {
    void Function(int status, Duration elapsed)? onResponse,
  }) => _get(uri, onResponse: onResponse, readHttpErrors: true);

  Future<JsonResponse> requestResponse(
    String method,
    Uri uri, {
    Map<String, Object?>? body,
    String? bearer,
    void Function(int status, Duration elapsed)? onResponse,
  }) => _get(
    uri,
    method: method,
    body: body,
    bearer: bearer,
    onResponse: onResponse,
    readHttpErrors: true,
  );

  Future<JsonResponse> _get(
    Uri uri, {
    required void Function(int status, Duration elapsed)? onResponse,
    bool readHttpErrors = false,
    String method = 'GET',
    Map<String, Object?>? body,
    String? bearer,
  }) => _withClient(
    (client) =>
        _read(client, uri, onResponse, readHttpErrors, method, body, bearer),
  );

  Future<T> _withClient<T>(Future<T> Function(HttpClient) operation) async {
    // Use a fresh, direct connection without environment proxy credentials.
    final client = HttpClient()..findProxy = null;
    final connect = connectionFactory;
    if (connect != null) client.connectionFactory = connect;
    try {
      return await operation(client).timeout(const Duration(seconds: 15));
    } finally {
      client.close(force: true);
    }
  }

  Future<JsonResponse> _read(
    HttpClient client,
    Uri uri,
    void Function(int status, Duration elapsed)? onResponse,
    bool readHttpErrors,
    String method,
    Map<String, Object?>? payload,
    String? bearer,
  ) async {
    final stopwatch = Stopwatch()..start();
    final request = await client.openUrl(method, uri);
    request.followRedirects = false;
    request.persistentConnection = false;
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (bearer != null) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $bearer');
    }
    if (payload != null) {
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(jsonEncode(payload)));
    } else if (method == 'POST') {
      request.contentLength = 0;
    }
    final response = await request.close();
    final status = response.statusCode;
    if (status != HttpStatus.ok &&
        (!readHttpErrors || status < 400 || status >= 600)) {
      onResponse?.call(status, stopwatch.elapsed);
      throw JsonHttpException(
        status,
        uri: uri,
        retryAfter: response.headers[HttpHeaders.retryAfterHeader]?.firstOrNull,
      );
    }
    try {
      final body = await _readBytes(response, maxResponseBytes, 'Catalogue');
      return (status: status, payload: jsonDecode(utf8.decode(body)));
    } finally {
      onResponse?.call(status, stopwatch.elapsed);
    }
  }

  Future<Uint8List> _readBytes(
    HttpClientResponse response,
    int maxBytes,
    String resource,
  ) async {
    if (response.contentLength > maxBytes) {
      throw FormatException('$resource response exceeds size limit');
    }
    final body = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (chunk.length > maxBytes - body.length) {
        throw FormatException('$resource response exceeds size limit');
      }
      body.add(chunk);
    }
    return body.takeBytes();
  }
}

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'protected_reading_format.dart';

typedef JsonResponse = ({int status, Object? payload});

typedef JsonRequest =
    Future<JsonResponse> Function(
      String method,
      Uri uri, {
      Map<String, Object?>? body,
      String? bearer,
      void Function(int status, Duration elapsed)? onResponse,
    });

typedef ProtectedReadingRequest =
    Future<JsonResponse> Function(
      Uri uri, {
      required String bearer,
      String? imageKey,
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

  Future<({Object? payload, int? totalPages})> getWordPressPage(Uri uri) async {
    int? totalPages;
    final response = await _get(
      uri,
      onResponse: null,
      onHeaders: (headers) {
        totalPages = int.tryParse(headers.value('x-wp-totalpages') ?? '');
      },
    );
    return (payload: response.payload, totalPages: totalPages);
  }

  Future<JsonResponse> getResponse(
    Uri uri, {
    void Function(int status, Duration elapsed)? onResponse,
  }) => _get(uri, onResponse: onResponse, readHttpErrors: true);

  Future<JsonResponse> getProtectedReading(
    Uri uri, {
    required String bearer,
    String? imageKey,
    bool productionPilot = false,
    void Function(int status, Duration elapsed)? onResponse,
  }) {
    if (uri.scheme != 'https' ||
        uri.host !=
            (productionPilot
                ? protectedReadingProductionHost
                : protectedReadingLocalHost) ||
        uri.port != 443 ||
        uri.authority.contains('@') ||
        uri.hasQuery ||
        uri.hasFragment ||
        !isProtectedReadingLessonPath(uri.path) ||
        (imageKey != null && !isProtectedReadingImageKey(imageKey))) {
      throw ArgumentError('Invalid protected reading request.');
    }
    return _get(
      uri,
      bearer: bearer,
      onResponse: onResponse,
      readHttpErrors: true,
      headers: {
        protectedReadingFormatHeader: protectedReadingFormat,
        if (imageKey != null) protectedReadingImageHeader: imageKey,
      },
      maxBytes: imageKey == null ? maxResponseBytes : 3 * 1024 * 1024,
    );
  }

  Future<JsonResponse> requestResponse(
    String method,
    Uri uri, {
    int successStatus = HttpStatus.ok,
    Map<String, Object?>? body,
    String? bearer,
    void Function(int status, Duration elapsed)? onResponse,
  }) => _get(
    uri,
    method: method,
    successStatus: successStatus,
    body: body,
    bearer: bearer,
    onResponse: onResponse,
    readHttpErrors: true,
  );

  Future<JsonResponse> postExactJsonResponse(
    Uri uri, {
    required List<int> bytes,
    required String bearer,
  }) => _get(
    uri,
    method: 'POST',
    exactBody: bytes,
    bearer: bearer,
    onResponse: null,
    readHttpErrors: true,
  );

  Future<JsonResponse> _get(
    Uri uri, {
    required void Function(int status, Duration elapsed)? onResponse,
    bool readHttpErrors = false,
    int successStatus = HttpStatus.ok,
    String method = 'GET',
    Map<String, Object?>? body,
    List<int>? exactBody,
    String? bearer,
    void Function(HttpHeaders)? onHeaders,
    Map<String, String> headers = const {},
    int maxBytes = maxResponseBytes,
  }) => _withClient(
    (client) => _read(
      client,
      uri,
      onResponse,
      readHttpErrors,
      successStatus,
      method,
      body,
      exactBody,
      bearer,
      onHeaders,
      headers,
      maxBytes,
    ),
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
    int successStatus,
    String method,
    Map<String, Object?>? payload,
    List<int>? exactBody,
    String? bearer,
    void Function(HttpHeaders)? onHeaders,
    Map<String, String> headers,
    int maxBytes,
  ) async {
    final stopwatch = Stopwatch()..start();
    final request = await client.openUrl(method, uri);
    request.followRedirects = false;
    request.persistentConnection = false;
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    headers.forEach((name, value) => request.headers.set(name, value));
    if (bearer != null) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $bearer');
    }
    if (exactBody != null) {
      request.headers.contentType = ContentType.json;
      request.contentLength = exactBody.length;
      request.add(exactBody);
    } else if (payload != null) {
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(jsonEncode(payload)));
    } else if (method == 'POST') {
      request.contentLength = 0;
    }
    final response = await request.close();
    onHeaders?.call(response.headers);
    final status = response.statusCode;
    if (status != successStatus &&
        (!readHttpErrors || status < 400 || status >= 600)) {
      onResponse?.call(status, stopwatch.elapsed);
      throw JsonHttpException(
        status,
        uri: uri,
        retryAfter: response.headers[HttpHeaders.retryAfterHeader]?.firstOrNull,
      );
    }
    try {
      final body = await _readBytes(response, maxBytes, 'Catalogue');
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

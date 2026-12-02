import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class JsonHttpException extends HttpException {
  JsonHttpException(this.status, {required Uri uri, this.retryAfter})
    : super('Catalogue returned HTTP $status', uri: uri);

  final int status;
  final String? retryAfter;
}

class JsonClient {
  const JsonClient();

  static const maxResponseBytes = 1024 * 1024;

  Future<Object?> get(
    Uri uri, {
    void Function(int status, Duration elapsed)? onResponse,
  }) async {
    // Use a fresh, direct connection without environment proxy credentials.
    final client = HttpClient()..findProxy = null;
    try {
      return await _read(
        client,
        uri,
        onResponse,
      ).timeout(const Duration(seconds: 15));
    } finally {
      client.close(force: true);
    }
  }

  Future<Object?> _read(
    HttpClient client,
    Uri uri,
    void Function(int status, Duration elapsed)? onResponse,
  ) async {
    final stopwatch = Stopwatch()..start();
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    request.persistentConnection = false;
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final response = await request.close();
    final status = response.statusCode;
    if (status != HttpStatus.ok) {
      onResponse?.call(status, stopwatch.elapsed);
      throw JsonHttpException(
        status,
        uri: uri,
        retryAfter: response.headers[HttpHeaders.retryAfterHeader]?.firstOrNull,
      );
    }
    try {
      if (response.contentLength > maxResponseBytes) {
        throw const FormatException('Catalogue response exceeds size limit');
      }
      final body = BytesBuilder(copy: false);
      await for (final chunk in response) {
        if (chunk.length > maxResponseBytes - body.length) {
          throw const FormatException('Catalogue response exceeds size limit');
        }
        body.add(chunk);
      }
      return jsonDecode(utf8.decode(body.takeBytes()));
    } finally {
      onResponse?.call(status, stopwatch.elapsed);
    }
  }
}

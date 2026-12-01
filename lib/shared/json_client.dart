import 'dart:convert';
import 'dart:io';

class JsonClient {
  const JsonClient();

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
      throw HttpException('Catalogue returned HTTP $status', uri: uri);
    }
    try {
      return jsonDecode(await utf8.decoder.bind(response).join());
    } finally {
      onResponse?.call(status, stopwatch.elapsed);
    }
  }
}

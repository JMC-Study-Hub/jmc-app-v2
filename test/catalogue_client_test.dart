import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/shared/json_client.dart';

void main() {
  test('request timeout closes the underlying connection', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final accepted = Completer<Socket>();
    final disconnected = Completer<void>();
    server.listen((socket) {
      accepted.complete(socket);
      socket.listen(
        (_) {},
        onDone: () => disconnected.complete(),
        onError: (Object _) => disconnected.complete(),
        cancelOnError: true,
      );
    });

    final uri = Uri.http('${server.address.address}:${server.port}', '/');
    final result = expectLater(
      const JsonClient().get(uri),
      throwsA(isA<TimeoutException>()),
    );
    final peer = await accepted.future.timeout(const Duration(seconds: 5));
    addTearDown(peer.destroy);
    await result;
    await disconnected.future.timeout(const Duration(seconds: 5));
  });

  test(
    'bounds declared and streamed catalogue responses before JSON parsing',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final limit = JsonClient.maxResponseBytes;
      server.listen((request) async {
        final response = request.response;
        final mode = request.uri.path;
        if (mode == '/declared') {
          response.contentLength = limit + 1;
        }
        final size = mode == '/exact' ? limit : limit + 1;
        response.write('"${'a' * (size - 2)}"');
        await response.close();
      });
      Uri endpoint(String path) =>
          Uri.http('${server.address.address}:${server.port}', path);
      expect(
        (await const JsonClient().get(endpoint('/exact')) as String).length,
        limit - 2,
      );
      for (final path in ['/declared', '/streamed']) {
        await expectLater(
          const JsonClient().get(endpoint(path)),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'message',
              'Catalogue response exceeds size limit',
            ),
          ),
        );
      }
    },
  );

  test(
    'configuration defaults to the saved catalogue and pins the historical page',
    () {
      expect(
        AppConfig.fromEnvironment().catalogueSource,
        CatalogueSource.cached,
      );
      expect(
        AppConfig.productionCatalogueUri.toString(),
        'https://jmcstudyhub.com/wp-json/tutor/v1/courses?paged=1',
      );
    },
  );

  test('sends one anonymous JSON GET and reads the response', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final endpoint = AppConfig.productionCatalogueUri;
    final requestUri = endpoint.replace(
      scheme: 'http',
      host: server.address.address,
      port: server.port,
    );
    final requests = <(String, String, String?, String?, String?, String)>[];
    server.listen((request) async {
      requests.add((
        request.method,
        request.uri.toString(),
        request.headers.value(HttpHeaders.acceptHeader),
        request.headers.value(HttpHeaders.authorizationHeader),
        request.headers.value(HttpHeaders.cookieHeader),
        await utf8.decoder.bind(request).join(),
      ));
      request.response.write('{"code":"tutor_read_course"}');
      await request.response.close();
    });

    expect(await const JsonClient().get(requestUri), {
      'code': 'tutor_read_course',
    });
    expect(requests, [
      (
        'GET',
        '/wp-json/tutor/v1/courses?paged=1',
        'application/json',
        null,
        null,
        '',
      ),
    ]);
  });

  test('does not follow redirects or retry server errors', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final paths = <String>[];
    server.listen((request) async {
      paths.add(request.uri.path);
      request.response.statusCode = switch (request.uri.path) {
        '/redirect' => HttpStatus.found,
        '/unavailable' => HttpStatus.serviceUnavailable,
        _ => HttpStatus.ok,
      };
      request.response.headers.set(HttpHeaders.locationHeader, '/other');
      await request.response.close();
    });

    for (final path in ['/redirect', '/unavailable']) {
      final uri = Uri.http('${server.address.address}:${server.port}', path);
      await expectLater(
        const JsonClient().get(uri),
        throwsA(isA<HttpException>()),
      );
    }
    expect(paths, ['/redirect', '/unavailable']);
  });

  test('surfaces HTTP 429 and Retry-After after one request', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var requests = 0;
    server.listen((request) async {
      requests++;
      request.response.statusCode = HttpStatus.tooManyRequests;
      request.response.headers.set(HttpHeaders.retryAfterHeader, '120');
      await request.response.close();
    });

    await expectLater(
      const JsonClient().get(
        Uri.http('${server.address.address}:${server.port}', '/'),
      ),
      throwsA(
        isA<JsonHttpException>()
            .having((error) => error.status, 'status', 429)
            .having((error) => error.retryAfter, 'Retry-After', '120'),
      ),
    );
    expect(requests, 1);
  });
}

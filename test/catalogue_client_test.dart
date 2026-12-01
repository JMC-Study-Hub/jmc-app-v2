import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/shared/json_client.dart';

void main() {
  test('configuration defaults to fixture and pins the production page', () {
    expect(
      AppConfig.fromEnvironment().catalogueSource,
      CatalogueSource.fixture,
    );
    expect(
      AppConfig.productionCatalogueUri.toString(),
      'https://jmcstudyhub.com/wp-json/tutor/v1/courses?paged=1',
    );
  });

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
}

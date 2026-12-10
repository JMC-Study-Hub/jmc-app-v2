import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/catalogue/local_course_client.dart';
import 'package:jmc_app_v2/shared/debug_local_https_transport.dart';

void main() {
  test('rejects requests outside the exact controlled local GET paths', () {
    final transport = DebugLocalHttpsTransport(
      certificate: Uint8List(0),
      authorizedPaths: LocalCourseClient.authorizedPaths,
    );
    const route = '/wp-json/jmc-mobile/v1/courses/26539';
    for (final url in [
      'http://jmc-dev.local$route',
      'https://127.0.0.1$route',
      'https://jmcstudyhub.com$route',
      'https://jmc-dev.local:444$route',
      'https://user@jmc-dev.local$route',
      'https://jmc-dev.local$route?context=edit',
      'https://jmc-dev.local$route#outline',
      'https://jmc-dev.local$route/curriculum',
      'https://jmc-dev.local/wp-json/jmc-mobile/v1/courses/26540',
    ]) {
      expect(
        () => transport.get(Uri.parse(url)),
        throwsArgumentError,
        reason: url,
      );
    }
  });

  test(
    'invalid certificate material fails closed on preflight and GET',
    () async {
      final transport = DebugLocalHttpsTransport(
        certificate: Uint8List.fromList([1, 2, 3]),
        authorizedPaths: LocalCourseClient.authorizedPaths,
      );
      await expectLater(transport.verifyHttps(), throwsA(isA<TlsException>()));
      await expectLater(
        transport.get(
          Uri.https('jmc-dev.local', '/wp-json/jmc-mobile/v1/courses/26539'),
        ),
        throwsA(isA<TlsException>()),
      );
    },
  );
}

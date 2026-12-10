// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_responses.dart';
import 'package:jmc_app_v2/features/accounts_local/local_accounts_client.dart';
import 'package:jmc_app_v2/features/accounts_local/local_accounts_page.dart';

const _bootstrap = '/wp-json/jmc-mobile/v1/app/bootstrap';
const _me = '/wp-json/jmc-mobile/v1/auth/me';

void main() {
  testWidgets(
    'local Accounts displays bootstrap and anonymous dependency failure',
    (tester) async {
      final requested = <Uri>[];
      var verified = false;
      final client = LocalAccountsClient(
        verifyHttps: () async {
          verified = true;
        },
        get: (uri, {onResponse}) async {
          expect(verified, isTrue);
          requested.add(uri);
          return switch (uri.path) {
            _bootstrap => (
              status: 200,
              payload: {
                'success': true,
                'meta': {'request_id': 'sample-bootstrap'},
                'data': {
                  'api_version': '1',
                  'features': {
                    for (final feature in AccountsFeature.values)
                      feature.wireName: false,
                    'unknown_capability': true,
                  },
                  'registration_mode': 'website',
                  'registration_url': null,
                  'recovery_url': null,
                },
              },
            ),
            _me => (
              status: 503,
              payload: {
                'success': false,
                'meta': {'request_id': 'sample-dependency'},
                'error': {
                  'code': 'DEPENDENCY_UNAVAILABLE',
                  'message': LocalAccountsClient.dependencyMessage,
                },
              },
            ),
            _ => throw StateError('Unexpected endpoint'),
          };
        },
      );
      await tester.pumpWidget(
        MaterialApp(home: LocalAccountsPage(client: client)),
      );
      await tester.pumpAndSettle();

      expect(requested, [
        Uri.https('jmc-dev.local', _bootstrap),
        Uri.https('jmc-dev.local', _me),
      ]);
      expect(find.text('API version: 1'), findsOneWidget);
      expect(find.text('Bootstrap request ID: present'), findsOneWidget);
      expect(find.text('Registration mode: website'), findsOneWidget);
      expect(find.text('Registration URL: unavailable'), findsOneWidget);
      expect(find.text('Recovery URL: unavailable'), findsOneWidget);
      expect(find.text('11 of 11 server flags disabled'), findsOneWidget);
      expect(find.text('unknown_capability'), findsNothing);
      expect(find.text(LocalAccountsClient.dependencyMessage), findsOneWidget);
      for (final tile in tester.widgetList<ListTile>(find.byType(ListTile))) {
        expect(tile.onTap, isNull);
      }
      await tester.pump();
      expect(requested, hasLength(2));
    },
  );

  test(
    'an unexpected anonymous failure never becomes dependency unavailable',
    () async {
      final result = await LocalAccountsClient(
        verifyHttps: () async {},
        get: (uri, {onResponse}) async => uri.path == _bootstrap
            ? (status: 200, payload: const <String, Object?>{})
            : (
                status: 401,
                payload: {
                  'code': 'AUTH_REQUIRED',
                  'message': 'Session required.',
                  'data': {'status': 401},
                },
              ),
      ).load();
      expect(result.bootstrap, isNull);
      expect(result.bootstrapStatus, 200);
      expect(result.anonymousStatus, 401);
      expect(result.anonymousUnavailable, isFalse);
    },
  );
}

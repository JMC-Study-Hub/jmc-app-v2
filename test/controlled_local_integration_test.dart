import 'dart:convert';
import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_responses.dart';
import 'package:jmc_app_v2/features/accounts_local/controlled_accounts_demo_page.dart';
import 'package:jmc_app_v2/features/accounts_local/controlled_accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/fixture_session_controller.dart';
import 'package:jmc_app_v2/features/catalogue/local_public_catalogue_page.dart';
import 'package:jmc_app_v2/features/courses_contract/course_fixture_adapter.dart';
import 'package:jmc_app_v2/features/courses_contract/course_responses.dart';
import 'package:jmc_app_v2/shared/debug_local_https_transport.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;

void main() {
  test(
    'combined transport rejects unauthorized methods, bearer and page queries',
    () {
      final routes = {
        ...ControlledAccountsRepository.authorizedRoutes,
        LocalPublicCataloguePage.route,
      };
      final transport = DebugLocalHttpsTransport(
        certificate: Uint8List(0),
        authorizedRoutes: routes,
      );
      final catalogue = Uri.https(
        'jmc-dev.local',
        LocalPublicCataloguePage.route.path,
        {'page': '1', 'per_page': '20'},
      );
      final bearer = fixture.session()['access_token']! as String;
      expect(
        () => transport.requestResponse('GET', catalogue, bearer: bearer),
        throwsArgumentError,
      );
      expect(
        () => transport.requestResponse('POST', catalogue),
        throwsArgumentError,
      );
      expect(
        () => transport.get(catalogue.replace(query: 'page=2&per_page=20')),
        throwsArgumentError,
      );
      expect(
        () => transport.get(
          catalogue.replace(query: 'page=1&per_page=20&page=1'),
        ),
        throwsArgumentError,
      );
      expect(
        () => transport.get(
          Uri.https('jmc-dev.local', AccountsEndpoints.me.route),
        ),
        throwsArgumentError,
      );
      expect(
        () => transport.requestResponse(
          'POST',
          Uri.https('jmc-dev.local', AccountsEndpoints.register.route),
          body: const {},
        ),
        throwsArgumentError,
      );
    },
  );

  test(
    'controlled lifecycle rotates tokens, tests retired access once and revokes',
    () async {
      final retired = fixture.session()['access_token'];
      final rotated = fixture.session(rotated: true)['access_token'];
      final calls = <String>[];
      const identity = {'id': 8983, 'display_name': 'Synthetic Student'};
      final repository = ControlledAccountsRepository((
        method,
        uri, {
        body,
        bearer,
        onResponse,
      }) async {
        calls.add('$method ${uri.path}');
        if (uri.path == AccountsEndpoints.me.route && bearer == retired) {
          return (
            status: 401,
            payload: jsonDecode(fixture.jmcError('SESSION_REVOKED')),
          );
        }
        final payload = switch (uri.path) {
          '/wp-json/jmc-mobile/v1/auth/login' => {
            ...fixture.session(),
            'user': identity,
          },
          '/wp-json/jmc-mobile/v1/auth/refresh' => {
            ...fixture.session(rotated: true),
            'user': identity,
          },
          '/wp-json/jmc-mobile/v1/auth/logout-all' => <String, Object?>{
            'revoked': true,
          },
          _ => throw StateError('Unexpected request'),
        };
        if (uri.path == AccountsEndpoints.refresh.route) {
          expect(bearer, isNull);
          expect(body, {'refresh_token': fixture.session()['refresh_token']});
        }
        if (uri.path == AccountsEndpoints.logoutAll.route) {
          expect(bearer, rotated);
          expect(body, isNull);
        }
        return (status: 200, payload: jsonDecode(fixture.success(payload)));
      });
      final controller = FixtureSessionController(
        repository: repository,
        clock: () => fixture.fixtureClock,
      );
      addTearDown(controller.dispose);
      await expectLater(
        repository.send(
          AccountsEndpoints.login,
          LoginRequest(
            identifier: fixture.fixtureIdentifier,
            password: fixture.fixturePassword,
          ),
        ),
        throwsArgumentError,
      );
      await controller.login(
        LoginRequest(
          identifier: approvedLocalStudents.keys.first,
          password: fixture.fixturePassword,
        ),
      );
      expect(controller.presentation.identity?.id, 8983);
      final proof = await controller.verifyRotation();
      expect(proof, (
        rotated: true,
        previousStatus: 401,
        previousRejected: true,
      ));
      expect(controller.presentation.identity?.id, 8983);
      expect(
        await controller.signOut(all: true),
        isA<AccountsSuccess<LogoutResponse>>(),
      );
      expect(controller.presentation.identity, isNull);
      expect(calls, [
        'POST ${AccountsEndpoints.login.route}',
        'POST ${AccountsEndpoints.refresh.route}',
        'GET ${AccountsEndpoints.me.route}',
        'POST ${AccountsEndpoints.logoutAll.route}',
      ]);
    },
  );

  testWidgets(
    'malformed bootstrap leaves sign-in disabled and sends no other request',
    (tester) async {
      final calls = <Uri>[];
      final repository = ControlledAccountsRepository((
        method,
        uri, {
        body,
        bearer,
        onResponse,
      }) async {
        calls.add(uri);
        return (
          status: 200,
          payload: jsonDecode(
            fixture.success({
              ...fixture.bootstrap,
              'features': {'email_login': true},
            }),
          ),
        );
      });
      await tester.pumpWidget(
        MaterialApp(
          home: ControlledAccountsDemoPage(
            repository: repository,
            verifyHttps: () async {},
            openCatalogue: (_, _) => const SizedBox.shrink(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Sign in'))
            .onPressed,
        isNull,
      );
      expect(calls.single.path, AccountsEndpoints.bootstrap.route);
    },
  );

  test('public course page accepts authoritative non-candidate totals', () {
    final parsed = CoursesFixtureAdapter.decoded(200, {
      'success': true,
      'meta': {'request_id': 'test-public'},
      'data': {
        'items': <Object>[],
        'pagination': {
          'page': 1,
          'per_page': 20,
          'total_items': 0,
          'total_pages': 0,
          'counts_are_candidates': false,
        },
      },
    }).publicCatalogue(page: 1, perPage: 20);
    expect(parsed, isA<CoursesSuccess<PublicCatalogueResponse>>());
  });
}

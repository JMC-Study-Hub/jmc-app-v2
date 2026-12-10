import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_local/controlled_accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/fixture_session_controller.dart';
import 'package:jmc_app_v2/features/catalogue/local_course_entitlement.dart';
import 'package:jmc_app_v2/features/catalogue/local_entitlement_panel.dart';
import 'package:jmc_app_v2/shared/json_client.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;

FixtureSessionController _session(List<String> calls) {
  return FixtureSessionController(
    clock: () => fixture.fixtureClock,
    repository: ControlledAccountsRepository((
      method,
      uri, {
      bearer,
      body,
      onResponse,
    }) async {
      calls.add(uri.path);
      final data = switch (uri.path) {
        '/wp-json/jmc-mobile/v1/auth/login' => {
          ...fixture.session(),
          'user': {
            'id': approvedLocalStudents[body!['identifier']],
            'display_name': 'Synthetic student',
          },
        },
        '/wp-json/jmc-mobile/v1/auth/refresh' => {
          ...fixture.session(rotated: true),
          'user': {'id': 8983, 'display_name': 'Synthetic student'},
        },
        '/wp-json/jmc-mobile/v1/auth/logout' => <String, Object?>{
          'revoked': true,
        },
        _ => throw StateError('Unexpected route'),
      };
      return (status: 200, payload: jsonDecode(fixture.success(data)));
    }),
  );
}

Future<void> _login(FixtureSessionController session, String username) =>
    session.login(
      LoginRequest(identifier: username, password: fixture.fixturePassword),
    );

JsonResponse _decision(bool entitled) => (
  status: 200,
  payload: jsonDecode(
    fixture.success({
      'course_id': 26539,
      'entitled': entitled,
      'reason': entitled ? null : 'ENROLLMENT_REQUIRED',
    }),
  ),
);

JsonResponse _failure(int status, String code) =>
    (status: status, payload: jsonDecode(fixture.jmcError(code)));

void main() {
  test(
    'only typed token expiry rotates once and replays the entitlement read',
    () async {
      for (final (code, rotates) in [
        ('TOKEN_EXPIRED', true),
        ('SESSION_REVOKED', false),
        ('UNEXPECTED_401', false),
      ]) {
        final calls = <String>[];
        final session = _session(calls);
        final tokens = <String?>[];
        final entitlement = LocalCourseEntitlement((
          method,
          uri, {
          bearer,
          onResponse,
        }) async {
          expect(method, 'GET');
          expect(
            uri.toString(),
            'https://jmc-dev.local/wp-json/jmc-mobile/v1/courses/26539/entitlement',
          );
          tokens.add(bearer);
          return tokens.length == 1 ? _failure(401, code) : _decision(true);
        });
        await _login(session, approvedLocalStudents.keys.first);
        final result = await session.readWithSession(entitlement.read);
        if (rotates) {
          expect(result, isA<AccountsSuccess<Object?>>());
          expect(tokens, [
            fixture.session()['access_token'],
            fixture.session(rotated: true)['access_token'],
          ]);
          expect(calls.last, AccountsEndpoints.refresh.route);
        } else {
          expect(result?.status, 401);
          expect(tokens, hasLength(1));
          expect(calls, [AccountsEndpoints.login.route]);
          expect(session.accountScope, isNull);
        }
        session.dispose();
      }
    },
  );

  testWidgets('switching accounts discards an in-flight positive entitlement', (
    tester,
  ) async {
    final session = _session([]);
    addTearDown(session.dispose);
    final deferred = Completer<JsonResponse>();
    var reads = 0;
    final entitlement = LocalCourseEntitlement(
      (_, _, {bearer, onResponse}) =>
          ++reads == 1 ? deferred.future : Future.value(_decision(false)),
    );
    final usernames = approvedLocalStudents.keys;
    await _login(session, usernames.first);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LocalEntitlementPanel(session: session, read: entitlement.read),
        ),
      ),
    );
    await tester.tap(find.text('Check course entitlement'));
    await tester.pump();
    expect(find.text('Checking course entitlement.'), findsOneWidget);

    await session.signOut();
    await _login(session, usernames.last);
    deferred.complete(_decision(true));
    await tester.pumpAndSettle();
    expect(find.text('Course access confirmed.'), findsNothing);
    await tester.tap(find.text('Check course entitlement'));
    await tester.pumpAndSettle();
    expect(
      find.text('Enrolment required (ENROLLMENT_REQUIRED).'),
      findsOneWidget,
    );
    expect(find.text('Start Learning'), findsNothing);
    await session.signOut();
    await tester.pumpAndSettle();
    expect(find.textContaining('ENROLLMENT_REQUIRED'), findsNothing);
  });

  testWidgets(
    'verified access and resource or service errors remain distinct',
    (tester) async {
      final session = _session([]);
      addTearDown(session.dispose);
      await _login(session, approvedLocalStudents.keys.first);
      var response = _decision(true);
      final entitlement = LocalCourseEntitlement(
        (_, _, {bearer, onResponse}) async => response,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LocalEntitlementPanel(
              session: session,
              read: entitlement.read,
            ),
          ),
        ),
      );
      for (final (reply, message) in [
        (_decision(true), 'Course access confirmed.'),
        (
          _failure(404, 'RESOURCE_NOT_FOUND'),
          'Course entitlement resource is unavailable (HTTP 404).',
        ),
        (
          _failure(503, 'DEPENDENCY_UNAVAILABLE'),
          'Entitlement service is unavailable (HTTP 503).',
        ),
      ]) {
        response = reply;
        await tester.tap(find.text('Check course entitlement'));
        await tester.pumpAndSettle();
        expect(find.text(message), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

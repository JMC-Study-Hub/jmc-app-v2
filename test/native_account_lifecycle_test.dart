import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/account_lifecycle.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_responses.dart';
import 'package:jmc_app_v2/features/accounts_local/controlled_accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/connected_learner.dart';
import 'package:jmc_app_v2/features/accounts_session/fixture_session_controller.dart';
import 'package:jmc_app_v2/features/auth/auth_presentation.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/features/courses_repository/session_courses_repository.dart';
import 'package:jmc_app_v2/main.dart';
import 'package:jmc_app_v2/shared/json_client.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;

const _accepted = {
  AccountLifecycle.registration,
  AccountLifecycle.passwordRecovery,
};
const _registered = 'jmc_test_registration_01';
const _pending = 'jmc_test_registration_02';
const _genericRecovery =
    'If the account is eligible, follow the official password reset link when it becomes available.';

JsonResponse _ok(Map<String, Object?> data, {int status = 200}) =>
    (status: status, payload: jsonDecode(fixture.success(data)));

final class _LocalLifecycle {
  _LocalLifecycle({
    this.enabled = true,
    this.verify = false,
    this.duplicate = false,
  }) {
    repository = ControlledAccountsRepository(
      _request,
      acceptedLifecycle: _accepted,
    );
    session = FixtureSessionController(
      repository: repository,
      clock: () => fixture.fixtureClock,
    );
    learner = ConnectedLearner(
      accounts: repository,
      session: session,
      acceptedLifecycle: _accepted,
      bootstrap: () async =>
          (await repository.send(
                    AccountsEndpoints.bootstrap,
                    const NoAccountsBody(),
                  )
                  as AccountsSuccess<BootstrapResponse>)
              .data,
    );
  }

  bool enabled;
  final bool verify;
  final bool duplicate;
  bool emailVerified = false;
  final calls = <String>[];
  int registrations = 0;
  int recoveries = 0;
  late final ControlledAccountsRepository repository;
  late final FixtureSessionController session;
  late final ConnectedLearner learner;

  Future<JsonResponse> _request(
    String method,
    Uri uri, {
    String? bearer,
    Map<String, Object?>? body,
    void Function(int status, Duration elapsed)? onResponse,
  }) async {
    expect(uri.origin, 'https://jmc-dev.local');
    expect(uri.hasQuery, isFalse);
    expect(bearer, isNull);
    calls.add(uri.path);
    switch (uri.path) {
      case '/wp-json/jmc-mobile/v1/app/bootstrap':
        return _ok({
          ...fixture.bootstrap,
          'features': {
            ...fixture.bootstrap['features']! as Map<String, Object>,
            'registration': enabled,
            'native_registration': enabled,
            'password_recovery': enabled,
          },
        });
      case '/wp-json/jmc-mobile/v1/auth/registration/options':
        expect(method, 'GET');
        expect(body, isNull);
        return _ok({
          ...fixture.registrationOptions,
          'native_registration': true,
          'verification_required': verify,
        });
      case '/wp-json/jmc-mobile/v1/auth/register':
        registrations++;
        expect(method, 'POST');
        final username = verify ? _pending : _registered;
        expect(body?['username'], username);
        expect(body?['email'], '$username@example.invalid');
        expect(body?['consent_version'], 'fixture-consent-version');
        expect(body?['consents'], {'terms_conditions': true});
        if (duplicate) {
          return (
            status: 409,
            payload: jsonDecode(fixture.jmcError('REGISTRATION_UNAVAILABLE')),
          );
        }
        return _ok({'verification_required': verify}, status: 201);
      case '/wp-json/jmc-mobile/v1/auth/password/forgot':
        recoveries++;
        expect(method, 'POST');
        expect(body, {'identifier': '$_registered@example.invalid'});
        return _ok({'accepted': true});
      case '/wp-json/jmc-mobile/v1/auth/login':
        if (verify && !emailVerified) {
          return (
            status: 401,
            payload: jsonDecode(fixture.jmcError('INVALID_CREDENTIALS')),
          );
        }
        final username = verify ? _pending : _registered;
        expect(body?['identifier'], '$username@example.invalid');
        return _ok({
          ...fixture.session(),
          'user': {
            'id': verify ? 8986 : 8985,
            'display_name': 'Test Registration',
          },
        });
      default:
        throw StateError('Unexpected LocalWP fixture operation.');
    }
  }
}

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

void main() {
  testWidgets(
    'guest header and My Learning offer only authorized native registration',
    (tester) async {
      for (final enabled in [false, true]) {
        final fixture = _LocalLifecycle(enabled: enabled);
        await tester.pumpWidget(
          JmcApp.guestDemo(
            repository: const FixtureCourseRepository(),
            connectedLearner: fixture.learner,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(NavigationDestination, 'My Learning'),
        );
        await tester.pumpAndSettle();
        final create = find.widgetWithText(OutlinedButton, 'Create account');
        expect(create, enabled ? findsOneWidget : findsNothing);
        await tester.tap(find.byTooltip('Profile menu'));
        await tester.pumpAndSettle();
        final signUp = find.widgetWithText(
          PopupMenuItem<VoidCallback>,
          'Sign up',
        );
        expect(signUp, enabled ? findsOneWidget : findsNothing);
        if (enabled) {
          await tester.tap(signUp);
          await tester.pumpAndSettle();
          expect(find.widgetWithText(AppBar, 'Registration'), findsOneWidget);
          expect(
            find.widgetWithText(FilledButton, 'Create account'),
            findsOneWidget,
          );
          expect(fixture.registrations, 0);
          await tester.pageBack();
          await tester.pumpAndSettle();
          await tester.tap(create);
          await tester.pumpAndSettle();
          expect(find.widgetWithText(AppBar, 'Registration'), findsOneWidget);
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    },
  );
  for (final (verify, duplicate) in [
    (false, false),
    (true, false),
    (true, true),
  ]) {
    testWidgets(
      'registration enforces consent (verification $verify, duplicate $duplicate)',
      (tester) async {
        final env = _LocalLifecycle(verify: verify, duplicate: duplicate);
        addTearDown(env.learner.dispose);
        await tester.binding.setSurfaceSize(const Size(750, 1050));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MaterialApp(
            home: ConnectedLifecyclePage(
              learner: env.learner,
              operation: AccountLifecycle.registration,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final username = verify ? _pending : _registered;
        for (final (label, value) in [
          ('First name', 'Test'),
          ('Last name', 'Registration'),
          ('Email', '$username@example.invalid'),
          ('Username', username),
          ('Password', fixture.fixturePassword),
          ('Confirm password', fixture.fixturePassword),
        ]) {
          await tester.enterText(_field(label), value);
        }
        await tester.tap(find.text('Create account'));
        await tester.pumpAndSettle();
        expect(env.registrations, 0);
        await tester.tap(
          find.widgetWithText(CheckboxListTile, 'Terms and conditions'),
        );
        await tester.tap(find.text('Create account'));
        await tester.pumpAndSettle();
        expect(env.registrations, 1);
        expect(env.session.accountScope, isNull);
        expect(find.text('Create account'), findsNothing);
        expect(
          find.textContaining(
            duplicate
                ? 'Registration is unavailable for these details'
                : verify
                ? 'Verification is required'
                : 'Account created',
          ),
          findsOneWidget,
        );
        expect(find.text('Resend verification'), findsNothing);
      },
    );
  }

  testWidgets(
    'recovery submits the approved synthetic alias and gives a generic response',
    (tester) async {
      final env = _LocalLifecycle();
      addTearDown(env.learner.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ConnectedLifecyclePage(
            learner: env.learner,
            operation: AccountLifecycle.passwordRecovery,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        _field('Username or email'),
        '$_registered@example.invalid',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Password recovery'));
      await tester.pumpAndSettle();
      expect(env.recoveries, 1);
      expect(find.text(_genericRecovery), findsOneWidget);
      expect(env.session.accountScope, isNull);
      expect(find.byType(FilledButton), findsNothing);
    },
  );

  test(
    'runtime flags gate registration and recovery and excluded routes cannot dispatch',
    () async {
      final env = _LocalLifecycle(enabled: false);
      addTearDown(env.learner.dispose);
      final bootstrap = await env.learner.bootstrap();
      expect(
        env.learner.lifecycleAvailable(
          AccountLifecycle.registration,
          bootstrap,
        ),
        isFalse,
      );
      await expectLater(
        env.repository.send(
          AccountsEndpoints.registrationOptions,
          const NoAccountsBody(),
        ),
        throwsArgumentError,
      );
      await expectLater(
        env.repository.send(
          AccountsEndpoints.passwordForgot,
          PasswordRecoveryRequest(identifier: _registered),
        ),
        throwsArgumentError,
      );
      await expectLater(
        env.repository.send(
          AccountsEndpoints.verificationResend,
          VerificationResendRequest(
            identifier: _pending,
            password: fixture.fixturePassword,
          ),
        ),
        throwsArgumentError,
      );
      await expectLater(
        env.repository.send(AccountsEndpoints.profile, const NoAccountsBody()),
        throwsArgumentError,
      );
      expect(env.calls, [AccountsEndpoints.bootstrap.route]);

      final gated = ControlledAccountsRepository.routesFor(_accepted);
      for (final path in [
        AccountsEndpoints.verificationResend.route,
        AccountsEndpoints.profile.route,
        AccountsEndpoints.changePassword.route,
        AccountsEndpoints.googleLogin.route,
      ]) {
        expect(gated.any((route) => route.path == path), isFalse);
      }
    },
  );

  test(
    'registration options and mandatory consent are enforced at the repository',
    () async {
      final env = _LocalLifecycle(verify: true);
      addTearDown(env.learner.dispose);
      await env.learner.bootstrap();
      final request = RegistrationRequest(
        firstName: 'Test',
        lastName: 'Registration',
        email: '$_pending@example.invalid',
        username: _pending,
        password: fixture.fixturePassword,
        passwordConfirmation: fixture.fixturePassword,
      );
      await expectLater(
        env.repository.send(AccountsEndpoints.register, request),
        throwsArgumentError,
      );
      final result = await env.repository.send(
        AccountsEndpoints.registrationOptions,
        const NoAccountsBody(),
      );
      final options = (result as AccountsSuccess<RegistrationOptions>).data;
      expect(options.verificationRequired, isTrue);
      await expectLater(
        env.repository.send(AccountsEndpoints.register, request),
        throwsArgumentError,
      );
      expect(env.registrations, 0);
    },
  );

  test(
    'registered students can sign in but stay outside the protected learning scope',
    () async {
      for (final verify in [false, true]) {
        final env = _LocalLifecycle(verify: verify);
        addTearDown(env.learner.dispose);
        final username = verify ? _pending : _registered;
        final credentials = LoginRequest(
          identifier: '$username@example.invalid',
          password: fixture.fixturePassword,
        );
        if (verify) {
          await env.session.login(credentials);
          expect(env.session.accountScope, isNull);
          env.emailVerified = true;
        }
        await env.session.login(credentials);
        expect(env.session.presentation.identity?.id, verify ? 8986 : 8985);
        final courses = SessionCoursesRepository(
          session: env.session,
          origin: Uri.https('jmc-dev.local'),
          request: (_, _, {bearer, body, onResponse}) async => fail(
            'Account-only session must not be sent to protected learning',
          ),
          allowsStudent: approvedLocalStudents.containsValue,
        );
        expect(await courses.learning(), isNull);
        expect(await courses.entitlement(26539), isNull);
        expect(
          env.session.presentation.status,
          FixtureSessionStatus.authenticated,
        );
      }
    },
  );

  test(
    'ambiguous native success shapes cannot claim verification or recovery',
    () {
      expect(
        AccountsEndpoints.register.parse(
          status: 201,
          json: fixture.success({
            'verification_required': true,
            'status': 'verification_required',
          }),
        ),
        isA<InvalidAccountsResponse<RegistrationResponse>>(),
      );
      expect(
        AccountsEndpoints.passwordForgot.parse(
          status: 200,
          json: fixture.success({'accepted': false}),
        ),
        isA<InvalidAccountsResponse<RecoveryResponse>>(),
      );
    },
  );
}

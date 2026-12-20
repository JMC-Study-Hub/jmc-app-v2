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
import 'fixtures/ui_refinement_capture.dart';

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
    this.requireUpdatedConsent = false,
    this.account1 = false,
  }) {
    repository = ControlledAccountsRepository(
      _request,
      account1: account1,
      acceptedLifecycle: _accepted,
    );
    session = FixtureSessionController(
      repository: repository,
      clock: () => fixture.fixtureClock,
    );
    learner = ConnectedLearner(
      accounts: repository,
      session: session,
      account1: account1,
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
  final bool account1;
  final bool requireUpdatedConsent;
  AccountsErrorCode? registrationError;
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
          'registration_mode': enabled ? 'native' : 'website',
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
          if (requireUpdatedConsent && registrations > 0)
            'consent_version': 'updated-fixture-consent-version',
          'native_registration': true,
          'verification_required': verify,
        });
      case '/wp-json/jmc-mobile/v1/auth/register':
        registrations++;
        expect(method, 'POST');
        final username = verify ? _pending : _registered;
        if (account1) {
          expect(body!.containsKey('username'), isFalse);
          expect(
            body['email'],
            registrations == 1
                ? 'jmc_account_lab_000000000001@example.invalid'
                : 'jmc_account_lab_000000000002@example.invalid',
          );
        } else {
          expect(body?['username'], username);
          expect(body?['email'], '$username@example.invalid');
        }
        expect(
          body?['consent_version'],
          requireUpdatedConsent && registrations > 1
              ? 'updated-fixture-consent-version'
              : 'fixture-consent-version',
        );
        expect(body?['consents'], {'terms_conditions': true});
        if (registrationError case final error?) {
          return (
            status: error.httpStatus,
            payload: jsonDecode(fixture.jmcError(error.wireName)),
          );
        }
        if (requireUpdatedConsent && registrations == 1) {
          return (
            status: 422,
            payload: jsonDecode(fixture.jmcError('CONSENT_REQUIRED')),
          );
        }
        if (duplicate && (!account1 || registrations == 1)) {
          return (
            status: 409,
            payload: jsonDecode(
              fixture.jmcError(
                account1 ? 'ACCOUNT_EXISTS' : 'REGISTRATION_UNAVAILABLE',
              ),
            ),
          );
        }
        return _ok({'verification_required': verify}, status: 201);
      case '/wp-json/jmc-mobile/v1/auth/login/options':
        return _ok(fixture.loginOptions);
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
    'Account.2 duplicate keeps signup editable and preserves valid consent',
    (tester) async {
      final env = _LocalLifecycle(
        account1: true,
        duplicate: true,
        verify: true,
      );
      addTearDown(env.learner.dispose);
      await tester.binding.setSurfaceSize(const Size(750, 1200));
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
      expect(
        find.textContaining('Some characters use more than one byte'),
        findsOneWidget,
      );
      for (final (label, value) in [
        ('First name', 'Test'),
        ('Last name', 'Registration'),
        ('Email', 'student@example.invalid'),
        ('Password', fixture.fixturePassword),
        ('Confirm password', 'wrong confirmation'),
      ]) {
        await tester.enterText(_field(label), value);
      }
      final button = find.widgetWithText(FilledButton, 'Create account');
      Future<void> submit() async {
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      await submit();
      expect(
        find.text('Use the LocalWP lab format shown below.'),
        findsOneWidget,
      );
      expect(find.text('Passwords do not match.'), findsOneWidget);
      expect(env.registrations, 0);
      await tester.enterText(
        _field('Email'),
        'jmc_account_lab_000000000001@example.invalid',
      );
      await tester.enterText(
        _field('Confirm password'),
        fixture.fixturePassword,
      );
      final consent = find.widgetWithText(
        CheckboxListTile,
        'Terms and conditions',
      );
      await tester.ensureVisible(consent);
      await tester.tap(consent);
      await submit();
      expect(env.registrations, 1);
      expect(
        find.textContaining('Registration is unavailable for these details'),
        findsOneWidget,
      );
      expect(tester.widget<CheckboxListTile>(consent).value, isTrue);
      expect(
        tester.widget<TextField>(_field('Password')).controller?.text,
        fixture.fixturePassword,
      );
      expect(
        tester.widget<TextField>(_field('First name')).controller?.text,
        'Test',
      );
      await tester.enterText(
        _field('Email'),
        'jmc_account_lab_000000000002@example.invalid',
      );
      await submit();
      expect(env.registrations, 2);
      expect(find.text('Check your email'), findsOneWidget);
      expect(env.session.accountScope, isNull);
    },
  );

  test(
    'Account.1 binds disposable identity and uses native lifecycle payloads',
    () async {
      const login = 'jmc_account_lab_012345abcdef';
      const email = '$login@example.invalid';
      const id = 9100;
      const accepted = {
        AccountLifecycle.registration,
        AccountLifecycle.passwordRecovery,
        AccountLifecycle.profile,
        AccountLifecycle.passwordChange,
        AccountLifecycle.verificationResend,
        AccountLifecycle.accountDeletion,
      };
      var profileOwner = login;
      var deletionCalls = 0;
      var recoveryCalls = 0;
      var resendCalls = 0;
      final repository = ControlledAccountsRepository(
        (method, uri, {body, bearer, onResponse}) async {
          final route = uri.path;
          if (route == AccountsEndpoints.bootstrap.route) {
            return _ok({
              ...fixture.bootstrap,
              'registration_mode': 'native',
              'recovery_url':
                  'https://jmc-dev.local/wp-login.php?action=lostpassword',
              'features': {
                ...fixture.bootstrap['features']! as Map<String, Object>,
                'registration': true,
                'native_registration': true,
                'password_recovery': true,
                'profile': true,
                'password_change': true,
                'verification_resend': true,
                'account_deletion': true,
              },
            });
          }
          if (route == AccountsEndpoints.registrationOptions.route) {
            return _ok({
              ...Map<String, Object?>.of(fixture.registrationOptions)
                ..remove('native_registration')
                ..remove('registration_url'),
              'verification_required': true,
            });
          }
          if (route == AccountsEndpoints.register.route) {
            expect(body?['email'], email);
            expect(body?.containsKey('username'), isFalse);
            expect(bearer, isNull);
            return _ok({'status': 'verification_required'}, status: 201);
          }
          if (route == AccountsEndpoints.passwordForgot.route) {
            recoveryCalls++;
            expect(body, {'email': 'unknown@example.invalid'});
            return _ok({'status': 'accepted'});
          }
          if (route == AccountsEndpoints.accountVerificationResend.route) {
            resendCalls++;
            expect(body, {'email': email});
            return _ok({'status': 'accepted'});
          }
          if (route == AccountsEndpoints.login.route) {
            return _ok({
              ...fixture.session(),
              'user': {'id': id, 'display_name': 'Local lab'},
            });
          }
          if (route == AccountsEndpoints.me.route) {
            return _ok({
              'user': {'id': id, 'display_name': 'Local lab'},
            });
          }
          if (route == AccountsEndpoints.profile.route) {
            expect(bearer, fixture.session()['access_token']);
            return _ok({
              'id': id,
              'username': profileOwner,
              'email': '$profileOwner@example.invalid',
              'first_name': 'Local',
              'last_name': 'Lab',
              'display_name': 'Local lab',
            });
          }
          if (route == AccountsEndpoints.requestAccountDeletion.route) {
            deletionCalls++;
            expect(body, {
              'password': fixture.fixturePassword,
              'confirmation': 'DELETE',
            });
            return _ok({
              'status': 'requested',
              'account_deleted': false,
              'retention_pending': true,
            });
          }
          throw StateError('Unexpected Account.1 route');
        },
        acceptedLifecycle: accepted,
        account1: true,
      );
      final session = FixtureSessionController(
        repository: repository,
        clock: () => fixture.fixtureClock,
      );
      addTearDown(session.dispose);

      final config = await repository.send(
        AccountsEndpoints.bootstrap,
        const NoAccountsBody(),
      );
      expect(config, isA<AccountsSuccess<BootstrapResponse>>());
      final options = await repository.send(
        AccountsEndpoints.account1RegistrationOptions,
        const NoAccountsBody(),
      );
      final schema = (options as AccountsSuccess<RegistrationOptions>).data;
      final registered = await session.register(
        RegistrationRequest(
          firstName: 'Local',
          lastName: 'Lab',
          email: email,
          username: login,
          deriveUsername: true,
          password: fixture.fixturePassword,
          passwordConfirmation: fixture.fixturePassword,
          consent: ConsentSubmission.registration(
            options: schema,
            choices: {
              for (final field in schema.fields)
                if (!field.textOnly) field.name: true,
            },
          ),
        ),
      );
      expect(
        (registered as AccountsSuccess<RegistrationResponse>).data.status,
        RegistrationStatus.verificationRequired,
      );
      expect(session.accountScope, isNull);
      await repository.send(
        AccountsEndpoints.accountVerificationResend,
        AccountVerificationRequest(email),
      );
      await repository.send(
        AccountsEndpoints.passwordForgot,
        PasswordRecoveryRequest(
          identifier: 'unknown@example.invalid',
          emailOnly: true,
        ),
      );
      expect(resendCalls, 1);
      expect(recoveryCalls, 1);

      final signIn = LoginRequest(
        identifier: login,
        password: fixture.fixturePassword,
      );
      profileOwner = 'jmc_account_lab_012345abcdee';
      await session.login(signIn);
      expect(session.accountScope, isNull);
      profileOwner = login;
      await session.login(signIn);
      final scope = session.accountScope;
      expect(scope, isNotNull);
      expect(repository.isDisposableAccount(id), isTrue);
      final deletion = AccountDeletionRequest(
        fixture.fixturePassword,
        'DELETE',
      );
      for (var repeat = 0; repeat < 2; repeat++) {
        expect(
          await session.requestAccountDeletion(deletion),
          isA<AccountsSuccess<bool>>(),
        );
        expect(session.accountScope, scope);
      }
      profileOwner = 'ordinary_student';
      expect((await session.requestAccountDeletion(deletion))?.status, 403);
      expect(deletionCalls, 2);
      expect(session.accountScope, scope);
    },
  );

  testWidgets(
    'guest registration rechecks updated consent and returns to sign-in',
    (tester) async {
      final env = _LocalLifecycle(verify: true, requireUpdatedConsent: true);
      await tester.binding.setSurfaceSize(const Size(600, 1050));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        JmcApp.guestDemo(
          repository: const FixtureCourseRepository(),
          connectedLearner: env.learner,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(NavigationDestination, 'My Learning'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Create account'));
      await tester.pumpAndSettle();
      for (final (label, value) in [
        ('First name', 'Test'),
        ('Last name', 'Registration'),
        ('Email', '$_pending@example.invalid'),
        ('Username', _pending),
      ]) {
        await tester.enterText(_field(label), value);
      }
      final consent = find.widgetWithText(
        CheckboxListTile,
        'Terms and conditions',
      );
      final submit = find.widgetWithText(FilledButton, 'Create account');
      Future<void> enterPassword() async {
        await tester.enterText(_field('Password'), fixture.fixturePassword);
        await tester.enterText(
          _field('Confirm password'),
          fixture.fixturePassword,
        );
      }

      await enterPassword();
      await tester.tap(consent);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.textContaining('Review the updated terms'), findsOneWidget);
      expect(tester.widget<CheckboxListTile>(consent).value, isFalse);
      expect(env.registrations, 1);
      expect(
        tester.widget<TextField>(_field('Password')).controller!.text,
        fixture.fixturePassword,
      );
      expect(
        tester.widget<TextField>(_field('Confirm password')).controller!.text,
        fixture.fixturePassword,
      );
      await enterPassword();
      await tester.tap(consent);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(env.registrations, 2);
      expect(env.session.authorizationContext, isNull);
      await tester.tap(find.text('Back to sign in'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Login'), findsOneWidget);
      expect(find.text('Registration'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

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
        final theme = await refinementTheme(tester);
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            debugShowCheckedModeBanner: false,
            builder: (_, child) => refinementCapture(child!),
            home: ConnectedLifecyclePage(
              learner: env.learner,
              operation: AccountLifecycle.registration,
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (!verify && !duplicate) {
          await captureRefinement(tester, 'p0-registration-fixture');
          await tester.tap(find.text('Create account'));
          await tester.pumpAndSettle();
          expect(find.text('This field is required.'), findsWidgets);
          expect(find.text('Enter a valid email address.'), findsOneWidget);
          expect(env.registrations, 0);
        }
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
        if (!verify && !duplicate) {
          await tester.enterText(
            _field('Confirm password'),
            'different fixture password',
          );
          await tester.tap(find.text('Create account'));
          await tester.pumpAndSettle();
          expect(find.text('Passwords do not match.'), findsOneWidget);
          expect(env.registrations, 0);
          await tester.enterText(
            _field('Confirm password'),
            fixture.fixturePassword,
          );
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
        expect(
          find.text('Create account'),
          duplicate ? findsOneWidget : findsNothing,
        );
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
        expect(
          find.text('Back to sign in'),
          duplicate ? findsNothing : findsOneWidget,
        );
        if (verify && !duplicate) {
          await captureRefinement(
            tester,
            'p0-registration-verification-fixture',
          );
        }
      },
    );
  }

  for (final (code, notice) in [
    (
      AccountsErrorCode.verificationDeliveryFailed,
      'Registration could not be confirmed',
    ),
    (
      AccountsErrorCode.useWebsiteRegistration,
      'Registration is available through',
    ),
  ]) {
    testWidgets('registration stops on ${code.wireName} without a session', (
      tester,
    ) async {
      final env = _LocalLifecycle()..registrationError = code;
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
      for (final (label, value) in [
        ('First name', 'Test'),
        ('Last name', 'Registration'),
        ('Email', '$_registered@example.invalid'),
        ('Username', _registered),
        ('Password', fixture.fixturePassword),
        ('Confirm password', fixture.fixturePassword),
      ]) {
        await tester.enterText(_field(label), value);
      }
      await tester.tap(find.byType(CheckboxListTile));
      await tester.tap(find.text('Create account'));
      await tester.pumpAndSettle();
      expect(find.textContaining(notice), findsOneWidget);
      expect(find.text('Create account'), findsNothing);
      expect(env.registrations, 1);
      expect(env.session.accountScope, isNull);
    });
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
      await tester.tap(find.widgetWithText(FilledButton, 'Password recovery'));
      await tester.pumpAndSettle();
      expect(find.text('This field is required.'), findsOneWidget);
      expect(env.recoveries, 0);
      await tester.enterText(
        _field('Username or email'),
        '$_registered@example.invalid',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Password recovery'));
      await tester.pumpAndSettle();
      expect(env.recoveries, 1);
      expect(find.text(_genericRecovery), findsOneWidget);
      expect(env.session.accountScope, isNull);
      expect(
        find.widgetWithText(FilledButton, 'Back to sign in'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(FilledButton, 'Password recovery'),
        findsNothing,
      );
    },
  );

  test(
    'website registration mode overrides contradictory native flags',
    () async {
      final env = _LocalLifecycle();
      addTearDown(env.learner.dispose);
      final bootstrap =
          AccountsEndpoints.bootstrap.parse(
                status: 200,
                json: fixture.success({
                  ...fixture.bootstrap,
                  'features': {
                    ...fixture.bootstrap['features']! as Map<String, Object>,
                    'native_registration': true,
                  },
                }),
              )
              as AccountsSuccess<BootstrapResponse>;
      expect(
        env.learner.lifecycleAvailable(
          AccountLifecycle.registration,
          bootstrap.data,
        ),
        isFalse,
      );
      expect(env.calls, isEmpty);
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

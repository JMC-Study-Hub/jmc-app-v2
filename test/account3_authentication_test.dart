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
import 'package:jmc_app_v2/features/auth/google_authentication.dart';
import 'package:jmc_app_v2/shared/jmc_theme.dart';
import 'package:jmc_app_v2/shared/json_client.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;

const _email = 'jmc_account_lab_abcdef123456@example.invalid';
const _username = 'Student Choice';
const _googleEmail = 'google-lab@example.invalid';
const _accepted = {
  AccountLifecycle.registration,
  AccountLifecycle.verificationResend,
  AccountLifecycle.profile,
};

const _validation = {
  'username': {'required': true, 'max_bytes': 60, 'rule': 'wordpress_strict'},
  'email': {'max_bytes': 100, 'local_fixture_only': true},
  'password': {'min_bytes': 8, 'max_bytes': 4096, 'complexity_required': false},
  'name_max_bytes': 100,
  'password_confirmation_required': true,
};

Map<String, Object?> _created({bool verify = true, String? delivery}) => {
  'status': verify ? 'verification_required' : 'registered',
  'account_created': true,
  'session_established': false,
  'verification_required': verify,
  'verification_delivery': delivery ?? (verify ? 'sent' : 'not_required'),
  'next_action': verify ? 'verify_email' : 'sign_in',
};

JsonResponse _ok(Map<String, Object?> data, {int status = 200}) =>
    (status: status, payload: jsonDecode(fixture.success(data)));

JsonResponse _error(int status, String code, {Map<String, String>? fields}) => (
  status: status,
  payload: {
    'success': false,
    'error': {
      'code': code,
      'message': 'Registration error.',
      if (fields != null) 'fields': fields,
    },
    'meta': {'request_id': 'fixture-request'},
  },
);

class _Lab {
  _Lab() {
    repository = ControlledAccountsRepository(
      _request,
      account1: true,
      account3: true,
      unifiedGoogle: true,
      googleVerificationEmail: _googleEmail,
      acceptedLifecycle: _accepted,
    );
    session = FixtureSessionController(
      repository: repository,
      clock: () => fixture.fixtureClock,
    );
    learner = ConnectedLearner(
      accounts: repository,
      session: session,
      account1: true,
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

  late final ControlledAccountsRepository repository;
  late final FixtureSessionController session;
  late final ConnectedLearner learner;
  int registrations = 0;
  final resendEmails = <String>[];
  bool verified = false;
  String profileEmail = _email;
  JsonResponse registration = _ok(
    _created(delivery: 'resend_required'),
    status: 201,
  );
  bool rejectFirst = false;

  Future<JsonResponse> _request(
    String method,
    Uri uri, {
    Map<String, Object?>? body,
    String? bearer,
    void Function(int, Duration)? onResponse,
  }) async {
    if (uri.path == AccountsEndpoints.bootstrap.route) {
      return _ok({
        ...fixture.bootstrap,
        'registration_mode': 'native',
        'features': {
          ...fixture.bootstrap['features']! as Map<String, Object?>,
          'registration': true,
          'native_registration': true,
          'profile': true,
          'verification_resend': true,
          'google_sign_in': true,
          'google_continuations': true,
        },
      });
    }
    if (uri.path == AccountsEndpoints.registrationOptions.route) {
      return _ok({
        ...fixture.registrationOptions,
        'verification_required': true,
        'validation': _validation,
      });
    }
    if (uri.path == AccountsEndpoints.register.route) {
      registrations++;
      expect(bearer, isNull);
      expect(body?['email'], _email);
      if (rejectFirst && registrations == 1) {
        expect(body?['username'], 'Invalid/username');
        return _error(
          422,
          'VALIDATION_FAILED',
          fields: {'username': 'INVALID_USERNAME'},
        );
      }
      expect(body?['username'], _username);
      return registration;
    }
    if (uri.path == AccountsEndpoints.accountVerificationResend.route) {
      expect(bearer, isNull);
      resendEmails.add(body!['email']! as String);
      return _ok({'status': 'accepted'});
    }
    if (uri.path == AccountsEndpoints.login.route) {
      expect(body?['identifier'], anyOf(_username, _email));
      return verified
          ? _ok({
              ...fixture.session(),
              'user': {'id': 9100, 'display_name': 'Student Choice'},
            })
          : _error(401, 'INVALID_CREDENTIALS');
    }
    if (uri.path == AccountsEndpoints.profile.route) {
      return _ok({
        'id': 9100,
        'username': _username,
        'email': profileEmail,
        'first_name': 'Student',
        'last_name': 'Choice',
        'display_name': 'Student Choice',
      });
    }
    throw StateError('Unexpected fixture route');
  }
}

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

class _GooglePicker implements GoogleAccountProvider {
  @override
  Future<String?> selectAccount({required String nonce}) async =>
      'fixture-proof';
}

Future<void> _openSignup(WidgetTester tester, _Lab lab, String username) async {
  await tester.binding.setSurfaceSize(const Size(540, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  addTearDown(lab.learner.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: jmcTheme(reduceMotion: true),
      home: ConnectedLifecyclePage(
        learner: lab.learner,
        operation: AccountLifecycle.registration,
      ),
    ),
  );
  await tester.pumpAndSettle();
  for (final (label, value) in [
    ('First name', 'Student'),
    ('Last name', 'Choice'),
    ('Email', _email),
    ('Username', username),
    ('Password', fixture.fixturePassword),
    ('Confirm password', fixture.fixturePassword),
  ]) {
    await tester.ensureVisible(_field(label));
    await tester.enterText(_field(label), value);
  }
  final consent = find.widgetWithText(CheckboxListTile, 'Terms and conditions');
  await tester.ensureVisible(consent);
  await tester.tap(consent);
}

Future<void> _submit(WidgetTester tester) async {
  final button = find.widgetWithText(FilledButton, 'Create account');
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Google pending verification offers the approved resend journey without a session',
    (tester) async {
      final lab = _Lab();
      addTearDown(lab.learner.dispose);
      var resend = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GoogleAuthForm(
              authentication: (
                provider: _GooglePicker(),
                challenge: () async =>
                    const GoogleCredentialChallenge('fixture_nonce', 300),
                exchange: (_) async => GoogleAuthStopped.verificationRequired,
              ),
              session: lab.session,
              blocked: false,
              beginAttempt: () => true,
              finishAttempt: () {},
              onResendVerification: () => resend++,
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('google-sign-in')));
      await tester.pumpAndSettle();
      expect(find.text('Check your email'), findsOneWidget);
      expect(find.textContaining('Return to this app'), findsOneWidget);
      expect(lab.session.accountScope, isNull);
      await tester.tap(find.text('Resend Google verification email'));
      expect(resend, 1);
    },
  );
  test('Account.3 exact creation, delivery and uncertain response shapes', () {
    for (final verify in [true, false]) {
      final response = AccountsEndpoints.register.parseDecoded(
        status: 201,
        payload: _ok(_created(verify: verify)).payload,
      );
      expect(
        (response as AccountsSuccess<RegistrationResponse>).data.status,
        verify
            ? RegistrationStatus.verificationRequired
            : RegistrationStatus.created,
      );
    }
    final bad = AccountsEndpoints.register.parseDecoded(
      status: 201,
      payload: _ok({..._created(), 'session_established': true}).payload,
    );
    expect(bad, isA<InvalidAccountsResponse<RegistrationResponse>>());
    for (final status in [409, 503]) {
      final result = AccountsEndpoints.register.parseDecoded(
        status: status,
        payload: _error(status, 'REGISTRATION_UNCERTAIN').payload,
      );
      expect(
        (result as AccountsApiFailure<RegistrationResponse>).code,
        AccountsErrorCode.registrationUncertain,
      );
    }
  });

  testWidgets(
    'Account.3 field errors preserve form, delivery issue enters pending and resend cools down',
    (tester) async {
      final lab = _Lab()..rejectFirst = true;
      await _openSignup(tester, lab, 'Invalid/username');
      await _submit(tester);
      expect(
        find.textContaining('Enter a valid WordPress username'),
        findsOneWidget,
      );
      expect(
        tester.widget<TextField>(_field('Email')).controller!.text,
        _email,
      );
      expect(
        tester.widget<TextField>(_field('Password')).controller!.text,
        fixture.fixturePassword,
      );
      await tester.ensureVisible(_field('Username'));
      await tester.enterText(_field('Username'), _username);
      await tester.pumpAndSettle();
      await _submit(tester);
      expect(lab.registrations, 2);
      expect(find.text('Check your email'), findsOneWidget);
      expect(find.text(_email), findsOneWidget);
      expect(find.text(_username), findsOneWidget);
      expect(
        find.textContaining('delivery could not be confirmed'),
        findsOneWidget,
      );
      expect(lab.session.accountScope, isNull);
      final resend = find.widgetWithText(TextButton, 'Resend verification');
      await tester.ensureVisible(resend);
      await tester.pumpAndSettle();
      await tester.tap(resend);
      await tester.pumpAndSettle();
      expect(lab.resendEmails, [_email]);
      expect(find.textContaining('Resend in'), findsOneWidget);
      expect(lab.session.accountScope, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Account.3 uncertain conflict stops repeat registration', (
    tester,
  ) async {
    final lab = _Lab()..registration = _error(409, 'REGISTRATION_UNCERTAIN');
    await _openSignup(tester, lab, _username);
    await _submit(tester);
    expect(
      find.textContaining('Registration could not be confirmed'),
      findsOneWidget,
    );
    expect(find.text('Create account'), findsNothing);
    expect(lab.registrations, 1);
    expect(lab.session.accountScope, isNull);
  });

  test(
    'Account.3 independent username is verified against returned lab profile and approved Google resend is isolated',
    () async {
      final lab = _Lab();
      addTearDown(lab.learner.dispose);
      await lab.learner.bootstrap();
      final request = LoginRequest(
        identifier: _username,
        password: fixture.fixturePassword,
      );
      await lab.session.login(request);
      expect(lab.session.accountScope, isNull);
      lab.verified = true;
      lab.profileEmail = 'ordinary@example.invalid';
      await lab.session.login(request);
      expect(lab.session.accountScope, isNull);
      lab.profileEmail = _email;
      await lab.session.login(request);
      expect(lab.session.accountScope, isNotNull);
      expect(lab.repository.isDisposableAccount(9100), isTrue);
      final result = await lab.repository.send(
        AccountsEndpoints.accountVerificationResend,
        AccountVerificationRequest(_googleEmail),
      );
      expect(result, isA<AccountsSuccess<RecoveryResponse>>());
      await expectLater(
        lab.repository.send(
          AccountsEndpoints.accountVerificationResend,
          AccountVerificationRequest('other@example.invalid'),
        ),
        throwsArgumentError,
      );
      expect(lab.resendEmails, [_googleEmail]);
    },
  );
}

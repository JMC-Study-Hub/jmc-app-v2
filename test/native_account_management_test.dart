import 'dart:async';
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
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/features/learner/account_support_page.dart';
import 'package:jmc_app_v2/main.dart';
import 'package:jmc_app_v2/shared/json_client.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;

import 'fixtures/tab_header_finder.dart';
import 'fixtures/ui_refinement_capture.dart';

const _accepted = {AccountLifecycle.profile, AccountLifecycle.passwordChange};
const _newPassword = 'replacement-fixture-password';
final _origin = Uri.https('jmc-dev.local');
final _profile = AccountsEndpoints.profile.route;
final _password = AccountsEndpoints.changePassword.route;

class _StoredCredentials implements SecureSessionStorage {
  StoredSession? saved;

  @override
  Future<StoredSession?> read(Uri apiOrigin) async => saved;

  @override
  Future<void> write(
    Uri apiOrigin,
    SessionPair session,
    DateTime accessExpiresAt,
  ) async {
    expect(apiOrigin, _origin);
    saved = (session: session, accessExpiresAt: accessExpiresAt);
  }

  @override
  Future<void> remove(Uri apiOrigin) async {
    expect(apiOrigin, _origin);
    saved = null;
  }
}

class _LocalAccount {
  _LocalAccount({
    this.student = approvedLocalAccountMutationStudent,
    bool accepted = true,
    bool readOnly = false,
    this.profileEnabled = true,
    this.passwordEnabled = true,
  }) {
    final operations = accepted ? _accepted : const <AccountLifecycle>{};
    accounts = ControlledAccountsRepository(
      _request,
      acceptedLifecycle: operations,
    );
    session = FixtureSessionController(
      repository: accounts,
      clock: () => fixture.fixtureClock,
      persistence: (storage: storage, origin: _origin),
    );
    learner = ConnectedLearner(
      accounts: accounts,
      session: session,
      acceptedLifecycle: operations,
      accountMutationStudent: readOnly
          ? null
          : approvedLocalAccountMutationStudent,
      readOnlyProfile: readOnly,
      bootstrap: () async =>
          (await accounts.send(
                    AccountsEndpoints.bootstrap,
                    const NoAccountsBody(),
                  )
                  as AccountsSuccess<BootstrapResponse>)
              .data,
    );
  }

  final int student;
  bool profileEnabled;
  bool rejectProfile = false;
  bool passwordEnabled;
  int? profileId;
  String name = 'Original Student';
  String currentPassword = fixture.fixturePassword;
  bool rejectPasswordAsExpired = false;
  Completer<void>? passwordDelay;
  Completer<void>? logoutDelay;
  final storage = _StoredCredentials();
  final calls = <(String, String)>[];
  late final ControlledAccountsRepository accounts;
  late final FixtureSessionController session;
  late final ConnectedLearner learner;

  String get username => student == approvedLocalAccountMutationStudent
      ? 'jmc_test_registration_01'
      : 'jmc_test_student_01';

  Map<String, Object> get identity => {'id': student, 'display_name': name};

  Future<void> login([String password = fixture.fixturePassword]) =>
      session.login(LoginRequest(identifier: username, password: password));

  JsonResponse _ok(Map<String, Object?> data) =>
      (status: 200, payload: jsonDecode(fixture.success(data)));

  Future<JsonResponse> _request(
    String method,
    Uri uri, {
    String? bearer,
    Map<String, Object?>? body,
    void Function(int status, Duration elapsed)? onResponse,
  }) async {
    expect(uri.origin, _origin.origin);
    calls.add((method, uri.path));
    if (uri.path == AccountsEndpoints.bootstrap.route) {
      return _ok({
        ...fixture.bootstrap,
        'registration_url': null,
        'recovery_url': null,
        'features': {
          ...fixture.bootstrap['features']! as Map<String, Object>,
          'profile': profileEnabled,
          'password_change': passwordEnabled,
        },
      });
    }
    if (uri.path == AccountsEndpoints.login.route) {
      if (body?['password'] != currentPassword) {
        return (
          status: 401,
          payload: jsonDecode(fixture.jmcError('INVALID_CREDENTIALS')),
        );
      }
      return _ok({...fixture.session(), 'user': identity});
    }
    if (uri.path == AccountsEndpoints.loginOptions.route) {
      return _ok({'fields': <Object>[], 'consent_version': 'test-login'});
    }
    if (uri.path == AccountsEndpoints.refresh.route) {
      return _ok({...fixture.session(rotated: true), 'user': identity});
    }
    expect(bearer, isNotNull);
    if (uri.path == AccountsEndpoints.me.route) {
      expect(body, isNull);
      return _ok({'user': identity});
    }
    if (uri.path == AccountsEndpoints.logout.route) {
      expect(method, 'POST');
      await logoutDelay?.future;
      return _ok(fixture.revoked);
    }
    if (uri.path == _profile) {
      if (rejectProfile || student != approvedLocalAccountMutationStudent) {
        return (
          status: 503,
          payload: jsonDecode(fixture.jmcError('DEPENDENCY_UNAVAILABLE')),
        );
      }
      if (method == 'PATCH') {
        expect(body!.keys, ['display_name']);
        name = (body['display_name']! as String).trim();
      } else {
        expect(method, 'GET');
        expect(body, isNull);
      }
      return _ok({
        ...identity,
        'id': profileId ?? student,
        'username': username,
        'email': 'synthetic@example.invalid',
        'first_name': 'Original',
        'last_name': 'Student',
      });
    }
    if (uri.path == _password) {
      expect(method, 'POST');
      expect(body!.keys, [
        'previous_password',
        'new_password',
        'password_confirmation',
      ]);
      if (rejectPasswordAsExpired) {
        return (
          status: 401,
          payload: jsonDecode(fixture.jmcError('TOKEN_EXPIRED')),
        );
      }
      if (body['previous_password'] != currentPassword) {
        return (
          status: 401,
          payload: jsonDecode(fixture.jmcError('INVALID_CREDENTIALS')),
        );
      }
      await passwordDelay?.future;
      currentPassword = body['new_password']! as String;
      expect(body['password_confirmation'], currentPassword);
      return _ok({'password_changed': true, 'reauthenticate': true});
    }
    throw StateError('Unexpected fixture route');
  }
}

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

Future<void> _tap(WidgetTester tester, String label) async {
  final target = find.text(label);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _app(WidgetTester tester, _LocalAccount account) async {
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.binding.setSurfaceSize(const Size(750, 1050));
  await account.login();
  await tester.pumpWidget(
    JmcApp.guestDemo(
      repository: const FixtureCourseRepository(),
      connectedLearner: account.learner,
    ),
  );
  await tester.pumpAndSettle();
}

PasswordChangeRequest _passwordRequest() => PasswordChangeRequest(
  previousPassword: fixture.fixturePassword,
  newPassword: _newPassword,
  passwordConfirmation: _newPassword,
);

void main() {
  testWidgets(
    'refined profile and settings preserve Task 93 capability gates',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(480, 820));
      final theme = await refinementTheme(tester);
      final editable = _LocalAccount();
      addTearDown(editable.learner.dispose);
      await editable.login();
      Future<void> show(
        _LocalAccount account,
        AccountDestination destination,
      ) async {
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey((account, destination)),
            theme: theme,
            builder: (_, child) => refinementCapture(child!),
            home: AccountSupportPage(
              destination: destination,
              connected: account.learner,
              accountScope: account.session.accountScope,
              onSignOut: (_) async {},
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await show(editable, AccountDestination.profile);
      expect(find.text('Account details'), findsOneWidget);
      expect(find.text('synthetic@example.invalid'), findsOneWidget);
      await _tap(tester, 'Edit profile');
      expect(_field('First name'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Save profile'), findsOneWidget);
      await captureRefinement(tester, '03-student-profile');
      await show(editable, AccountDestination.settings);
      expect(find.text('Account security'), findsOneWidget);
      expect(find.text('Change password'), findsOneWidget);
      expect(find.text('Sign out all sessions'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Sign out'), findsOneWidget);
      await captureRefinement(tester, '07-account-settings');

      final stakeholder = _LocalAccount(readOnly: true);
      addTearDown(stakeholder.learner.dispose);
      await stakeholder.login();
      await show(stakeholder, AccountDestination.profile);
      expect(find.text('synthetic@example.invalid'), findsOneWidget);
      expect(find.text('Edit profile'), findsNothing);
      await captureRefinement(tester, 'stakeholder-profile-fixture');

      final restricted = _LocalAccount(student: 8983, accepted: false);
      addTearDown(restricted.learner.dispose);
      await restricted.login();
      await show(restricted, AccountDestination.profile);
      expect(find.text('Original Student'), findsOneWidget);
      expect(find.text('Student ID ${restricted.student}'), findsOneWidget);
      expect(
        find.text(
          'Profile details and editing are unavailable for this account.',
        ),
        findsOneWidget,
      );
      expect(find.text('Edit profile'), findsNothing);
      expect(restricted.calls.where((call) => call.$2 == _profile), isEmpty);
      await captureRefinement(tester, '03-student-profile-read-only');
      await show(restricted, AccountDestination.settings);
      expect(find.text('Change password'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'sign-in during account switching opens one route and returns to Account',
    (tester) async {
      final account = _LocalAccount();
      await _app(tester, account);
      await _tap(tester, 'Account');
      final logout = account.logoutDelay = Completer<void>();
      await _tap(tester, 'Switch account');
      await _tap(tester, 'Sign in');
      logout.complete();
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(AppBar, 'Login', skipOffstage: false),
        findsOneWidget,
      );
      await tester.enterText(_field('Username or email'), account.username);
      await tester.enterText(_field('Password'), fixture.fixturePassword);
      await _tap(tester, 'Sign in');
      expect(find.widgetWithText(AppBar, 'Login'), findsNothing);
      expect(findTabHeader('Account'), findsOneWidget);
      expect(find.text(account.name), findsOneWidget);
    },
  );

  testWidgets('failed Profile refresh clears previously verified details', (
    tester,
  ) async {
    final account = _LocalAccount();
    await _app(tester, account);
    await _tap(tester, 'Account');
    await _tap(tester, 'Student Profile');
    expect(find.text('synthetic@example.invalid'), findsOneWidget);
    account.rejectProfile = true;
    await _tap(tester, 'Refresh profile');
    expect(account.session.presentation.profile, isNull);
    expect(find.text('synthetic@example.invalid'), findsNothing);
    expect(find.text('Edit profile'), findsNothing);
    expect(find.text('Original Student'), findsOneWidget);
    expect(
      find.textContaining('profile service is currently unavailable'),
      findsOneWidget,
    );
    account.rejectProfile = false;
    await _tap(tester, 'Refresh profile');
    expect(find.text('synthetic@example.invalid'), findsOneWidget);
    account.profileEnabled = false;
    await _tap(tester, 'Refresh profile');
    expect(account.session.presentation.profile, isNull);
    expect(find.text('synthetic@example.invalid'), findsNothing);
  });

  testWidgets('Refresh profile rechecks a previously disabled capability', (
    tester,
  ) async {
    final account = _LocalAccount(profileEnabled: false);
    await _app(tester, account);
    await _tap(tester, 'Account');
    await _tap(tester, 'Student Profile');
    expect(account.calls, isNot(contains(('GET', _profile))));
    expect(
      find.text('Full profile information is currently unavailable.'),
      findsOneWidget,
    );
    account.profileEnabled = true;
    await _tap(tester, 'Refresh profile');
    expect(account.calls, contains(('GET', _profile)));
    expect(find.text(account.username), findsOneWidget);
  });

  testWidgets(
    'Profile keeps identity visible for a learner outside its scope',
    (tester) async {
      final account = _LocalAccount(student: 8983);
      await _app(tester, account);
      await _tap(tester, 'Account');
      await _tap(tester, 'Student Profile');
      expect(find.text(account.name), findsOneWidget);
      expect(
        find.text('Full profile information is unavailable for this account.'),
        findsOneWidget,
      );
      expect(find.text('Edit profile'), findsNothing);
      expect(account.calls, isNot(contains(('GET', _profile))));
    },
  );

  testWidgets(
    'Account uses a secondary sign-out and full-width primary sign-in',
    (tester) async {
      final account = _LocalAccount();
      await _app(tester, account);
      await _tap(tester, 'Account');
      final signOut = find.widgetWithText(OutlinedButton, 'Sign out');
      final switchAccount = find.widgetWithText(TextButton, 'Switch account');
      expect(tester.getSize(signOut).height, greaterThanOrEqualTo(48));
      expect(tester.getCenter(signOut).dy, tester.getCenter(switchAccount).dy);
      await _tap(tester, 'Sign out');
      final signIn = find.widgetWithText(FilledButton, 'Sign in');
      expect(tester.getSize(signIn).width, closeTo(750 - 32, 1));
      expect(tester.getSize(signIn).height, greaterThanOrEqualTo(48));
      expect(
        account.calls.where(
          (call) => call.$2 == AccountsEndpoints.logout.route,
        ),
        hasLength(1),
      );
    },
  );

  testWidgets(
    'profile only edits names and re-reads identity for Account and Home',
    (tester) async {
      final account = _LocalAccount();
      await _app(tester, account);
      await _tap(tester, 'Account');
      await _tap(tester, 'Student Profile');
      expect(find.text('Student ID 8985'), findsOneWidget);
      expect(find.text(account.username), findsOneWidget);
      expect(find.text('synthetic@example.invalid'), findsOneWidget);
      await _tap(tester, 'Edit profile');
      expect(find.byType(TextField), findsNWidgets(3));
      await tester.enterText(_field('Display name'), '  Updated Student  ');
      await _tap(tester, 'Save profile');
      expect(find.text('Profile updated.'), findsOneWidget);
      expect(account.calls.where((call) => call.$2 == _profile), [
        ('GET', _profile),
        ('PATCH', _profile),
        ('GET', _profile),
      ]);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Updated Student'), findsOneWidget);
      await _tap(tester, 'Home');
      expect(find.textContaining('Updated Student'), findsOneWidget);
    },
  );

  testWidgets(
    'confirmed native password change clears storage and requires fresh login',
    (tester) async {
      final account = _LocalAccount(profileEnabled: false);
      await _app(tester, account);
      expect(account.storage.saved, isNotNull);
      await _tap(tester, 'Account');
      await _tap(tester, 'Account Settings');
      await _tap(tester, 'Change password');
      await tester.tap(find.byTooltip('Show current password'));
      await tester.pump();
      expect(
        tester.widget<TextField>(_field('Current password')).obscureText,
        isFalse,
      );
      expect(
        tester.widget<TextField>(_field('New password')).obscureText,
        isTrue,
      );
      await tester.tap(find.byTooltip('Hide current password'));
      await tester.pump();
      await tester.enterText(
        _field('Current password'),
        fixture.fixturePassword,
      );
      await tester.enterText(_field('New password'), _newPassword);
      await tester.enterText(
        _field('Confirm new password'),
        'different-fixture-password',
      );
      await _tap(tester, 'Update password');
      expect(find.text('The new passwords must match.'), findsOneWidget);
      expect(account.calls.where((call) => call.$2 == _password), isEmpty);

      await tester.enterText(_field('Confirm new password'), _newPassword);
      await _tap(tester, 'Update password');
      expect(
        find.text('Password changed. Sign in again with your new password.'),
        findsOneWidget,
      );
      expect(account.calls.where((call) => call.$2 == _password), [
        ('POST', _password),
      ]);
      expect(account.session.accountScope, isNull);
      expect(account.storage.saved, isNull);
      await _tap(tester, 'Back to Account');
      expect(find.text('Sign in'), findsOneWidget);
      await account.learner.restoreSession();
      expect(account.session.accountScope, isNull);
      await account.login();
      expect(account.session.accountScope, isNull);
      await account.login(_newPassword);
      expect(account.session.presentation.identity?.id, 8985);
    },
  );

  testWidgets('unaccepted operations stay hidden even when advertised', (
    tester,
  ) async {
    final account = _LocalAccount(student: 8983, accepted: false);
    await _app(tester, account);
    await _tap(tester, 'Account');
    await _tap(tester, 'Student Profile');
    expect(find.text('Edit profile'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await _tap(tester, 'Account Settings');
    expect(find.text('Change password'), findsNothing);
    expect(
      account.calls.where((call) => [_profile, _password].contains(call.$2)),
      isEmpty,
    );
  });

  test(
    'controlled capability and bearer ownership checks block out-of-scope writes',
    () async {
      final unpublished = _LocalAccount(
        profileEnabled: false,
        passwordEnabled: false,
      );
      addTearDown(unpublished.learner.dispose);
      await unpublished.login();
      await unpublished.learner.bootstrap();
      await expectLater(
        unpublished.session.changePassword(_passwordRequest()),
        throwsArgumentError,
      );
      await expectLater(unpublished.session.loadProfile(), throwsArgumentError);
      expect(
        unpublished.calls.where(
          (call) => [_profile, _password].contains(call.$2),
        ),
        isEmpty,
      );

      final other = _LocalAccount(student: 8983);
      addTearDown(other.learner.dispose);
      await other.login();
      await other.learner.bootstrap();
      expect((await other.session.loadProfile())?.status, 503);
      final update = await other.session.updateProfile(
        ProfileUpdateRequest(displayName: 'Unauthorised'),
      );
      final password = await other.session.changePassword(_passwordRequest());
      expect(update?.status, 403);
      expect(password?.status, 403);
      expect(other.calls, isNot(contains(('PATCH', _profile))));
      expect(other.calls, isNot(contains(('POST', _password))));
      expect(other.storage.saved, isNotNull);
    },
  );

  test(
    'mismatched profile invalidates the session without showing another identity',
    () async {
      final account = _LocalAccount()..profileId = 8983;
      addTearDown(account.learner.dispose);
      await account.login();
      await account.learner.bootstrap();
      expect(await account.session.loadProfile(), isNull);
      expect(account.session.presentation.identity, isNull);
      expect(account.session.presentation.profile, isNull);
      expect(account.storage.saved, isNull);
    },
  );

  test(
    'password rejection never replays; pending submissions are single flight',
    () async {
      final account = _LocalAccount()..rejectPasswordAsExpired = true;
      addTearDown(account.learner.dispose);
      await account.login();
      await account.learner.bootstrap();
      final rejected = await account.session.changePassword(_passwordRequest());
      expect(rejected?.status, 401);
      expect(account.calls.where((call) => call.$2 == _password), [
        ('POST', _password),
      ]);
      expect(
        account.calls.where(
          (call) => call.$2 == AccountsEndpoints.refresh.route,
        ),
        hasLength(1),
      );
      expect(account.storage.saved, isNotNull);

      account.rejectPasswordAsExpired = false;
      final delay = account.passwordDelay = Completer<void>();
      final pending = account.session.changePassword(_passwordRequest());
      expect(await account.session.changePassword(_passwordRequest()), isNull);
      delay.complete();
      expect(await pending, isA<AccountsSuccess<PasswordChangeResponse>>());
      expect(account.calls.where((call) => call.$2 == _password), hasLength(2));
      expect(account.storage.saved, isNull);
    },
  );

  test('password parser requires confirmation and reauthentication', () {
    for (final data in [
      {'password_changed': false, 'reauthenticate': true},
      {'password_changed': true, 'reauthenticate': false},
      {'password_changed': true, 'reauthenticate': true, 'status': 'rejected'},
    ]) {
      expect(
        AccountsEndpoints.changePassword.parseDecoded(
          status: 200,
          payload: jsonDecode(fixture.success(data)),
        ),
        isA<InvalidAccountsResponse<PasswordChangeResponse>>(),
      );
    }
  });
}

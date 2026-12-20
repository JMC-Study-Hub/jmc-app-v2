import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_responses.dart';
import 'package:jmc_app_v2/features/accounts_repository/accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_repository/fixture_accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/fixture_session_controller.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;

typedef _Endpoint = AccountsEndpoint<AccountsRequest, Object?>;
typedef _Reply = ({int status, String json});

final class _Gate {
  final arrived = Completer<void>();
  final release = Completer<void>();

  Future<void> pause() async {
    arrived.complete();
    await release.future;
  }
}

final class _RepositoryProbe implements AccountsRepository {
  _RepositoryProbe(this.delegate);

  final AccountsRepository delegate;
  final calls = <_Endpoint>[];
  final holdReply = <_Endpoint, _Gate>{};
  final overrides = <_Endpoint, _Reply>{};
  final offline = <_Endpoint>{};

  int count(_Endpoint endpoint) =>
      calls.where((call) => call == endpoint).length;

  @override
  Future<AccountsResult<Response>>
  send<Request extends AccountsRequest, Response>(
    AccountsEndpoint<Request, Response> endpoint,
    Request request, {
    String? accessToken,
  }) async {
    calls.add(endpoint);
    if (offline.contains(endpoint)) throw const AccountsFixtureOffline();
    final gate = holdReply.remove(endpoint);
    final override = overrides[endpoint];
    final result = override == null
        ? await delegate.send(endpoint, request, accessToken: accessToken)
        : endpoint.parse(status: override.status, json: override.json);
    await gate?.pause();
    return result;
  }
}

final class _Harness {
  _Harness({bool nativeRegistration = false, bool production = false}) {
    probe = _RepositoryProbe(
      FixtureAccountsRepository(
        clock: () => now,
        nativeRegistration: nativeRegistration,
      ),
    );
    controller = FixtureSessionController(
      repository: probe,
      clock: () => now,
      coordinateProductionSession: production,
    );
  }

  DateTime now = fixture.fixtureClock;
  late final _RepositoryProbe probe;
  late final FixtureSessionController controller;

  Future<void> login() => controller.login(_credentials());

  void advance(int seconds) {
    now = now.add(Duration(seconds: seconds));
  }
}

LoginRequest _credentials({String password = fixture.fixturePassword}) =>
    LoginRequest(identifier: fixture.fixtureIdentifier, password: password);

_Reply _failure(AccountsErrorCode code) =>
    (status: code.httpStatus, json: fixture.jmcError(code.wireName));

PasswordChangeRequest _passwordChange() => PasswordChangeRequest(
  previousPassword: fixture.fixturePassword,
  newPassword: 'new-fixture-only-password',
  passwordConfirmation: 'new-fixture-only-password',
);

void main() {
  late _Harness harness;
  late FixtureSessionController controller;
  late _RepositoryProbe probe;

  setUp(() {
    harness = _Harness(nativeRegistration: true);
    controller = harness.controller;
    probe = harness.probe;
  });
  tearDown(() => controller.dispose());

  test(
    'production waits for rotation and retries a stale revoked GET once',
    () async {
      final h = _Harness(production: true);
      addTearDown(h.controller.dispose);
      await h.login();
      final oldRead = _Gate();
      final rotation = _Gate();
      final tokens = <String>[];
      Future<AccountsResult<bool>> read(String token) async {
        tokens.add(token);
        if (tokens.length == 1) {
          await oldRead.pause();
          final error =
              AccountsEndpoints.logout.parse(
                    status: 401,
                    json: fixture.jmcError('SESSION_REVOKED'),
                  )
                  as AccountsApiFailure<LogoutResponse>;
          return AccountsApiFailure(
            error.status,
            error.requestId,
            envelope: error.envelope,
            code: error.code,
            wireCode: error.wireCode,
            message: error.message,
          );
        }
        return AccountsSuccess(200, 'fixture', true);
      }

      final stale = h.controller.readWithSession(read);
      await oldRead.arrived.future;
      h.advance(901);
      h.probe.holdReply[AccountsEndpoints.refresh] = rotation;
      final dependent = h.controller.readWithSession(read);
      await rotation.arrived.future;
      final waiting = h.controller.readWithSession(read);
      oldRead.release.complete();
      await Future<void>.delayed(Duration.zero);
      expect(tokens, hasLength(1));
      rotation.release.complete();
      expect(
        await Future.wait([stale, dependent, waiting]),
        everyElement(isA<AccountsSuccess<bool>>()),
      );
      expect(tokens.skip(1).toSet(), hasLength(1));
      expect(tokens.last, isNot(tokens.first));
      expect(h.probe.count(AccountsEndpoints.refresh), 1);
    },
  );

  test(
    'production uncertain refresh blocks dependent reads and is not replayed',
    () async {
      final h = _Harness(production: true);
      addTearDown(h.controller.dispose);
      await h.login();
      h.advance(901);
      h.probe.offline.add(AccountsEndpoints.refresh);
      for (var i = 0; i < 2; i++) {
        expect(
          await h.controller.readWithSession<bool>(
            (_) async => fail('An expired token must not be sent'),
          ),
          isNull,
        );
      }
      expect(h.controller.refreshUncertain, isTrue);
      expect(h.controller.authorizationContext, isNull);
      expect(h.probe.count(AccountsEndpoints.refresh), 1);
    },
  );

  test(
    'Starts guest and establishes only minimal identity after login',
    () async {
      expect(controller.presentation, (
        status: FixtureSessionStatus.guest,
        identity: null,
        profile: null,
        error: null,
      ));
      expect(await controller.currentUser(), isNull);
      expect(probe.calls, isEmpty);

      final gate = _Gate();
      probe.holdReply[AccountsEndpoints.login] = gate;
      final login = harness.login();
      await gate.arrived.future;
      expect(
        controller.presentation.status,
        FixtureSessionStatus.authenticating,
      );
      expect(controller.presentation.identity, isNull);
      gate.release.complete();
      await login;

      expect(
        controller.presentation.status,
        FixtureSessionStatus.authenticated,
      );
      final identity = controller.presentation.identity!;
      expect(identity.id, 101);
      expect(identity.displayName, 'Sample Student');
      expect(controller.presentation.profile, isNull);
      expect(probe.calls, [AccountsEndpoints.login]);
    },
  );

  test(
    'Failed login stays unauthenticated and dependency failures are distinct',
    () async {
      await controller.login(
        _credentials(password: 'invalid-fixture-password'),
      );
      expect(
        controller.presentation.status,
        FixtureSessionStatus.authenticationFailure,
      );
      expect(
        controller.presentation.error,
        AccountsErrorCode.invalidCredentials,
      );
      expect(controller.presentation.identity, isNull);

      probe.overrides[AccountsEndpoints.login] = _failure(
        AccountsErrorCode.dependencyUnavailable,
      );
      await harness.login();
      expect(
        controller.presentation.status,
        FixtureSessionStatus.dependencyUnavailable,
      );
      expect(controller.presentation.identity, isNull);
      expect(probe.count(AccountsEndpoints.refresh), 0);
    },
  );

  test(
    'Registration pending verification leaves the controller in guest state',
    () async {
      final result = await controller.register(
        RegistrationRequest(
          firstName: 'Pending',
          lastName: 'Student',
          email: 'pending@example.invalid',
          username: 'pending_student',
          password: fixture.fixturePassword,
          passwordConfirmation: fixture.fixturePassword,
        ),
      );
      expect(result, isA<AccountsSuccess<RegistrationResponse>>());
      expect(
        (result as AccountsSuccess<RegistrationResponse>).data.status,
        RegistrationStatus.verificationRequired,
      );
      expect(controller.presentation.status, FixtureSessionStatus.guest);
      expect(controller.presentation.identity, isNull);
      expect(probe.calls, [AccountsEndpoints.register]);
    },
  );

  test(
    'Access expiry starts refresh only after the protected endpoint responds',
    () async {
      await harness.login();
      harness.advance(900);
      expect(controller.presentation.status, FixtureSessionStatus.expired);
      expect(probe.count(AccountsEndpoints.refresh), 0);

      final gate = _Gate();
      probe.holdReply[AccountsEndpoints.profile] = gate;
      final pending = controller.loadProfile();
      await gate.arrived.future;
      expect(probe.count(AccountsEndpoints.refresh), 0);
      gate.release.complete();
      expect(await pending, isA<AccountsSuccess<ProfileResponse>>());
      expect(
        controller.presentation.status,
        FixtureSessionStatus.authenticated,
      );
      expect(controller.presentation.profile?.displayName, 'Sample Student');
      expect(probe.calls, [
        AccountsEndpoints.login,
        AccountsEndpoints.profile,
        AccountsEndpoints.refresh,
        AccountsEndpoints.profile,
      ]);
    },
  );

  test(
    'Near absolute expiry a rotation retains the shortened lifetime',
    () async {
      await harness.login();
      harness.advance(2592000 - 12);
      expect(
        await controller.currentUser(),
        isA<AccountsSuccess<CurrentUserResponse>>(),
      );
      harness.advance(11);
      expect(
        controller.presentation.status,
        FixtureSessionStatus.authenticated,
      );
      harness.advance(1);
      expect(controller.presentation.status, FixtureSessionStatus.expired);
      expect(controller.presentation.identity, isNull);
      expect(controller.presentation.profile, isNull);
      expect(await controller.currentUser(), isNull);
      expect(probe.count(AccountsEndpoints.refresh), 1);
      expect(probe.count(AccountsEndpoints.me), 2);
    },
  );

  test(
    'Concurrent expired reads share one refresh and each replay once',
    () async {
      await harness.login();
      harness.advance(900);
      final gate = _Gate();
      probe.holdReply[AccountsEndpoints.refresh] = gate;
      final me = controller.currentUser();
      final profile = controller.loadProfile();
      await gate.arrived.future;
      expect(controller.presentation.status, FixtureSessionStatus.refreshing);
      expect(controller.presentation.identity?.id, 101);
      expect(controller.presentation.profile, isNull);
      expect(probe.count(AccountsEndpoints.refresh), 1);
      gate.release.complete();
      expect(await me, isA<AccountsSuccess<CurrentUserResponse>>());
      expect(await profile, isA<AccountsSuccess<ProfileResponse>>());
      expect(probe.count(AccountsEndpoints.refresh), 1);
      expect(probe.count(AccountsEndpoints.me), 2);
      expect(probe.count(AccountsEndpoints.profile), 2);
    },
  );

  test(
    'A late expiry response for the old pair uses the completed rotation',
    () async {
      await harness.login();
      harness.advance(900);
      final delayed = _Gate();
      probe.holdReply[AccountsEndpoints.profile] = delayed;
      final profile = controller.loadProfile();
      await delayed.arrived.future;
      expect(
        await controller.currentUser(),
        isA<AccountsSuccess<CurrentUserResponse>>(),
      );
      delayed.release.complete();
      expect(await profile, isA<AccountsSuccess<ProfileResponse>>());
      expect(probe.count(AccountsEndpoints.refresh), 1);
      expect(probe.count(AccountsEndpoints.profile), 2);
    },
  );

  test(
    'A delayed refresh cannot replay with an already-expired rotated token',
    () async {
      await harness.login();
      harness.advance(900);
      final gate = _Gate();
      probe.holdReply[AccountsEndpoints.refresh] = gate;
      final pending = controller.currentUser();
      await gate.arrived.future;
      harness.advance(900);
      gate.release.complete();
      expect(await pending, isNull);
      expect(controller.presentation.status, FixtureSessionStatus.expired);
      expect(controller.presentation.identity, isNull);
      expect(probe.count(AccountsEndpoints.me), 1);
      expect(probe.count(AccountsEndpoints.refresh), 1);
    },
  );

  test('An expired replay never refreshes or replays again', () async {
    await harness.login();
    harness.advance(900);
    probe.overrides[AccountsEndpoints.me] = _failure(
      AccountsErrorCode.tokenExpired,
    );
    expect(
      await controller.currentUser(),
      isA<AccountsApiFailure<CurrentUserResponse>>(),
    );
    expect(probe.count(AccountsEndpoints.refresh), 1);
    expect(probe.count(AccountsEndpoints.me), 2);
    expect(controller.presentation.status, FixtureSessionStatus.expired);
    expect(controller.presentation.identity, isNull);
  });

  test('Expired mutations refresh without replay or side effects', () async {
    await harness.login();
    harness.advance(900);
    final update = await controller.updateProfile(
      ProfileUpdateRequest(firstName: 'Updated'),
    );
    expect(update, isA<AccountsApiFailure<ProfileResponse>>());
    expect(
      (update as AccountsApiFailure<ProfileResponse>).code,
      AccountsErrorCode.tokenExpired,
    );
    expect(controller.presentation.status, FixtureSessionStatus.authenticated);
    expect(probe.count(AccountsEndpoints.updateProfile), 1);
    expect(probe.count(AccountsEndpoints.refresh), 1);
    await controller.loadProfile();
    expect(controller.presentation.profile?.firstName, 'Sample');
  });

  test('Unrelated protected errors never trigger refresh', () async {
    await harness.login();
    for (final code in [
      AccountsErrorCode.invalidCredentials,
      AccountsErrorCode.rateLimited,
      AccountsErrorCode.dependencyUnavailable,
    ]) {
      probe.overrides[AccountsEndpoints.profile] = _failure(code);
      expect(
        await controller.loadProfile(),
        isA<AccountsApiFailure<ProfileResponse>>(),
      );
      expect(controller.presentation.identity?.id, 101);
    }
    expect(
      controller.presentation.status,
      FixtureSessionStatus.dependencyUnavailable,
    );
    probe.overrides[AccountsEndpoints.me] = _failure(
      AccountsErrorCode.authRequired,
    );
    await controller.currentUser();
    expect(
      controller.presentation.status,
      FixtureSessionStatus.reauthenticationRequired,
    );
    expect(controller.presentation.identity, isNull);
    expect(probe.count(AccountsEndpoints.refresh), 0);
  });

  test('A revoked session clears both identity and cached profile', () async {
    await harness.login();
    await controller.loadProfile();
    expect(controller.presentation.profile, isNotNull);
    probe.overrides[AccountsEndpoints.me] = _failure(
      AccountsErrorCode.sessionRevoked,
    );
    await controller.currentUser();
    expect(controller.presentation.status, FixtureSessionStatus.revoked);
    expect(controller.presentation.identity, isNull);
    expect(controller.presentation.profile, isNull);
    expect(probe.count(AccountsEndpoints.refresh), 0);
  });

  for (final (description, reply) in <(String, _Reply?)>[
    ('rejected', _failure(AccountsErrorCode.dependencyUnavailable)),
    ('malformed', (status: 200, json: '{"success":')),
    ('offline', null),
    (
      'extended absolute expiry',
      (
        status: 200,
        json: fixture.success({
          ...fixture.session(rotated: true),
          'session_expires_at': '2027-01-03T09:00:00+00:00',
        }),
      ),
    ),
  ]) {
    test(
      'A $description refresh requires reauthentication without replay',
      () async {
        await harness.login();
        await controller.loadProfile();
        harness.advance(900);
        if (reply == null) {
          probe.offline.add(AccountsEndpoints.refresh);
        } else {
          probe.overrides[AccountsEndpoints.refresh] = reply;
        }
        expect(await controller.currentUser(), isNull);
        expect(
          controller.presentation.status,
          FixtureSessionStatus.reauthenticationRequired,
        );
        expect(controller.presentation.identity, isNull);
        expect(controller.presentation.profile, isNull);
        expect(probe.count(AccountsEndpoints.refresh), 1);
        expect(probe.count(AccountsEndpoints.me), 1);
      },
    );
  }

  test('A delayed refresh cannot resurrect a signed-out session', () async {
    await harness.login();
    await controller.loadProfile();
    harness.advance(900);
    final refreshGate = _Gate();
    final logoutGate = _Gate();
    probe.holdReply[AccountsEndpoints.refresh] = refreshGate;
    probe.holdReply[AccountsEndpoints.logout] = logoutGate;
    final pending = controller.currentUser();
    await refreshGate.arrived.future;
    final logout = controller.signOut();
    await logoutGate.arrived.future;
    expect(controller.presentation.status, FixtureSessionStatus.signingOut);
    expect(controller.presentation.identity, isNull);
    expect(controller.presentation.profile, isNull);
    logoutGate.release.complete();
    expect(await logout, isA<AccountsApiFailure<LogoutResponse>>());
    refreshGate.release.complete();
    expect(await pending, isNull);
    expect(controller.presentation.status, FixtureSessionStatus.guest);
    expect(probe.count(AccountsEndpoints.me), 1);
  });

  test(
    'Account switching suppresses old login, refresh and profile completions',
    () async {
      final staleLogin = _Gate();
      probe.holdReply[AccountsEndpoints.login] = staleLogin;
      final pendingLogin = harness.login();
      await staleLogin.arrived.future;
      await harness.login();

      final staleProfile = _Gate();
      probe.holdReply[AccountsEndpoints.profile] = staleProfile;
      final pendingProfile = controller.loadProfile();
      await staleProfile.arrived.future;
      await controller.loadProfile();
      expect(controller.presentation.profile, isNotNull);

      harness.advance(900);
      final staleRefresh = _Gate();
      probe.holdReply[AccountsEndpoints.refresh] = staleRefresh;
      final pendingRead = controller.currentUser();
      await staleRefresh.arrived.future;

      probe.overrides[AccountsEndpoints.login] = (
        status: 200,
        json: fixture.success({
          ...fixture.session(),
          'user': {'id': 202, 'display_name': 'Another Sample'},
          'session_expires_at': '2027-01-02T09:15:00+00:00',
        }),
      );
      final switching = harness.login();
      expect(
        controller.presentation.status,
        FixtureSessionStatus.authenticating,
      );
      expect(controller.presentation.identity, isNull);
      expect(controller.presentation.profile, isNull);
      await switching;
      staleProfile.release.complete();
      staleRefresh.release.complete();
      staleLogin.release.complete();
      await pendingLogin;
      expect(await pendingProfile, isNull);
      expect(await pendingRead, isNull);
      expect(controller.presentation.identity?.id, 202);
      expect(controller.presentation.profile, isNull);
      expect(probe.count(AccountsEndpoints.me), 1);
    },
  );

  test(
    'Password change requiring reauthentication clears the session',
    () async {
      await harness.login();
      await controller.loadProfile();
      expect(
        await controller.changePassword(_passwordChange()),
        isA<AccountsSuccess<PasswordChangeResponse>>(),
      );
      expect(
        controller.presentation.status,
        FixtureSessionStatus.reauthenticationRequired,
      );
      expect(controller.presentation.identity, isNull);
      expect(controller.presentation.profile, isNull);
      expect(await controller.currentUser(), isNull);
      expect(probe.count(AccountsEndpoints.refresh), 0);
    },
  );

  test(
    'Logout-all can confirm revocation and offline logout still clears locally',
    () async {
      await harness.login();
      final all = await controller.signOut(all: true);
      expect((all as AccountsSuccess<LogoutResponse>).data.revoked, isTrue);
      expect(probe.count(AccountsEndpoints.logoutAll), 1);
      expect(controller.presentation.status, FixtureSessionStatus.guest);

      await harness.login();
      await controller.loadProfile();
      probe.offline.add(AccountsEndpoints.logout);
      expect(await controller.signOut(), isNull);
      expect(controller.presentation.status, FixtureSessionStatus.guest);
      expect(controller.presentation.identity, isNull);
      expect(controller.presentation.profile, isNull);
      expect(probe.count(AccountsEndpoints.refresh), 0);
    },
  );

  test(
    'A second controller starts guest and keeps an independent session',
    () async {
      final other = _Harness();
      addTearDown(other.controller.dispose);
      await harness.login();
      await controller.loadProfile();
      expect(other.controller.presentation.status, FixtureSessionStatus.guest);
      await other.login();
      await controller.signOut();
      expect(
        other.controller.presentation.status,
        FixtureSessionStatus.authenticated,
      );
      expect(other.controller.presentation.profile, isNull);
      expect(
        await other.controller.currentUser(),
        isA<AccountsSuccess<CurrentUserResponse>>(),
      );
    },
  );
}

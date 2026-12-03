import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_responses.dart';
import 'package:jmc_app_v2/features/accounts_repository/accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_repository/fixture_accounts_repository.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;

const _empty = NoAccountsBody();

Future<T> _data<T>(Future<AccountsResult<T>> operation) async {
  final result = await operation;
  expect(result, isA<AccountsSuccess<T>>());
  expect(result.requestId, startsWith('fixture-accounts-'));
  return (result as AccountsSuccess<T>).data;
}

Future<void> _error(
  Future<AccountsResult<Object?>> operation,
  AccountsErrorCode code, {
  AccountsErrorEnvelope envelope = AccountsErrorEnvelope.jmc,
}) async {
  final result = await operation;
  expect(result, isA<AccountsApiFailure<Object?>>());
  final failure = result as AccountsApiFailure<Object?>;
  expect(failure.status, code.httpStatus);
  expect(failure.code, code);
  expect(failure.envelope, envelope);
  if (envelope == AccountsErrorEnvelope.jmc) {
    expect(failure.requestId, startsWith('fixture-accounts-'));
  } else {
    expect(failure.requestId, isNull);
  }
}

Future<AccountsResult<SessionPair>> _login(
  AccountsRepository repository, {
  String identifier = fixture.fixtureIdentifier,
  String password = fixture.fixturePassword,
  ConsentSubmission? consent,
}) => repository.send(
  AccountsEndpoints.login,
  LoginRequest(identifier: identifier, password: password, consent: consent),
);

Future<AccountsResult<SessionPair>> _refresh(
  AccountsRepository repository,
  SessionPair pair,
) => repository.send(
  AccountsEndpoints.refresh,
  RefreshRequest(refreshToken: pair.refreshToken),
);

Future<AccountsResult<CurrentUserResponse>> _me(
  AccountsRepository repository, [
  SessionPair? pair,
]) => repository.send(
  AccountsEndpoints.me,
  _empty,
  accessToken: pair?.accessToken,
);

RegistrationRequest _registration({
  String email = 'pending@example.invalid',
  ConsentSubmission? consent,
}) => RegistrationRequest(
  firstName: 'Pending',
  lastName: 'Student',
  email: email,
  username: 'pending_student',
  password: fixture.fixturePassword,
  passwordConfirmation: fixture.fixturePassword,
  consent: consent,
);

Future<GoogleChallenge> _challenge(AccountsRepository repository) =>
    _data(repository.send(AccountsEndpoints.googleChallenge, _empty));

Future<AccountsResult<SessionPair>> _googleLogin(
  AccountsRepository repository,
  GoogleChallenge challenge, {
  String proof = fixture.fixtureGoogleProof,
}) => repository.send(
  AccountsEndpoints.googleLogin,
  GoogleLoginRequest(idToken: proof, nonce: challenge.nonce),
);

Future<AccountsResult<GoogleLinkResponse>> _googleLink(
  AccountsRepository repository,
  GoogleChallenge challenge,
  SessionPair pair, {
  String password = fixture.fixturePassword,
}) => repository.send(
  AccountsEndpoints.googleLink,
  GoogleLinkRequest(
    idToken: fixture.fixtureGoogleProof,
    nonce: challenge.nonce,
    password: password,
  ),
  accessToken: pair.accessToken,
);

void main() {
  test(
    'The injectable repository dispatches in memory through the typed API',
    () async {
      await HttpOverrides.runZoned(
        () async {
          final AccountsRepository repository = FixtureAccountsRepository();
          final bootstrap = await _data(
            repository.send(AccountsEndpoints.bootstrap, _empty),
          );
          expect(bootstrap.registrationMode, RegistrationMode.website);
          expect(bootstrap.features[AccountsFeature.freeEnrollment], isFalse);
          expect(bootstrap.features[AccountsFeature.googleSignIn], isFalse);
          final options = await _data(
            repository.send(AccountsEndpoints.loginOptions, _empty),
          );
          expect(options.fields, isEmpty);
          final pair = await _data(_login(repository));
          expect(pair.expiresIn, 900);
          expect(
            pair.sessionExpiresAt,
            fixture.fixtureClock.add(const Duration(days: 30)),
          );
          expect((await _data(_me(repository, pair))).user.id, 101);
        },
        createHttpClient: (_) =>
            throw StateError('HTTP is unavailable in this fixture test'),
      );
    },
  );

  test(
    'Invalid credentials, HTTP faults, malformed data and offline stay distinct',
    () async {
      await _error(
        _login(
          FixtureAccountsRepository(),
          password: 'incorrect-fixture-password',
        ),
        AccountsErrorCode.invalidCredentials,
      );
      for (final code in [
        AccountsErrorCode.rateLimited,
        AccountsErrorCode.dependencyUnavailable,
      ]) {
        final repository = FixtureAccountsRepository(
          faults: {AccountsEndpoints.login: AccountsFixtureFault.jmc(code)},
        );
        await _error(_login(repository), code);
        await _error(_me(repository), AccountsErrorCode.authRequired);
      }

      final malformed = FixtureAccountsRepository(
        faults: {
          AccountsEndpoints.login: const AccountsFixtureFault.malformed(),
        },
      );
      expect(
        await _login(malformed),
        isA<InvalidAccountsResponse<SessionPair>>().having(
          (result) => result.kind,
          'kind',
          InvalidAccountsResponseKind.nonJson,
        ),
      );
      final offline = FixtureAccountsRepository(
        faults: {AccountsEndpoints.login: const AccountsFixtureFault.offline()},
      );
      await expectLater(
        _login(offline),
        throwsA(isA<AccountsFixtureOffline>()),
      );
    },
  );

  test(
    'Consent is explicit and a changed fixture version requires reacceptance',
    () async {
      final previous = FixtureAccountsRepository(
        loginConsentVersion: 'fixture-version-before',
      );
      final current = FixtureAccountsRepository(
        loginConsentVersion: 'fixture-version-after',
      );
      final priorOptions = await _data(
        previous.send(AccountsEndpoints.loginOptions, _empty),
      );
      final currentOptions = await _data(
        current.send(AccountsEndpoints.loginOptions, _empty),
      );
      final field = currentOptions.fields.single;
      expect(field.name, 'terms_conditions');
      expect(field.required, isTrue);
      await _error(_login(current), AccountsErrorCode.consentRequired);
      await _error(
        _login(
          current,
          consent: ConsentSubmission(
            options: priorOptions,
            choices: {field.name: true},
          ),
        ),
        AccountsErrorCode.consentRequired,
      );
      final explicit = ConsentSubmission(
        options: currentOptions,
        choices: {field.name: true},
      );
      await _data(_login(current, consent: explicit));
    },
  );

  test(
    'Registration supports website fallback and pending native verification',
    () async {
      final website = FixtureAccountsRepository();
      expect(
        (await _data(
          website.send(AccountsEndpoints.registrationOptions, _empty),
        )).nativeRegistration,
        isFalse,
      );
      await _error(
        website.send(AccountsEndpoints.register, _registration()),
        AccountsErrorCode.useWebsiteRegistration,
      );
      final native = FixtureAccountsRepository(
        nativeRegistration: true,
        registrationConsentVersion: 'fixture-registration-version',
      );
      final bootstrap = await _data(
        native.send(AccountsEndpoints.bootstrap, _empty),
      );
      expect(bootstrap.registrationMode, RegistrationMode.nativeCandidate);
      final options = await _data(
        native.send(AccountsEndpoints.registrationOptions, _empty),
      );
      expect(options.nativeRegistration, isTrue);
      await _error(
        native.send(AccountsEndpoints.register, _registration()),
        AccountsErrorCode.consentRequired,
      );
      final consent = ConsentSubmission.registration(
        options: options,
        choices: {options.fields.single.name: true},
      );
      final result = await native.send(
        AccountsEndpoints.register,
        _registration(consent: consent),
      );
      expect(result, isA<AccountsSuccess<RegistrationResponse>>());
      expect(result.status, 201);
      expect(
        (result as AccountsSuccess<RegistrationResponse>).data.status,
        RegistrationStatus.verificationRequired,
      );
      await _error(_me(native), AccountsErrorCode.authRequired);
      await _error(
        _login(native, identifier: 'pending@example.invalid'),
        AccountsErrorCode.invalidCredentials,
      );
      await _error(
        native.send(
          AccountsEndpoints.register,
          _registration(consent: consent),
        ),
        AccountsErrorCode.accountExists,
      );
      await _error(
        native.send(
          AccountsEndpoints.register,
          _registration(email: 'invalid-fixture-email', consent: consent),
        ),
        AccountsErrorCode.validationFailed,
      );
    },
  );

  test(
    'Verification delivery uncertainty leaves the fixture registration pending',
    () async {
      final repository = FixtureAccountsRepository(
        nativeRegistration: true,
        verificationDeliveryFails: true,
      );
      await _error(
        repository.send(AccountsEndpoints.register, _registration()),
        AccountsErrorCode.verificationDeliveryFailed,
      );
      await _error(
        repository.send(AccountsEndpoints.register, _registration()),
        AccountsErrorCode.accountExists,
      );
      await _error(_me(repository), AccountsErrorCode.authRequired);
    },
  );

  test(
    'Recovery and resend accept generically and can report source failures',
    () async {
      final repository = FixtureAccountsRepository(nativeRegistration: true);
      final recovery = PasswordRecoveryRequest(
        identifier: 'unmatched@example.invalid',
      );
      final resend = VerificationResendRequest(
        identifier: 'unmatched@example.invalid',
        password: fixture.fixturePassword,
      );
      expect(
        (await _data(
          repository.send(AccountsEndpoints.passwordForgot, recovery),
        )).status,
        RecoveryStatus.accepted,
      );
      expect(
        (await _data(
          repository.send(AccountsEndpoints.verificationResend, resend),
        )).status,
        RecoveryStatus.accepted,
      );
      await _error(
        FixtureAccountsRepository().send(
          AccountsEndpoints.verificationResend,
          resend,
        ),
        AccountsErrorCode.useWebsiteRegistration,
      );

      final restricted = FixtureAccountsRepository(
        faults: {
          AccountsEndpoints.passwordForgot: const AccountsFixtureFault.jmc(
            AccountsErrorCode.recoveryWebsiteRequired,
          ),
          AccountsEndpoints.verificationResend: const AccountsFixtureFault.jmc(
            AccountsErrorCode.rateLimited,
          ),
        },
      );
      await _error(
        restricted.send(AccountsEndpoints.passwordForgot, recovery),
        AccountsErrorCode.recoveryWebsiteRequired,
      );
      await _error(
        restricted.send(AccountsEndpoints.verificationResend, resend),
        AccountsErrorCode.rateLimited,
      );
      final dependency = FixtureAccountsRepository(
        faults: {
          AccountsEndpoints.passwordForgot:
              const AccountsFixtureFault.wordpressDependency(),
          AccountsEndpoints.verificationResend: const AccountsFixtureFault.jmc(
            AccountsErrorCode.dependencyUnavailable,
          ),
        },
      );
      await _error(
        dependency.send(AccountsEndpoints.passwordForgot, recovery),
        AccountsErrorCode.dependencyUnavailable,
        envelope: AccountsErrorEnvelope.wordpress,
      );
      await _error(
        dependency.send(AccountsEndpoints.verificationResend, resend),
        AccountsErrorCode.dependencyUnavailable,
      );
    },
  );

  test(
    'An existing linked account can use a synthetic challenge once',
    () async {
      var now = fixture.fixtureClock;
      final repository = FixtureAccountsRepository(
        googleEnabled: true,
        clock: () => now,
      );
      final challenge = await _challenge(repository);
      expect(challenge.expiresIn, 300);
      final pair = await _data(_googleLogin(repository, challenge));
      expect(pair.user.id, 101);
      await _error(
        _googleLogin(repository, challenge),
        AccountsErrorCode.googleProofInvalid,
      );
      final invalid = await _challenge(repository);
      await _error(
        _googleLogin(repository, invalid, proof: 'invalid-fixture-proof'),
        AccountsErrorCode.googleProofInvalid,
      );
      final expiring = await _challenge(repository);
      now = now.add(const Duration(minutes: 5));
      await _error(
        _googleLogin(repository, expiring),
        AccountsErrorCode.googleProofInvalid,
      );
      await _error(
        FixtureAccountsRepository().send(
          AccountsEndpoints.googleChallenge,
          _empty,
        ),
        AccountsErrorCode.dependencyUnavailable,
      );
    },
  );

  test(
    'Google linking requires an existing signed-in account and its password',
    () async {
      final repository = FixtureAccountsRepository(
        googleEnabled: true,
        googleIdentity: FixtureGoogleIdentity.unlinked,
      );
      final challenge = await _challenge(repository);
      await _error(
        _googleLogin(repository, challenge),
        AccountsErrorCode.googleLinkRequired,
      );
      final pair = await _data(_login(repository));
      await _error(
        _googleLink(repository, challenge, pair),
        AccountsErrorCode.googleProofInvalid,
      );
      await _error(
        _googleLink(
          repository,
          await _challenge(repository),
          pair,
          password: 'wrong-fixture-password',
        ),
        AccountsErrorCode.invalidCredentials,
      );
      expect(
        (await _data(
          _googleLink(repository, await _challenge(repository), pair),
        )).linked,
        isTrue,
      );
      await _data(_googleLogin(repository, await _challenge(repository)));
    },
  );

  test(
    'Google email mismatch and link conflict leave the account unlinked',
    () async {
      for (final (identity, linkError, loginError) in [
        (
          FixtureGoogleIdentity.emailMismatch,
          AccountsErrorCode.googleEmailMismatch,
          AccountsErrorCode.googleEmailMismatch,
        ),
        (
          FixtureGoogleIdentity.linkConflict,
          AccountsErrorCode.googleLinkConflict,
          AccountsErrorCode.googleLinkRequired,
        ),
      ]) {
        final repository = FixtureAccountsRepository(
          googleEnabled: true,
          googleIdentity: identity,
        );
        final pair = await _data(_login(repository));
        await _error(
          _googleLink(repository, await _challenge(repository), pair),
          linkError,
        );
        await _error(
          _googleLogin(repository, await _challenge(repository)),
          loginError,
        );
      }
    },
  );

  test(
    'Refresh rotates both tokens, shortens the TTL and never extends absolute expiry',
    () async {
      var now = fixture.fixtureClock;
      final repository = FixtureAccountsRepository(clock: () => now);
      final original = await _data(_login(repository));
      now = original.sessionExpiresAt.subtract(const Duration(seconds: 17));
      await _error(_me(repository, original), AccountsErrorCode.tokenExpired);
      final rotated = await _data(_refresh(repository, original));
      expect(rotated.expiresIn, 17);
      expect(rotated.sessionExpiresAt, original.sessionExpiresAt);
      expect(rotated.accessToken == original.accessToken, isFalse);
      expect(rotated.refreshToken == original.refreshToken, isFalse);
      await _error(_me(repository, original), AccountsErrorCode.sessionRevoked);
      await _error(
        _refresh(repository, original),
        AccountsErrorCode.sessionRevoked,
      );
      await _data(_me(repository, rotated));
      now = rotated.sessionExpiresAt;
      await _error(_me(repository, rotated), AccountsErrorCode.sessionRevoked);
      await _error(
        _refresh(repository, rotated),
        AccountsErrorCode.sessionRevoked,
      );
    },
  );

  test(
    'Only one explicit refresh succeeds and a simulated refresh failure leaves access alone',
    () async {
      final repository = FixtureAccountsRepository();
      final pair = await _data(_login(repository));
      final results = await Future.wait([
        _refresh(repository, pair),
        _refresh(repository, pair),
      ]);
      expect(results.whereType<AccountsSuccess<SessionPair>>(), hasLength(1));
      expect(
        results.whereType<AccountsApiFailure<SessionPair>>().single.code,
        AccountsErrorCode.sessionRevoked,
      );
      final failing = FixtureAccountsRepository(
        faults: {
          AccountsEndpoints.refresh: const AccountsFixtureFault.jmc(
            AccountsErrorCode.dependencyUnavailable,
          ),
        },
      );
      final unchanged = await _data(_login(failing));
      await _error(
        _refresh(failing, unchanged),
        AccountsErrorCode.dependencyUnavailable,
      );
      await _data(_me(failing, unchanged));
    },
  );

  test(
    'Self-profile changes are isolated and deterministic across fixture instances',
    () async {
      final first = FixtureAccountsRepository();
      final second = FixtureAccountsRepository();
      final left = await _login(first);
      final right = await _login(second);
      expect(left.requestId, right.requestId);
      final firstPair = (left as AccountsSuccess<SessionPair>).data;
      final secondPair = (right as AccountsSuccess<SessionPair>).data;
      expect(firstPair.accessToken == secondPair.accessToken, isTrue);
      final original = await _data(
        first.send(
          AccountsEndpoints.profile,
          _empty,
          accessToken: firstPair.accessToken,
        ),
      );
      final updated = await _data(
        first.send(
          AccountsEndpoints.updateProfile,
          ProfileUpdateRequest(
            firstName: 'Updated',
            displayName: 'Updated Student',
          ),
          accessToken: firstPair.accessToken,
        ),
      );
      expect(updated.profile.firstName, 'Updated');
      expect(updated.profile.lastName, original.profile.lastName);
      expect(updated.profile.email == original.profile.email, isTrue);
      expect(
        (await _data(_me(first, firstPair))).user.displayName,
        'Updated Student',
      );
      expect(
        (await _data(_me(second, secondPair))).user.displayName,
        'Sample Student',
      );
      expect(original.profile.displayName, 'Sample Student');
    },
  );

  test(
    'Logout revokes one session and logout-all revokes the remaining sessions',
    () async {
      final repository = FixtureAccountsRepository();
      final first = await _data(_login(repository));
      final second = await _data(_login(repository));
      final third = await _data(_login(repository));
      expect(
        (await _data(
          repository.send(
            AccountsEndpoints.logout,
            _empty,
            accessToken: first.accessToken,
          ),
        )).revoked,
        isTrue,
      );
      await _error(
        _refresh(repository, first),
        AccountsErrorCode.sessionRevoked,
      );
      await _data(_me(repository, second));
      expect(
        (await _data(
          repository.send(
            AccountsEndpoints.logoutAll,
            _empty,
            accessToken: second.accessToken,
          ),
        )).revoked,
        isTrue,
      );
      await _error(_me(repository, second), AccountsErrorCode.sessionRevoked);
      await _error(
        _refresh(repository, third),
        AccountsErrorCode.sessionRevoked,
      );
      await _error(
        repository.send(AccountsEndpoints.logoutAll, _empty),
        AccountsErrorCode.authRequired,
      );
    },
  );

  test(
    'Password change requires reauthentication and accepts only synthetic credentials',
    () async {
      final repository = FixtureAccountsRepository();
      final pair = await _data(_login(repository));
      final other = await _data(_login(repository));
      const newPassword = 'new-fixture-only-password';
      final response = await _data(
        repository.send(
          AccountsEndpoints.changePassword,
          PasswordChangeRequest(
            previousPassword: fixture.fixturePassword,
            newPassword: newPassword,
            passwordConfirmation: newPassword,
          ),
          accessToken: pair.accessToken,
        ),
      );
      expect(response.status, PasswordStatus.passwordChanged);
      expect(response.reauthenticate, isTrue);
      await _error(_me(repository, pair), AccountsErrorCode.sessionRevoked);
      await _error(
        _refresh(repository, other),
        AccountsErrorCode.sessionRevoked,
      );
      await _error(_login(repository), AccountsErrorCode.invalidCredentials);
      await _data(_login(repository, password: newPassword));
      await _data(_login(FixtureAccountsRepository()));
    },
  );
}

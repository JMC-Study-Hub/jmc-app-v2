import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_responses.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;

T _success<T>(
  AccountsEndpoint<AccountsRequest, T> endpoint,
  Map<String, Object?> data, {
  int status = 200,
}) {
  final result = endpoint.parse(status: status, json: fixture.success(data));
  expect(result, isA<AccountsSuccess<T>>());
  expect(result.requestId, 'fixture-accounts-001');
  return (result as AccountsSuccess<T>).data;
}

void main() {
  group('Source route metadata and typed responses', () {
    test('${AccountsMethod.get.name} /app/bootstrap', () {
      const endpoint = AccountsEndpoints.bootstrap;
      expect(endpoint.method, AccountsMethod.get);
      expect(endpoint.route, '/wp-json/jmc-mobile/v1/app/bootstrap');
      expect(endpoint.successStatus, 200);
      expect(endpoint.requiresBearer, false);
      expect(endpoint.encode(const NoAccountsBody()), isNull);
      final data = _success(endpoint, fixture.bootstrap);
      expect(data.registrationMode, RegistrationMode.website);
    });

    test('${AccountsMethod.get.name} /auth/login/options', () {
      const endpoint = AccountsEndpoints.loginOptions;
      expect(endpoint.method, AccountsMethod.get);
      expect(endpoint.route, '/wp-json/jmc-mobile/v1/auth/login/options');
      expect(endpoint.successStatus, 200);
      expect(endpoint.requiresBearer, false);
      expect(endpoint.encode(const NoAccountsBody()), isNull);
      final data = _success(endpoint, fixture.loginOptions);
      expect(data.consentVersion, 'fixture-consent-version');
    });

    test('${AccountsMethod.post.name} /auth/login', () {
      const endpoint = AccountsEndpoints.login;
      expect(endpoint.method, AccountsMethod.post);
      expect(endpoint.route, '/wp-json/jmc-mobile/v1/auth/login');
      expect(endpoint.successStatus, 200);
      expect(endpoint.requiresBearer, false);
      expect(endpoint.hasBody, isTrue);
      final data = _success(endpoint, fixture.session());
      expect(data.tokenType, SessionTokenType.bearer);
    });

    test('${AccountsMethod.get.name} /auth/registration/options', () {
      const endpoint = AccountsEndpoints.registrationOptions;
      expect(endpoint.method, AccountsMethod.get);
      expect(
        endpoint.route,
        '/wp-json/jmc-mobile/v1/auth/registration/options',
      );
      expect(endpoint.successStatus, 200);
      expect(endpoint.requiresBearer, false);
      expect(endpoint.encode(const NoAccountsBody()), isNull);
      final data = _success(endpoint, fixture.registrationOptions);
      expect(data.nativeRegistration, false);
    });

    test('${AccountsMethod.post.name} /auth/register', () {
      const endpoint = AccountsEndpoints.register;
      expect(endpoint.method, AccountsMethod.post);
      expect(endpoint.route, '/wp-json/jmc-mobile/v1/auth/register');
      expect(endpoint.successStatus, 201);
      expect(endpoint.requiresBearer, false);
      expect(endpoint.hasBody, isTrue);
      final data = _success(endpoint, fixture.pendingRegistration, status: 201);
      expect(data.status, RegistrationStatus.verificationRequired);
    });

    test('${AccountsMethod.post.name} /auth/verification/resend', () {
      const endpoint = AccountsEndpoints.verificationResend;
      expect(endpoint.method, AccountsMethod.post);
      expect(endpoint.route, '/wp-json/jmc-mobile/v1/auth/verification/resend');
      expect(endpoint.successStatus, 200);
      expect(endpoint.requiresBearer, false);
      expect(endpoint.hasBody, isTrue);
      final data = _success(endpoint, fixture.accepted);
      expect(data.status, RecoveryStatus.accepted);
    });

    test('${AccountsMethod.post.name} /auth/password/forgot', () {
      const endpoint = AccountsEndpoints.passwordForgot;
      expect(endpoint.method, AccountsMethod.post);
      expect(endpoint.route, '/wp-json/jmc-mobile/v1/auth/password/forgot');
      expect(endpoint.successStatus, 200);
      expect(endpoint.requiresBearer, false);
      expect(endpoint.hasBody, isTrue);
      final data = _success(endpoint, fixture.accepted);
      expect(data.status, RecoveryStatus.accepted);
    });

    test('${AccountsMethod.post.name} /auth/refresh', () {
      const endpoint = AccountsEndpoints.refresh;
      expect(endpoint.method, AccountsMethod.post);
      expect(endpoint.route, '/wp-json/jmc-mobile/v1/auth/refresh');
      expect(endpoint.successStatus, 200);
      expect(endpoint.requiresBearer, false);
      expect(endpoint.hasBody, isTrue);
      final data = _success(endpoint, fixture.session(rotated: true));
      expect(data.expiresIn, 900);
    });

    test('${AccountsMethod.get.name} /auth/me', () {
      const endpoint = AccountsEndpoints.me;
      expect(endpoint.method, AccountsMethod.get);
      expect(endpoint.route, '/wp-json/jmc-mobile/v1/auth/me');
      expect(endpoint.successStatus, 200);
      expect(endpoint.requiresBearer, true);
      expect(endpoint.encode(const NoAccountsBody()), isNull);
      final data = _success(endpoint, fixture.currentUser);
      expect(data.user.id, 101);
    });

    test('${AccountsMethod.post.name} /auth/logout', () {
      const endpoint = AccountsEndpoints.logout;
      expect(endpoint.method, AccountsMethod.post);
      expect(endpoint.route, '/wp-json/jmc-mobile/v1/auth/logout');
      expect(endpoint.successStatus, 200);
      expect(endpoint.requiresBearer, true);
      expect(endpoint.encode(const NoAccountsBody()), isNull);
      final data = _success(endpoint, fixture.revoked);
      expect(data.revoked, true);
    });

    test('${AccountsMethod.post.name} /auth/logout-all', () {
      const endpoint = AccountsEndpoints.logoutAll;
      expect(endpoint.method, AccountsMethod.post);
      expect(endpoint.route, '/wp-json/jmc-mobile/v1/auth/logout-all');
      expect(endpoint.successStatus, 200);
      expect(endpoint.requiresBearer, true);
      expect(endpoint.encode(const NoAccountsBody()), isNull);
      final data = _success(endpoint, fixture.revoked);
      expect(data.revoked, true);
    });

    test('${AccountsMethod.post.name} /auth/google/challenge', () {
      const endpoint = AccountsEndpoints.googleChallenge;
      expect(endpoint.method, AccountsMethod.post);
      expect(endpoint.route, '/wp-json/jmc-mobile/v1/auth/google/challenge');
      expect(endpoint.successStatus, 200);
      expect(endpoint.requiresBearer, false);
      expect(endpoint.encode(const NoAccountsBody()), isNull);
      final data = _success(endpoint, fixture.challenge);
      expect(data.expiresIn, 300);
    });

    test('${AccountsMethod.post.name} /auth/google', () {
      const endpoint = AccountsEndpoints.googleLogin;
      expect(endpoint.method, AccountsMethod.post);
      expect(endpoint.route, '/wp-json/jmc-mobile/v1/auth/google');
      expect(endpoint.successStatus, 200);
      expect(endpoint.requiresBearer, false);
      expect(endpoint.hasBody, isTrue);
      final data = _success(endpoint, fixture.session());
      expect(data.user.id, 101);
    });

    test('${AccountsMethod.post.name} /auth/google/link', () {
      const endpoint = AccountsEndpoints.googleLink;
      expect(endpoint.method, AccountsMethod.post);
      expect(endpoint.route, '/wp-json/jmc-mobile/v1/auth/google/link');
      expect(endpoint.successStatus, 200);
      expect(endpoint.requiresBearer, true);
      expect(endpoint.hasBody, isTrue);
      final data = _success(endpoint, fixture.linked);
      expect(data.linked, true);
    });

    test('${AccountsMethod.get.name} /account/profile', () {
      const endpoint = AccountsEndpoints.profile;
      expect(endpoint.method, AccountsMethod.get);
      expect(endpoint.route, '/wp-json/jmc-mobile/v1/account/profile');
      expect(endpoint.successStatus, 200);
      expect(endpoint.requiresBearer, true);
      expect(endpoint.encode(const NoAccountsBody()), isNull);
      final data = _success(endpoint, fixture.profile);
      expect(data.profile.id, 101);
    });

    test('${AccountsMethod.patch.name} /account/profile', () {
      const endpoint = AccountsEndpoints.updateProfile;
      expect(endpoint.method, AccountsMethod.patch);
      expect(endpoint.route, '/wp-json/jmc-mobile/v1/account/profile');
      expect(endpoint.successStatus, 200);
      expect(endpoint.requiresBearer, true);
      expect(endpoint.hasBody, isTrue);
      final data = _success(endpoint, fixture.profile);
      expect(data.profile.firstName, 'Sample');
    });

    test('${AccountsMethod.post.name} /account/password', () {
      const endpoint = AccountsEndpoints.changePassword;
      expect(endpoint.method, AccountsMethod.post);
      expect(endpoint.route, '/wp-json/jmc-mobile/v1/account/password');
      expect(endpoint.successStatus, 200);
      expect(endpoint.requiresBearer, true);
      expect(endpoint.hasBody, isTrue);
      final data = _success(endpoint, fixture.passwordChanged);
      expect(data.reauthenticate, true);
    });
  });

  test(
    'Session rotation keeps the UTC absolute expiry and accepts short TTL',
    () {
      final first = _success(AccountsEndpoints.login, fixture.session());
      final next = _success(AccountsEndpoints.refresh, {
        ...fixture.session(rotated: true),
        'expires_in': 12,
      });
      expect(isAccountsHex64(first.accessToken), isTrue);
      expect(isAccountsHex64(first.refreshToken), isTrue);
      expect(next.accessToken == first.accessToken, isFalse);
      expect(next.refreshToken == first.refreshToken, isFalse);
      expect(next.sessionExpiresAt, first.sessionExpiresAt);
      expect(next.sessionExpiresAt.isUtc, isTrue);
      expect(next.sessionExpiresAt.difference(fixture.fixtureClock).inDays, 30);
      expect(next.expiresIn, 12);
      expect(
        AccountsEndpoints.refresh
            .encode(RefreshRequest(refreshToken: first.refreshToken))
            ?.keys,
        ['refresh_token'],
      );
    },
  );

  test('Malformed session data is rejected', () {
    for (final invalid in <String, Object?>{
      'access_token': 'short',
      'refresh_token': List.filled(64, 'B').join(),
      'token_type': 'bearer',
      'expires_in': 901,
      'session_expires_at': '2027-01-02T09:00:00+05:30',
      'user': {'id': '101', 'display_name': 'Sample Student'},
    }.entries) {
      final result = AccountsEndpoints.login.parse(
        status: 200,
        json: fixture.success({
          ...fixture.session(),
          invalid.key: invalid.value,
        }),
      );
      expect(
        result,
        isA<InvalidAccountsResponse<SessionPair>>().having(
          (failure) => failure.kind,
          'kind',
          InvalidAccountsResponseKind.malformed,
        ),
        reason: invalid.key,
      );
    }
    final missing = fixture.session()..remove('expires_in');
    expect(
      AccountsEndpoints.refresh.parse(
        status: 200,
        json: fixture.success(missing),
      ),
      isA<InvalidAccountsResponse<SessionPair>>(),
    );
  });

  test('Registration requires 201 and a verification-only payload', () {
    final wrongStatus = AccountsEndpoints.register.parse(
      status: 200,
      json: fixture.success(fixture.pendingRegistration),
    );
    expect(
      wrongStatus,
      isA<InvalidAccountsResponse<RegistrationResponse>>().having(
        (failure) => failure.kind,
        'kind',
        InvalidAccountsResponseKind.unexpectedStatus,
      ),
    );
    final sessionLeak = AccountsEndpoints.register.parse(
      status: 201,
      json: fixture.success({
        ...fixture.pendingRegistration,
        ...fixture.session(),
      }),
    );
    expect(sessionLeak, isA<InvalidAccountsResponse<RegistrationResponse>>());
  });

  test(
    'Consent options preserve wire metadata and require explicit choices',
    () {
      final options = _success(
        AccountsEndpoints.loginOptions,
        fixture.loginOptions,
      );
      final field = options.fields.single;
      expect(field.name, 'terms_conditions');
      expect(field.title, 'Terms and conditions');
      expect(field.html, 'Terms and conditions');
      expect(field.version, 'legacy');
      expect(field.required, isTrue);
      expect(field.textOnly, isFalse);
      expect(
        () => ConsentSubmission(options: options, choices: {}),
        throwsArgumentError,
      );
      expect(
        () => ConsentSubmission(options: options, choices: {'unknown': true}),
        throwsArgumentError,
      );
      final consent = ConsentSubmission(
        options: options,
        choices: {field.name: true},
      );
      final request = LoginRequest(
        identifier: fixture.fixtureIdentifier,
        password: fixture.fixturePassword,
        consent: consent,
      );
      final body = AccountsEndpoints.login.encode(request)!;
      expect(body.keys, [
        'identifier',
        'password',
        'consent_version',
        'consents',
      ]);
      expect(body['consent_version'], options.consentVersion);
      expect(body['consents'], {field.name: true});
      final empty = _success(AccountsEndpoints.loginOptions, {
        ...fixture.loginOptions,
        'fields': [],
      });
      expect(empty.fields, isEmpty);
      expect(empty.consentVersion, options.consentVersion);
      final bad = AccountsEndpoints.loginOptions.parse(
        status: 200,
        json: fixture.success({
          ...fixture.loginOptions,
          'fields': [
            {...fixture.consentField, 'text_only': 'false'},
          ],
        }),
      );
      expect(bad, isA<InvalidAccountsResponse<LoginOptions>>());
    },
  );

  test('Body models serialize only permitted fields', () {
    expect(
      AccountsEndpoints.login
          .encode(
            LoginRequest(
              identifier: fixture.fixtureIdentifier,
              password: fixture.fixturePassword,
            ),
          )
          ?.keys,
      ['identifier', 'password'],
    );
    final options = _success(
      AccountsEndpoints.registrationOptions,
      fixture.registrationOptions,
    );
    final consent = ConsentSubmission.registration(
      options: options,
      choices: {'terms_conditions': true},
    );
    expect(
      AccountsEndpoints.register
          .encode(
            RegistrationRequest(
              firstName: 'Sample',
              lastName: 'Student',
              email: fixture.fixtureIdentifier,
              username: 'sample_student',
              password: fixture.fixturePassword,
              passwordConfirmation: fixture.fixturePassword,
              consent: consent,
            ),
          )
          ?.keys,
      [
        'first_name',
        'last_name',
        'email',
        'username',
        'password',
        'password_confirmation',
        'consent_version',
        'consents',
      ],
    );
    expect(
      AccountsEndpoints.verificationResend
          .encode(
            VerificationResendRequest(
              identifier: fixture.fixtureIdentifier,
              password: fixture.fixturePassword,
            ),
          )
          ?.keys,
      ['identifier', 'password'],
    );
    expect(
      AccountsEndpoints.passwordForgot
          .encode(
            PasswordRecoveryRequest(identifier: fixture.fixtureIdentifier),
          )
          ?.keys,
      ['identifier'],
    );
    expect(
      AccountsEndpoints.googleLogin
          .encode(
            GoogleLoginRequest(
              idToken: fixture.fixtureGoogleProof,
              nonce: fixture.fixtureNonce,
            ),
          )
          ?.keys,
      ['id_token', 'nonce'],
    );
    expect(
      AccountsEndpoints.googleLink
          .encode(
            GoogleLinkRequest(
              idToken: fixture.fixtureGoogleProof,
              nonce: fixture.fixtureNonce,
              password: fixture.fixturePassword,
            ),
          )
          ?.keys,
      ['id_token', 'nonce', 'password'],
    );
    expect(
      AccountsEndpoints.changePassword
          .encode(
            PasswordChangeRequest(
              previousPassword: fixture.fixturePassword,
              newPassword: 'new-fixture-only-password',
              passwordConfirmation: 'new-fixture-only-password',
            ),
          )
          ?.keys,
      ['previous_password', 'new_password', 'password_confirmation'],
    );
    expect(
      AccountsEndpoints.updateProfile.encode(
        ProfileUpdateRequest(firstName: 'Sample', displayName: 'Sample S.'),
      ),
      {'first_name': 'Sample', 'display_name': 'Sample S.'},
    );
    expect(() => ProfileUpdateRequest(), throwsArgumentError);
    expect(() => ProfileUpdateRequest(lastName: ''), throwsArgumentError);
  });

  test(
    'Challenge rejects invalid nonce and incorrect expiry type or value',
    () {
      for (final invalid in [
        {...fixture.challenge, 'nonce': ''},
        {...fixture.challenge, 'expires_in': 301},
        {...fixture.challenge, 'expires_in': 300.0},
      ]) {
        expect(
          AccountsEndpoints.googleChallenge.parse(
            status: 200,
            json: fixture.success(invalid),
          ),
          isA<InvalidAccountsResponse<GoogleChallenge>>(),
        );
      }
    },
  );

  test(
    'Unknown flags confer no known feature and known flags must be boolean',
    () {
      final features = fixture.bootstrap['features']! as Map<String, bool>;
      final data = _success(AccountsEndpoints.bootstrap, {
        ...fixture.bootstrap,
        'features': {...features, 'unrecognized_feature': true},
      });
      expect(data.features.length, AccountsFeature.values.length);
      expect(data.features[AccountsFeature.freeEnrollment], isFalse);
      expect(data.features[AccountsFeature.googleSignIn], isFalse);
      final invalid = AccountsEndpoints.bootstrap.parse(
        status: 200,
        json: fixture.success({
          ...fixture.bootstrap,
          'features': {...features, 'profile': 'yes'},
        }),
      );
      expect(invalid, isA<InvalidAccountsResponse<BootstrapResponse>>());
    },
  );

  test('JMC error codes retain typed code and request ID', () {
    const examples = {
      400: 'INVALID_REQUEST',
      401: 'TOKEN_EXPIRED',
      404: 'RESOURCE_NOT_FOUND',
      409: 'GOOGLE_LINK_REQUIRED',
      422: 'CONSENT_REQUIRED',
      429: 'RATE_LIMITED',
      500: 'INTERNAL_ERROR',
      503: 'VERIFICATION_DELIVERY_FAILED',
    };
    for (final example in examples.entries) {
      final result = AccountsEndpoints.login.parse(
        status: example.key,
        json: fixture.jmcError(example.value),
      );
      expect(result, isA<AccountsApiFailure<SessionPair>>());
      final failure = result as AccountsApiFailure<SessionPair>;
      expect(failure.envelope, AccountsErrorEnvelope.jmc);
      expect(failure.code?.wireName, example.value);
      expect(failure.requestId, 'fixture-accounts-error-001');
    }
    final unknown =
        AccountsEndpoints.login.parse(
              status: 409,
              json: fixture.jmcError('FUTURE_ERROR'),
            )
            as AccountsApiFailure<SessionPair>;
    expect(unknown.code, isNull);
    expect(unknown.wireCode, 'FUTURE_ERROR');
  });

  test(
    'WordPress permission errors carry HTTP status without JMC metadata',
    () {
      final result =
          AccountsEndpoints.me.parse(
                status: 503,
                json: fixture.wordpressDependencyError,
              )
              as AccountsApiFailure<CurrentUserResponse>;
      expect(result.envelope, AccountsErrorEnvelope.wordpress);
      expect(result.code, AccountsErrorCode.dependencyUnavailable);
      expect(result.requestId, isNull);
      expect(
        AccountsEndpoints.me.parse(
          status: 401,
          json: fixture.wordpressDependencyError,
        ),
        isA<InvalidAccountsResponse<CurrentUserResponse>>().having(
          (failure) => failure.kind,
          'kind',
          InvalidAccountsResponseKind.unexpectedStatus,
        ),
      );
    },
  );

  test('Malformed JSON, malformed envelopes and wrong status are distinct', () {
    const cases = {
      '<html>Unavailable</html>': InvalidAccountsResponseKind.nonJson,
      '[]': InvalidAccountsResponseKind.malformed,
      '{"success":true,"data":{}}': InvalidAccountsResponseKind.malformed,
      '{"success":true,"data":{},"meta":{"request_id":"fixture-id"}}':
          InvalidAccountsResponseKind.unexpectedStatus,
    };
    for (final entry in cases.entries) {
      final result = AccountsEndpoints.me.parse(status: 502, json: entry.key);
      expect(
        result,
        isA<InvalidAccountsResponse<CurrentUserResponse>>().having(
          (failure) => failure.kind,
          'kind',
          entry.value,
        ),
      );
    }
  });
}

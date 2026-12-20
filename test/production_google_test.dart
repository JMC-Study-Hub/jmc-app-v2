import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_responses.dart';
import 'package:jmc_app_v2/features/accounts_repository/accounts_repository.dart';
import 'package:jmc_app_v2/features/auth/google_authentication.dart';
import 'package:jmc_app_v2/features/remote_demo/remote_demo_backend.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;
import 'fixtures/google_continuations.dart';

void main() {
  test(
    'production Google requires verified flags and restricts the wire routes',
    () async {
      const base = 'https://jmcstudyhub.com/wp-json/jmc-mobile/v1';
      const proof = fixture.fixtureGoogleProof;
      const legal =
          '<a href="https://jmcstudyhub.com/terms-of-service/">Terms</a>';
      var signIn = true;
      var continuations = true;
      var keys = false;
      var registrationChallenge = false;
      var linked = false;
      var finishLink = false;
      final paths = <String>[];
      final backend = RemoteDemoBackend(
        suppliedBase: base,
        approvedBase: base,
        designatedPreview: true,
        productionAccounts: true,
        enableProductionGoogle: true,
        clock: () => fixture.fixtureClock,
        request: (method, uri, {body, bearer, onResponse}) async {
          expect(uri.origin, 'https://jmcstudyhub.com');
          if (uri.path == AccountsEndpoints.bootstrap.route) {
            return ok({
              ...fixture.bootstrap,
              'registration_url': null,
              'features': <String, Object?>{
                ...fixture.bootstrap['features'] as Map<String, Object?>,
                'google_sign_in': signIn,
                'google_continuations': continuations,
                'google_keys_ready': keys,
                'google_registration': false,
              },
            });
          }
          expect(method, 'POST');
          paths.add(uri.path);
          if (uri.path == AccountsEndpoints.logout.route) {
            expect(bearer, pair()['access_token']);
            return ok({'revoked': true});
          }
          expect(bearer, isNull);
          switch (uri.path) {
            case '$googlePath/challenge':
              expect(body, isEmpty);
              return ok({'nonce': 'a' * 43, 'expires_in': 300});
            case googlePath:
              expect(body, {'id_token': proof});
              if (registrationChallenge) {
                return rejected(
                  409,
                  'REGISTRATION_REQUIRED',
                  prompt('register'),
                );
              }
              if (linked) {
                return rejected(
                  422,
                  'CONSENT_REQUIRED',
                  prompt('login', seed: '2', label: legal),
                );
              }
              return rejected(
                409,
                'ACCOUNT_LINK_REQUIRED',
                prompt('link', label: legal),
              );
            case '$googlePath/link':
              if (body?['password'] == 'wrong') {
                return rejected(
                  401,
                  'INVALID_CREDENTIALS',
                  prompt('link', seed: 'f', label: legal),
                );
              }
              expect(body?['password'], 'correct');
              expect(
                body?['continuation_token'],
                (finishLink ? 'e' : 'f') * 64,
              );
              if (finishLink) {
                linked = true;
                return ok(pair());
              }
              return rejected(
                422,
                'CONSENT_REQUIRED',
                prompt('link', seed: '1', label: legal),
              );
            case '$googlePath/continue':
              expect(body?['continuation_token'], '2' * 64);
              return ok(pair());
            case '$googlePath/cancel':
              expect(body, {'continuation_token': '1' * 64});
              return ok({'cancelled': true});
            default:
              fail('Unexpected route: ${uri.path}');
          }
        },
      );
      addTearDown(backend.dispose);
      addTearDown(backend.session.dispose);
      final adapter = GoogleAccountsAdapter(backend, production: true);
      for (final flags in [
        (true, true, false),
        (true, false, true),
        (false, true, true),
      ]) {
        (signIn, continuations, keys) = flags;
        await backend.check();
        await expectLater(
          adapter.challenge(),
          throwsA(isA<AccountsFixtureOffline>()),
        );
      }
      expect(paths, isEmpty);
      signIn = true;
      await backend.check();
      expect(backend.verifiedBootstrap?.supportsProductionGoogle, isTrue);
      final challenge = await adapter.challenge();
      expect(challenge.expiresInSeconds, 300);
      await expectLater(
        backend.send(AccountsEndpoints.googleChallenge, const NoAccountsBody()),
        throwsA(isA<AccountsFixtureOffline>()),
      );
      await expectLater(
        backend.send(
          AccountsEndpoints.googleRegistrationOptions,
          const NoAccountsBody(),
        ),
        throwsA(isA<AccountsFixtureOffline>()),
      );
      await expectLater(
        backend.send(
          AccountsEndpoints.googleSignedChallenge,
          const NoAccountsBody(),
          accessToken: 'a' * 64,
        ),
        throwsA(isA<AccountsFixtureOffline>()),
      );
      final first = await adapter.exchange(proof) as GooglePrompt;
      expect(first.operation, GoogleOperation.link);
      final retry =
          await first.submit(
                const GoogleFormInput(
                  password: 'wrong',
                  choices: {'login_terms': true},
                ),
              )
              as GooglePrompt;
      expect(retry.reason, AccountsErrorCode.invalidCredentials);
      expect(
        await first.submit(const GoogleFormInput()),
        GoogleAuthStopped.unconfirmed,
      );
      final cancel =
          await retry.submit(
                const GoogleFormInput(
                  password: 'correct',
                  choices: {'login_terms': true},
                ),
              )
              as GooglePrompt;
      await cancel.cancel();
      expect(backend.session.authorizationContext, isNull);
      registrationChallenge = true;
      expect(await adapter.exchange(proof), GoogleAuthStopped.unconfirmed);
      registrationChallenge = false;
      finishLink = true;
      final link = await adapter.exchange(proof) as GooglePrompt;
      final outcome =
          await link.submit(
                const GoogleFormInput(
                  password: 'correct',
                  choices: {'login_terms': true},
                ),
              )
              as GoogleSessionIssued;
      final session = backend.session;
      expect(
        await session.completeVerifiedSignIn(
          outcome.session,
          revision: session.externalSignInRevision!,
        ),
        isNotNull,
      );
      expect(session.presentation.identity?.id, 9100);
      expect(session.authorizationContext, isNotNull);
      expect(await session.signOut(), isA<AccountsSuccess<LogoutResponse>>());
      expect(session.authorizationContext, isNull);
      final consent = await adapter.exchange(proof) as GooglePrompt;
      expect(consent.operation, GoogleOperation.login);
      expect(
        await consent.submit(
          const GoogleFormInput(choices: {'login_terms': true}),
        ),
        isA<GoogleSessionIssued>(),
      );
    },
  );
}

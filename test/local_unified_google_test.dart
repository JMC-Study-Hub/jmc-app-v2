import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/account_lifecycle.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_responses.dart';
import 'package:jmc_app_v2/features/accounts_local/controlled_accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/connected_learner.dart';
import 'package:jmc_app_v2/features/accounts_session/fixture_session_controller.dart';
import 'package:jmc_app_v2/features/auth/google_authentication.dart';
import 'package:jmc_app_v2/shared/debug_local_https_transport.dart';
import 'package:jmc_app_v2/shared/json_client.dart';

import 'fixtures/google_continuations.dart';
import 'fixtures/accounts_contract_fixtures.dart' as fixture;

const empty = NoAccountsBody();
const google = '/wp-json/jmc-mobile/v1/auth/google';

void main() {
  test(
    'Account.4 authorizes only the approved Google profile update',
    () async {
      const student = approvedLocalGoogleProfileStudent;
      const operations = {
        AccountLifecycle.profile,
        AccountLifecycle.passwordChange,
        AccountLifecycle.accountDeletion,
      };
      var actor = student;
      var profileEnabled = true;
      var googleEnabled = true;
      var patches = 0;
      final repo = ControlledAccountsRepository(
        (method, uri, {body, bearer, onResponse}) async {
          if (uri.path == AccountsEndpoints.bootstrap.route) {
            return ok({
              ...fixture.bootstrap,
              'features': {
                ...fixture.bootstrap['features'] as Map<String, Object?>,
                'profile': profileEnabled,
                'google_sign_in': googleEnabled,
                'google_continuations': true,
                'password_change': true,
                'account_deletion': true,
              },
            });
          }
          if (uri.path == AccountsEndpoints.me.route) {
            return ok({'user': pair(actor)['user']});
          }
          expect(uri.path, AccountsEndpoints.profile.route);
          expect(method, 'PATCH');
          expect(body, {
            'first_name': 'Test',
            'last_name': 'Student',
            'display_name': 'Test Student',
          });
          patches++;
          return ok({
            'id': student,
            'username': 'fixture_google',
            'email': 'fixture@example.invalid',
            ...body!,
          });
        },
        account1: true,
        unifiedGoogle: true,
        acceptedLifecycle: operations,
      );
      final session = FixtureSessionController(
        repository: repo,
        clock: () => fixture.fixtureClock,
      );
      final learner = ConnectedLearner(
        accounts: repo,
        session: session,
        acceptedLifecycle: operations,
        isProfileOnlyAccount: repo.isGoogleProfileStudent,
        bootstrap: () async =>
            (await repo.send(AccountsEndpoints.bootstrap, empty)
                    as AccountsSuccess<BootstrapResponse>)
                .data,
      );
      addTearDown(learner.dispose);
      final bootstrap = await learner.bootstrap();
      final credentials =
          AccountsEndpoints.googleExchange.parseDecoded(
                status: 200,
                payload: ok(pair(student)).payload,
              )
              as AccountsSuccess<SessionPair>;
      final signedIn = await session.completeVerifiedSignIn(
        credentials.data,
        revision: session.externalSignInRevision!,
      );
      expect(signedIn, isNotNull);
      expect(learner.canReadProfile(bootstrap), isTrue);
      expect(
        learner.canManageAccount(AccountLifecycle.profile, bootstrap),
        isTrue,
      );
      expect(
        learner.canManageAccount(AccountLifecycle.passwordChange, bootstrap),
        isFalse,
      );
      expect(
        learner.canManageAccount(AccountLifecycle.accountDeletion, bootstrap),
        isFalse,
      );

      final request = ProfileUpdateRequest(
        firstName: 'Test',
        lastName: 'Student',
        displayName: 'Test Student',
      );
      expect(
        await session.updateProfile(request),
        isA<AccountsSuccess<ProfileResponse>>(),
      );
      expect(patches, 1);
      final restricted = await repo.send(
        AccountsEndpoints.changePassword,
        PasswordChangeRequest(
          previousPassword: 'fixture-previous',
          newPassword: 'fixture-replacement',
          passwordConfirmation: 'fixture-replacement',
        ),
        accessToken: credentials.data.accessToken,
      );
      expect(restricted.status, 403);
      final deletion = await repo.send(
        AccountsEndpoints.requestAccountDeletion,
        AccountDeletionRequest('fixture-password', 'DELETE'),
        accessToken: credentials.data.accessToken,
      );
      expect(deletion.status, 403);
      actor = 8995;
      expect((await session.updateProfile(request))?.status, 403);
      actor = student;
      googleEnabled = false;
      final inactive = await learner.bootstrap(retry: true);
      expect(learner.canReadProfile(inactive), isFalse);
      expect((await session.updateProfile(request))?.status, 403);
      profileEnabled = false;
      googleEnabled = true;
      final profileDisabled = await learner.bootstrap(retry: true);
      expect(
        learner.canManageAccount(AccountLifecycle.profile, profileDisabled),
        isFalse,
      );
      expect(patches, 1);
    },
  );

  test('Unified opt-in adds exactly seven anonymous Google routes', () {
    final routes = ControlledAccountsRepository.routesFor(
      {},
      unifiedGoogle: true,
    ).difference(ControlledAccountsRepository.authorizedRoutes);
    expect(routes.length, 7);
    for (final path in [
      '',
      '/challenge',
      '/link',
      '/register',
      '/cancel',
      '/continue',
      '/registration/options',
    ]) {
      final read = path.endsWith('options');
      expect(
        routes,
        contains((
          path: '$google$path',
          method: read ? 'GET' : 'POST',
          query: null,
          bearer: false,
          body: !read,
        )),
      );
    }
  });

  test(
    'Local account adapter requires opt-in and active bootstrap and rejects historical routes',
    () async {
      var active = false;
      Future<JsonResponse> probe(
        String method,
        Uri uri, {
        body,
        bearer,
        onResponse,
      }) async {
        expect(uri.path, AccountsEndpoints.bootstrap.route);
        return (
          status: 200,
          payload: jsonDecode(
            fixture.success({
              ...fixture.bootstrap,
              'features': {
                ...fixture.bootstrap['features'] as Map,
                'google_sign_in': active,
                'google_continuations': true,
              },
            }),
          ),
        );
      }

      for (final enabled in [false, true]) {
        final repo = ControlledAccountsRepository(
          probe,
          unifiedGoogle: enabled,
        );
        active = !enabled;
        await repo.send(AccountsEndpoints.bootstrap, empty);
        await expectLater(
          repo.send(AccountsEndpoints.googleSignedChallenge, empty),
          throwsArgumentError,
        );
        active = true;
        await repo.send(AccountsEndpoints.bootstrap, empty);
        await expectLater(
          repo.send(AccountsEndpoints.googleChallenge, empty),
          throwsArgumentError,
        );
        await expectLater(
          repo.send(
            AccountsEndpoints.googleSignedChallenge,
            empty,
            accessToken: 'a' * 64,
          ),
          throwsArgumentError,
        );
        expect(repo.validateIdentifier('jmc_google_link_test'), isNotNull);
      }
    },
  );

  test(
    'missing or non-boolean continuation flag never enables Google',
    () async {
      for (final flag in [null, false, 1, 'true']) {
        final lab = GoogleLab()..continuations = flag;
        await lab.boot();
        await expectLater(
          lab.repo.send(AccountsEndpoints.googleSignedChallenge, empty),
          throwsArgumentError,
        );
        expect(lab.calls, isEmpty);
      }
    },
  );
  test('local Google identities isolated across every pair path', () async {
    for (final id in [8983, 8985, 8986, 8988, 8993, 8995, 9100]) {
      final lab = GoogleLab();
      await lab.boot();
      expect(lab.repo.validateIdentifier('jmc_google_link_rahul'), isNotNull);
      expect(lab.repo.validateIdentifier('outside-lab@example.invalid'), isNotNull);
      lab.replies.addAll([
        ok(pair(id)),
        rejected(409, 'ACCOUNT_LINK_REQUIRED', prompt('link')),
        ok(pair(id)),
        rejected(409, 'REGISTRATION_REQUIRED', prompt('register')),
        ok({'status': 'registered', 'session': pair(id)}, 201),
        rejected(422, 'CONSENT_REQUIRED', prompt('login')),
        ok(pair(id)),
      ]);
      Future<GoogleAuthOutcome> exchange() =>
          lab.adapter.exchange(fixture.fixtureGoogleProof);
      expect(await exchange() is GoogleSessionIssued, id == 8995 || id == 9100);
      final link = await exchange() as GooglePrompt;
      expect(await link.submit(linkInput) is GoogleSessionIssued, id == 8995);
      final signup = await exchange() as GooglePrompt;
      expect(
        await signup.submit(signupInput) is GoogleSessionIssued,
        id == 9100,
      );
      final login = await exchange() as GooglePrompt;
      expect(
        await login.submit(loginInput) is GoogleSessionIssued,
        id == 9100 || id == 8995,
      );
    }
  });
  test('retired fixture cannot restore or rotate', () async {
    final lab = GoogleLab()
      ..replies.addAll([
        ok({'user': pair(8993)['user']}),
        ok(pair(8993, true)),
      ]);
    await lab.boot();
    expect(
      await lab.repo.send(AccountsEndpoints.me, empty, accessToken: 'a' * 64),
      isA<InvalidAccountsResponse>(),
    );
    expect(
      await lab.repo.send(
        AccountsEndpoints.refresh,
        RefreshRequest(refreshToken: 'b' * 64, expectedUserId: 8993),
      ),
      isA<InvalidAccountsResponse>(),
    );
  });
  for (final id in [8995, 9100]) {
    test(
      'same-owner session rotation for $id rejects account switch',
      () async {
        final lab = GoogleLab()..replies.add(ok(pair(id)));
        final issued = await lab.start() as GoogleSessionIssued;
        final session = FixtureSessionController(
          repository: lab.repo,
          clock: () => fixture.fixtureClock,
        );
        addTearDown(session.dispose);
        await session.completeVerifiedSignIn(
          issued.session,
          revision: session.externalSignInRevision!,
        );
        lab.handler = (path, body) async => path.endsWith('/me')
            ? rejected(401, 'SESSION_REVOKED')
            : ok(pair(id, true));
        expect((await session.verifyRotation()).previousRejected, true);
        lab.handler = (path, body) async => ok(pair(9101));
        expect((await session.verifyRotation()).rotated, false);
        expect(session.accountScope, isNull);
      },
    );
  }
  test(
    'HTTP 201 reaches registration decoder without relaxing default status handling',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        expect(request.headers.value('Authorization'), isNull);
        expect(request.headers.value('Cookie'), isNull);
        await request.drain<void>();
        request.response.statusCode = 201;
        request.response.write(
          jsonEncode(
            ok({'status': 'registered', 'session': pair()}, 201).payload,
          ),
        );
        await request.response.close();
      });
      final uri = Uri.http(
        '127.0.0.1:' + server.port.toString(),
        '$google/register',
      );
      const client = JsonClient();
      await expectLater(
        client.requestResponse('POST', uri, body: {}),
        throwsA(isA<JsonHttpException>()),
      );
      final result = await client.requestResponse(
        'POST',
        uri,
        body: {},
        successStatus: 201,
      );
      final decoded = AccountsEndpoints.googleRegister.parseDecoded(
        status: result.status,
        payload: result.payload,
      );
      expect(
        (decoded as AccountsSuccess<GoogleRegistrationResult>).data,
        isA<GoogleRegistered>(),
      );
    },
  );
  if (const bool.fromEnvironment('JMC_LOCAL_GOOGLE_PROBE')) {
    test(
      'Pinned LocalWP anonymous bootstrap, options and challenge only',
      () async {
        final pem = File(
          Platform.environment['APPDATA']! +
              r'\Local\run\router\nginx\certs\jmc-dev.local.crt',
        ).readAsStringSync();
        final bytes = base64Decode(
          pem
              .split('-----BEGIN CERTIFICATE-----')[1]
              .split('-----END CERTIFICATE-----')
              .first
              .replaceAll(RegExp(r'\s'), ''),
        );
        final transport = DebugLocalHttpsTransport(
          certificate: bytes,
          authorizedRoutes: ControlledAccountsRepository.routesFor(
            {},
            unifiedGoogle: true,
          ),
        );
        await transport.verifyHttps();
        final repo = ControlledAccountsRepository(
          transport.requestResponse,
          unifiedGoogle: true,
        );
        final boot =
            await repo.send(AccountsEndpoints.bootstrap, empty)
                as AccountsSuccess<BootstrapResponse>;
        expect(boot.data.supportsGoogleContinuations, isTrue);
        final login =
            await repo.send(AccountsEndpoints.loginOptions, empty)
                as AccountsSuccess<LoginOptions>;
        expect(login.data.fields, isEmpty);
        final options =
            await repo.send(AccountsEndpoints.googleRegistrationOptions, empty)
                as AccountsSuccess<GoogleRegistrationOptions>;
        expect(options.data.verificationRequired, isFalse);
        expect(options.data.consent.fields.single.required, isTrue);
        final challenge = await GoogleAccountsAdapter(repo).challenge();
        expect(challenge.nonce.length, 43);
        expect(challenge.expiresInSeconds, 300);
      },
    );
  }
}

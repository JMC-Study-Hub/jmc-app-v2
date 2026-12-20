import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_responses.dart';
import 'package:jmc_app_v2/features/accounts_local/controlled_accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_repository/fixture_accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/fixture_session_controller.dart';
import 'package:jmc_app_v2/features/auth/google_authentication.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;
import 'fixtures/google_continuations.dart';

const _channel = MethodChannel('jmc/google_credentials');
const _config = GoogleOAuthConfiguration.stakeholder;

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  final authentication = (
    provider: AndroidGoogleAccountProvider(
      serverClientId: _config.serverClientId,
    ),
  );
  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(_channel, null);
  });

  test('signed challenge rejects wrong nonce length, alphabet or expiry', () {
    for (final value in [
      {'nonce': 'a' * 42, 'expires_in': 300},
      {'nonce': 'a' * 43, 'expires_in': 299},
      {'nonce': 'a' * 43, 'expires_in': '300'},
      {'nonce': ('a' * 42) + '=', 'expires_in': 300},
    ]) {
      expect(
        AccountsEndpoints.googleSignedChallenge.parseDecoded(
          status: 200,
          payload: ok(value).payload,
        ),
        isA<InvalidAccountsResponse>(),
      );
    }
  });
  test(
    'registration login prompt retains student identity restriction across retry',
    () async {
      final lab = GoogleLab()
        ..replies.addAll([
          rejected(409, 'REGISTRATION_REQUIRED', prompt('register')),
          ok({
            'status': 'login_consent_required',
            'continuation': prompt('login', seed: 'f'),
          }, 201),
          rejected(422, 'CONSENT_REQUIRED', prompt('login', seed: '1')),
          ok(pair(8995)),
        ]);
      final first = await lab.start() as GooglePrompt;
      final consent = await first.submit(signupInput) as GooglePrompt;
      final retry = await consent.submit(loginInput) as GooglePrompt;
      expect(await retry.submit(loginInput), GoogleAuthStopped.unconfirmed);
      expect(lab.selections, 1);
    },
  );
  test(
    'unavailable registration options and malformed cancel never authorize a transition',
    () {
      final options = prompt('register')['options'] as Map<String, Object?>;
      expect(
        AccountsEndpoints.googleRegistrationOptions.parseDecoded(
          status: 200,
          payload: ok(options).payload,
        ),
        isA<AccountsSuccess<GoogleRegistrationOptions>>(),
      );
      expect(
        AccountsEndpoints.googleCancel.parseDecoded(
          status: 200,
          payload: ok({'cancelled': false}).payload,
        ),
        isA<InvalidAccountsResponse>(),
      );
      expect(
        AccountsEndpoints.googleExchange.parseDecoded(
          status: 200,
          payload: ok({
            ...pair(),
            'session_expires_at': '2027-01-02T09:00:00Z',
          }).payload,
        ),
        isA<AccountsSuccess<SessionPair>>(),
      );
    },
  );
  test('rate limit survives reopening login on the same adapter', () async {
    final lab = GoogleLab()..replies.add(rejected(429, 'RATE_LIMITED'));
    expect(await lab.start(), GoogleAuthStopped.rateLimited);
    lab.clock = const Duration(seconds: 299);
    expect(await lab.start(), GoogleAuthStopped.rateLimited);
    expect(lab.selections, 1);
    lab.clock = const Duration(seconds: 300);
    lab.replies.add(ok(pair()));
    expect(await lab.start(), isA<GoogleSessionIssued>());
    expect(lab.selections, 2);
  });
  test('one picker returns a linked pair', () async {
    final lab = GoogleLab()..replies.add(ok(pair()));
    expect(await lab.start(), isA<GoogleSessionIssued>());
    expect(lab.calls, ['/challenge', '']);
    expect(lab.selections, 1);
  });
  test(
    'anonymous registration sends edited names, current choices and no identity',
    () async {
      final lab = GoogleLab();
      lab.handler = (path, body) async {
        if (path == googlePath)
          return rejected(
            409,
            'REGISTRATION_REQUIRED',
            prompt(
              'register',
              names: {'first_name': 'Maya', 'last_name': 'Singh'},
            ),
          );
        expect(
          body!.keys,
          unorderedEquals([
            'first_name',
            'last_name',
            'consents',
            'consent_version',
            'continuation_token',
          ]),
        );
        expect(body['first_name'], 'Edited');
        expect(body['consents'], {nativeField: true});
        expect(body['consent_version'] == 'a' * 64, true);
        return ok({'status': 'registered', 'session': pair()}, 201);
      };
      final form = await lab.start() as GooglePrompt;
      expect([form.firstName, form.lastName], ['Maya', 'Singh']);
      final issued = await form.submit(signupInput) as GoogleSessionIssued;
      expect(issued.session.user.id, 9100);
      expect(await form.submit(signupInput), GoogleAuthStopped.unconfirmed);
      expect(lab.selections, 1);
      expect(lab.calls, ['/challenge', '', '/register']);
    },
  );
  test(
    'manual name fallback, no consent fields and pending Tutor verification',
    () async {
      final lab = GoogleLab();
      lab.handler = (path, body) async {
        if (path == googlePath)
          return rejected(
            409,
            'REGISTRATION_REQUIRED',
            prompt(
              'register',
              verification: true,
              label: null,
              names: {'first_name': '<tag>', 'last_name': 42},
            ),
          );
        expect(
          body!.keys,
          unorderedEquals(['continuation_token', 'first_name', 'last_name']),
        );
        return ok({'status': 'verification_required'}, 201);
      };
      final form = await lab.start() as GooglePrompt;
      expect(form.verificationRequired, true);
      expect(form.firstName + form.lastName, isEmpty);
      expect(
        await form.submit(const GoogleFormInput(firstName: 'A', lastName: 'B')),
        GoogleAuthStopped.verificationRequired,
      );
      expect(lab.selections, 1);
    },
  );
  test(
    'registration validation and consent renewal preserve edits, login starts clean',
    () async {
      final lab = GoogleLab()
        ..replies.addAll([
          rejected(409, 'REGISTRATION_REQUIRED', prompt('register')),
          rejected(422, 'VALIDATION_FAILED', prompt('register', seed: 'f')),
          rejected(422, 'CONSENT_REQUIRED', prompt('register', seed: '1')),
          ok({
            'status': 'login_consent_required',
            'continuation': prompt('login', seed: '2'),
          }, 201),
          rejected(422, 'CONSENT_REQUIRED', prompt('login', seed: '3')),
          ok(pair()),
        ]);
      var form = await lab.start() as GooglePrompt;
      expect(form.firstName, isEmpty);
      for (var i = 0; i < 2; i++) {
        form = await form.submit(signupInput) as GooglePrompt;
        expect(form.firstName, 'Edited');
        expect(form.lastName, 'Student');
      }
      form = await form.submit(signupInput) as GooglePrompt;
      expect(form.operation, GoogleOperation.login);
      expect(form.firstName, isEmpty);
      expect(form.options.fields.single.name, 'login_terms');
      form = await form.submit(loginInput) as GooglePrompt;
      expect(await form.submit(loginInput), isA<GoogleSessionIssued>());
      expect(lab.calls, [
        '/challenge',
        '',
        '/register',
        '/register',
        '/register',
        '/continue',
        '/continue',
      ]);
      expect(lab.selections, 1);
    },
  );
  test(
    'password retry uses rotated credential, no bearer or refresh',
    () async {
      final lab = GoogleLab();
      var sends = 0;
      lab.handler = (path, body) async {
        if (path == googlePath)
          return rejected(409, 'ACCOUNT_LINK_REQUIRED', prompt('link'));
        expect(path, '$googlePath/link');
        expect(
          body!.keys,
          unorderedEquals([
            'continuation_token',
            'password',
            'consents',
            'consent_version',
          ]),
        );
        expect(body['password'] == fixture.fixturePassword, true);
        expect(
          body['continuation_token'] == (sends == 0 ? 'e' : 'f') * 64,
          true,
        );
        return ++sends == 1
            ? rejected(401, 'INVALID_CREDENTIALS', prompt('link', seed: 'f'))
            : ok(pair(8995));
      };
      final first = await lab.start() as GooglePrompt;
      final next = await first.submit(linkInput) as GooglePrompt;
      expect(next.reason, AccountsErrorCode.invalidCredentials);
      expect(await first.submit(linkInput), GoogleAuthStopped.unconfirmed);
      expect(await next.submit(linkInput), isA<GoogleSessionIssued>());
      expect(lab.selections, 1);
      expect(sends, 2);
    },
  );
  test(
    'shorter original deadline wins across renewals and expiry prevents submit',
    () async {
      final lab = GoogleLab()
        ..replies.addAll([
          rejected(422, 'CONSENT_REQUIRED', prompt('login', ttl: 12)),
          rejected(422, 'CONSENT_REQUIRED', prompt('login', seed: 'f')),
        ]);
      final form = await lab.start() as GooglePrompt;
      lab.clock = const Duration(seconds: 10);
      final retry = await form.submit(loginInput) as GooglePrompt;
      expect(retry.remaining, const Duration(seconds: 2));
      lab.clock = const Duration(seconds: 12);
      expect(
        await retry.submit(loginInput),
        GoogleAuthStopped.continuationExpired,
      );
      expect(lab.calls, ['/challenge', '', '/continue']);
    },
  );
  test('cancel once without replay', () async {
    final lab = GoogleLab()
      ..replies.add(rejected(409, 'ACCOUNT_LINK_REQUIRED', prompt('link')));
    final form = await lab.start() as GooglePrompt;
    await form.cancel();
    await form.cancel();
    expect(await form.submit(linkInput), GoogleAuthStopped.unconfirmed);
    expect(lab.calls, ['/challenge', '', '/cancel']);
  });
  test(
    'malformed prompts, status mismatches and wrong operations fail closed',
    () async {
      for (final response in [
        rejected(409, 'REGISTRATION_REQUIRED'),
        rejected(422, 'ACCOUNT_LINK_REQUIRED', prompt('link')),
        rejected(409, 'ACCOUNT_LINK_REQUIRED', prompt('register')),
        rejected(409, 'REGISTRATION_REQUIRED', prompt('register', ttl: 0)),
        rejected(409, 'REGISTRATION_REQUIRED', prompt('register', ttl: 301)),
        rejected(409, 'REGISTRATION_REQUIRED', prompt('register', seed: 'A')),
        rejected(409, 'REGISTRATION_REQUIRED', {
          ...prompt('register'),
          'token': 'short',
        }),
        rejected(409, 'REGISTRATION_REQUIRED', {
          ...prompt('register'),
          'options': fixture.loginOptions,
        }),
        rejected(422, 'CONSENT_REQUIRED', prompt('link')),
        rejected(401, 'INVALID_CREDENTIALS', prompt('link')),
        rejected(409, 'GOOGLE_LINK_REQUIRED'),
      ]) {
        final lab = GoogleLab()..replies.add(response);
        expect(await lab.start(), GoogleAuthStopped.unconfirmed);
      }
    },
  );
  test(
    'renewal requires distinct, same-operation prompt and approved error',
    () async {
      for (final response in [
        rejected(401, 'INVALID_CREDENTIALS'),
        rejected(401, 'INVALID_CREDENTIALS', prompt('link')),
        rejected(401, 'INVALID_CREDENTIALS', prompt('login', seed: 'f')),
        rejected(422, 'VALIDATION_FAILED', prompt('link', seed: 'f')),
        rejected(409, 'ACCOUNT_LINK_REQUIRED', prompt('link', seed: 'f')),
        rejected(403, 'ACCESS_DENIED', prompt('link', seed: 'f')),
      ]) {
        final lab = GoogleLab()
          ..replies.addAll([
            rejected(409, 'ACCOUNT_LINK_REQUIRED', prompt('link')),
            response,
          ]);
        final form = await lab.start() as GooglePrompt;
        expect(await form.submit(linkInput), GoogleAuthStopped.unconfirmed);
      }
    },
  );
  test('nested session and registration envelopes are strict', () {
    for (final value in [
      {'status': 'registered'},
      {'status': 'login_consent_required', 'continuation': prompt('register')},
      {'status': 'verification_required', 'session': pair()},
      for (final bad in [
        {
          'user': {'id': 0, 'display_name': 'Synthetic'},
        },
        {
          'user': {'id': 9100},
        },
        {'access_token': 'A' * 64},
        {'refresh_token': 'a' * 64},
        {'token_type': 'bearer'},
        {'expires_in': 901},
        {'expires_in': 0},
        {'session_expires_at': 'bad'},
        {'extra': true},
      ])
        {
          'status': 'registered',
          'session': {...pair(), ...bad},
        },
    ]) {
      expect(
        AccountsEndpoints.googleRegister.parseDecoded(
          status: 201,
          payload: ok(value).payload,
        ),
        isA<InvalidAccountsResponse>(),
      );
    }
    expect(
      AccountsEndpoints.googleRegister.parseDecoded(
        status: 200,
        payload: ok({'status': 'registered', 'session': pair()}).payload,
      ),
      isA<InvalidAccountsResponse>(),
    );
  });
  test(
    'optional fields sent false, text-only skipped and invalid choices rejected',
    () {
      for (final textOnly in [false, true]) {
        final schema = (
          fields: [
            (
              name: 'terms',
              title: 'Terms',
              version: '1',
              html: 'Notice',
              required: false,
              textOnly: textOnly,
            ),
          ],
          consentVersion: 'a' * 64,
        );
        final value = GoogleContinuation(
          operation: GoogleOperation.login,
          token: 'a' * 64,
          expiresIn: 120,
          options: schema,
        );
        expect(
          GoogleContinueRequest(value, {}).toJson()['consents'],
          textOnly ? <String, bool>{} : {'terms': false},
        );
        expect(
          () => GoogleContinueRequest(value, {'other': true}),
          throwsArgumentError,
        );
        expect(
          () => GooglePasswordLinkRequest(value, password: 'x', choices: {}),
          throwsArgumentError,
        );
      }
      expect(validGoogleName('é' * 50), true);
      expect(validGoogleName('é' * 51), false);
    },
  );
  test('legal projection refuses unsafe or unusable notices', () async {
    for (final html in [
      '',
      '{terms_condition}',
      '&#123;privacy_policy&#125;',
      '<script>unsafe()</script>',
      '<form>Terms</form>',
      '<a href="javascript:test()">Terms</a>',
      '<a href="https://example.org/">Terms</a>',
      '<a href="https://jmc-dev.local:444/legal/">Terms</a>',
      '<a href="http://jmc-dev.local/legal/">Terms</a>',
      '<a href="https://jmc-dev.local/legal/" onclick="test()">Terms</a>',
      '<a href="https://jmc-dev.local/legal/"></a>',
      '<a href="https://jmc-dev.local/legal/">https://jmc-dev.local/legal/</a>',
    ]) {
      final lab = GoogleLab()
        ..replies.add(
          rejected(
            409,
            'REGISTRATION_REQUIRED',
            prompt('register', label: html),
          ),
        );
      expect(await lab.start(), GoogleAuthStopped.legalUnavailable);
    }
  });
  test(
    'completed registration, legal, review and uncertainty never auto-retry',
    () async {
      for (final (code, expected) in [
        (
          'REGISTRATION_SESSION_UNAVAILABLE',
          GoogleAuthStopped.registrationCompleted,
        ),
        ('REGISTRATION_INCOMPLETE', GoogleAuthStopped.reviewRequired),
        ('LEGAL_DESTINATION_UNAVAILABLE', GoogleAuthStopped.legalUnavailable),
        ('CONSENT_NOT_RECORDED', GoogleAuthStopped.reviewRequired),
        ('DEPENDENCY_UNAVAILABLE', GoogleAuthStopped.unconfirmed),
      ]) {
        final lab = GoogleLab()
          ..replies.addAll([
            rejected(409, 'REGISTRATION_REQUIRED', prompt('register')),
            rejected(503, code),
          ]);
        final form = await lab.start() as GooglePrompt;
        expect(await form.submit(signupInput), expected);
        expect(lab.calls, ['/challenge', '', '/register']);
      }
    },
  );
  test(
    'uncertain response and concurrent duplicate never replay a mutation',
    () async {
      final lab = GoogleLab()
        ..replies.add(
          rejected(409, 'REGISTRATION_REQUIRED', prompt('register')),
        );
      final form = await lab.start() as GooglePrompt;
      lab.handler = (path, body) async => throw TimeoutException('offline');
      final first = form.submit(signupInput);
      expect(await form.submit(signupInput), GoogleAuthStopped.unconfirmed);
      expect(await first, GoogleAuthStopped.unconfirmed);
      expect(lab.calls, ['/challenge', '', '/register']);
    },
  );

  test(
    'bearer link uses a fresh documented challenge and never replaces the user',
    () async {
      final repository = FixtureAccountsRepository(
        googleEnabled: true,
        googleIdentity: FixtureGoogleIdentity.unlinked,
      );
      final owner = FixtureSessionController(
        repository: repository,
        clock: () => fixture.fixtureClock,
      );
      addTearDown(owner.dispose);
      final adapter = GoogleAccountsAdapter(repository);
      final seen = <String>{};
      messenger.setMockMethodCallHandler(_channel, (call) async {
        expect(seen.add(call.arguments['nonce'] as String), isTrue);
        return fixture.fixtureGoogleProof;
      });
      Future<GoogleAuthOutcome?> link(String password) =>
          adapter.linkExistingAccount(
            session: owner,
            provider: authentication.provider,
            currentPassword: password,
            isCurrent: () => true,
          );
      expect(await link(fixture.fixturePassword), GoogleAuthStopped.denied);
      expect(seen, isEmpty);
      await owner.login(
        LoginRequest(
          identifier: fixture.fixtureIdentifier,
          password: fixture.fixturePassword,
        ),
      );
      final scope = owner.authorizationContext;
      expect(scope, isNotNull);
      expect(await link('wrong'), GoogleAuthStopped.denied);
      expect(await link(fixture.fixturePassword), GoogleAuthStopped.linked);
      expect(seen.length, 2);
      expect(owner.authorizationContext, scope);
    },
  );

  test('controlled LocalWP transport excludes every Google route', () {
    expect(
      ControlledAccountsRepository.authorizedRoutes.any(
        (route) => route.path.contains('/google'),
      ),
      isFalse,
    );
  });
}

import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:jmc_app_v2/shared/json_client.dart';

import 'fixtures/google_continuations.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_responses.dart';
import 'package:jmc_app_v2/features/accounts_local/controlled_accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/connected_learner.dart';
import 'package:jmc_app_v2/features/accounts_session/fixture_session_controller.dart';
import 'package:jmc_app_v2/features/auth/connected_login.dart';
import 'package:jmc_app_v2/features/auth/google_authentication.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;
import 'fixtures/ui_refinement_capture.dart';

final class _Picker implements GoogleAccountProvider {
  Future<String?> Function() pick = () async => fixture.fixtureGoogleProof;
  int calls = 0;
  final nonces = <String>[];

  @override
  Future<String?> selectAccount({required String nonce}) {
    calls++;
    nonces.add(nonce);
    return pick();
  }
}

final class _Storage implements SecureSessionStorage {
  StoredSession? saved;
  Completer<void>? pendingWrite;

  @override
  Future<StoredSession?> read(Uri apiOrigin) async => saved;

  @override
  Future<void> write(
    Uri apiOrigin,
    SessionPair session,
    DateTime accessExpiresAt,
  ) async {
    await pendingWrite?.future;
    saved = (session: session, accessExpiresAt: accessExpiresAt);
  }

  @override
  Future<void> remove(Uri apiOrigin) async => saved = null;
}

SessionPair _pair(int student, String letter) => SessionPair(
  accessToken: letter * 64,
  refreshToken: (letter == 'a' ? 'b' : 'd') * 64,
  tokenType: SessionTokenType.bearer,
  expiresIn: 900,
  sessionExpiresAt: fixture.fixtureClock.add(const Duration(days: 10)),
  user: AccountIdentity(id: student, displayName: 'Fixture learner'),
);

final class _Environment {
  _Environment({
    bool advertised = true,
    bool continuations = true,
    bool wired = true,
    bool password = true,
    Future<BootstrapResponse?> Function()? readBootstrap,
  }) {
    learner = ConnectedLearner(
      accounts: accounts,
      session: session,
      googleAuthentication: wired
          ? (
              provider: picker,
              challenge: () async => GoogleCredentialChallenge(
                'fixture_nonce_${++challenges}',
                300,
              ),
              exchange: (token) async {
                expect(token, fixture.fixtureGoogleProof);
                exchanges++;
                return exchange();
              },
            )
          : null,
      bootstrap:
          readBootstrap ??
          () async => (
            apiVersion: '1',
            features: {
              AccountsFeature.emailLogin: password,
              AccountsFeature.googleSignIn: advertised,
            },
            additionalFeatures: <String, bool>{
              'google_continuations': continuations,
            },
            registrationMode: RegistrationMode.website,
            registrationUrl: null,
            recoveryUrl: null,
          ),
    );
  }

  final picker = _Picker();
  final storage = _Storage();
  Future<GoogleAuthOutcome> Function() exchange = () async =>
      GoogleAuthStopped.denied;
  int exchanges = 0;
  int challenges = 0;
  final bearers = <String?>[];
  late final accounts = ControlledAccountsRepository((
    method,
    uri, {
    body,
    bearer,
    onResponse,
  }) async {
    final Map<String, Object?> data;
    switch (uri.pathSegments.last) {
      case 'options':
        data = fixture.loginOptions;
      case 'me':
        bearers.add(bearer);
        data = {
          'user': {
            'id': storage.saved!.session.user.id,
            'display_name': 'Verified fixture learner',
          },
        };
      case 'logout':
        bearers.add(bearer);
        data = fixture.revoked;
      default:
        throw StateError('Unexpected fixture route');
    }
    return (status: 200, payload: jsonDecode(fixture.success(data)));
  });
  late final session = FixtureSessionController(
    repository: accounts,
    clock: () => fixture.fixtureClock,
    persistence: (storage: storage, origin: Uri.https('jmc-dev.local')),
  );
  late final ConnectedLearner learner;
}

final _google = find.byKey(const ValueKey('google-sign-in'));

Future<void> _open(WidgetTester tester, _Environment env) async {
  addTearDown(env.learner.dispose);
  await tester.binding.setSurfaceSize(const Size(410, 850));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final theme = await refinementTheme(tester);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      debugShowCheckedModeBanner: false,
      builder: (_, child) => refinementCapture(child!),
      home: Scaffold(
        body: Builder(
          builder: (context) => ListenableBuilder(
            listenable: env.session,
            builder: (_, _) => env.session.authorizationContext == null
                ? FilledButton(
                    onPressed: () => openConnectedLogin(context, env.learner),
                    child: const Text('Sign in to My Learning'),
                  )
                : const Text('My Learning for the authorized learner'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Sign in to My Learning'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'rechecks unavailable bootstrap when login returns to foreground',
    (tester) async {
      var requests = 0;
      final env = _Environment(
        readBootstrap: () async {
          if (++requests == 1) return null;
          return (
            apiVersion: '1',
            features: {AccountsFeature.googleSignIn: true},
            additionalFeatures: {'google_continuations': true},
            registrationMode: RegistrationMode.website,
            registrationUrl: null,
            recoveryUrl: null,
          );
        },
      );
      await _open(tester, env);
      expect(
        find.textContaining('Could not check sign-in availability'),
        findsOneWidget,
      );
      expect(_google, findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(requests, 2);
      expect(_google, findsOneWidget);
    },
  );

  void expectReleased(WidgetTester tester, _Environment env) {
    expect(find.bySemanticsLabel('Signing in with Google'), findsNothing);
    expect(tester.widget<TextButton>(_google).onPressed, isNotNull);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Sign in'))
          .onPressed,
      isNotNull,
    );
    expect(env.storage.saved, isNull);
    expect(env.session.authorizationContext, isNull);
  }

  Future<(_Environment, GoogleLab)> begin(
    WidgetTester tester,
    JsonResponse response,
  ) async {
    final env = _Environment();
    final lab = GoogleLab()..replies.add(response);
    await lab.boot();
    env.exchange = () => lab.adapter.exchange(fixture.fixtureGoogleProof);
    await _open(tester, env);
    await tester.tap(_google);
    await tester.pumpAndSettle();
    return (env, lab);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  final signup = find.text('Create account');
  final requiredBox = find.byKey(const ValueKey(nativeField));
  final loginBox = find.byKey(const ValueKey('login_terms'));
  final firstName = find.widgetWithText(TextField, 'First name');
  final lastName = find.widgetWithText(TextField, 'Last name');
  final password = find.widgetWithText(TextField, 'JMC password');
  JsonResponse registerPrompt({int ttl = 300}) => rejected(
    409,
    'REGISTRATION_REQUIRED',
    prompt(
      'register',
      ttl: ttl,
      names: {'first_name': 'Maya', 'last_name': 'Singh'},
    ),
  );
  testWidgets(
    'registration edits survive retry and direct pair opens learning after one picker',
    (tester) async {
      final (env, lab) = await begin(tester, registerPrompt());
      lab.replies.addAll([
        rejected(422, 'VALIDATION_FAILED', prompt('register', seed: 'f')),
        ok({'status': 'registered', 'session': pair()}, 201),
      ]);
      expect(tester.widget<TextField>(firstName).controller!.text, 'Maya');
      expect(tester.widget<TextField>(lastName).controller!.text, 'Singh');
      await captureRefinement(tester, 'google3-registration');
      await tester.enterText(firstName, 'é' * 51);
      await tap(tester, requiredBox);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Create account'),
            )
            .onPressed,
        isNull,
      );
      await tester.enterText(firstName, 'Edited');
      await tester.pump();
      await tap(tester, signup);
      expect(tester.widget<TextField>(firstName).controller!.text, 'Edited');
      expect(tester.widget<Checkbox>(requiredBox).value, false);
      await tap(tester, requiredBox);
      await tap(tester, signup);
      expect(env.storage.saved!.session.user.id, 9100);
      expect(env.picker.calls, 1);
      expect(
        find.text('My Learning for the authorized learner'),
        findsOneWidget,
      );
    },
  );
  testWidgets(
    'separate login consent after registration is initially unchecked',
    (tester) async {
      final (env, lab) = await begin(tester, registerPrompt());
      lab.replies.addAll([
        ok({
          'status': 'login_consent_required',
          'continuation': prompt('login', seed: 'f'),
        }, 201),
        ok(pair()),
      ]);
      await tap(tester, requiredBox);
      await tap(tester, signup);
      expect(tester.widget<Checkbox>(loginBox).value, false);
      expect(env.storage.saved, isNull);
      await captureRefinement(tester, 'google3-consent');
      await tap(tester, loginBox);
      await tap(tester, find.text('Accept and continue'));
      expect(env.storage.saved!.session.user.id, 9100);
      expect(env.picker.calls, 1);
      expect(lab.calls, ['', '/register', '/continue']);
    },
  );
  testWidgets(
    'password is cleared on retry, consent requires explicit confirmation and one picker',
    (tester) async {
      final (env, lab) = await begin(
        tester,
        rejected(409, 'ACCOUNT_LINK_REQUIRED', prompt('link')),
      );
      lab.replies.addAll([
        rejected(401, 'INVALID_CREDENTIALS', prompt('link', seed: 'f')),
        ok(pair(8995)),
      ]);
      expect(tester.widget<TextField>(password).obscureText, true);
      await captureRefinement(tester, 'google3-link');
      for (var i = 0; i < 2; i++) {
        expect(tester.widget<TextField>(password).controller!.text, isEmpty);
        expect(tester.widget<Checkbox>(loginBox).value, false);
        await tester.enterText(password, fixture.fixturePassword);
        await tap(tester, loginBox);
        await tap(tester, find.text('Link and sign in'));
      }
      expect(env.storage.saved!.session.user.id, 8995);
      expect(env.picker.calls, 1);
      expect(lab.calls, ['', '/link', '/link']);
    },
  );
  testWidgets(
    'clickable native labels send only the projected URI and cancellation spends the prompt',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      const channel = MethodChannel('jmc/local_legal');
      final destinations = <Object?>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'openLegal');
        destinations.add(call.arguments);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final (env, lab) = await begin(tester, registerPrompt());
      expect(find.textContaining('https://', findRichText: true), findsNothing);
      for (final label in ['Terms and Conditions', 'Privacy Policy']) {
        await tester.tapOnText(find.textRange.ofSubstring(label));
        await tester.pumpAndSettle();
      }
      expect(destinations, [
        'https://jmc-dev.local/legal/a/',
        'https://jmc-dev.local/legal/b/',
      ]);
      await tap(tester, find.text('Cancel'));
      expect(lab.calls, ['', '/cancel']);
      expectReleased(tester, env);
    },
  );
  testWidgets(
    'small-screen manual signup can scroll to consent and native verification remains signed out',
    (tester) async {
      final (env, lab) = await begin(
        tester,
        rejected(
          409,
          'REGISTRATION_REQUIRED',
          prompt('register', verification: true),
        ),
      );
      lab.replies.add(ok({'status': 'verification_required'}, 201));
      await tester.binding.setSurfaceSize(const Size(320, 450));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(firstName).controller!.text, isEmpty);
      await tester.enterText(firstName, 'Maya');
      await tester.enterText(lastName, 'Singh');
      await tap(tester, requiredBox);
      await tap(tester, signup);
      expectReleased(tester, env);
      expect(find.textContaining('Tutor email'), findsOneWidget);
      expect(env.picker.calls, 1);
    },
  );
  testWidgets('prompt expiry dismisses UI, releases locks and never submits', (
    tester,
  ) async {
    final (env, lab) = await begin(tester, registerPrompt(ttl: 5));
    lab.clock = const Duration(seconds: 6);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(find.textContaining('has expired'), findsOneWidget);
    expectReleased(tester, env);
    expect(lab.calls, ['']);
  });
  testWidgets('account change dismisses and cancels an unused continuation', (
    tester,
  ) async {
    final (env, lab) = await begin(tester, registerPrompt());
    await env.session.signOut();
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(lab.calls, ['', '/cancel']);
    expectReleased(tester, env);
  });
  testWidgets('late completed registration ignored after bounded wait', (
    tester,
  ) async {
    final (env, lab) = await begin(tester, registerPrompt());
    final delayed = Completer<JsonResponse>();
    lab.handler = (_, _) => delayed.future;
    await tap(tester, requiredBox);
    await tester.tap(signup);
    await tester.pump();
    await tester.pump(const Duration(seconds: 36));
    await tester.pumpAndSettle();
    expectReleased(tester, env);
    delayed.complete(ok({'status': 'registered', 'session': pair()}, 201));
    await tester.pumpAndSettle();
    expectReleased(tester, env);
    expect(lab.calls, ['', '/register']);
  });
  testWidgets(
    'missing legal destination blocks registration with a plain-language message',
    (tester) async {
      final (env, _) = await begin(
        tester,
        rejected(503, 'LEGAL_DESTINATION_UNAVAILABLE'),
      );
      expect(
        find.textContaining('legal information is unavailable'),
        findsOneWidget,
      );
      expectReleased(tester, env);
    },
  );
  testWidgets('rate limit blocks repeat sign-in for five minutes', (
    tester,
  ) async {
    final (env, lab) = await begin(tester, rejected(429, 'RATE_LIMITED'));
    expect(tester.widget<TextButton>(_google).onPressed, isNull);
    await tester.pump(const Duration(seconds: 301));
    expectReleased(tester, env);
    expect(lab.calls, ['']);
  });

  testWidgets(
    'interruption: missing picker result expires and late proof cannot register',
    (tester) async {
      final env = _Environment();
      final pending = Completer<String?>();
      env.picker.pick = () => pending.future;
      await _open(tester, env);
      await tester.tap(_google);
      await tester.pump();
      await tester.pump(const Duration(seconds: 241));
      await tester.pumpAndSettle();
      expectReleased(tester, env);
      expect(find.textContaining('was interrupted'), findsOneWidget);
      pending.complete(fixture.fixtureGoogleProof);
      await tester.pumpAndSettle();
      expect(env.exchanges, 0);
      env.picker.pick = () async => fixture.fixtureGoogleProof;
      final lab = GoogleLab()..replies.add(registerPrompt());
      await lab.boot();
      env.exchange = () => lab.adapter.exchange(fixture.fixtureGoogleProof);
      await tester.tap(_google);
      await tester.pumpAndSettle();
      expect(env.picker.nonces.toSet(), hasLength(2));
      expect(find.text('Create your student account'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expectReleased(tester, env);
    },
  );

  testWidgets(
    'interruption: lost exchange releases UI and ignores late success',
    (tester) async {
      final env = _Environment();
      final pending = Completer<GoogleAuthOutcome>();
      env.exchange = () => pending.future;
      await _open(tester, env);
      await tester.tap(_google);
      await tester.pump();
      await tester.pump(const Duration(seconds: 36));
      await tester.pumpAndSettle();
      expectReleased(tester, env);
      expect(find.textContaining('could not be confirmed'), findsOneWidget);
      pending.complete(GoogleSessionIssued(_pair(9100, 'a')));
      await tester.pumpAndSettle();
      expectReleased(tester, env);
      expect(env.exchanges, 1);
    },
  );

  testWidgets(
    'interruption: delayed secure write cannot publish or retain a stale session',
    (tester) async {
      final env = _Environment();
      env.storage.pendingWrite = Completer<void>();
      env.exchange = () async => GoogleSessionIssued(_pair(9100, 'a'));
      await _open(tester, env);
      await tester.tap(_google);
      await tester.pump();
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expectReleased(tester, env);
      env.storage.pendingWrite!.complete();
      await tester.pumpAndSettle();
      expectReleased(tester, env);
    },
  );

  testWidgets(
    'mocked Google sign-in uses the existing bearer session and returns to learning',
    (tester) async {
      final env = _Environment();
      final selection = Completer<String?>();
      env.picker.pick = () => selection.future;
      env.exchange = () async => GoogleSessionIssued(_pair(9100, 'a'));
      await _open(tester, env);
      final artwork = tester.widget<Image>(
        find.descendant(of: _google, matching: find.byType(Image)),
      );
      expect(artwork.semanticLabel, 'Sign in with Google');
      await tester.runAsync(
        () => precacheImage(artwork.image, tester.element(_google)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Show password'));
      await tester.pump();
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Password'))
            .obscureText,
        isFalse,
      );
      await tester.tap(find.byTooltip('Hide password'));
      await tester.pump();

      await tester.tap(_google);
      await tester.tap(_google);
      await tester.pump();
      expect(find.bySemanticsLabel('Signing in with Google'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Sign in'))
            .onPressed,
        isNull,
      );
      expect(env.picker.calls, 1);
      expect(env.exchanges, 0);
      expect(env.challenges, 1);
      expect(env.session.authorizationContext, isNull);
      selection.complete(fixture.fixtureGoogleProof);
      await tester.pumpAndSettle();
      expect(env.exchanges, 1);
      expect(
        find.text('My Learning for the authorized learner'),
        findsOneWidget,
      );
      expect(env.storage.saved!.session.user.id, 9100);
      expect(
        env.storage.saved!.session.accessToken,
        _pair(9100, 'a').accessToken,
      );
      await env.session.currentUser();
      expect(env.bearers.single, _pair(9100, 'a').accessToken);
      final firstScope = env.session.accountScope;
      await env.session.signOut();
      await tester.pumpAndSettle();
      expect(env.storage.saved, isNull);
      expect(find.text('My Learning for the authorized learner'), findsNothing);
      expect(find.text('Sign in to My Learning'), findsOneWidget);
      env.picker.pick = () async => fixture.fixtureGoogleProof;
      env.exchange = () async => GoogleSessionIssued(_pair(9101, 'c'));
      await tester.tap(find.text('Sign in to My Learning'));
      await tester.pumpAndSettle();
      await tester.tap(_google);
      await tester.pumpAndSettle();
      expect(env.session.accountScope, isNot(firstScope));
      await env.session.currentUser();
      expect(env.bearers, [
        _pair(9100, 'a').accessToken,
        _pair(9100, 'a').accessToken,
        _pair(9101, 'c').accessToken,
      ]);
    },
  );

  testWidgets(
    'Google cancellation, provider failure and account conflict leave the user signed out',
    (tester) async {
      final env = _Environment();
      await _open(tester, env);
      env.picker.pick = () async => null;
      await tester.tap(_google);
      await tester.pumpAndSettle();
      expect(find.text('Google sign-in was cancelled.'), findsOneWidget);
      expect(env.exchanges, 0);
      env.picker.pick = () async => throw const GoogleAccountUnavailable();
      await tester.tap(_google);
      await tester.pumpAndSettle();
      expect(find.textContaining('Check your connection'), findsOneWidget);
      expect(env.exchanges, 0);
      env.picker.pick = () async => fixture.fixtureGoogleProof;
      env.exchange = () async => GoogleAuthStopped.conflict;
      await tester.tap(_google);
      await tester.pumpAndSettle();
      expect(find.textContaining('could not be linked'), findsOneWidget);
      expect(env.storage.saved, isNull);
      expect(env.session.authorizationContext, isNull);
      env.exchange = () async => GoogleAuthStopped.denied;
      await tester.tap(_google);
      await tester.pumpAndSettle();
      expect(find.textContaining('was not approved'), findsOneWidget);
      env.exchange = () async => GoogleAuthStopped.verificationRequired;
      await tester.tap(_google);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Follow the account verification'),
        findsOneWidget,
      );
      env.exchange = () async => GoogleAuthStopped.challengeRejected;
      await tester.tap(_google);
      await tester.pumpAndSettle();
      expect(find.textContaining('Start a new sign-in'), findsOneWidget);
      expect(env.picker.nonces.toSet(), hasLength(env.challenges));
      expect(env.storage.saved, isNull);
      expect(env.session.accountScope, isNull);
    },
  );

  testWidgets(
    'Google is hidden without the advertised capability or accepted adapter',
    (tester) async {
      for (final env in [
        _Environment(advertised: false),
        _Environment(continuations: false),
        _Environment(wired: false),
      ]) {
        await _open(tester, env);
        expect(_google, findsNothing);
        expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
  );

  testWidgets('late Google outcome cannot replace a newer session', (
    tester,
  ) async {
    final env = _Environment();
    final pending = Completer<GoogleAuthOutcome>();
    env.exchange = () => pending.future;
    await _open(tester, env);
    await tester.tap(_google);
    await tester.pump();
    await env.session.signOut();
    final revision = env.session.externalSignInRevision!;
    await env.session.completeVerifiedSignIn(
      _pair(9101, 'c'),
      revision: revision,
    );
    pending.complete(GoogleSessionIssued(_pair(9100, 'a')));
    await tester.pumpAndSettle();
    expect(env.session.presentation.identity!.id, 9101);
    expect(env.storage.saved!.session.user.id, 9101);
  });

  test(
    'verified Google-only capability restores an existing JMC bearer session',
    () async {
      final env = _Environment(password: false);
      addTearDown(env.learner.dispose);
      final pair = _pair(9100, 'a');
      env.storage.saved = (
        session: pair,
        accessExpiresAt: fixture.fixtureClock.add(const Duration(minutes: 15)),
      );
      await env.learner.restoreSession();
      expect(env.session.authorizationContext, isNotNull);
      expect(env.picker.calls, 0);
      expect(env.bearers, [pair.accessToken]);
    },
  );
}

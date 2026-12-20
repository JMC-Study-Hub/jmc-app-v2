import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/account_lifecycle.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_responses.dart';
import 'package:jmc_app_v2/features/accounts_repository/accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/android_secure_session_storage.dart';
import 'package:jmc_app_v2/features/accounts_session/connected_learner.dart';
import 'package:jmc_app_v2/features/accounts_session/fixture_session_controller.dart';
import 'package:jmc_app_v2/features/auth/connected_login.dart';
import 'package:jmc_app_v2/features/auth/google_authentication.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/main.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;

final _local = Uri.parse('https://jmc-dev.local');
final _staging = Uri.parse('https://review.example.org');
final _pair =
    (AccountsEndpoints.login.parse(
              status: 200,
              json: fixture.success(fixture.session()),
            )
            as AccountsSuccess<SessionPair>)
        .data;

Future<bool> _authorized() async => true;

final class _Storage implements SecureSessionStorage {
  final slots = <Uri, StoredSession>{};
  bool failRead = false;
  bool failWrite = false;
  bool failRemove = false;
  Completer<void>? holdWrite;

  @override
  Future<StoredSession?> read(Uri apiOrigin) async {
    if (failRead) throw PlatformException(code: 'unavailable');
    return slots[apiOrigin];
  }

  @override
  Future<void> write(
    Uri apiOrigin,
    SessionPair session,
    DateTime accessExpiresAt,
  ) async {
    if (holdWrite case final gate?) await gate.future;
    if (failWrite) throw PlatformException(code: 'unavailable');
    slots[apiOrigin] = (session: session, accessExpiresAt: accessExpiresAt);
  }

  @override
  Future<void> remove(Uri apiOrigin) async {
    if (failRemove) throw PlatformException(code: 'unavailable');
    slots.remove(apiOrigin);
  }
}

typedef _Reply = ({int status, String json});
_Reply _success(Map<String, Object?> data) =>
    (status: 200, json: fixture.success(data));
_Reply _failure(AccountsErrorCode error) =>
    (status: error.httpStatus, json: fixture.jmcError(error.wireName));

final class _Accounts implements AccountsRepository {
  final calls = <String>[];
  late Future<_Reply> Function(
    String route,
    String? bearer,
    AccountsRequest request,
  )
  respond = (route, bearer, request) async => switch (route) {
    final path when path == AccountsEndpoints.login.route => _success(
      fixture.session(),
    ),
    final path when path == AccountsEndpoints.me.route => _success(
      fixture.currentUser,
    ),
    final path when path == AccountsEndpoints.refresh.route => _success(
      fixture.session(rotated: true),
    ),
    _ => _success(fixture.revoked),
  };

  @override
  Future<AccountsResult<Response>>
  send<Request extends AccountsRequest, Response>(
    AccountsEndpoint<Request, Response> endpoint,
    Request request, {
    String? accessToken,
  }) async {
    calls.add(endpoint.route);
    final reply = await respond(endpoint.route, accessToken, request);
    return endpoint.parse(status: reply.status, json: reply.json);
  }
}

final class _Harness {
  final storage = _Storage();
  final accounts = _Accounts();
  DateTime now = fixture.fixtureClock;

  Future<void> save({DateTime? accessExpiresAt}) => storage.write(
    _local,
    _pair,
    accessExpiresAt ?? now.add(const Duration(minutes: 15)),
  );

  FixtureSessionController controller({Uri? origin}) {
    final result = FixtureSessionController(
      repository: accounts,
      clock: () => now,
      persistence: (storage: storage, origin: origin ?? _local),
    );
    addTearDown(result.dispose);
    return result;
  }

  Future<void> login(FixtureSessionController controller) => controller.login(
    LoginRequest(
      identifier: fixture.fixtureIdentifier,
      password: fixture.fixturePassword,
    ),
  );
}

void main() {
  test(
    'restoration validates current user before any authenticated access',
    () async {
      final harness = _Harness();
      final first = harness.controller();
      await harness.login(first);
      expect(harness.storage.slots[_local]?.session.user.id, _pair.user.id);
      final restarted = harness.controller();
      final pending = Completer<_Reply>();
      final called = Completer<void>();
      harness.accounts.respond = (route, bearer, _) {
        expect(route, AccountsEndpoints.me.route);
        expect(bearer, _pair.accessToken);
        called.complete();
        return pending.future;
      };
      final restore = restarted.restore(authorize: _authorized);
      expect(restarted.restore(authorize: _authorized), same(restore));
      await called.future;
      expect(restarted.presentation.identity, isNull);
      expect(restarted.accountScope, isNull);
      expect(
        await restarted.readWithSession<Object?>(
          (_) async => fail('Unverified bearer dispatched'),
        ),
        isNull,
      );
      pending.complete(
        _success({
          'user': {'id': _pair.user.id, 'display_name': 'Verified learner'},
        }),
      );
      await restore;
      expect(restarted.presentation.identity?.displayName, 'Verified learner');
      expect(harness.accounts.calls, [
        AccountsEndpoints.login.route,
        AccountsEndpoints.me.route,
      ]);
    },
  );

  for (final knownExpired in [false, true]) {
    test(
      'restore rotates and verifies once (known expired: $knownExpired)',
      () async {
        final harness = _Harness();
        await harness.save(accessExpiresAt: knownExpired ? harness.now : null);
        final restarted = harness.controller();
        final rotated = fixture.session(rotated: true);
        harness.accounts.respond = (route, bearer, request) async {
          if (route == AccountsEndpoints.refresh.route) {
            expect(
              (request as RefreshRequest).refreshToken,
              _pair.refreshToken,
            );
            return _success(rotated);
          }
          return bearer == _pair.accessToken
              ? _failure(AccountsErrorCode.tokenExpired)
              : _success(fixture.currentUser);
        };
        await restarted.restore(authorize: _authorized);
        expect(harness.accounts.calls, [
          if (!knownExpired) AccountsEndpoints.me.route,
          AccountsEndpoints.refresh.route,
          AccountsEndpoints.me.route,
        ]);
        expect(
          harness.storage.slots[_local]?.session.refreshToken,
          rotated['refresh_token'],
        );
        expect(
          restarted.presentation.status,
          FixtureSessionStatus.authenticated,
        );
      },
    );
  }

  test(
    'absolute expiry removes the slot without dispatching credentials',
    () async {
      final harness = _Harness();
      await harness.save();
      harness.now = _pair.sessionExpiresAt;
      final restarted = harness.controller();
      await restarted.restore(
        authorize: () async => fail('Expired session contacted backend'),
      );
      expect(harness.accounts.calls, isEmpty);
      expect(restarted.presentation.status, FixtureSessionStatus.expired);
      expect(harness.storage.slots, isEmpty);
    },
  );

  test(
    'unavailable bootstrap and temporary failures leave the session recoverable',
    () async {
      final harness = _Harness();
      await harness.save(accessExpiresAt: harness.now);
      final restarted = harness.controller();
      await restarted.restore(authorize: () async => false);
      expect(harness.accounts.calls, isEmpty);
      expect(restarted.presentation.identity, isNull);
      final rotated = fixture.session(rotated: true);
      harness.accounts.respond = (route, _, _) async {
        if (route == AccountsEndpoints.refresh.route) return _success(rotated);
        throw const AccountsFixtureOffline();
      };
      await restarted.restore(authorize: _authorized);
      expect(restarted.restorationPending, isTrue);
      expect(restarted.presentation.identity, isNull);
      expect(
        harness.storage.slots[_local]?.session.accessToken,
        rotated['access_token'],
      );
      harness.accounts.respond = (route, bearer, _) async {
        expect(route, AccountsEndpoints.me.route);
        expect(bearer, rotated['access_token']);
        return _success(fixture.currentUser);
      };
      await restarted.restore(authorize: _authorized);
      expect(restarted.restorationPending, isFalse);
      expect(restarted.presentation.status, FixtureSessionStatus.authenticated);
    },
  );

  test(
    'revocation and mismatched restored identity discard saved credentials',
    () async {
      for (final response in [
        _failure(AccountsErrorCode.sessionRevoked),
        _success({
          'user': {'id': 202, 'display_name': 'Other learner'},
        }),
      ]) {
        final harness = _Harness();
        await harness.save();
        harness.accounts.respond = (_, _, _) async => response;
        final restarted = harness.controller();
        await restarted.restore(authorize: _authorized);
        expect(restarted.presentation.identity, isNull);
        expect(harness.storage.slots, isEmpty);
      }
    },
  );

  test(
    'storage can fail closed on restore and degrade to in-memory login',
    () async {
      final harness = _Harness();
      await harness.save();
      harness.storage.failRead = true;
      final restarted = harness.controller();
      await restarted.restore(authorize: _authorized);
      expect(restarted.persistenceUnavailable, isTrue);
      expect(restarted.presentation.identity, isNull);
      expect(harness.accounts.calls, isEmpty);
      harness.storage.failRead = false;
      harness.storage.failWrite = true;
      await harness.login(restarted);
      expect(restarted.presentation.status, FixtureSessionStatus.authenticated);
      expect(restarted.persistenceUnavailable, isTrue);
      expect(harness.storage.slots, isEmpty);
    },
  );

  test('late verification cannot restore a replaced account', () async {
    final harness = _Harness();
    await harness.save();
    final restarted = harness.controller();
    final pending = Completer<_Reply>();
    final called = Completer<void>();
    harness.accounts.respond = (route, _, _) {
      if (route == AccountsEndpoints.me.route) {
        called.complete();
        return pending.future;
      }
      return Future.value(
        _success({
          ...fixture.session(rotated: true),
          'user': {'id': 202, 'display_name': 'Other learner'},
        }),
      );
    };
    final restore = restarted.restore(authorize: _authorized);
    await called.future;
    await harness.login(restarted);
    pending.complete(_success(fixture.currentUser));
    await restore;
    expect(restarted.presentation.identity?.id, 202);
    expect(harness.storage.slots[_local]?.session.user.id, 202);
  });

  test(
    'rotation storage is serialized with logout and cannot resurrect a session',
    () async {
      final harness = _Harness();
      final session = harness.controller();
      await harness.login(session);
      final started = Completer<void>();
      harness.accounts.respond = (route, bearer, _) async {
        if (route == AccountsEndpoints.me.route)
          return _failure(AccountsErrorCode.tokenExpired);
        if (route == AccountsEndpoints.refresh.route) {
          started.complete();
          return _success(fixture.session(rotated: true));
        }
        throw const AccountsFixtureOffline();
      };
      final write = Completer<void>();
      harness.storage.holdWrite = write;
      final read = session.currentUser();
      await started.future;
      await Future<void>.delayed(Duration.zero);
      final signOut = session.signOut(all: true);
      expect(session.presentation.identity, isNull);
      write.complete();
      await signOut;
      await read;
      expect(harness.storage.slots, isEmpty);
      expect(harness.accounts.calls.last, AccountsEndpoints.logoutAll.route);
    },
  );

  test(
    'logout is origin-specific and removes the local pair during an outage',
    () async {
      final harness = _Harness();
      await harness.save();
      final remote = harness.controller(origin: _staging);
      await remote.restore(
        authorize: () async => fail('Another origin was contacted'),
      );
      expect(remote.presentation.identity, isNull);
      await harness.login(remote);
      final local = harness.controller();
      await local.restore(authorize: _authorized);
      harness.accounts.respond = (_, _, _) async =>
          throw const AccountsFixtureOffline();
      await local.signOut();
      expect(harness.accounts.calls.last, AccountsEndpoints.logout.route);
      expect(local.presentation.identity, isNull);
      expect(harness.storage.slots.keys, [_staging]);
    },
  );

  test(
    'returning from native password reset clears credentials on Accounts revocation',
    () async {
      final harness = _Harness();
      final session = FixtureSessionController(
        repository: harness.accounts,
        clock: () => harness.now,
        persistence: (storage: harness.storage, origin: _local),
      );
      final learner = ConnectedLearner(
        accounts: harness.accounts,
        session: session,
        acceptedLifecycle: const {AccountLifecycle.passwordRecovery},
        bootstrap: () async => null,
      );
      addTearDown(learner.dispose);
      await harness.login(session);
      harness.accounts.respond = (path, bearer, _) async {
        expect(path, AccountsEndpoints.me.route);
        expect(bearer, _pair.accessToken);
        return _failure(AccountsErrorCode.sessionRevoked);
      };
      await learner.revalidateOnResume();
      expect(session.presentation.status, FixtureSessionStatus.revoked);
      expect(session.accountScope, isNull);
      expect(harness.storage.slots, isEmpty);
      final restarted = harness.controller();
      await restarted.restore(
        authorize: () async => fail('Revoked credentials survived reset'),
      );
      expect(restarted.presentation.identity, isNull);
    },
  );

  test(
    'production foreground retains valid credentials and coordinates required expiry recovery',
    () async {
      final harness = _Harness();
      final session = FixtureSessionController(
        repository: harness.accounts,
        clock: () => harness.now,
        persistence: (storage: harness.storage, origin: _local),
        coordinateProductionSession: true,
      );
      final learner = ConnectedLearner(
        accounts: harness.accounts,
        session: session,
        productionAccounts: true,
        clock: () => harness.now,
        bootstrap: () async => throw StateError('No routine bootstrap request'),
      );
      addTearDown(learner.dispose);
      await harness.login(session);
      final initial = session.authorizationContext;
      for (final seconds in [1, 3, 130]) {
        harness.now = harness.now.add(Duration(seconds: seconds));
        await learner.revalidateOnResume();
        expect(session.authorizationContext, initial);
      }
      expect(harness.accounts.calls, [AccountsEndpoints.login.route]);

      harness.now = fixture.fixtureClock.add(const Duration(seconds: 901));
      final refreshStarted = Completer<void>();
      final pending = Completer<_Reply>();
      final fresh = fixture.session(rotated: true);
      harness.accounts.respond = (route, bearer, _) async {
        if (route == AccountsEndpoints.refresh.route) {
          refreshStarted.complete();
          return pending.future;
        }
        expect(route, AccountsEndpoints.me.route);
        expect(bearer, fresh['access_token']);
        return _success(fixture.currentUser);
      };
      final resumed = learner.revalidateOnResume();
      await refreshStarted.future;
      expect(session.authorizationContext, isNull);
      final duplicate = learner.revalidateOnResume();
      final read = session.readWithSession<bool>((token) async {
        expect(token, fresh['access_token']);
        return const AccountsSuccess(200, 'fixture', true);
      });
      pending.complete(_success(fresh));
      await Future.wait([resumed, duplicate]);
      expect(await read, isA<AccountsSuccess<bool>>());
      expect(session.authorizationContext?.scope, initial?.scope);
      expect(
        harness.accounts.calls.where(
          (call) => call == AccountsEndpoints.refresh.route,
        ),
        hasLength(1),
      );
      expect(
        harness.accounts.calls.where(
          (call) => call == AccountsEndpoints.me.route,
        ),
        hasLength(1),
      );
      expect(
        harness.storage.slots[_local]?.session.accessToken,
        fresh['access_token'],
      );
      expect(
        harness.storage.slots[_local]?.session.sessionExpiresAt,
        _pair.sessionExpiresAt,
      );

      // A definitive server response, rather than a lifecycle transition,
      // invalidates the currently established credentials.
      harness.accounts.respond = (_, _, _) async =>
          _failure(AccountsErrorCode.sessionRevoked);
      await session.currentUser();
      expect(session.authorizationContext, isNull);
      expect(session.presentation.status, FixtureSessionStatus.revoked);
      await learner.revalidateOnResume();
      expect(harness.storage.slots, isEmpty);
      expect(
        harness.accounts.calls.where(
          (call) => call == AccountsEndpoints.refresh.route,
        ),
        hasLength(1),
      );
    },
  );

  test(
    'failed local cleanup leaves no in-memory authentication and is recoverable',
    () async {
      final harness = _Harness();
      final session = harness.controller();
      await harness.login(session);
      harness.storage.failRemove = true;
      await session.signOut();
      expect(session.presentation.identity, isNull);
      expect(session.persistenceUnavailable, isTrue);
      final afterLogout = harness.accounts.calls.length;
      await harness.login(session);
      expect(session.presentation.identity, isNull);
      expect(harness.accounts.calls, hasLength(afterLogout));
      harness.storage.failRemove = false;
      await session.signOut();
      expect(session.persistenceUnavailable, isFalse);
      expect(harness.storage.slots, isEmpty);
    },
  );

  testWidgets(
    'startup keeps the catalogue accessible while Accounts is unavailable',
    (tester) async {
      final harness = _Harness();
      await harness.save();
      final session = FixtureSessionController(
        repository: harness.accounts,
        clock: () => harness.now,
        persistence: (storage: harness.storage, origin: _local),
      );
      final learner = ConnectedLearner(
        accounts: harness.accounts,
        session: session,
        bootstrap: () async => null,
      );
      await tester.pumpWidget(
        JmcApp.guestDemo(
          repository: const FixtureCourseRepository(),
          connectedLearner: learner,
        ),
      );
      await tester.pumpAndSettle();
      expect(harness.accounts.calls, isEmpty);
      expect(session.presentation.identity, isNull);
      await tester.tap(find.widgetWithText(NavigationDestination, 'Courses'));
      await tester.pumpAndSettle();
      expect(
        find.text(FixtureCourseRepository.snapshot.courses.first.title),
        findsWidgets,
      );
      await tester.tap(find.widgetWithText(NavigationDestination, 'Account'));
      await tester.pumpAndSettle();
      expect(find.text('Retry saved sign-in'), findsOneWidget);
      expect(find.text('Clear saved sign-in'), findsOneWidget);
      expect(harness.storage.slots, hasLength(1));
      await tester.tap(find.text('Clear saved sign-in'));
      await tester.pumpAndSettle();
      expect(harness.storage.slots, isEmpty);
      expect(find.text('Retry saved sign-in'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'production Login retries an unavailable startup bootstrap and reuses readiness after logout',
    () async {
      final harness = _Harness();
      final session = FixtureSessionController(
        repository: harness.accounts,
        clock: () => harness.now,
      );
      var checks = 0;
      final verified =
          (AccountsEndpoints.bootstrap.parse(
                    status: 200,
                    json: fixture.success(fixture.bootstrap),
                  )
                  as AccountsSuccess<BootstrapResponse>)
              .data;
      final learner = ConnectedLearner(
        accounts: harness.accounts,
        session: session,
        productionAccounts: true,
        clock: () => harness.now,
        bootstrap: () async => ++checks == 1 ? null : verified,
      );
      addTearDown(learner.dispose);
      expect(await learner.bootstrapForLogin(), verified);
      await harness.login(session);
      await session.signOut();
      expect(await learner.bootstrapForLogin(), verified);
      expect(checks, 2);
    },
  );

  testWidgets(
    'production Login keeps fields visible and gates submit during restore',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final harness = _Harness();
      await harness.save();
      final session = FixtureSessionController(
        repository: harness.accounts,
        clock: () => harness.now,
        persistence: (storage: harness.storage, origin: _local),
        coordinateProductionSession: true,
      );
      final readiness = Completer<BootstrapResponse?>();
      final learner = ConnectedLearner(
        accounts: harness.accounts,
        session: session,
        productionAccounts: true,
        bootstrap: () => readiness.future,
        googleAuthentication: (
          provider: AndroidGoogleAccountProvider(serverClientId: 'fixture'),
          challenge: () async => throw StateError('Google must remain blocked'),
          exchange: (_) async => GoogleAuthStopped.unavailable,
        ),
      );
      final restore = learner.restoreSession();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => openConnectedLogin(context, learner),
                child: const Text('Open Login'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Login'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(2));
      expect(find.text('Welcome Back!'), findsOneWidget);
      final google = find.byKey(const ValueKey('google-sign-in'));
      expect(
        tester.getTopLeft(google).dy,
        greaterThan(tester.getBottomLeft(fields.last).dy),
      );
      expect(tester.widget<TextButton>(google).onPressed, isNull);
      expect(find.text('Restoring your session…'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Sign in'))
            .onPressed,
        isNull,
      );
      readiness.complete(
        (AccountsEndpoints.bootstrap.parse(
                  status: 200,
                  json: fixture.success(fixture.bootstrap),
                )
                as AccountsSuccess<BootstrapResponse>)
            .data,
      );
      await tester.pumpAndSettle();
      await restore;
      expect(find.text('Open Login'), findsOneWidget);
      expect(session.authorizationContext, isNotNull);
      expect(
        harness.accounts.calls,
        isNot(contains(AccountsEndpoints.login.route)),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      learner.dispose();
    },
  );

  testWidgets('production Login accepts typing while capability checks run', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(430, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final harness = _Harness();
    final session = FixtureSessionController(
      repository: harness.accounts,
      clock: () => harness.now,
    );
    final pending = Completer<BootstrapResponse?>();
    final verified =
        (AccountsEndpoints.bootstrap.parse(
                  status: 200,
                  json: fixture.success(fixture.bootstrap),
                )
                as AccountsSuccess<BootstrapResponse>)
            .data;
    var bootstrapChecks = 0;
    var optionsChecks = 0;
    harness.accounts.respond = (route, _, _) async {
      expect(route, AccountsEndpoints.loginOptions.route);
      return ++optionsChecks == 1
          ? (status: 503, json: '{}')
          : _success(fixture.loginOptions);
    };
    final learner = ConnectedLearner(
      accounts: harness.accounts,
      session: session,
      productionAccounts: true,
      bootstrap: () async => switch (++bootstrapChecks) {
        1 => pending.future,
        2 => null,
        _ => verified,
      },
    );
    addTearDown(learner.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => openConnectedLogin(context, learner),
              child: const Text('Open Login'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open Login'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final fields = find.byType(TextField);
    final signIn = find.widgetWithText(FilledButton, 'Sign in');
    await tester.enterText(fields.first, fixture.fixtureIdentifier);
    expect(find.text('Checking sign-in requirements...'), findsOneWidget);
    expect(tester.widget<FilledButton>(signIn).onPressed, isNull);
    expect(optionsChecks, 0);
    pending.complete(null);
    await tester.pumpAndSettle();
    final checkAgain = find.text('Check again');
    await tester.ensureVisible(checkAgain);
    await tester.tap(checkAgain);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(signIn).onPressed, isNull);
    expect(
      tester.widget<TextField>(fields.first).controller!.text,
      fixture.fixtureIdentifier,
    );
    await tester.tap(find.text('Retry sign-in options'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(signIn).onPressed, isNotNull);
    expect(bootstrapChecks, 3);
    expect(optionsChecks, 2);
  });

  testWidgets('Android channel scopes credentials by environment and origin', (
    tester,
  ) async {
    const channel = MethodChannel('jmc/secure_session');
    final messenger = tester.binding.defaultBinaryMessenger;
    final slots = <(String, String), String>{};
    messenger.setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map;
      final slot = (args['environment'] as String, args['origin'] as String);
      switch (call.method) {
        case 'write':
          final payload = args['payload'] as String;
          expect(
            (jsonDecode(payload) as Map).keys,
            unorderedEquals([
              'version',
              'id',
              'access',
              'refresh',
              'expiresIn',
              'absoluteExpiry',
              'accessExpiry',
              if ((jsonDecode(payload) as Map)['refreshPending'] == true)
                'refreshPending',
            ]),
          );
          slots[slot] = payload;
        case 'read':
          return slots[slot];
        case 'remove':
          slots.remove(slot);
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const local = AndroidSecureSessionStorage(
      SecureSessionEnvironment.controlledLocal,
    );
    const remote = AndroidSecureSessionStorage(
      SecureSessionEnvironment.remoteAuthenticated,
    );
    await local.write(_local, _pair, _pair.sessionExpiresAt);
    expect(await remote.read(_local), isNull);
    expect(await local.read(_staging), isNull);
    final saved = await local.read(_local);
    expect(saved?.session.user.id, _pair.user.id);
    expect(saved?.session.accessToken, _pair.accessToken);
    expect(saved?.session.user.displayName, isEmpty);
    await local.writeRefreshPending(_local, saved!);
    expect((await local.readRefreshState(_local)).refreshPending, isTrue);
    final accounts = _Accounts();
    final restarted = FixtureSessionController(
      repository: accounts,
      clock: () => _pair.sessionExpiresAt.subtract(const Duration(seconds: 1)),
      persistence: (storage: local, origin: _local),
      coordinateProductionSession: true,
    );
    addTearDown(restarted.dispose);
    await local.writeRefreshPending(_local, (
      session: saved.session,
      accessExpiresAt: _pair.sessionExpiresAt.subtract(
        const Duration(minutes: 1),
      ),
    ));
    await restarted.restore(authorize: _authorized);
    expect(restarted.restorationPending, isTrue);
    expect(restarted.authorizationContext, isNull);
    expect(accounts.calls, isEmpty);
    await local.write(_local, _pair, _pair.sessionExpiresAt);
    expect((await local.readRefreshState(_local)).refreshPending, isFalse);
    await local.remove(_local);
    expect(await local.read(_local), isNull);
  });
}

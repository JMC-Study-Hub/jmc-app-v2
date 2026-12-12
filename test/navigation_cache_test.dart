import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_responses.dart';
import 'package:jmc_app_v2/features/accounts_local/controlled_accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/connected_learner.dart';
import 'package:jmc_app_v2/features/accounts_session/fixture_session_controller.dart';
import 'package:jmc_app_v2/features/courses_repository/session_courses_repository.dart';
import 'package:jmc_app_v2/shared/json_client.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;

JsonResponse _ok(Map<String, Object?> data) =>
    (status: 200, payload: jsonDecode(fixture.success(data)));

JsonResponse _outage() => (
  status: 503,
  payload: jsonDecode(fixture.jmcError('DEPENDENCY_UNAVAILABLE')),
);

JsonResponse _listing(String title) => _ok({
  'items': [
    {
      'id': 26539,
      'title': title,
      'slug': 'fixture',
      'thumbnail_url': null,
      'categories': <Object?>[],
      'tags': <Object?>[],
      'pricing': null,
    },
  ],
  'pagination': {
    'page': 1,
    'per_page': 20,
    'total_items': 1,
    'total_pages': 1,
    'counts_are_candidates': true,
  },
});

Future<void> _login(
  FixtureSessionController session, [
  String identifier = 'jmc_test_student_01',
]) => session.login(
  LoginRequest(identifier: identifier, password: fixture.fixturePassword),
);

void main() {
  late FixtureSessionController session;
  late ControlledAccountsRepository accounts;
  late DateTime clock;
  late bool identityDown;
  late int calls;

  setUp(() async {
    clock = fixture.fixtureClock;
    identityDown = false;
    calls = 0;
    accounts = ControlledAccountsRepository((
      _,
      uri, {
      bearer,
      body,
      onResponse,
    }) async {
      if (uri.path == AccountsEndpoints.logout.route)
        return _ok({'revoked': true});
      if (uri.path == AccountsEndpoints.me.route) {
        return identityDown
            ? _outage()
            : _ok({
                'user': {'id': 8983, 'display_name': 'Fixture account'},
              });
      }
      return _ok({
        ...fixture.session(),
        'user': {
          'id': approvedLocalStudents[body?['identifier']],
          'display_name': 'Fixture account',
        },
      });
    });
    session = FixtureSessionController(
      repository: accounts,
      clock: () => clock,
    );
    await _login(session);
  });

  tearDown(() => session.dispose());

  SessionCoursesRepository repository(
    Future<JsonResponse> Function(Uri) respond, {
    String host = 'jmc-dev.local',
  }) {
    final result = SessionCoursesRepository(
      session: session,
      origin: Uri.https(host),
      clock: () => clock,
      request: (_, uri, {bearer, body, onResponse}) {
        expect(uri.host, host);
        expect(bearer, fixture.session()['access_token']);
        calls++;
        return respond(uri);
      },
    );
    addTearDown(result.dispose);
    return result;
  }

  test(
    'fresh learning pages are shared and only a successful authorized revalidation is kept',
    () async {
      var wire = Completer<JsonResponse>();
      final courses = repository((_) => wire.future);
      final first = courses.learning(force: false);
      expect(courses.learning(force: false), same(first));
      wire.complete(_listing('Account one'));
      await first;
      await courses.learning(force: false);
      expect(calls, 1);
      expect(courses.cachedLearning(1)?.items.single.title, 'Account one');

      clock = clock.add(SessionCoursesRepository.learningFreshness);
      wire = Completer<JsonResponse>();
      final background = courses.learning(force: false);
      expect(courses.cachedLearning(1)?.items.single.title, 'Account one');
      expect(courses.learning(force: true), same(background));
      wire.complete(_outage());
      expect((await background)?.status, 503);
      expect(courses.cachedLearning(1), isNull);
      expect(session.accountScope, isNotNull);
      expect(calls, 2);
    },
  );

  test(
    'same account and resource on different origins have isolated caches',
    () async {
      final local = repository((_) async => _listing('Local course'));
      final remote = repository(
        (_) async => _listing('Remote course'),
        host: 'review.example.com',
      );
      await Future.wait([local.learning(), remote.learning()]);
      expect(local.cachedLearning(1)?.items.single.title, 'Local course');
      expect(remote.cachedLearning(1)?.items.single.title, 'Remote course');
      await session.signOut();
      expect(local.cachedLearning(1), isNull);
      expect(remote.cachedLearning(1), isNull);
    },
  );

  test(
    'identity outage hides retained content and a late result cannot authorize a replacement context',
    () async {
      var wire = Future.value(_listing('Original listing'));
      final courses = repository((_) => wire);
      await courses.learning();
      final late = Completer<JsonResponse>();
      wire = late.future;
      final old = courses.learning();

      identityDown = true;
      await session.currentUser();
      expect(session.authorizationSuspended, isTrue);
      expect(courses.cachedLearning(1), isNull);
      expect(await courses.learning(), isNull);
      expect(calls, 2);

      identityDown = false;
      await session.currentUser();
      wire = Future.value(_listing('Verified replacement'));
      await courses.learning();
      late.complete(_listing('Late protected listing'));
      expect(await old, isNull);
      expect(
        courses.cachedLearning(1)?.items.single.title,
        'Verified replacement',
      );

      await session.signOut();
      await _login(session, 'jmc_test_student_02');
      expect(courses.cachedLearning(1), isNull);
    },
  );

  test(
    'bootstrap shares one in-flight request and expiry revalidates it',
    () async {
      var reads = 0;
      final learner = ConnectedLearner(
        accounts: accounts,
        session: FixtureSessionController(
          repository: accounts,
          clock: () => clock,
        ),
        clock: () => clock,
        bootstrap: () async {
          reads++;
          final value = AccountsEndpoints.bootstrap.parseDecoded(
            status: 200,
            payload: _ok(fixture.bootstrap).payload,
          );
          return (value as AccountsSuccess<BootstrapResponse>).data;
        },
      );
      await Future.wait([
        learner.bootstrap(),
        learner.bootstrap(),
        learner.bootstrap(),
      ]);
      expect(reads, 1);
      await learner.bootstrap();
      expect(reads, 1);
      clock = clock.add(const Duration(minutes: 5));
      await learner.bootstrap();
      expect(reads, 2);
      learner.dispose();
    },
  );
}

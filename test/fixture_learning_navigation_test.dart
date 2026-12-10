import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_repository/accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_repository/fixture_accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/fixture_session_controller.dart';
import 'package:jmc_app_v2/features/catalogue/course_access_scenario.dart';
import 'package:jmc_app_v2/features/catalogue/course_contract_fixtures.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/features/courses_contract/course_fixture_adapter.dart';
import 'package:jmc_app_v2/features/courses_contract/course_requests.dart';
import 'package:jmc_app_v2/features/courses_repository/course_access_fixtures.dart';
import 'package:jmc_app_v2/features/courses_repository/fixture_courses_repository.dart';
import 'package:jmc_app_v2/features/learner/fixture_my_learning_content.dart';
import 'package:jmc_app_v2/main.dart';

import 'fixtures/accounts_contract_fixtures.dart' as accounts;

const _title = 'Algebra & Functions';
const _noAccess =
    'This sample account does not have access to the course curriculum.';
const _sessionExpired = 'Sign in again and reopen the fixture curriculum.';
const _emptyCurriculum = 'No curriculum items in this fixture.';

Widget _app([CourseAccessScenario? scenario]) => JmcApp(
  repository: const FixtureCourseRepository(),
  source: CatalogueSource.fixture,
  contractFixtures: courseContractFixtures,
  courseAccessScenario: scenario,
);

Future<void> _tab(WidgetTester tester, String title) async {
  await tester.tap(find.widgetWithText(NavigationDestination, title));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String text) async {
  final finder = find.text(text);
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

void _size(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(550, 1150);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

Future<void> _enrolFromHome(
  WidgetTester tester,
  CourseAccessScenario scenario,
) async {
  _size(tester);
  await tester.pumpWidget(_app(scenario));
  await _tap(tester, _title);
  await _tap(tester, 'Sign in for fixture access');
  await _tap(tester, 'Terms and conditions');
  await _tap(tester, 'Sign in');
  await _tap(tester, 'Continue to app');
  await _tap(tester, 'Simulate free enrolment');
}

final class _Gate {
  final arrived = Completer<void>();
  final release = Completer<void>();
}

class _CoursesProbe implements CoursesRepository {
  _CoursesProbe(this._delegate);

  final CoursesRepository _delegate;
  final List<CoursesFixtureKey> calls = [];
  final Map<CoursesFixtureKey, _Gate> gates = {};

  @override
  FixtureCoursePresentation? presentation(int courseId) =>
      _delegate.presentation(courseId);

  @override
  Future<CoursesResult<T>> send<T>(
    CoursesRequest<T> request, {
    FixtureCoursesActor? actor,
  }) async {
    final key = request.fixtureKey;
    calls.add(key);
    final gate = gates.remove(key);
    final result = await _delegate.send(request, actor: actor);
    if (gate != null) {
      gate.arrived.complete();
      await gate.release.future;
    }
    return result;
  }
}

class _AccountsSwitch implements AccountsRepository {
  final _fixture = FixtureAccountsRepository();
  bool other = false;

  @override
  Future<AccountsResult<Response>>
  send<Request extends AccountsRequest, Response>(
    AccountsEndpoint<Request, Response> endpoint,
    Request request, {
    String? accessToken,
  }) {
    if (other && endpoint == AccountsEndpoints.login) {
      return Future.value(
        endpoint.parse(
          status: 200,
          json: accounts.success({
            ...accounts.session(),
            'user': {'id': 102, 'display_name': 'Second sample user'},
          }),
        ),
      );
    }
    return _fixture.send(endpoint, request, accessToken: accessToken);
  }
}

Future<FixtureSessionController> _session([
  AccountsRepository? repository,
]) async {
  final result = FixtureSessionController(
    repository: repository ?? FixtureAccountsRepository(),
    clock: () => accounts.fixtureClock,
  );
  addTearDown(result.dispose);
  await _login(result);
  return result;
}

Future<void> _login(FixtureSessionController session) => session.login(
  LoginRequest(
    identifier: accounts.fixtureIdentifier,
    password: accounts.fixturePassword,
  ),
);

Widget _learning(
  FixtureSessionController session,
  CoursesRepository repository,
) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: FixtureMyLearningContent(
        active: true,
        session: session,
        repository: repository,
        onSignIn: () {},
        onBrowseCourses: () {},
      ),
    ),
  ),
);

Map<String, Object?> _card(int id, String title) => {
  'id': id,
  'title': title,
  'slug': 'fixture-$id',
  'thumbnail_url': null,
  'categories': <Object?>[],
  'tags': <Object?>[],
  'pricing': null,
};

CoursesFixtureResponse _listing({
  int page = 1,
  int total = 2,
  int totalPages = 1,
  List<Map<String, Object?>> items = const [],
}) => CoursesFixtureResponse.success({
  'items': items,
  'pagination': {
    'page': page,
    'per_page': 20,
    'total_items': total,
    'total_pages': totalPages,
    'counts_are_candidates': true,
  },
});

final _learningKey = CoursesRequests.learning().fixtureKey;
final _entitlementKey = CoursesRequests.entitlement(101).fixtureKey;
final _curriculumKey = CoursesRequests.curriculum(101).fixtureKey;

CoursesFixtureResponse _entitlement(bool entitled, [String? reason]) =>
    CoursesFixtureResponse.success({
      'course_id': 101,
      'entitled': entitled,
      'reason': reason,
    });

CoursesFixtureResponse _curriculum(
  int courseId, {
  List<Map<String, Object?>> items = const [],
}) => CoursesFixtureResponse.success({
  'course_id': courseId,
  'items': items,
  'next_lesson_id': null,
  'resume_strategy': 'first_incomplete_accessible',
  'progress_percent': 100,
});

FixtureCoursesRepository _repository(
  Map<CoursesFixtureKey, CoursesFixtureResponse?> first, {
  Map<CoursesFixtureKey, CoursesFixtureResponse?>? second,
}) => FixtureCoursesRepository(
  courses: {101: FixtureCoursePresentation(), 102: FixtureCoursePresentation()},
  learners: {
    101: FixtureLearnerPlan(responses: first),
    if (second != null) 102: FixtureLearnerPlan(responses: second),
  },
);

void main() {
  testWidgets(
    'The connected demo resumes from Home and My Learning and confirms both completion stages',
    (tester) async {
      await _enrolFromHome(tester, CourseAccessScenario.demo);
      await _back(tester);
      final homeResume = find.widgetWithText(FilledButton, 'Continue Learning');
      await tester.ensureVisible(homeResume);
      await tester.tap(homeResume);
      await tester.pumpAndSettle();
      expect(find.text('Synthetic protected reading.'), findsOneWidget);
      await _back(tester);
      await _tab(tester, 'My Learning');
      await _tap(tester, 'Continue Learning');
      expect(find.text('Synthetic protected reading.'), findsOneWidget);
      await _tap(tester, 'Simulate Mark Complete');
      expect(
        find.text('Simulated lesson completion acknowledged.'),
        findsOneWidget,
      );
      expect(find.text('Sample completion: complete'), findsOneWidget);
      expect(find.text('Simulate Mark Complete'), findsNothing);
      await _back(tester);
      final resume = find.widgetWithText(FilledButton, 'Continue Learning');
      expect(tester.widget<FilledButton>(resume).onPressed, isNull);
      await _tap(tester, _title);
      expect(find.text('Sample progress 100%'), findsOneWidget);
      await _tap(tester, 'Learning progress');
      expect(
        find.text('Eligible for simulated course completion.'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Course completion and certificate eligibility are unverified.',
        ),
        findsOneWidget,
      );
      await _tap(tester, 'Simulate course completion');
      expect(find.text('Fixture course completion confirmed.'), findsOneWidget);
      expect(find.text('Simulate course completion'), findsNothing);
    },
  );

  testWidgets(
    'Default guest My Learning remains unchanged and fixture mode is opt-in',
    (tester) async {
      await tester.pumpWidget(_app());
      await _tab(tester, 'My Learning');
      expect(
        find.text(
          'Sign in to view your courses. Sign-in is currently unavailable.',
        ),
        findsOneWidget,
      );
      expect(find.text('My Learning simulation'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(_app(CourseAccessScenario.demo));
      await _tab(tester, 'My Learning');
      expect(find.text('My Learning simulation'), findsOneWidget);
      expect(
        find.text('Sign in with a sample account to try My Learning.'),
        findsOneWidget,
      );
      expect(find.text(_title), findsNothing);
    },
  );

  testWidgets(
    'Enrolment connects Details and My Learning through both guarded curriculum entries',
    (tester) async {
      await _enrolFromHome(tester, CourseAccessScenario.demo);
      await _tap(tester, 'Start Learning');
      expect(
        find.widgetWithText(AppBar, 'Enrolled curriculum'),
        findsOneWidget,
      );
      expect(find.text(_title), findsOneWidget);
      expect(find.text('Sample progress 25%'), findsOneWidget);
      expect(find.text('Topic 11'), findsNWidgets(2));
      expect(find.text('Continue Learning'), findsNothing);
      expect(find.text('Mark complete'), findsNothing);
      await _back(tester);
      expect(find.widgetWithText(AppBar, 'Course details'), findsOneWidget);
      await _back(tester);
      expect(find.widgetWithText(AppBar, 'Home'), findsOneWidget);

      await _tab(tester, 'My Learning');
      expect(
        find.text('Courses on this page: 1. Total candidate records: 2.'),
        findsOneWidget,
      );
      expect(find.text('Sample progress 25%'), findsNothing);
      await _tap(tester, _title);
      expect(
        find.widgetWithText(AppBar, 'Enrolled curriculum'),
        findsOneWidget,
      );
      await _back(tester);
      expect(find.widgetWithText(AppBar, 'My Learning'), findsOneWidget);
      expect(find.text(_title), findsOneWidget);
    },
  );

  testWidgets(
    'Acknowledged enrolment without entitlement does not insert any cards',
    (tester) async {
      await _enrolFromHome(tester, CourseAccessScenario.acknowledgedDenied);
      expect(find.text('Start Learning'), findsNothing);
      await _back(tester);
      await _tab(tester, 'My Learning');
      expect(
        find.text('The fixture returned zero candidate records.'),
        findsOneWidget,
      );
      expect(find.text(_title), findsNothing);
    },
  );

  testWidgets(
    'Candidate pagination preserves empty filtered pages and requests only the requested page',
    (tester) async {
      final session = await _session();
      final pageTwo = CoursesRequests.learning(page: 2).fixtureKey;
      final repository = _CoursesProbe(
        _repository({
          _learningKey: _listing(
            total: 22,
            totalPages: 2,
            items: [_card(101, 'First sample')],
          ),
          pageTwo: _listing(page: 2, total: 22, totalPages: 2),
        }),
      );
      await tester.pumpWidget(_learning(session, repository));
      await tester.pumpAndSettle();
      expect(find.text('Candidate page 1 of 2'), findsOneWidget);
      expect(
        find.text('Courses on this page: 1. Total candidate records: 22.'),
        findsOneWidget,
      );
      await _tap(tester, 'Next page');
      expect(find.text('Candidate page 2 of 2'), findsOneWidget);
      expect(
        find.text(
          'No courses were returned on this page. Candidate records remain.',
        ),
        findsOneWidget,
      );
      expect(find.text('First sample'), findsNothing);
      await _tap(tester, 'Previous page');
      expect(find.text('First sample'), findsOneWidget);
      expect(
        repository.calls.where(
          (call) => call == _learningKey || call == pageTwo,
        ),
        [_learningKey, pageTwo, _learningKey],
      );
    },
  );

  for (final (response, expected) in <(CoursesFixtureResponse?, String)>[
    (null, 'The My Learning fixture is offline.'),
    (
      CoursesFixtureResponse.failure(503, 'DEPENDENCY_UNAVAILABLE'),
      'A My Learning fixture dependency is unavailable.',
    ),
    (
      const CoursesFixtureResponse(200, '{"success":true}'),
      'The My Learning fixture response could not be verified.',
    ),
  ]) {
    testWidgets(expected, (tester) async {
      final session = await _session();
      await tester.pumpWidget(
        _learning(session, _repository({_learningKey: response})),
      );
      await tester.pumpAndSettle();
      expect(find.text(expected), findsOneWidget);
      expect(find.text('Retry My Learning'), findsOneWidget);
      expect(find.textContaining('candidate records'), findsNothing);
    });
  }

  testWidgets(
    'A stale listed card cannot bypass an independent course entitlement check',
    (tester) async {
      final session = await _session();
      final repository = _CoursesProbe(
        _repository({
          _learningKey: _listing(items: [_card(101, 'Stale sample')]),
          _entitlementKey: _entitlement(false, 'ENROLLMENT_REQUIRED'),
          _curriculumKey: _curriculum(101),
        }),
      );
      await tester.pumpWidget(_learning(session, repository));
      await tester.pumpAndSettle();
      await _tap(tester, 'Stale sample');
      expect(find.text(_noAccess), findsOneWidget);
      expect(find.text(_emptyCurriculum), findsNothing);
      expect(repository.calls, [
        _learningKey,
        _entitlementKey,
        _entitlementKey,
      ]);
    },
  );

  testWidgets(
    'Enrolled curriculum preserves native order and independent item metadata',
    (tester) async {
      _size(tester);
      final session = await _session();
      await tester.pumpWidget(
        _learning(
          session,
          createCourseAccessFixture(dripMode: FixtureDripMode.unlockByDate),
        ),
      );
      await tester.pumpAndSettle();
      await _tap(tester, _title);
      final titles = <String>[
        'Introduction',
        'Communication elements',
        'Later reading',
        'Media presentation',
        'Sample quiz',
      ];
      final positions = <double>[];
      for (final title in titles) {
        final row = find.widgetWithText(ListTile, title);
        expect(
          tester.widget<ListTile>(row).onTap,
          {'Later reading', 'Sample quiz'}.contains(title) ? isNull : isNotNull,
        );
        positions.add(tester.getTopLeft(row).dy);
      }
      expect(positions, orderedEquals([...positions]..sort()));
      final locked = find.widgetWithText(ListTile, 'Later reading');
      expect(
        find.descendant(of: locked, matching: find.text('Content locked')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: locked, matching: find.text('Mobile available')),
        findsOneWidget,
      );
      final media = find.widgetWithText(ListTile, 'Media presentation');
      expect(
        find.descendant(of: media, matching: find.text('Mobile unavailable')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: media,
          matching: find.text('Sample access: accessible'),
        ),
        findsOneWidget,
      );
      expect(find.text('Completion unavailable'), findsOneWidget);
    },
  );

  testWidgets(
    'An unavailable item stays distinct from a course-wide dependency failure',
    (tester) async {
      _size(tester);
      final session = await _session();
      await tester.pumpWidget(
        _learning(
          session,
          createCourseAccessFixture(
            dripMode: FixtureDripMode.specificDays,
            dripOutcome: FixtureDripOutcome.dependencyUnavailable,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _tap(tester, _title);
      expect(find.text('Dependency unavailable'), findsOneWidget);
      expect(find.text('Sample progress 25%'), findsOneWidget);
      expect(
        find.text('A curriculum fixture dependency is unavailable.'),
        findsNothing,
      );
    },
  );

  for (final (response, expected) in [
    (_curriculum(101), _emptyCurriculum),
    (_curriculum(102), 'The fixture response was for a different course.'),
    (
      const CoursesFixtureResponse(200, '{"success":true}'),
      'The curriculum fixture response could not be verified.',
    ),
    (
      CoursesFixtureResponse.failure(503, 'DEPENDENCY_UNAVAILABLE'),
      'A curriculum fixture dependency is unavailable.',
    ),
  ]) {
    testWidgets(expected, (tester) async {
      final session = await _session();
      final repository = _repository({
        _learningKey: _listing(items: [_card(101, 'Sample')]),
        _entitlementKey: _entitlement(true),
        _curriculumKey: response,
      });
      await tester.pumpWidget(_learning(session, repository));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Continue Learning'),
            )
            .onPressed,
        isNull,
      );
      await _tap(tester, 'Sample');
      expect(find.text(expected), findsOneWidget);
      if (expected == _emptyCurriculum) {
        expect(find.text('Sample progress 100%'), findsOneWidget);
        expect(
          find.text(
            'Course completion and certificate eligibility are unverified.',
          ),
          findsOneWidget,
        );
      } else {
        expect(find.text(_emptyCurriculum), findsNothing);
        expect(find.textContaining('Sample progress'), findsNothing);
      }
    });
  }

  testWidgets('A delayed listing cannot restore cards after sign-out', (
    tester,
  ) async {
    final session = await _session();
    final repository = _CoursesProbe(createCourseAccessFixture());
    final gate = _Gate();
    repository.gates[_learningKey] = gate;
    await tester.pumpWidget(_learning(session, repository));
    await gate.arrived.future;
    await tester.pump();
    expect(find.text('Loading sample courses.'), findsOneWidget);
    await session.signOut();
    gate.release.complete();
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text(_title), findsNothing);
  });

  testWidgets(
    'An account switch invalidates a pending curriculum and replaces the listing',
    (tester) async {
      final accounts = _AccountsSwitch();
      final session = await _session(accounts);
      final repository = _CoursesProbe(
        _repository(
          {
            _learningKey: _listing(items: [_card(101, 'First account course')]),
            _entitlementKey: _entitlement(true),
            _curriculumKey: _curriculum(101),
          },
          second: {
            _learningKey: _listing(
              items: [_card(102, 'Second account course')],
            ),
          },
        ),
      );
      final gate = _Gate();
      await tester.pumpWidget(_learning(session, repository));
      await tester.pumpAndSettle();
      repository.gates[_curriculumKey] = gate;
      await tester.tap(find.text('First account course'));
      await tester.pump();
      await gate.arrived.future;
      accounts.other = true;
      await _login(session);
      gate.release.complete();
      await tester.pumpAndSettle();
      expect(find.text(_sessionExpired), findsOneWidget);
      expect(find.text(_emptyCurriculum), findsNothing);
      await _back(tester);
      expect(find.text('First account course'), findsNothing);
      expect(find.text('Second account course'), findsOneWidget);
    },
  );

  testWidgets(
    'Back and course switching cannot restore a delayed curriculum from the old route',
    (tester) async {
      final session = await _session();
      final repository = _CoursesProbe(
        _repository({
          _learningKey: _listing(
            items: [_card(101, 'First course'), _card(102, 'Second course')],
          ),
          _entitlementKey: _entitlement(true),
          _curriculumKey: _curriculum(101),
        }),
      );
      final gate = _Gate();
      await tester.pumpWidget(_learning(session, repository));
      await tester.pumpAndSettle();
      repository.gates[_curriculumKey] = gate;
      await tester.tap(find.text('First course'));
      await tester.pump();
      await gate.arrived.future;
      await _back(tester);
      await _tap(tester, 'Second course');
      gate.release.complete();
      await tester.pumpAndSettle();
      expect(find.text(_noAccess), findsOneWidget);
      expect(find.text('First course'), findsNothing);
      expect(find.text(_emptyCurriculum), findsNothing);
    },
  );
}

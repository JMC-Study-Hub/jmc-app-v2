import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_repository/accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_repository/fixture_accounts_repository.dart';
import 'package:jmc_app_v2/features/auth/auth_presentation.dart';
import 'package:jmc_app_v2/features/catalogue/course.dart';
import 'package:jmc_app_v2/features/catalogue/course_access_scenario.dart';
import 'package:jmc_app_v2/features/catalogue/course_contract_fixtures.dart';
import 'package:jmc_app_v2/features/catalogue/course_details_access.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/features/courses_contract/course_fixture_adapter.dart';
import 'package:jmc_app_v2/features/courses_contract/course_requests.dart';
import 'package:jmc_app_v2/features/courses_repository/fixture_courses_repository.dart';
import 'package:jmc_app_v2/main.dart';

import 'fixtures/accounts_contract_fixtures.dart' as accounts;

import 'fixtures/tab_header_finder.dart';

const _confirmed = 'Fixture enrolment confirmed for this course.';
const _enrol = 'Simulate free enrolment';
const _curriculum = 'Start Learning';
const _signIn = 'Sign in for fixture access';

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

Future<void> _tab(WidgetTester tester, String title) async {
  await tester.tap(find.widgetWithText(NavigationDestination, title));
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

Future<void> _openCourse(
  WidgetTester tester, {
  String title = 'Algebra & Functions',
}) async {
  await _tap(tester, title);
  expect(find.widgetWithText(AppBar, 'Course details'), findsOneWidget);
}

Future<void> _loginFromCourse(WidgetTester tester) async {
  await _tap(tester, _signIn);
  expect(find.widgetWithText(AppBar, 'Login'), findsOneWidget);
  await _tap(tester, 'Terms and conditions');
  await _tap(tester, 'Sign in');
  await _tap(tester, 'Continue to app');
  expect(find.widgetWithText(AppBar, 'Course details'), findsOneWidget);
}

Widget _app({
  CourseAccessScenario? scenario,
  AuthFixtureScenario? auth,
  CourseRepository repository = const FixtureCourseRepository(),
}) => JmcApp(
  source: CatalogueSource.fixture,
  repository: repository,
  contractFixtures: courseContractFixtures,
  authFixtureScenario: auth,
  courseAccessScenario: scenario,
);

void _availableCurriculum(WidgetTester tester) {
  final button = find.widgetWithText(OutlinedButton, _curriculum);
  expect(button, findsOneWidget);
  expect(tester.widget<OutlinedButton>(button).onPressed, isNotNull);
}

final class _OtherCatalogue implements CourseRepository {
  @override
  Future<CourseCatalogue> fetch() async => FixtureCourseRepository.snapshot;
}

final class _Gate {
  final arrived = Completer<void>();
  final release = Completer<void>();
}

final class _Probe implements CoursesRepository {
  _Probe(this.delegate);
  final CoursesRepository delegate;
  final calls = <CoursesFixtureKey>[];
  final gates = <CoursesOperation, _Gate>{};
  CoursesFixtureResponse? entitlementOverride;

  @override
  FixtureCoursePresentation? presentation(int courseId) =>
      delegate.presentation(courseId);

  @override
  Future<CoursesResult<T>> send<T>(
    CoursesRequest<T> request, {
    FixtureCoursesActor? actor,
  }) async {
    calls.add(request.fixtureKey);
    final gate = gates.remove(request.operation);
    final override = entitlementOverride;
    final result =
        override != null && request.operation == CoursesOperation.entitlement
        ? request.parse(override)
        : await delegate.send(request, actor: actor);
    if (gate != null) {
      gate.arrived.complete();
      await gate.release.future;
    }
    return result;
  }
}

final class _AccountsSwitch implements AccountsRepository {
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

FixtureAuthFlow _flow() {
  final flow = FixtureAuthFlow.withRepository(
    _AccountsSwitch(),
    clock: () => accounts.fixtureClock,
  );
  addTearDown(flow.dispose);
  return flow;
}

Future<void> _loginFixture(FixtureAuthFlow flow) => flow.session.login(
  LoginRequest(
    identifier: accounts.fixtureIdentifier,
    password: accounts.fixturePassword,
  ),
);

Widget _panel(
  FixtureAuthFlow auth,
  CoursesRepository repository, {
  int id = 101,
}) => MaterialApp(
  home: Scaffold(
    body: CourseDetailsAccess(
      courseId: id,
      courseTitle: 'Sample course',
      auth: auth,
      repository: repository,
    ),
  ),
);

void _size(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

void main() {
  testWidgets(
    'An explicit guest preview uses SCR-15 without granting access or completion',
    (tester) async {
      _size(tester, const Size(500, 1050));
      await tester.pumpWidget(_app(scenario: CourseAccessScenario.demo));
      await _openCourse(tester);
      expect(
        tester
            .widget<ListTile>(
              find.widgetWithText(ListTile, 'Reading an equation'),
            )
            .onTap,
        isNull,
      );
      await _tap(tester, 'Open fixture reading preview');
      expect(find.text('Synthetic preview reading.'), findsOneWidget);
      expect(find.text('Reading preview fixture'), findsOneWidget);
      expect(
        find.text('Completion is unavailable in this preview.'),
        findsOneWidget,
      );
      expect(find.text('Mark complete'), findsNothing);
      await _back(tester);
      expect(find.text('Sign in for fixture access'), findsOneWidget);
      expect(find.text('Start Learning'), findsNothing);
    },
  );

  testWidgets(
    'Public outline metadata alone does not offer a reading preview',
    (tester) async {
      _size(tester, const Size(500, 1050));
      await tester.pumpWidget(
        _app(scenario: CourseAccessScenario.unlockByDate),
      );
      await _openCourse(tester);
      expect(find.text('Preview access is unverified.'), findsOneWidget);
      expect(find.text('Open fixture reading preview'), findsNothing);
    },
  );

  testWidgets(
    'Ordinary guest Course Details keeps the public outline and no access controls',
    (tester) async {
      _size(tester, const Size(500, 1000));
      await tester.pumpWidget(_app(auth: AuthFixtureScenario.demo));
      await _openCourse(tester);
      expect(find.text('Course access simulation'), findsNothing);
      expect(find.text('Preview access is unverified.'), findsOneWidget);
      expect(
        tester
            .widget<ListTile>(
              find.widgetWithText(ListTile, 'Reading an equation'),
            )
            .onTap,
        isNull,
      );
      expect(find.text(_enrol), findsNothing);
    },
  );

  testWidgets(
    'Login from Home returns to the same course before enquiry and explicit enrolment',
    (tester) async {
      _size(tester, const Size(500, 1050));
      await tester.pumpWidget(_app(scenario: CourseAccessScenario.demo));
      await _openCourse(tester);
      expect(find.text('Course access simulation'), findsOneWidget);
      expect(find.text(_enrol), findsNothing);
      await _loginFromCourse(tester);
      expect(find.text('Algebra & Functions'), findsOneWidget);
      expect(
        find.text('This sample account is not enrolled in the course.'),
        findsOneWidget,
      );
      expect(find.text(_confirmed), findsNothing);
      await _tap(tester, _enrol);
      expect(find.text('Simulated enrolment acknowledged.'), findsOneWidget);
      expect(find.text(_confirmed), findsOneWidget);
      _availableCurriculum(tester);
      expect(
        tester
            .widget<ListTile>(
              find.widgetWithText(ListTile, 'Reading an equation'),
            )
            .onTap,
        isNull,
      );

      await _back(tester);
      expect(findTabHeader('Home'), findsOneWidget);
      await _tab(tester, 'Courses');
      await _openCourse(tester);
      expect(find.text(_confirmed), findsOneWidget);
      await _back(tester);
      expect(find.byType(TextFormField), findsOneWidget);
      await _openCourse(tester, title: 'Introduction to Biology');
      expect(find.text('Course access simulation'), findsNothing);
    },
  );

  testWidgets(
    'Login from Courses confirms the selected fixture and Back restores search',
    (tester) async {
      _size(tester, const Size(500, 1000));
      await tester.pumpWidget(_app(scenario: CourseAccessScenario.entitled));
      await _tab(tester, 'Courses');
      final search = find.byType(TextFormField);
      await tester.enterText(search, 'Algebra');
      await tester.pumpAndSettle();
      await _openCourse(tester);
      await _loginFromCourse(tester);
      expect(find.text(_confirmed), findsOneWidget);
      expect(find.text(_enrol), findsNothing);
      _availableCurriculum(tester);
      await _back(tester);
      expect(tester.widget<TextFormField>(search).controller?.text, 'Algebra');
    },
  );

  testWidgets(
    'A repository outside the built-in catalogue cannot attach synthetic entitlement',
    (tester) async {
      _size(tester, const Size(500, 1000));
      await tester.pumpWidget(
        _app(
          scenario: CourseAccessScenario.demo,
          repository: _OtherCatalogue(),
        ),
      );
      await _tab(tester, 'Courses');
      await _openCourse(tester);
      expect(find.text('Course access simulation'), findsNothing);
      expect(find.text(_signIn), findsNothing);
    },
  );

  for (final (scenario, message) in [
    (
      CourseAccessScenario.locked,
      'This course is locked or coming soon in the fixture.',
    ),
    (
      CourseAccessScenario.paidDenied,
      'Course entitlement could not be confirmed.',
    ),
    (
      CourseAccessScenario.unavailable,
      'A course access dependency is unavailable.',
    ),
    (CourseAccessScenario.offline, 'The course access fixture is offline.'),
    (
      CourseAccessScenario.malformed,
      'The fixture entitlement response could not be verified.',
    ),
  ]) {
    testWidgets(
      '${scenario.name} presents distinct unavailable or denied access',
      (tester) async {
        final auth = _flow();
        await _loginFixture(auth);
        await tester.pumpWidget(_panel(auth, scenario.createRepository()));
        await tester.pumpAndSettle();
        expect(find.text(message), findsOneWidget);
        expect(
          find.text('You can purchase this course on our website.'),
          scenario == CourseAccessScenario.paidDenied
              ? findsOneWidget
              : findsNothing,
        );
        expect(find.text(_enrol), findsNothing);
        expect(find.text(_curriculum), findsNothing);
        expect(
          find.textContaining('checkout', findRichText: true),
          findsNothing,
        );
      },
    );
  }

  testWidgets(
    'Paid fixture entitlement requires a positive response and offers no purchase or enrolment',
    (tester) async {
      final auth = _flow();
      await _loginFixture(auth);
      await tester.pumpWidget(
        _panel(auth, CourseAccessScenario.paidEntitled.createRepository()),
      );
      await tester.pumpAndSettle();
      expect(find.text(_confirmed), findsOneWidget);
      _availableCurriculum(tester);
      expect(find.text(_enrol), findsNothing);
      expect(
        find.text('You can purchase this course on our website.'),
        findsNothing,
      );
    },
  );

  for (final scenario in [
    CourseAccessScenario.acknowledgedDenied,
    CourseAccessScenario.acknowledgedUnavailable,
  ]) {
    testWidgets('${scenario.name} never unlocks after acknowledgement alone', (
      tester,
    ) async {
      final auth = _flow();
      await _loginFixture(auth);
      final repository = _Probe(scenario.createRepository());
      await tester.pumpWidget(_panel(auth, repository));
      await tester.pumpAndSettle();
      await _tap(tester, _enrol);
      expect(
        find.text(
          'Simulated enrolment acknowledged. Course entitlement is still unconfirmed.',
        ),
        findsOneWidget,
      );
      expect(find.text(_confirmed), findsNothing);
      expect(find.text(_curriculum), findsNothing);
      expect(find.text(_enrol), findsNothing);
      expect(repository.calls.map((call) => call.operation), [
        CoursesOperation.entitlement,
        CoursesOperation.enroll,
        CoursesOperation.entitlement,
        CoursesOperation.learning,
        CoursesOperation.curriculum,
      ]);
    });
  }

  for (final (scenario, message) in [
    (CourseAccessScenario.pending, 'Simulated enrolment is pending.'),
    (
      CourseAccessScenario.notConfirmed,
      'Simulated enrolment was not confirmed.',
    ),
    (CourseAccessScenario.accessDenied, 'Simulated enrolment was denied.'),
    (
      CourseAccessScenario.operationInProgress,
      'A simulated enrolment operation is already in progress.',
    ),
    (
      CourseAccessScenario.enrollmentUnavailable,
      'A simulated enrolment dependency is unavailable.',
    ),
  ]) {
    testWidgets(
      '${scenario.name} displays the authoritative enrolment outcome',
      (tester) async {
        final auth = _flow();
        await _loginFixture(auth);
        await tester.pumpWidget(_panel(auth, scenario.createRepository()));
        await tester.pumpAndSettle();
        await _tap(tester, _enrol);
        expect(find.text(message), findsOneWidget);
        expect(find.text(_curriculum), findsNothing);
      },
    );
  }

  testWidgets(
    'Enrolment disables duplicate submissions while awaiting confirmation',
    (tester) async {
      final auth = _flow();
      await _loginFixture(auth);
      final repository = _Probe(CourseAccessScenario.demo.createRepository());
      final gate = _Gate();
      repository.gates[CoursesOperation.enroll] = gate;
      await tester.pumpWidget(_panel(auth, repository));
      await tester.pumpAndSettle();
      final button = find.widgetWithText(FilledButton, _enrol);
      await tester.tap(button);
      await tester.tap(button);
      await gate.arrived.future;
      await tester.pump();
      expect(find.text('Simulated enrolment in progress.'), findsOneWidget);
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      expect(
        repository.calls.where(
          (call) => call.operation == CoursesOperation.enroll,
        ),
        hasLength(1),
      );
      gate.release.complete();
      await tester.pumpAndSettle();
      expect(find.text(_confirmed), findsOneWidget);
    },
  );

  testWidgets(
    'Switching sample identity and signing out removes the preceding course entitlement',
    (tester) async {
      final switcher = _AccountsSwitch();
      final auth = FixtureAuthFlow.withRepository(
        switcher,
        clock: () => accounts.fixtureClock,
      );
      addTearDown(auth.dispose);
      await _loginFixture(auth);
      final repository = _Probe(
        CourseAccessScenario.entitled.createRepository(),
      );
      await tester.pumpWidget(_panel(auth, repository));
      await tester.pumpAndSettle();
      expect(find.text(_confirmed), findsOneWidget);
      switcher.other = true;
      await _loginFixture(auth);
      await tester.pumpAndSettle();
      expect(
        find.text('This sample account is not enrolled in the course.'),
        findsOneWidget,
      );
      expect(find.text(_curriculum), findsNothing);
      final gate = _Gate();
      repository.gates[CoursesOperation.entitlement] = gate;
      switcher.other = false;
      await _loginFixture(auth);
      await gate.arrived.future;
      await tester.pump();
      expect(find.text('Checking course entitlement.'), findsOneWidget);
      await auth.session.signOut();
      gate.release.complete();
      await tester.pumpAndSettle();
      expect(find.text(_signIn), findsOneWidget);
      expect(find.text(_confirmed), findsNothing);
    },
  );

  testWidgets(
    'A delayed positive response or a wrong-course payload cannot unlock the selected course',
    (tester) async {
      final auth = _flow();
      await _loginFixture(auth);
      final repository = _Probe(
        CourseAccessScenario.entitled.createRepository(),
      );
      final gate = _Gate();
      repository.gates[CoursesOperation.entitlement] = gate;
      await tester.pumpWidget(_panel(auth, repository));
      await gate.arrived.future;
      await tester.pumpWidget(_panel(auth, repository, id: 102));
      await tester.pumpAndSettle();
      gate.release.complete();
      await tester.pumpAndSettle();
      expect(
        find.text('This sample account is not enrolled in the course.'),
        findsOneWidget,
      );
      expect(find.text(_confirmed), findsNothing);

      repository.entitlementOverride = CoursesFixtureResponse.success({
        'course_id': 102,
        'entitled': true,
        'reason': null,
      });
      await tester.pumpWidget(_panel(auth, repository));
      await tester.pumpAndSettle();
      expect(
        find.text('The fixture entitlement response could not be verified.'),
        findsOneWidget,
      );
      expect(find.text(_curriculum), findsNothing);
    },
  );
}

import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_repository/fixture_accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/fixture_session_controller.dart';
import 'package:jmc_app_v2/features/catalogue/course_access_scenario.dart';
import 'package:jmc_app_v2/features/courses_access/fixture_course_access_controller.dart';
import 'package:jmc_app_v2/features/courses_contract/course_fixture_adapter.dart';
import 'package:jmc_app_v2/features/courses_contract/course_requests.dart';
import 'package:jmc_app_v2/features/courses_repository/course_access_fixtures.dart';
import 'package:jmc_app_v2/features/courses_repository/fixture_courses_repository.dart';
import 'package:jmc_app_v2/features/learner/enrolled_curriculum_page.dart';
import 'package:jmc_app_v2/features/learner/guarded_fixture_lesson.dart';
import 'package:jmc_app_v2/features/learner/reading_lesson_preview.dart';
import 'package:jmc_app_v2/features/learner/video_lesson_preview.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;

const _readingRow = 'Communication elements';
const _lockedRow = 'Later reading';
const _videoRow = 'Media presentation';
const _restrictedMarker = 'Should never be presented';

final class _Gate {
  final arrived = Completer<void>();
  final release = Completer<void>();
}

final class _Probe implements CoursesRepository {
  _Probe(this._delegate);
  final CoursesRepository _delegate;
  final calls = <CoursesOperation>[];
  final overrides = <CoursesOperation, CoursesFixtureResponse?>{};
  final holds = <CoursesOperation, _Gate>{};

  @override
  FixtureCoursePresentation? presentation(int courseId) =>
      _delegate.presentation(courseId);

  @override
  Future<CoursesResult<T>> send<T>(
    CoursesRequest<T> request, {
    FixtureCoursesActor? actor,
  }) async {
    final op = request.operation;
    calls.add(op);
    final gate = holds.remove(op);
    final override = overrides[op];
    final response = overrides.containsKey(op)
        ? request.parse(override ?? (throw const FixtureCoursesOffline()))
        : await _delegate.send(request, actor: actor);
    if (gate != null) {
      gate.arrived.complete();
      await gate.release.future;
    }
    return response;
  }
}

Future<FixtureSessionController> _account({DateTime Function()? clock}) async {
  final now = clock ?? () => fixture.fixtureClock;
  final session = FixtureSessionController(
    repository: FixtureAccountsRepository(clock: now),
    clock: now,
  );
  addTearDown(session.dispose);
  await _login(session);
  return session;
}

Future<void> _login(FixtureSessionController session) => session.login(
  LoginRequest(
    identifier: fixture.fixtureIdentifier,
    password: fixture.fixturePassword,
  ),
);

Future<void> _curriculum(
  WidgetTester tester,
  FixtureSessionController session,
  CoursesRepository repository,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(550, 1150);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    MaterialApp(
      home: EnrolledCurriculumPage.session(
        courseTitle: 'Algebra & Functions',
        courseId: 101,
        session: session,
        repository: repository,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _row(String title) => find.widgetWithText(ListTile, title);

Future<void> _tapRow(WidgetTester tester, String title) async {
  await tester.ensureVisible(_row(title));
  await tester.tap(_row(title));
  await tester.pumpAndSettle();
}

CoursesFixtureResponse _reading({int courseId = 101, int lessonId = 202}) =>
    CoursesFixtureResponse.success({
      'id': lessonId,
      'course_id': courseId,
      'title': _restrictedMarker,
      'content_html': '<p>$_restrictedMarker</p>',
      'completed': false,
    });

Widget _guard(
  FixtureSessionController session,
  FixtureCourseAccessController controller,
) => MaterialApp(
  home: GuardedFixtureLesson(
    courseId: 101,
    lessonId: 202,
    kind: FixtureLessonKind.reading,
    session: session,
    controller: controller,
  ),
);

void main() {
  testWidgets(
    'An acknowledgment cannot override refreshed authoritative progress or lesson state',
    (tester) async {
      final session = await _account();
      final probe = _Probe(createCourseAccessFixture());
      await _curriculum(tester, session, probe);
      await _tapRow(tester, _readingRow);
      final gate = _Gate();
      probe.holds[CoursesOperation.completeLesson] = gate;
      await tester.tap(find.text('Simulate Mark Complete'));
      await gate.arrived.future;
      probe.overrides[CoursesOperation.curriculum] =
          CoursesFixtureResponse.success({
            'course_id': 101,
            'items': [
              {
                'id': 202,
                'topic_id': 11,
                'title': _readingRow,
                'type': 'lesson',
                'accessible': true,
                'reason': null,
                'mobile_available': true,
                'completed': false,
              },
            ],
            'next_lesson_id': 202,
            'resume_strategy': 'first_incomplete_accessible',
            'progress_percent': 25,
          });
      gate.release.complete();
      await tester.pumpAndSettle();
      expect(
        find.text('Simulated lesson completion acknowledged.'),
        findsOneWidget,
      );
      expect(find.text('Sample completion: incomplete'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Sample progress 25%'), findsOneWidget);
    },
  );

  testWidgets(
    'Duplicate lesson submissions share one write and sign-out drops its delayed response',
    (tester) async {
      final session = await _account();
      final probe = _Probe(createCourseAccessFixture());
      await _curriculum(tester, session, probe);
      await _tapRow(tester, _readingRow);
      final gate = _Gate();
      probe.holds[CoursesOperation.completeLesson] = gate;
      final action = find.text('Simulate Mark Complete');
      await tester.tap(action);
      await tester.tap(action);
      await gate.arrived.future;
      await tester.pump();
      expect(find.text('Submitting simulated completion.'), findsOneWidget);
      expect(
        probe.calls.where((op) => op == CoursesOperation.completeLesson),
        hasLength(1),
      );
      await session.signOut();
      gate.release.complete();
      await tester.pumpAndSettle();
      expect(find.text('Synthetic protected reading.'), findsNothing);
      expect(
        find.text('Simulated lesson completion acknowledged.'),
        findsNothing,
      );
    },
  );

  testWidgets(
    'An uncertain completion is presented without retrying or marking the lesson complete',
    (tester) async {
      final session = await _account();
      final probe = _Probe(createCourseAccessFixture());
      probe.overrides[CoursesOperation.completeLesson] =
          CoursesFixtureResponse.failure(409, 'COMPLETION_NOT_CONFIRMED');
      await _curriculum(tester, session, probe);
      await _tapRow(tester, _readingRow);
      await tester.tap(find.text('Simulate Mark Complete'));
      await tester.pumpAndSettle();
      expect(
        find.text('Simulated completion was not confirmed.'),
        findsOneWidget,
      );
      expect(find.text('Sample completion: incomplete'), findsOneWidget);
      expect(
        probe.calls.where((op) => op == CoursesOperation.completeLesson),
        hasLength(1),
      );
    },
  );

  for (final (html, expected) in [
    (
      '<h2>Variables &amp; values</h2><p>First &lt; second.</p><p>Final paragraph.</p>',
      'Variables & values\n\nFirst < second.\n\nFinal paragraph.',
    ),
    (
      '<p>Hidden paragraph</p><script>Hidden script</script>',
      'Reading text is unavailable in this fixture.',
    ),
  ]) {
    testWidgets('Connected reader renders only supported text: $expected', (
      tester,
    ) async {
      final session = await _account();
      final probe = _Probe(createCourseAccessFixture());
      probe.overrides[CoursesOperation.protectedLesson] =
          CoursesFixtureResponse.success({
            'course_id': 101,
            'id': 202,
            'title': _readingRow,
            'completed': true,
            'content_html': html,
          });
      await _curriculum(tester, session, probe);
      await _tapRow(tester, _readingRow);
      expect(find.text(expected), findsOneWidget);
      expect(find.text('Sample completion: complete'), findsOneWidget);
      expect(find.textContaining('Hidden'), findsNothing);
      expect(find.byType(Image), findsNothing);
      expect(find.text('Simulate Mark Complete'), findsNothing);
    });
  }

  for (final (response, expected) in <(CoursesFixtureResponse?, String)>[
    (null, 'The lesson fixture is offline.'),
    (
      const CoursesFixtureResponse(200, '{'),
      'The lesson fixture response could not be verified.',
    ),
    (
      CoursesFixtureResponse.failure(503, 'DEPENDENCY_UNAVAILABLE'),
      'A lesson fixture dependency is unavailable.',
    ),
  ]) {
    testWidgets(expected, (tester) async {
      final session = await _account();
      final probe = _Probe(createCourseAccessFixture());
      probe.overrides[CoursesOperation.protectedLesson] = response;
      await _curriculum(tester, session, probe);
      await _tapRow(tester, _readingRow);
      expect(find.text(expected), findsOneWidget);
      expect(find.byType(ReadingLessonPreview), findsNothing);
      expect(probe.calls, isNot(contains(CoursesOperation.preview)));
    });
  }

  testWidgets(
    'Accessible reading rechecks authority and shows fixture text; Back returns to curriculum',
    (tester) async {
      final session = await _account();
      final probe = _Probe(createCourseAccessFixture());
      await _curriculum(tester, session, probe);
      probe.calls.clear();
      await _tapRow(tester, _readingRow);
      expect(find.byType(ReadingLessonPreview), findsOneWidget);
      expect(find.widgetWithText(AppBar, 'Reading lesson'), findsOneWidget);
      expect(find.text(_readingRow), findsOneWidget);
      expect(find.text('Sample completion: incomplete'), findsOneWidget);
      expect(find.text('Synthetic protected reading.'), findsOneWidget);
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Simulate Mark Complete'),
            )
            .onPressed,
        isNotNull,
      );
      expect(find.text('Continue Learning'), findsNothing);
      expect(probe.calls, [
        CoursesOperation.entitlement,
        CoursesOperation.curriculum,
        CoursesOperation.entitlement,
        CoursesOperation.protectedLesson,
      ]);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(AppBar, 'Enrolled curriculum'),
        findsOneWidget,
      );
      expect(find.text('Sample progress 25%'), findsOneWidget);
    },
  );

  for (final (mode, scenario) in [
    (FixtureDripMode.unlockByDate, CourseAccessScenario.unlockByDate),
    (FixtureDripMode.specificDays, CourseAccessScenario.specificDays),
    (
      FixtureDripMode.unlockSequentially,
      CourseAccessScenario.unlockSequentially,
    ),
    (
      FixtureDripMode.afterFinishingPrerequisites,
      CourseAccessScenario.afterFinishingPrerequisites,
    ),
  ]) {
    testWidgets(
      '${mode.name} uses supplied lock, accessible, and unavailable decisions',
      (tester) async {
        expect(scenario.createRepository().presentation(101)?.dripMode, mode);
        final session = await _account();
        for (final outcome in FixtureDripOutcome.values) {
          final probe = _Probe(
            createCourseAccessFixture(dripMode: mode, dripOutcome: outcome),
          );
          await _curriculum(tester, session, probe);
          expect(
            find.descendant(
              of: _row('Introduction'),
              matching: find.text('Completed'),
            ),
            findsOneWidget,
          );
          expect(tester.widget<ListTile>(_row('Sample quiz')).onTap, isNull);
          final row = tester.widget<ListTile>(_row(_lockedRow));
          switch (outcome) {
            case FixtureDripOutcome.locked:
              expect(row.onTap, isNull);
              expect(find.text('Content locked'), findsOneWidget);
            case FixtureDripOutcome.accessible:
              expect(row.onTap, isNotNull);
              await _tapRow(tester, _lockedRow);
              expect(find.byType(ReadingLessonPreview), findsOneWidget);
            case FixtureDripOutcome.dependencyUnavailable:
              expect(row.onTap, isNull);
              expect(find.text('Dependency unavailable'), findsOneWidget);
          }
          if (outcome != FixtureDripOutcome.accessible) {
            await _tapRow(tester, _lockedRow);
            expect(
              find.widgetWithText(AppBar, 'Enrolled curriculum'),
              findsOneWidget,
            );
            expect(
              probe.calls,
              isNot(contains(CoursesOperation.protectedLesson)),
            );
          }
          await tester.pumpWidget(const SizedBox.shrink());
        }
      },
    );
  }

  testWidgets(
    'Explicit video navigates to the unavailable component without reading or playback',
    (tester) async {
      final session = await _account();
      final probe = _Probe(
        createCourseAccessFixture(dripMode: FixtureDripMode.unlockByDate),
      );
      await _curriculum(tester, session, probe);
      probe.calls.clear();
      await _tapRow(tester, _videoRow);
      expect(find.byType(VideoLessonPreview), findsOneWidget);
      expect(find.text(_videoRow), findsOneWidget);
      expect(find.text('Video unavailable.'), findsOneWidget);
      expect(find.byTooltip('Play'), findsNothing);
      expect(find.text('Mark complete'), findsNothing);
      expect(probe.calls, [
        CoursesOperation.entitlement,
        CoursesOperation.curriculum,
      ]);
    },
  );

  testWidgets(
    'Unannotated mobile-unavailable content and quizzes remain inert',
    (tester) async {
      final session = await _account();
      final repository = FixtureCoursesRepository(
        courses: {101: FixtureCoursePresentation()},
        learners: {
          101: FixtureLearnerPlan(
            responses: {
              CoursesRequests.entitlement(
                101,
              ).fixtureKey: CoursesFixtureResponse.success({
                'course_id': 101,
                'entitled': true,
                'reason': null,
              }),
              CoursesRequests.curriculum(
                101,
              ).fixtureKey: CoursesFixtureResponse.success({
                'course_id': 101,
                'items': [
                  {
                    'id': 204,
                    'topic_id': 11,
                    'title': 'Unsupported media',
                    'type': 'lesson',
                    'accessible': true,
                    'reason': null,
                    'mobile_available': false,
                    'completed': true,
                  },
                  {
                    'id': 205,
                    'topic_id': 11,
                    'title': 'Sample quiz',
                    'type': 'quiz',
                    'accessible': true,
                    'reason': null,
                    'mobile_available': false,
                    'completed': null,
                  },
                ],
                'next_lesson_id': null,
                'resume_strategy': 'first_incomplete_accessible',
                'progress_percent': 100,
              }),
            },
          ),
        },
      );
      await _curriculum(tester, session, repository);
      expect(tester.widget<ListTile>(_row('Unsupported media')).onTap, isNull);
      expect(tester.widget<ListTile>(_row('Sample quiz')).onTap, isNull);
      await _tapRow(tester, 'Unsupported media');
      expect(find.byType(VideoLessonPreview), findsNothing);
      expect(
        find.text(
          'Course completion and certificate eligibility are unverified.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'A previously positive entitlement cannot override a current denial',
    (tester) async {
      final session = await _account();
      final probe = _Probe(createCourseAccessFixture());
      await _curriculum(tester, session, probe);
      probe.calls.clear();
      probe.overrides[CoursesOperation.entitlement] =
          CoursesFixtureResponse.success({
            'course_id': 101,
            'entitled': false,
            'reason': 'ENROLLMENT_REQUIRED',
          });
      await _tapRow(tester, _readingRow);
      expect(
        find.text('This sample account does not have lesson access.'),
        findsOneWidget,
      );
      expect(find.byType(ReadingLessonPreview), findsNothing);
      expect(probe.calls, [CoursesOperation.entitlement]);
    },
  );

  testWidgets(
    'A newly locked curriculum item blocks reading and stays inactive on Back',
    (tester) async {
      final session = await _account();
      final probe = _Probe(createCourseAccessFixture());
      await _curriculum(tester, session, probe);
      probe.calls.clear();
      probe.overrides[CoursesOperation.curriculum] =
          CoursesFixtureResponse.success({
            'course_id': 101,
            'items': [
              {
                'id': 202,
                'topic_id': 11,
                'title': _readingRow,
                'type': 'lesson',
                'accessible': false,
                'reason': 'CONTENT_LOCKED',
                'mobile_available': true,
                'completed': true,
              },
            ],
            'next_lesson_id': null,
            'resume_strategy': 'first_incomplete_accessible',
            'progress_percent': 25,
          });
      await _tapRow(tester, _readingRow);
      expect(find.text('Content locked.'), findsOneWidget);
      expect(probe.calls, [
        CoursesOperation.entitlement,
        CoursesOperation.curriculum,
      ]);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.widget<ListTile>(_row(_readingRow)).onTap, isNull);
    },
  );

  for (final (courseId, lessonId, message) in [
    (102, 202, 'The fixture response was for a different course.'),
    (101, 201, 'The fixture response was for a different lesson.'),
  ]) {
    testWidgets('Mismatched response $courseId/$lessonId never opens reading', (
      tester,
    ) async {
      final session = await _account();
      final probe = _Probe(createCourseAccessFixture());
      probe.overrides[CoursesOperation.protectedLesson] = _reading(
        courseId: courseId,
        lessonId: lessonId,
      );
      await _curriculum(tester, session, probe);
      await _tapRow(tester, _readingRow);
      expect(find.text(message), findsOneWidget);
      expect(find.textContaining(_restrictedMarker), findsNothing);
      expect(find.byType(ReadingLessonPreview), findsNothing);
      expect(probe.calls, isNot(contains(CoursesOperation.preview)));
    });
  }

  testWidgets(
    'A late lock from the protected reading response does not fall back to a public preview',
    (tester) async {
      final session = await _account();
      final probe = _Probe(createCourseAccessFixture());
      probe.overrides[CoursesOperation.protectedLesson] =
          CoursesFixtureResponse.failure(403, 'CONTENT_LOCKED');
      await _curriculum(tester, session, probe);
      await _tapRow(tester, _readingRow);
      expect(find.text('Content locked.'), findsOneWidget);
      expect(find.byType(ReadingLessonPreview), findsNothing);
      expect(probe.calls, isNot(contains(CoursesOperation.preview)));
    },
  );

  testWidgets(
    'Sign-out hides an open reading route and replacement sign-in cannot restore it',
    (tester) async {
      final session = await _account();
      await _curriculum(tester, session, createCourseAccessFixture());
      await _tapRow(tester, _readingRow);
      expect(find.byType(ReadingLessonPreview), findsOneWidget);
      await session.signOut();
      await tester.pumpAndSettle();
      expect(
        find.text('Sign in again and reopen the lesson from the curriculum.'),
        findsOneWidget,
      );
      expect(find.byType(ReadingLessonPreview), findsNothing);
      await _login(session);
      await tester.pumpAndSettle();
      expect(find.byType(ReadingLessonPreview), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(AppBar, 'Enrolled curriculum'),
        findsOneWidget,
      );
      expect(_row(_readingRow), findsNothing);
    },
  );

  testWidgets(
    'Course switching invalidates a pending lesson even after returning to the same course',
    (tester) async {
      final session = await _account();
      final probe = _Probe(createCourseAccessFixture());
      final controller = FixtureCourseAccessController(
        accounts: session,
        repository: probe,
      )..selectCourse(101);
      addTearDown(controller.dispose);
      final gate = _Gate();
      probe.holds[CoursesOperation.protectedLesson] = gate;
      await tester.pumpWidget(_guard(session, controller));
      await gate.arrived.future;
      controller.selectCourse(102);
      controller.selectCourse(101);
      gate.release.complete();
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Course selection changed. Reopen the lesson from the curriculum.',
        ),
        findsOneWidget,
      );
      expect(find.byType(ReadingLessonPreview), findsNothing);
    },
  );

  testWidgets(
    'Replacing the account during a pending response cannot restore the old lesson',
    (tester) async {
      final session = await _account();
      final probe = _Probe(createCourseAccessFixture());
      final controller = FixtureCourseAccessController(
        accounts: session,
        repository: probe,
      )..selectCourse(101);
      addTearDown(controller.dispose);
      final gate = _Gate();
      probe.holds[CoursesOperation.protectedLesson] = gate;
      await tester.pumpWidget(_guard(session, controller));
      await gate.arrived.future;
      await _login(session);
      gate.release.complete();
      await tester.pumpAndSettle();
      expect(
        find.text('Sign in again and reopen the lesson from the curriculum.'),
        findsOneWidget,
      );
      expect(find.byType(ReadingLessonPreview), findsNothing);
    },
  );

  testWidgets(
    'An expired session stays denied and a revoked lesson response exposes no lesson',
    (tester) async {
      var now = fixture.fixtureClock;
      final session = await _account(clock: () => now);
      final probe = _Probe(createCourseAccessFixture());
      final controller = FixtureCourseAccessController(
        accounts: session,
        repository: probe,
      )..selectCourse(101);
      addTearDown(controller.dispose);
      now = now.add(const Duration(minutes: 15));
      await tester.pumpWidget(_guard(session, controller));
      await tester.pumpAndSettle();
      expect(
        find.text('Sign in again and reopen the lesson from the curriculum.'),
        findsOneWidget,
      );
      expect(probe.calls, isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      await _login(session);
      probe.overrides[CoursesOperation.protectedLesson] =
          CoursesFixtureResponse.failure(401, 'SESSION_REVOKED');
      await tester.pumpWidget(_guard(session, controller));
      await tester.pumpAndSettle();
      expect(
        find.text('Sign in again and reopen the lesson from the curriculum.'),
        findsOneWidget,
      );
      expect(find.byType(ReadingLessonPreview), findsNothing);
    },
  );
}

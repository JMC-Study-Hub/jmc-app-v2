import 'dart:async';
import 'dart:convert';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_local/controlled_accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/connected_learner.dart';
import 'package:jmc_app_v2/features/accounts_session/fixture_session_controller.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/features/courses_access/local_learning_controller.dart';
import 'package:jmc_app_v2/features/courses_contract/course_fixture_adapter.dart';
import 'package:jmc_app_v2/features/courses_contract/course_requests.dart';
import 'package:jmc_app_v2/features/courses_contract/course_responses.dart';
import 'package:jmc_app_v2/features/courses_repository/local_learning_repository.dart';
import 'package:jmc_app_v2/features/courses_repository/session_courses_repository.dart';
import 'package:jmc_app_v2/features/learner/enrolled_curriculum_page.dart';
import 'package:jmc_app_v2/main.dart';
import 'package:jmc_app_v2/shared/json_client.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;
import 'fixtures/ui_refinement_capture.dart';
import 'fixtures/video_eligibility.dart';

const _course = 26539;
const _first = 26541;
const _second = 26542;
const _progressUsername = 'jmc_test_progress_02';
const _progressTitle = 'JMC V2 Progress Acceptance Course';

class _LoopbackHttpOverrides extends HttpOverrides {}

JsonResponse _ok(Map<String, Object?> data) =>
    (status: 200, payload: jsonDecode(fixture.success(data)));

JsonResponse _error(int status, String code) =>
    (status: status, payload: jsonDecode(fixture.jmcError(code)));

class _LocalFixture {
  _LocalFixture({
    bool completionEnabled = true,
    bool videoEnabled = false,
    this.progressAcceptance = false,
    this.academic = false,
  }) {
    accounts = ControlledAccountsRepository((
      _,
      uri, {
      bearer,
      body,
      onResponse,
    }) async {
      if (uri.path == AccountsEndpoints.logout.route)
        return _ok({'revoked': true});
      final rotated = uri.path == AccountsEndpoints.refresh.route;
      if (rotated) refreshes++;
      final userId = rotated
          ? session.presentation.identity?.id ?? 8983
          : approvedLocalStudents[body!['identifier']];
      return _ok({
        ...fixture.session(rotated: rotated),
        'user': {'id': userId, 'display_name': 'Approved fixture student'},
      });
    });
    session = FixtureSessionController(
      clock: () => fixture.fixtureClock,
      repository: accounts,
    );
    final courses = progressAcceptance || academic
        ? controlledLocalCourses(session: session, request: _request)
        : SessionCoursesRepository(
            session: session,
            origin: Uri.parse('https://jmc-dev.local'),
            request: _request,
          );
    repository = academic
        ? LocalLearningRepository.academic(
            courses,
            courseId: course,
            writesEnabled: completionEnabled,
            quizFor: (_) => throw UnsupportedError('Lesson fixture only'),
          )
        : progressAcceptance
        ? LocalLearningRepository.progressAcceptance(
            courses,
            completionEnabled: completionEnabled,
          )
        : LocalLearningRepository(
            courses,
            completionEnabled: completionEnabled,
            videoEnabled: videoEnabled,
          );
  }

  final bool progressAcceptance, academic;
  bool academicWindow = false;
  int academicChecks = 0;
  late final ControlledAccountsRepository accounts;
  late final FixtureSessionController session;
  late final LocalLearningRepository repository;
  int get course => academic
      ? 26602
      : progressAcceptance
      ? 26555
      : _course;
  int get firstLesson => academic
      ? 26604
      : progressAcceptance
      ? 26557
      : _first;
  int get secondLesson => academic
      ? 26606
      : progressAcceptance
      ? 26558
      : _second;
  int learningReads = 0;
  final submissions = <String>[];
  final done = <int>{};
  final locked = <int>{};
  final lessonReads = <int>[];
  final titles = <int, String>{};
  bool noNextItem = false;
  int? lockDuringRead;
  bool eligible = true;
  bool formallyCompleted = false;
  bool failCurriculum = false;
  int refreshes = 0;
  int completionReads = 0;
  int curriculumReads = 0;
  Future<JsonResponse>? delayedLesson;
  JsonResponse? lessonWriteFailure;
  Completer<void>? pendingWrite;
  Completer<void>? pendingCompletionRead;
  bool deferCompletionUntilWrite = false;
  bool nativeAcknowledgments = false;
  bool unlockSecondOnFirst = false;
  bool loseLessonAcknowledgment = false;
  int lostLessonAcknowledgmentStatus = 200;
  bool loseCourseAcknowledgment = false;

  Future<void> login([String username = 'jmc_test_student_01']) =>
      session.login(
        LoginRequest(identifier: username, password: fixture.fixturePassword),
      );

  Map<String, Object?> _progress() => {
    'completed_items': done.length,
    'total_items': 2,
    'percent': done.length * 50,
  };

  Map<String, Object?> _item(int id) => {
    'id': id,
    'title': titles[id] ?? 'Reading $id',
    'access': locked.contains(id) ? 'locked' : 'available',
    if (locked.contains(id))
      'unlock_message': 'Unlocks after <em>the release date</em>.',
    'type': 'lesson',
    'completed': done.contains(id),
    'lesson_type': 'reading',
    if (academic) ...{
      'mobile_available': true,
      'native_type': 'lesson',
      'lock_reason': locked.contains(id) ? 'CONTENT_LOCKED' : null,
      'quiz_progress': null,
    },
  };

  Future<JsonResponse> _request(
    String method,
    Uri uri, {
    String? bearer,
    Map<String, Object?>? body,
    void Function(int, Duration)? onResponse,
  }) async {
    expectSync(uri.origin, 'https://jmc-dev.local');
    expectSync(uri.hasQuery, uri.pathSegments.last == 'learning');
    expectSync(body, isNull);
    expectSync(bearer, isNotNull);
    switch ((method, uri.pathSegments.last)) {
      case ('GET', 'write-authorization') when academic:
        academicChecks++;
        final now = DateTime.now().toUtc();
        return _ok({
          'contract_version': 'academic.6.1',
          'actor_id': 8997,
          'server_now': now.toIso8601String(),
          'window_open': academicWindow,
          'window_expires_at': academicWindow
              ? now.add(const Duration(minutes: 1)).toIso8601String()
              : null,
          'quiz_write_ids': <int>[],
          'lesson_completion_ids': academicWindow ? [firstLesson] : <int>[],
          'course_completion': false,
        });
      case ('GET', 'learning'):
        expectSync(progressAcceptance || academic, isTrue);
        expectSync(uri.query, 'page=1&per_page=20');
        learningReads++;
        return _ok({
          'items': [
            {
              'id': course,
              'title': _progressTitle,
              'slug': 'jmc-v2-progress-acceptance-course',
              'thumbnail_url': null,
              'categories': <Object?>[],
              'tags': <Object?>[],
              'price_type': 'free',
              'pricing': null,
            },
          ],
          'pagination': {
            'page': 1,
            'per_page': 20,
            'total_items': 1,
            'total_pages': 1,
            'counts_are_candidates': false,
          },
        });
      case ('GET', 'entitlement'):
        final entitled = progressAcceptance
            ? session.presentation.identity?.id == 8989
            : const {8983, 8987}.contains(session.presentation.identity?.id);
        return _ok({
          'course_id': course,
          'entitled': entitled,
          'reason': entitled ? null : 'ENROLLMENT_REQUIRED',
        });
      case ('GET', 'curriculum' || 'full'):
        curriculumReads++;
        if (failCurriculum) return _error(503, 'DEPENDENCY_UNAVAILABLE');
        return _ok({
          'course_id': course,
          'access_mode': 'enrolled',
          if (academic) 'drip_mode': 'off',
          'topics': [
            {
              'id': progressAcceptance ? 26556 : 26540,
              'title': 'Native topic',
              'items': [_item(firstLesson), _item(secondLesson)],
            },
          ],
          'progress': _progress(),
          'next_item_id': noNextItem
              ? null
              : [firstLesson, secondLesson]
                    .where((id) => !done.contains(id) && !locked.contains(id))
                    .firstOrNull,
        });
      case ('GET', 'completion'):
        completionReads++;
        if (!deferCompletionUntilWrite || submissions.isNotEmpty)
          await pendingCompletionRead?.future;
        return _completion();
      case ('GET', final segment):
        final id = int.parse(segment);
        lessonReads.add(id);
        if (lockDuringRead == id) locked.add(id);
        if (locked.contains(id)) return _error(403, 'CONTENT_LOCKED');
        if (delayedLesson case final pending?) return pending;
        return _ok({
          ..._item(id)..removeWhere(
            (key, _) => const {
              'mobile_available',
              'native_type',
              'lock_reason',
              'quiz_progress',
            }.contains(key),
          ),
          'course_id': course,
          'content_html': '<p>Read safely.</p><ul><li>First point</li></ul>',
          if (repository.videoEnabled && id == firstLesson)
            'video_playback': availableVideoEligibility,
        });
      case ('POST', 'complete'):
        submissions.add(uri.path);
        final id = int.parse(uri.pathSegments[4]);
        if (id == course) {
          if (!formallyCompleted && (!eligible || done.length != 2)) {
            return _error(403, 'CONTENT_LOCKED');
          }
          final alreadyCompleted = formallyCompleted;
          formallyCompleted = true;
          if (loseCourseAcknowledgment) return (status: 200, payload: null);
          return _completion(
            alreadyCompleted: nativeAcknowledgments ? alreadyCompleted : null,
          );
        }
        if (lessonWriteFailure case final failure?) return failure;
        await pendingWrite?.future;
        final alreadyCompleted = !done.add(id);
        if (id == firstLesson && unlockSecondOnFirst)
          locked.remove(secondLesson);
        if (loseLessonAcknowledgment) {
          return (status: lostLessonAcknowledgmentStatus, payload: null);
        }
        if (nativeAcknowledgments) {
          return _ok({
            'id': id,
            'course_id': course,
            'completed': true,
            'already_completed': alreadyCompleted,
            'progress': _progress(),
          });
        }
        return _ok({'course_id': course, 'lesson_id': id, 'completed': true});
      default:
        throw StateError('Unexpected LocalWP request: $method ${uri.path}');
    }
  }

  JsonResponse _completion({bool? alreadyCompleted}) => _ok({
    'course_id': course,
    'completed': formallyCompleted,
    'can_complete': eligible && done.length == 2 && !formallyCompleted,
    'progress': _progress(),
    if (alreadyCompleted == null) ...{
      'reconciliation_required': false,
      'next_item_id': noNextItem
          ? null
          : [firstLesson, secondLesson]
                .where((id) => !done.contains(id) && !locked.contains(id))
                .firstOrNull,
      'lessons': [
        for (final id in [firstLesson, secondLesson])
          {
            'lesson_id': id,
            'completed': done.contains(id),
            'can_complete':
                !formallyCompleted &&
                !done.contains(id) &&
                !locked.contains(id),
          },
      ],
    },
    if (alreadyCompleted != null) 'already_completed': alreadyCompleted,
  });
}

void main() {
  testWidgets(
    'academic lesson completion binds retained enrollment and checks fresh policy',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final f = _LocalFixture(academic: true)..nativeAcknowledgments = true;
      addTearDown(f.repository.courses.dispose);
      addTearDown(f.session.dispose);
      await f.login('jmc_v2_physical_lab');
      expect(await f.repository.curriculum(), isNull);
      await f.repository.courses.learning();
      final curriculum = await f.repository.curriculum();
      expect(curriculum, isA<AccountsSuccess<LocalCurriculumResponse>>());
      expect(f.repository.supportsLesson(f.firstLesson), isTrue);
      expect(f.repository.canSubmitLesson, isTrue);
      expect(
        await f.repository.lesson(f.firstLesson),
        isA<AccountsSuccess<ProtectedLessonResponse>>(),
      );
      final closed = await f.repository.completeLesson(f.firstLesson);
      expect(
        closed,
        isA<AccountsMutationNotDispatched<LessonCompletionResponse>>(),
      );
      expect(f.academicChecks, 1);
      expect(f.submissions, isEmpty);
      f.academicWindow = true;
      f.locked.add(f.secondLesson);
      expect(await f.repository.completeLesson(f.secondLesson), isNull);
      expect(f.academicChecks, 1);
      final result = await f.repository.completeLesson(f.firstLesson);
      expect(result, isA<AccountsSuccess<LessonCompletionResponse>>());
      expect(f.academicChecks, 2);
      expect(f.submissions, [
        CoursesRequests.completeLesson(f.course, f.firstLesson).route,
      ]);
      expect(await f.repository.completeCourse(), isNull);
    },
  );

  testWidgets(
    'LocalWP readiness covers listing, Drip and native formal completion',
    (tester) async {
      final f = _LocalFixture(progressAcceptance: true)
        ..nativeAcknowledgments = true
        ..unlockSecondOnFirst = true
        ..locked.add(26558);
      await f.login(_progressUsername);
      final learner = ConnectedLearner(
        accounts: f.accounts,
        session: f.session,
        courses: f.repository.courses,
        localLearning: LocalLearningRepository(
          f.repository.courses,
          completionEnabled: true,
        ),
        additionalLocalLearning: [f.repository],
        bootstrap: () async => null,
      );
      await tester.binding.setSurfaceSize(const Size(480, 950));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        JmcApp.guestDemo(
          repository: const FixtureCourseRepository(),
          connectedLearner: learner,
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      final mark = find.widgetWithText(FilledButton, 'Mark as Complete');
      final complete = find.text('Complete Course');
      expect(find.text(_progressTitle), findsOneWidget);
      expect(find.text('0 of 2 items completed'), findsOneWidget);
      await tap(find.widgetWithText(NavigationDestination, 'My Learning'));
      expect(find.text(_progressTitle), findsOneWidget);
      expect(find.text('0 of 2 items completed'), findsOneWidget);
      expect(f.learningReads, 1);
      await tap(find.text('View Curriculum'));
      expect(find.text('0 of 2 items completed'), findsOneWidget);
      expect(find.textContaining('Unlocks after'), findsOneWidget);
      expect(complete, findsNothing);
      await tap(find.text('Continue Learning'));
      expect(f.lessonReads, [26557]);
      expect(find.textContaining('Read safely.'), findsOneWidget);
      expect(mark, findsOneWidget);
      expect(find.text('Next Lesson'), findsNothing);

      f.pendingWrite = Completer<void>();
      await tester.ensureVisible(mark);
      await tester.tap(mark);
      await tester.tap(mark);
      await tester.pump();
      expect(f.submissions, [
        CoursesRequests.completeLesson(26555, 26557).route,
      ]);
      f.pendingWrite!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Completed'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('1 of 2 items completed'), findsOneWidget);
      expect(find.textContaining('Unlocks after'), findsNothing);
      expect(complete, findsNothing);

      await tap(find.text('Continue Learning'));
      expect(f.lessonReads.last, 26558);
      f.done.add(26558);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Completed'), findsOneWidget);
      expect(mark, findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('2 of 2 items completed'), findsOneWidget);
      expect(find.text('Course completion confirmed.'), findsNothing);
      await tap(complete);
      expect(find.text('Course completion confirmed.'), findsOneWidget);
      expect(complete, findsNothing);
      expect(f.submissions, [
        CoursesRequests.completeLesson(26555, 26557).route,
        CoursesRequests.localCompletion(26555, submit: true).route,
      ]);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'LocalWP Unified restricts the progress acceptance fixture to its exact course',
    () async {
      final fixture = _LocalFixture();
      addTearDown(fixture.session.dispose);
      final requests = <String>[];
      final courses = SessionCoursesRepository(
        session: fixture.session,
        origin: Uri.parse('https://jmc-dev.local'),
        allowsStudent: approvedLocalStudents.containsValue,
        request: (method, uri, {body, bearer, onResponse}) async {
          expect(method, 'GET');
          expect(bearer, isNotNull);
          expect(body, isNull);
          requests.add(uri.path);
          return _ok({'course_id': 26555, 'entitled': true, 'reason': null});
        },
      );
      addTearDown(courses.dispose);
      final progress = LocalLearningRepository.progressAcceptance(
        courses,
        completionEnabled: true,
      );
      final readOnly = LocalLearningRepository.progressAcceptance(
        courses,
        completionEnabled: false,
      );
      final legacy = LocalLearningRepository(courses, completionEnabled: true);

      await fixture.login('jmc_test_progress_02');
      expect(fixture.session.presentation.identity?.id, 8989);
      expect(progress.courseId, 26555);
      expect(progress.canRead, isTrue);
      expect(progress.canSubmitLesson, isTrue);
      expect(progress.canSubmitCourse, isTrue);
      expect(readOnly.canSubmitLesson || readOnly.canSubmitCourse, isFalse);
      expect(progress.supportsLesson(26557), isTrue);
      expect(progress.supportsLesson(26558), isTrue);
      expect(progress.supportsLesson(26541), isFalse);
      expect(progress.supportsVideoPlayback(26557), isFalse);
      expect(legacy.canRead || legacy.canSubmitCourse, isFalse);
      expect(await legacy.entitlement(), isNull);
      expect(
        await progress.entitlement(),
        isA<AccountsSuccess<EntitlementResponse>>(),
      );
      expect(requests, [CoursesRequests.entitlement(26555).route]);

      await fixture.login();
      expect(progress.canRead || progress.canSubmitLesson, isFalse);
      expect(await progress.entitlement(), isNull);
      expect(legacy.canRead && legacy.canSubmitLesson, isTrue);
      expect(requests, hasLength(1));
    },
  );

  test(
    'LocalWP Unified adds only exact acceptance routes with gated writes',
    () {
      final base = localProtectedLearningRoutes(completion: false);
      final unified = localProtectedLearningRoutes(
        completion: false,
        progressAcceptance: true,
      );
      final writable = localProtectedLearningRoutes(
        completion: true,
        progressAcceptance: true,
      );
      final otherWritable = localProtectedLearningRoutes(completion: true);
      expect(
        unified
            .difference(base)
            .map((route) => (route.method, route.path))
            .toSet(),
        {
          ('GET', CoursesRequests.entitlement(26555).route),
          ('GET', CoursesRequests.localCurriculum(26555).route),
          ('GET', CoursesRequests.localCompletion(26555).route),
          ('GET', CoursesRequests.localReadingLesson(26555, 26557).route),
          ('GET', CoursesRequests.localReadingLesson(26555, 26558).route),
        },
      );
      expect(
        writable
            .difference(otherWritable)
            .where((route) => route.method == 'POST')
            .map((route) => route.path)
            .toSet(),
        {
          CoursesRequests.localCompletion(26555, submit: true).route,
          CoursesRequests.completeLesson(26555, 26557).route,
          CoursesRequests.completeLesson(26555, 26558).route,
        },
      );
      expect(
        writable
            .difference(otherWritable)
            .every(
              (route) => route.bearer && route.query == null && !route.body,
            ),
        isTrue,
      );
    },
  );

  testWidgets(
    'handoff native completion coexists with inline video and reading',
    (tester) async {
      final fixture = _LocalFixture(videoEnabled: true)
        ..nativeAcknowledgments = true
        ..unlockSecondOnFirst = true
        ..locked.add(_second)
        ..titles[_first] = 'Introduction to Media Studies'
        ..titles[_second] = 'Media and Public Life';
      addTearDown(fixture.session.dispose);
      await fixture.login();
      final theme = await refinementTheme(tester);
      await tester.binding.setSurfaceSize(const Size(460, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          builder: (_, child) => refinementCapture(child!),
          home: Scaffold(
            body: LocalLearningActions(
              courseTitle: 'Synthetic course',
              repository: fixture.repository,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue Learning'));
      await tester.pumpAndSettle();
      expect(find.text('Play video'), findsOneWidget);
      expect(find.widgetWithText(AppBar, 'Lesson'), findsOneWidget);
      expect(find.text('Study Material'), findsOneWidget);
      expect(find.textContaining('Read safely.'), findsOneWidget);
      expect(find.text('Incomplete'), findsOneWidget);
      expect(find.text('Next Lesson'), findsNothing);
      await captureRefinement(
        tester,
        'native-progress-01-unified-lesson-fixture',
      );
      fixture.pendingWrite = Completer<void>();
      final mark = find.text('Mark as Complete');
      await tester.ensureVisible(mark);
      await tester.tap(mark);
      await tester.tap(mark);
      await tester.pump();
      expect(find.text('Saving completion…'), findsOneWidget);
      expect(fixture.submissions, hasLength(1));
      fixture.pendingCompletionRead = Completer<void>();
      fixture.pendingWrite!.complete();
      await tester.pump();
      expect(find.text('Completed'), findsOneWidget);
      expect(find.text('Saving completion…'), findsNothing);
      fixture.pendingCompletionRead!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Lesson completion confirmed.'), findsOneWidget);
      expect(find.text('Play video'), findsOneWidget);
      expect(find.text('Completed'), findsOneWidget);
      final next = find.text('Next Lesson');
      await tester.ensureVisible(next);
      await captureRefinement(
        tester,
        'native-progress-02-unlocked-next-fixture',
      );
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.text('Media and Public Life'), findsOneWidget);
      expect(find.widgetWithText(AppBar, 'Lesson'), findsOneWidget);
      expect(find.text('Next Lesson'), findsNothing);
      final previous = find.text('Previous Lesson');
      await tester.ensureVisible(previous);
      await tester.tap(previous);
      await tester.pumpAndSettle();
      expect(find.text('Introduction to Media Studies'), findsOneWidget);
      expect(find.text('Completed'), findsOneWidget);
      expect(find.text('Play video'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue Learning'));
      await tester.pumpAndSettle();
      expect(fixture.lessonReads.last, _second);
      expect(find.text('Media and Public Life'), findsOneWidget);
      expect(fixture.submissions, hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'handoff foreground reads website progress even with writes off',
    (tester) async {
      final fixture = _LocalFixture(completionEnabled: false);
      addTearDown(fixture.session.dispose);
      await fixture.login();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LocalLearningActions(
              courseTitle: 'Synthetic course',
              repository: fixture.repository,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue Learning'));
      await tester.pumpAndSettle();
      final reads = fixture.curriculumReads;
      fixture.done.add(_first);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(fixture.curriculumReads, reads);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(fixture.curriculumReads, reads + 1);
      expect(fixture.lessonReads, [_first]);
      expect(find.textContaining('Read safely.'), findsOneWidget);
      expect(find.text('Completed'), findsOneWidget);
      expect(find.text('Mark as Complete'), findsNothing);
      expect(fixture.submissions, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'lesson completion redirect reconciles with one fresh authenticated read',
    () async {
      final fixture = _LocalFixture()
        ..nativeAcknowledgments = true
        ..loseLessonAcknowledgment = true
        ..lostLessonAcknowledgmentStatus = 302
        ..unlockSecondOnFirst = true
        ..locked.add(_second);
      addTearDown(fixture.session.dispose);
      await fixture.login();
      final controller = LocalLearningController(fixture.repository);
      addTearDown(controller.dispose);
      await controller.openLesson(_first);
      final outlines = fixture.curriculumReads;
      final statusReads = fixture.completionReads;
      await controller.completeLesson();
      expect(controller.lesson?.contentHtml, contains('Read safely.'));
      expect(controller.canCompleteLesson, isFalse);
      expect(controller.canCheckLessonCompletion, isFalse);
      expect(controller.lesson?.completed, isTrue);
      expect(controller.nextLessonId, _second);
      expect(controller.progress?.percent, 50);
      expect(controller.notice, 'Lesson completion confirmed.');
      expect(
        fixture.curriculumReads - outlines,
        2,
      ); // Preflight plus reconciliation.
      expect(fixture.completionReads - statusReads, 2);
      expect(fixture.lessonReads, [_first]);
      await controller.completeLesson();
      expect(fixture.submissions, hasLength(1));
    },
  );

  test(
    'handoff already-completed lesson acknowledgement is idempotent',
    () async {
      final fixture = _LocalFixture()..nativeAcknowledgments = true;
      addTearDown(fixture.session.dispose);
      await fixture.login();
      final controller = LocalLearningController(fixture.repository);
      addTearDown(controller.dispose);
      await controller.openLesson(_first);
      fixture.pendingWrite = Completer<void>();
      final submission = controller.completeLesson();
      await Future<void>.delayed(Duration.zero);
      expect(fixture.submissions, hasLength(1));
      fixture.done.add(
        _first,
      ); // Website wins the race after the app's preflight.
      fixture.pendingWrite!.complete();
      await submission;
      expect(controller.lesson?.completed, isTrue);
      expect(controller.progress?.completedItems, 1);
      expect(controller.nextLessonId, _second);
      expect(controller.canCompleteLesson, isFalse);
      expect(fixture.submissions, hasLength(1));
    },
  );

  test(
    'handoff summary cards share fresh native progress and deduplicate reads',
    () async {
      final fixture = _LocalFixture();
      addTearDown(fixture.session.dispose);
      await fixture.login();
      final home = LocalLearningController(
        fixture.repository,
        useNativeSummary: true,
      );
      final learning = LocalLearningController(
        fixture.repository,
        useNativeSummary: true,
      );
      final curriculum = LocalLearningController(fixture.repository);
      addTearDown(home.dispose);
      addTearDown(learning.dispose);
      addTearDown(curriculum.dispose);

      await Future.wait([
        home.refresh(force: false, summary: true),
        learning.refresh(force: false, summary: true),
      ]);
      expect(fixture.curriculumReads, 1);
      expect(home.progress?.percent, 0);
      expect(learning.progress, home.progress);
      expect(fixture.completionReads, 0);
      fixture.done.add(_first);
      await curriculum.syncNativeProgress();
      expect(home.progress, curriculum.progress);
      expect(learning.progress, curriculum.progress);
      expect(home.nextLessonId, _second);
      expect(learning.nextLessonId, _second);
      await home.refresh(force: false, summary: true);
      expect(fixture.curriculumReads, 2);
      await fixture.session.signOut();
      expect(home.progress, isNull);
      expect(learning.progress, isNull);
      expect(curriculum.progress, isNull);
    },
  );

  test(
    'handoff curriculum revocation clears reading before formal status returns',
    () async {
      final fixture = _LocalFixture();
      addTearDown(fixture.session.dispose);
      await fixture.login();
      final controller = LocalLearningController(fixture.repository);
      addTearDown(controller.dispose);
      await controller.openLesson(_first);
      expect(controller.lesson, isNotNull);
      fixture.locked.add(_first);
      fixture.pendingCompletionRead = Completer<void>();
      final refreshed = controller.syncNativeProgress();
      await Future<void>.delayed(Duration.zero);
      expect(controller.busy, isTrue);
      expect(controller.lesson, isNull);
      expect(controller.canCompleteLesson, isFalse);
      fixture.pendingCompletionRead!.complete();
      await refreshed;
      expect(controller.lesson, isNull);
      expect(controller.nextLessonId, _second);
    },
  );

  test(
    'handoff formal completion stays separate and reconciles by GET',
    () async {
      final fixture = _LocalFixture()
        ..nativeAcknowledgments = true
        ..eligible = false
        ..done.addAll([_first, _second]);
      addTearDown(fixture.session.dispose);
      await fixture.login();
      final controller = LocalLearningController(fixture.repository);
      addTearDown(controller.dispose);
      await controller.refresh();
      expect(controller.progress?.percent, 100);
      expect(controller.completion?.completed, isFalse);
      expect(controller.canCompleteCourse, isFalse);
      fixture.eligible = true;
      await controller.syncNativeProgress();
      expect(controller.canCompleteCourse, isTrue);
      fixture.loseCourseAcknowledgment = true;
      await controller.completeCourse();
      expect(controller.curriculum, isNotNull);
      expect(controller.canCompleteCourse, isFalse);
      await controller.completeCourse();
      await controller.refresh();
      expect(controller.completion?.completed, isTrue);
      expect(fixture.submissions, hasLength(1));
      fixture.loseCourseAcknowledgment = false;
      expect(await fixture.repository.completeCourse(), isNull);
      expect(fixture.submissions, hasLength(1));
    },
  );

  test(
    'drip account switch drops the earlier account outline and delayed lesson',
    () async {
      final f = _LocalFixture(completionEnabled: false);
      addTearDown(f.session.dispose);
      addTearDown(f.repository.courses.dispose);
      await f.login('jmc_test_drip_01');
      final original = LocalLearningController(f.repository);
      addTearDown(original.dispose);
      final pending = Completer<JsonResponse>();
      f.delayedLesson = pending.future;
      final opening = original.openLesson(_first);
      await Future<void>.delayed(Duration.zero);
      expect(f.lessonReads, [_first]);
      await f.session.signOut();
      await f.login();
      pending.complete(
        _ok({
          ...f._item(_first),
          'course_id': _course,
          'content_html': '<p>Previous account reading.</p>',
        }),
      );
      await opening;
      expect(original.curriculum, isNull);
      expect(original.lesson, isNull);

      f.delayedLesson = null;
      f.locked.add(_first);
      final current = LocalLearningController(f.repository);
      addTearDown(current.dispose);
      await current.refresh();
      expect(current.curriculum?.curriculum.items.first.accessible, isFalse);
      expect(current.nextLessonId, _second);
      expect(f.session.presentation.identity?.id, 8983);
    },
  );

  testWidgets(
    'content drip cards preserve the plain reason and native next item',
    (tester) async {
      final f = _LocalFixture(completionEnabled: false)..locked.add(_first);
      addTearDown(f.session.dispose);
      addTearDown(f.repository.courses.dispose);
      await f.login('jmc_test_drip_01');
      await tester.binding.setSurfaceSize(const Size(460, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final theme = await refinementTheme(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          builder: (_, child) => refinementCapture(child!),
          home: Scaffold(
            body: LocalLearningActions(
              courseTitle: 'LocalWP course',
              repository: f.repository,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open curriculum'));
      await tester.pumpAndSettle();
      final locked = find.widgetWithText(Card, 'Reading $_first');
      expect(
        find.descendant(of: locked, matching: find.byIcon(Icons.lock_outline)),
        findsOneWidget,
      );
      expect(find.text('Unlocks after the release date.'), findsOneWidget);
      expect(
        tester
            .widget<InkWell>(find.widgetWithText(InkWell, 'Reading $_first'))
            .onTap,
        isNull,
      );
      expect(f.lessonReads, isEmpty);
      await captureRefinement(tester, 'stakeholder-drip-fixture');
      await tester.tap(find.text('Continue Learning'));
      await tester.pumpAndSettle();
      expect(f.lessonReads, [_second]);
      final reads = f.curriculumReads;
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(f.curriculumReads, reads + 1);
      expect(locked, findsOneWidget);

      f.locked.clear();
      f.noNextItem = true;
      await tester.tap(find.byTooltip('Refresh curriculum access'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.lock_outline), findsNothing);
      expect(
        tester
            .widget<InkWell>(find.widgetWithText(InkWell, 'Reading $_first'))
            .onTap,
        isNotNull,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Continue Learning'),
            )
            .onPressed,
        isNull,
      );
      expect(f.lessonReads, [_second]);
      expect(f.submissions, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'content drip denial between outline and body refreshes access without sign-out',
    () async {
      final f = _LocalFixture(completionEnabled: false);
      addTearDown(f.session.dispose);
      addTearDown(f.repository.courses.dispose);
      await f.login('jmc_test_drip_01');
      final controller = LocalLearningController(f.repository);
      addTearDown(controller.dispose);
      await controller.openLesson(_first);
      expect(controller.lesson?.id, _first);
      f.lockDuringRead = _first;
      await controller.openLesson(_first);
      expect(controller.lesson, isNull);
      expect(controller.notice, 'Unlocks after the release date.');
      expect(controller.curriculum?.curriculum.items.first.accessible, isFalse);
      expect(controller.nextLessonId, _second);
      expect(f.session.presentation.status, FixtureSessionStatus.authenticated);
      expect(f.session.presentation.identity?.id, 8987);
      expect(f.refreshes, 0);
      expect(f.submissions, isEmpty);
    },
  );

  test(
    'lesson completion sends bearer authentication and zero body bytes',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final request = CoursesRequests.completeLesson(_course, _first);
      const token = 'fixture-bearer';
      final handled = server.first.then((incoming) async {
        expect(incoming.method, 'POST');
        expect(incoming.uri.path, request.route);
        expect(
          incoming.headers.value(HttpHeaders.authorizationHeader),
          'Bearer $token',
        );
        expect(incoming.contentLength, 0);
        expect(await incoming.expand((chunk) => chunk).toList(), isEmpty);
        incoming.response
          ..headers.contentType = ContentType.json
          ..write(
            fixture.success({
              'course_id': _course,
              'lesson_id': _first,
              'completed': true,
            }),
          );
        await incoming.response.close();
      });
      final response = await HttpOverrides.runWithHttpOverrides(
        () => const JsonClient().requestResponse(
          request.method,
          Uri.http('127.0.0.1:${server.port}', request.route),
          body: request.body,
          bearer: token,
        ),
        _LoopbackHttpOverrides(),
      );
      await handled;
      final parsed = request.parseDecoded(response.status, response.payload);
      expect(
        (parsed as CoursesSuccess<LessonCompletionResponse>).data.completed,
        isTrue,
      );
    },
  );

  test('mixed curriculum retains every native row and strips drip markup', () {
    final result = CoursesRequests.localCurriculum(_course).parseDecoded(
      200,
      _ok({
        'course_id': _course,
        'access_mode': 'enrolled',
        'topics': [
          for (final topic in [90, 20])
            {
              'id': topic,
              'title': 'Topic $topic',
              'items': [
                for (var n = 30; n > 0; n--)
                  {
                    'id': topic * 100 + n,
                    'title': 'Activity $n',
                    'type': n == 23 ? 'quiz' : 'lesson',
                    'access': n >= 23 ? 'locked' : 'available',
                    if (n != 23) 'lesson_type': 'reading',
                    'completed': false,
                    'unlock_message': n == 23
                        ? '<div>पहले &lt;em&gt;पाठ&lt;/em&gt;<br>पूरा करें &amp; review.</div><script>secret</script>'
                        : '<style>hidden</style>',
                  },
              ],
            },
        ],
        'progress': {'completed_items': 0, 'total_items': 60, 'percent': 0},
        'next_item_id': 2001,
      }).payload,
    );
    final data = (result as CoursesSuccess<LocalCurriculumResponse>).data;
    expect(data.topics.map((t) => t.id), [90, 20]);
    expect(data.curriculum.items.map((item) => item.id), [
      for (final topic in [90, 20])
        for (var n = 30; n > 0; n--) topic * 100 + n,
    ]);
    expect(data.curriculum.items[7].type, CourseItemType.quiz);
    expect(data.curriculum.items[7].accessible, isFalse);
    expect(
      data.curriculum.items[7].unlockMessage,
      'पहले पाठ पूरा करें & review.',
    );
    expect(data.curriculum.items.first.unlockMessage, isNull);
    expect(data.curriculum.nextLessonId, 2001);
  });

  test(
    'native curriculum trusts only a supported and accessible server next item',
    () {
      final full = CoursesRequests.localCurriculum(_course).parseDecoded(
        200,
        _ok({
          'course_id': _course,
          'access_mode': 'enrolled',
          'topics': [
            {
              'id': 26540,
              'title': 'Title',
              'items': [
                {
                  'id': _first,
                  'title': 'Locked',
                  'type': 'lesson',
                  'access': 'locked',
                  'completed': false,
                  'lesson_type': 'reading',
                },
              ],
            },
          ],
          'progress': {'completed_items': 0, 'total_items': 1, 'percent': 0},
          'next_item_id': _first,
        }).payload,
      );
      final data = (full as CoursesSuccess<LocalCurriculumResponse>).data;
      expect(data.curriculum.nextLessonId, isNull);
      expect(data.progress.percent, 0);
      final routes = localProtectedLearningRoutes(completion: true);
      expect(routes.where((route) => route.method == 'POST'), hasLength(3));
      expect(
        routes.every(
          (route) => route.bearer && !route.body && route.query == null,
        ),
        isTrue,
      );
      expect(routes.any((route) => route.path.endsWith('/enroll')), isFalse);
      expect(
        localProtectedLearningRoutes(
          completion: false,
        ).every((route) => route.method == 'GET'),
        isTrue,
      );
    },
  );

  test(
    'duplicate submissions are blocked and each successful lesson refresh reads both sources',
    () async {
      final fixture = _LocalFixture();
      addTearDown(fixture.session.dispose);
      await fixture.login();
      final controller = LocalLearningController(fixture.repository);
      addTearDown(controller.dispose);
      await controller.refresh();
      await controller.openLesson(_first, resume: true);
      fixture.pendingWrite = Completer<void>();
      final first = controller.completeLesson();
      await controller.completeLesson();
      expect(controller.progress?.percent, 0);
      fixture.pendingWrite!.complete();
      await first;
      expect(fixture.submissions, hasLength(1));
      expect(controller.progress?.percent, 50);
      expect(controller.nextLessonId, _second);
      expect(controller.completion?.completed, false);

      await controller.openLesson(_second, resume: true);
      final beforeCurriculum = fixture.curriculumReads;
      final beforeStatus = fixture.completionReads;
      fixture.pendingWrite = Completer<void>();
      final second = controller.completeLesson();
      // Wait for the successful preflight to dispatch the pending POST.
      await Future<void>.delayed(Duration.zero);
      expect(fixture.submissions, hasLength(2));
      fixture.failCurriculum = true;
      fixture.pendingWrite!.complete();
      await second;
      expect(fixture.curriculumReads - beforeCurriculum, 2);
      expect(fixture.completionReads - beforeStatus, 2);
      expect(controller.curriculum, isNull);
      expect(controller.completion?.progress.percent, 100);
      expect(controller.completion?.completed, false);
      expect(controller.canCompleteCourse, isFalse);
      expect(controller.lesson?.completed, isTrue);
      expect(controller.lesson?.contentHtml, contains('Read safely.'));
      expect(
        controller.notice,
        contains('Course progress could not be fully refreshed'),
      );
    },
  );

  test(
    'formal completion depends on can_complete and is sequentially idempotent',
    () async {
      final fixture = _LocalFixture()..done.addAll([_first, _second]);
      addTearDown(fixture.session.dispose);
      await fixture.login();
      final controller = LocalLearningController(fixture.repository);
      addTearDown(controller.dispose);
      fixture.eligible = false;
      await controller.refresh();
      expect(controller.progress?.percent, 100);
      expect(controller.completion?.completed, false);
      expect(controller.canCompleteCourse, isFalse);
      fixture.eligible = true;
      await controller.refresh();
      expect(controller.canCompleteCourse, isTrue);
      await controller.completeCourse();
      expect(controller.completion?.completed, true);
      expect(controller.canCompleteCourse, isFalse);
      expect(await fixture.repository.completeCourse(), isNull);
      expect(fixture.submissions, hasLength(1));
    },
  );

  test(
    'handoff locks purge reading and session rejections are never replayed',
    () async {
      final fixture = _LocalFixture();
      addTearDown(fixture.session.dispose);
      await fixture.login();
      final controller = LocalLearningController(fixture.repository);
      addTearDown(controller.dispose);
      await controller.openLesson(_first);
      fixture.lessonWriteFailure = _error(403, 'CONTENT_LOCKED');
      await controller.completeLesson();
      expect(controller.notice, 'Content locked.');
      expect(controller.lesson, isNull);
      expect(controller.canCompleteLesson, isFalse);
      await controller.openLesson(_first);
      fixture.lessonWriteFailure = _error(401, 'TOKEN_EXPIRED');
      await controller.completeLesson();
      expect(fixture.refreshes, 1);
      expect(fixture.submissions, hasLength(2));
      await fixture.login('jmc_test_student_02');
      expect(controller.progress, isNull);
      expect(await fixture.repository.completeLesson(_first), isNull);
      expect(await fixture.repository.completeCourse(), isNull);
      expect(fixture.submissions, hasLength(2));
    },
  );

  test(
    'a lost acknowledgement requires a read-only check and never resubmits a completed lesson',
    () async {
      final fixture = _LocalFixture();
      addTearDown(fixture.session.dispose);
      await fixture.login();
      final controller = LocalLearningController(fixture.repository);
      addTearDown(controller.dispose);
      await controller.openLesson(_first);
      fixture.lessonWriteFailure = (status: 200, payload: <String, Object?>{});
      await controller.completeLesson();
      expect(controller.lesson?.contentHtml, contains('Read safely.'));
      expect(controller.canCompleteLesson, isFalse);
      expect(controller.canCheckLessonCompletion, isTrue);
      fixture.done.add(_first);
      await controller.checkLessonCompletion();
      expect(controller.lesson?.completed, isTrue);
      expect(controller.progress?.percent, 50);
      await controller.completeLesson();
      expect(fixture.submissions, hasLength(1));
    },
  );

  testWidgets(
    'ambiguous HTTP 503 checks once and retains manual status verification',
    (tester) async {
      final fixture = _LocalFixture()
        ..lessonWriteFailure = _error(503, 'DEPENDENCY_UNAVAILABLE')
        ..deferCompletionUntilWrite = true;
      addTearDown(fixture.session.dispose);
      await fixture.login();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LocalLearningActions(
              courseTitle: 'Synthetic course 26539',
              repository: fixture.repository,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue Learning'));
      await tester.pumpAndSettle();
      fixture.pendingCompletionRead = Completer<void>();
      await tester.tap(find.text('Mark as Complete'));
      await tester.pump();
      expect(find.text('Checking completion…'), findsOneWidget);
      expect(find.text('Check completion status'), findsNothing);
      fixture.pendingCompletionRead!.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('Read safely.'), findsOneWidget);
      expect(
        find.textContaining('Lesson completion could not yet be confirmed'),
        findsOneWidget,
      );
      expect(find.text('Mark as Complete'), findsNothing);
      await tester.tap(find.text('Check completion status'));
      await tester.pumpAndSettle();
      expect(find.textContaining('This lesson is incomplete.'), findsOneWidget);
      expect(find.text('Mark as Complete'), findsNothing);
      expect(fixture.submissions, hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'an incomplete reconciliation still blocks a second completion after reopening',
    () async {
      final fixture = _LocalFixture()
        ..lessonWriteFailure = _error(503, 'DEPENDENCY_UNAVAILABLE');
      addTearDown(fixture.session.dispose);
      await fixture.login();
      final first = LocalLearningController(fixture.repository);
      addTearDown(first.dispose);
      await first.openLesson(_first);
      expect(first.canCompleteLesson, true);
      await first.completeLesson();
      expect(first.lesson?.completed, false);
      final reopened = LocalLearningController(fixture.repository);
      addTearDown(reopened.dispose);
      await reopened.openLesson(_first);
      expect(reopened.canCompleteLesson, false);
      expect(reopened.canCheckLessonCompletion, true);
      await reopened.checkLessonCompletion();
      expect(reopened.lesson?.completed, false);
      expect(await fixture.repository.completeLesson(_first), isNull);
      expect(fixture.submissions, hasLength(1));
    },
  );

  test('a reading response from a replaced session stays hidden', () async {
    final fixture = _LocalFixture();
    addTearDown(fixture.session.dispose);
    await fixture.login();
    final controller = LocalLearningController(fixture.repository);
    addTearDown(controller.dispose);
    final pending = Completer<JsonResponse>();
    fixture.delayedLesson = pending.future;
    final request = controller.openLesson(_first);
    await Future<void>.delayed(Duration.zero);
    await fixture.login('jmc_test_student_02');
    pending.complete(
      _ok({
        ...fixture._item(_first),
        'course_id': _course,
        'content_html': '<p>Previous session reading</p>',
      }),
    );
    await request;
    expect(controller.lesson, isNull);
    expect(controller.curriculum, isNull);
    expect(controller.canCompleteLesson, isFalse);
  });

  testWidgets(
    'curriculum offers formal course completion only when the server allows it',
    (tester) async {
      final fixture = _LocalFixture()
        ..done.addAll([_first, _second])
        ..eligible = false;
      addTearDown(fixture.session.dispose);
      await fixture.login();
      final theme = await refinementTheme(tester);
      await tester.binding.setSurfaceSize(const Size(460, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          builder: (_, child) => refinementCapture(child!),
          home: Scaffold(
            body: LocalLearningActions(
              courseTitle: 'Synthetic course 26539',
              repository: fixture.repository,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Learning items completed. Course completion is recorded separately.',
        ),
        findsOneWidget,
      );
      await captureRefinement(tester, 'optimized-completed-course-actions');
      await tester.tap(find.text('Review curriculum'));
      await tester.pumpAndSettle();
      expect(find.text('2 of 2 items completed'), findsOneWidget);
      expect(find.text('Complete Course'), findsNothing);
      expect(find.text('Course completion confirmed.'), findsNothing);
      expect(fixture.submissions, isEmpty);

      fixture.eligible = true;
      await tester.tap(find.text('Learning progress'));
      await tester.pumpAndSettle();
      expect(find.text('Eligible for course completion.'), findsOneWidget);
      expect(find.text('Complete Course'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Complete Course'), findsOneWidget);
      await captureRefinement(
        tester,
        'native-progress-03-formal-eligible-fixture',
      );

      final readsBeforeSubmit = fixture.completionReads;
      final curriculumReadsBeforeSubmit = fixture.curriculumReads;
      await tester.tap(find.text('Complete Course'));
      await tester.pumpAndSettle();
      expect(fixture.submissions, [
        CoursesRequests.localCompletion(_course, submit: true).route,
      ]);
      expect(fixture.completionReads - readsBeforeSubmit, 2);
      expect(fixture.curriculumReads - curriculumReadsBeforeSubmit, 1);
      expect(find.text('Course completion confirmed.'), findsOneWidget);
      expect(find.text('Complete Course'), findsNothing);
      await captureRefinement(
        tester,
        'native-progress-04-formally-completed-fixture',
      );

      await tester.tap(find.text('Learning progress'));
      await tester.pumpAndSettle();
      expect(find.text('Course completion confirmed.'), findsOneWidget);
      expect(find.text('Complete Course'), findsNothing);
      expect(fixture.submissions, hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'My Learning actions reuse curriculum, reading and native progress screens',
    (tester) async {
      final fixture = _LocalFixture();
      addTearDown(fixture.session.dispose);
      await fixture.login();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LocalLearningActions(
              courseTitle: 'Synthetic course 26539',
              repository: fixture.repository,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Course progress'), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);
      expect(find.text('0 of 2 items completed'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byWidgetPredicate(
                (widget) =>
                    widget is LinearProgressIndicator &&
                    widget.semanticsLabel == 'Course progress',
              ),
            )
            .value,
        0,
      );
      await tester.tap(find.text('Open curriculum'));
      await tester.pumpAndSettle();
      expect(find.text('Native topic'), findsOneWidget);
      await tester.tap(find.text('Continue Learning'));
      await tester.pumpAndSettle();
      expect(find.textContaining('First point'), findsOneWidget);
      await tester.tap(find.text('Mark as Complete'));
      await tester.pumpAndSettle();
      expect(find.text('Lesson completion confirmed.'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('1 of 2 items completed'), findsOneWidget);
      await tester.tap(find.text('Learning progress'));
      await tester.pumpAndSettle();
      expect(
        find.text('Course completion requirements are unmet.'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

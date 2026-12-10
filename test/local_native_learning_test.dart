import 'dart:async';
import 'dart:convert';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_local/controlled_accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/fixture_session_controller.dart';
import 'package:jmc_app_v2/features/courses_access/local_learning_controller.dart';
import 'package:jmc_app_v2/features/courses_contract/course_fixture_adapter.dart';
import 'package:jmc_app_v2/features/courses_contract/course_requests.dart';
import 'package:jmc_app_v2/features/courses_contract/course_responses.dart';
import 'package:jmc_app_v2/features/courses_repository/local_learning_repository.dart';
import 'package:jmc_app_v2/features/courses_repository/session_courses_repository.dart';
import 'package:jmc_app_v2/features/learner/enrolled_curriculum_page.dart';
import 'package:jmc_app_v2/shared/json_client.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;

const _course = 26539;
const _first = 26541;
const _second = 26542;

class _LoopbackHttpOverrides extends HttpOverrides {}

JsonResponse _ok(Map<String, Object?> data) =>
    (status: 200, payload: jsonDecode(fixture.success(data)));

JsonResponse _error(int status, String code) =>
    (status: status, payload: jsonDecode(fixture.jmcError(code)));

class _LocalFixture {
  _LocalFixture() {
    session = FixtureSessionController(
      clock: () => fixture.fixtureClock,
      repository: ControlledAccountsRepository((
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
            ? 8983
            : approvedLocalStudents[body!['identifier']];
        return _ok({
          ...fixture.session(rotated: rotated),
          'user': {'id': userId, 'display_name': 'Approved fixture student'},
        });
      }),
    );
    repository = LocalLearningRepository(
      SessionCoursesRepository(
        session: session,
        origin: Uri.parse('https://jmc-dev.local'),
        request: _request,
      ),
      completionEnabled: true,
    );
  }

  late final FixtureSessionController session;
  late final LocalLearningRepository repository;
  final submissions = <String>[];
  final done = <int>{};
  bool eligible = true;
  bool formallyCompleted = false;
  bool failCurriculum = false;
  int refreshes = 0;
  int completionReads = 0;
  int curriculumReads = 0;
  Future<JsonResponse>? delayedLesson;
  JsonResponse? lessonWriteFailure;
  Completer<void>? pendingWrite;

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
    'title': 'Reading $id',
    'access': 'available',
    'type': 'lesson',
    'completed': done.contains(id),
    'lesson_type': 'reading',
  };

  Future<JsonResponse> _request(
    String method,
    Uri uri, {
    String? bearer,
    Map<String, Object?>? body,
    void Function(int, Duration)? onResponse,
  }) async {
    expect(uri.origin, 'https://jmc-dev.local');
    expect(uri.hasQuery, isFalse);
    expect(body, isNull);
    expect(bearer, isNotNull);
    switch ((method, uri.pathSegments.last)) {
      case ('GET', 'entitlement'):
        final entitled = session.presentation.identity?.id == 8983;
        return _ok({
          'course_id': _course,
          'entitled': entitled,
          'reason': entitled ? null : 'ENROLLMENT_REQUIRED',
        });
      case ('GET', 'curriculum'):
        curriculumReads++;
        if (failCurriculum) return _error(503, 'DEPENDENCY_UNAVAILABLE');
        return _ok({
          'course_id': _course,
          'access_mode': 'enrolled',
          'topics': [
            {
              'id': 26540,
              'title': 'Native topic',
              'items': [_item(_first), _item(_second)],
            },
          ],
          'progress': _progress(),
          'next_item_id': [
            _first,
            _second,
          ].where((id) => !done.contains(id)).firstOrNull,
        });
      case ('GET', 'completion'):
        completionReads++;
        return _completion();
      case ('GET', final segment):
        final id = int.parse(segment);
        if (delayedLesson case final pending?) return pending;
        return _ok({
          ..._item(id),
          'course_id': _course,
          'content_html': '<p>Read safely.</p><ul><li>First point</li></ul>',
        });
      case ('POST', 'complete'):
        submissions.add(uri.path);
        final id = int.parse(uri.pathSegments[4]);
        if (id == _course) {
          if (!formallyCompleted && (!eligible || done.length != 2)) {
            return _error(403, 'CONTENT_LOCKED');
          }
          formallyCompleted = true;
          return _completion();
        }
        if (lessonWriteFailure case final failure?) return failure;
        await pendingWrite?.future;
        done.add(id);
        return _ok({'course_id': _course, 'lesson_id': id, 'completed': true});
      default:
        throw StateError('Unexpected LocalWP request: $method ${uri.path}');
    }
  }

  JsonResponse _completion() => _ok({
    'course_id': _course,
    'completed': formallyCompleted,
    'can_complete': eligible && done.length == 2 && !formallyCompleted,
    'progress': _progress(),
  });
}

void main() {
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
      expect(fixture.completionReads - beforeStatus, 1);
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
      final repeated = await fixture.repository.completeCourse();
      expect(
        (repeated as AccountsSuccess<LocalCourseCompletion>).data,
        controller.completion,
      );
      expect(fixture.submissions, hasLength(2));
    },
  );

  test(
    'a completion rejection is not replayed and can never mutate the control account',
    () async {
      final fixture = _LocalFixture();
      addTearDown(fixture.session.dispose);
      await fixture.login();
      final controller = LocalLearningController(fixture.repository);
      addTearDown(controller.dispose);
      await controller.openLesson(_first);
      fixture.lessonWriteFailure = _error(403, 'CONTENT_LOCKED');
      await controller.completeLesson();
      expect(controller.notice, contains('lesson is locked'));
      expect(controller.lesson?.contentHtml, contains('Read safely.'));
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
    'completion HTTP 503 keeps the reading and offers a status check',
    (tester) async {
      final fixture = _LocalFixture()
        ..lessonWriteFailure = _error(503, 'DEPENDENCY_UNAVAILABLE');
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
      await tester.tap(find.text('Mark Complete'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Read safely.'), findsOneWidget);
      expect(
        find.textContaining('Lesson completion is unavailable on LocalWP'),
        findsOneWidget,
      );
      expect(find.text('Mark Complete'), findsNothing);
      await tester.tap(find.text('Check completion status'));
      await tester.pumpAndSettle();
      expect(find.text('This lesson is incomplete.'), findsOneWidget);
      expect(fixture.submissions, hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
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
      await tester.tap(find.text('Open curriculum'));
      await tester.pumpAndSettle();
      expect(
        find.text('Progress: 100% (2 of 2 items completed)'),
        findsOneWidget,
      );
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
      expect(find.textContaining('Progress: 0%'), findsOneWidget);
      await tester.tap(find.text('Open curriculum'));
      await tester.pumpAndSettle();
      expect(find.text('Native topic'), findsOneWidget);
      await tester.tap(find.text('Continue Learning'));
      await tester.pumpAndSettle();
      expect(find.textContaining('First point'), findsOneWidget);
      await tester.tap(find.text('Mark Complete'));
      await tester.pumpAndSettle();
      expect(find.text('Lesson completion confirmed.'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.textContaining('Progress: 50%'), findsOneWidget);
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

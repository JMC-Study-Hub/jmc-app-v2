import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_repository/accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_repository/fixture_accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/fixture_session_controller.dart';
import 'package:jmc_app_v2/features/courses_access/fixture_course_access_controller.dart';
import 'package:jmc_app_v2/features/courses_contract/course_fixture_adapter.dart';
import 'package:jmc_app_v2/features/courses_contract/course_requests.dart';
import 'package:jmc_app_v2/features/courses_contract/course_responses.dart';
import 'package:jmc_app_v2/features/courses_repository/course_access_fixtures.dart';
import 'package:jmc_app_v2/features/courses_repository/fixture_courses_repository.dart';

import 'fixtures/accounts_contract_fixtures.dart' as accounts;

const _actor = (accountId: 101, expired: false);
const _otherActor = (accountId: 102, expired: false);

T _data<T>(CoursesResult<T>? result) => (result as CoursesSuccess<T>).data;

void _error(CoursesResult<Object?>? result, int status, String code) {
  expect(result, isA<CoursesFailure<Object?>>());
  final failure = result as CoursesFailure<Object?>;
  expect(failure.status, status);
  expect(failure.code, code);
}

final class _Gate {
  final arrived = Completer<void>();
  final release = Completer<void>();
}

final class _Probe implements CoursesRepository {
  _Probe(this.delegate);
  final CoursesRepository delegate;
  final calls = <CoursesOperation>[];
  final gates = <CoursesOperation, _Gate>{};
  final replacements = <CoursesOperation, CoursesFixtureResponse?>{};

  @override
  FixtureCoursePresentation? presentation(int courseId) =>
      delegate.presentation(courseId);

  @override
  Future<CoursesResult<T>> send<T>(
    CoursesRequest<T> request, {
    FixtureCoursesActor? actor,
  }) async {
    final operation = request.operation;
    calls.add(operation);
    final gate = gates.remove(operation);
    final result = replacements.containsKey(operation)
        ? request.parse(
            replacements[operation] ?? (throw const FixtureCoursesOffline()),
          )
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
  bool secondAccount = false;

  @override
  Future<AccountsResult<Response>>
  send<Request extends AccountsRequest, Response>(
    AccountsEndpoint<Request, Response> endpoint,
    Request request, {
    String? accessToken,
  }) async {
    if (secondAccount && endpoint == AccountsEndpoints.login) {
      return endpoint.parse(
        status: 200,
        json: accounts.success({
          ...accounts.session(),
          'user': {'id': 102, 'display_name': 'Second Sample'},
        }),
      );
    }
    return _fixture.send(endpoint, request, accessToken: accessToken);
  }
}

final class _Harness {
  _Harness(CoursesRepository repository) {
    probe = _Probe(repository);
    session = FixtureSessionController(
      repository: accountsRepository,
      clock: () => now,
    );
    controller = FixtureCourseAccessController(
      repository: probe,
      accounts: session,
    )..selectCourse(101);
    addTearDown(() {
      controller.dispose();
      session.dispose();
    });
  }

  final accountsRepository = _AccountsSwitch();
  DateTime now = accounts.fixtureClock;
  late final _Probe probe;
  late final FixtureSessionController session;
  late final FixtureCourseAccessController controller;

  Future<void> login({bool other = false}) {
    accountsRepository.secondAccount = other;
    return session.login(
      LoginRequest(
        identifier: accounts.fixtureIdentifier,
        password: accounts.fixturePassword,
      ),
    );
  }
}

FixtureCoursesRepository _script(
  Map<CoursesFixtureKey, CoursesFixtureResponse?> responses,
) => FixtureCoursesRepository(
  courses: {101: FixtureCoursePresentation()},
  learners: {101: FixtureLearnerPlan(responses: responses)},
);

void main() {
  test(
    'Guest outline and preview stay public, cannot complete, and never create a session',
    () async {
      final repository = createCourseAccessFixture();
      final harness = _Harness(repository);
      final controller = harness.controller;
      final outline = _data(await controller.outline());
      expect(outline.topics.single.items.map((item) => item.id), [201, 202]);
      final reading = _data(await controller.preview(201));
      expect(reading.canComplete, isFalse);
      expect(reading.accessMode, PreviewAccessMode.preview);
      expect(harness.session.presentation.identity, isNull);
      expect(controller.access, FixtureCourseAccess.unchecked);
      expect(controller.entitlement, isNull);
      expect(await controller.readLesson(202), isNull);
      _error(controller.entitlement, 401, 'AUTH_REQUIRED');
      _error(
        await repository.send(
          CoursesRequests.preview(101, 201),
          actor: (accountId: 999, expired: false),
        ),
        401,
        'SESSION_REVOKED',
      );
      _error(
        await repository.send(
          CoursesRequests.preview(101, 201),
          actor: (accountId: 101, expired: true),
        ),
        401,
        'TOKEN_EXPIRED',
      );
      _error(
        await repository.send(CoursesRequests.preview(102, 201)),
        404,
        'RESOURCE_NOT_FOUND',
      );
    },
  );

  test(
    'Actor, course and repository instances are independently scoped',
    () async {
      final repository = createCourseAccessFixture();
      final otherInstance = createCourseAccessFixture();
      final entitled = CoursesRequests.entitlement(101);
      expect(
        _data(await repository.send(entitled, actor: _actor)).entitled,
        isTrue,
      );
      expect(
        _data(await repository.send(entitled, actor: _otherActor)).reason,
        'ENROLLMENT_REQUIRED',
      );
      expect(
        _data(
          await repository.send(
            CoursesRequests.entitlement(102),
            actor: _actor,
          ),
        ).reason,
        'ENROLLMENT_REQUIRED',
      );
      _error(
        await repository.send(CoursesRequests.entitlement(999), actor: _actor),
        404,
        'RESOURCE_NOT_FOUND',
      );
      _error(
        await repository.send(
          CoursesRequests.protectedLesson(101, 202),
          actor: _otherActor,
        ),
        403,
        'ENROLLMENT_REQUIRED',
      );

      await repository.send(CoursesRequests.enroll(101), actor: _otherActor);
      expect(
        _data(await repository.send(entitled, actor: _otherActor)).entitled,
        isTrue,
      );
      expect(
        _data(await otherInstance.send(entitled, actor: _otherActor)).entitled,
        isFalse,
      );
      expect(
        _data(
          await repository.send(
            CoursesRequests.entitlement(102),
            actor: _otherActor,
          ),
        ).entitled,
        isFalse,
      );
    },
  );

  test(
    'Enrollment independently rereads entitlement, learning and curriculum',
    () async {
      final harness = _Harness(createCourseAccessFixture());
      await harness.login(other: true);
      final controller = harness.controller;
      final before = _data(await controller.loadLearning());
      expect(before.items, isEmpty);
      expect(before.pagination.totalItems, 1);
      harness.probe.calls.clear();
      expect(
        _data(await controller.enroll()).enrollmentStatus,
        EnrollmentStatus.enrolled,
      );
      expect(harness.probe.calls, [
        CoursesOperation.enroll,
        CoursesOperation.entitlement,
        CoursesOperation.learning,
        CoursesOperation.curriculum,
      ]);
      expect(controller.access, FixtureCourseAccess.entitled);
      expect(controller.learning?.items.single.id, 101);
      expect(controller.curriculum?.nextLessonId, 202);

      final page = _data(await controller.loadLearning(page: 2, perPage: 1));
      expect(page.items, isEmpty);
      expect(page.pagination.totalItems, 2);
      expect(page.pagination.totalPages, 2);
      expect(controller.access, FixtureCourseAccess.entitled);
    },
  );

  test('An acknowledgment alone cannot grant access', () async {
    final harness = _Harness(
      _script({
        CoursesRequests.enroll(101).fixtureKey: CoursesFixtureResponse.success({
          'course_id': 101,
          'enrollment_status': 'enrolled',
        }),
      }),
    );
    await harness.login();
    final controller = harness.controller;
    expect(_data(await controller.enroll()).courseId, 101);
    expect(controller.access, FixtureCourseAccess.denied);
    expect(_data(controller.entitlement).reason, 'ENROLLMENT_REQUIRED');
    expect(controller.learning?.pagination.totalItems, 0);
    expect(controller.curriculum, isNull);
    expect(await controller.readLesson(202), isNull);
    expect(
      harness.probe.calls.where((op) => op == CoursesOperation.protectedLesson),
      isEmpty,
    );
  });

  test(
    'Unresolved enrollment outcomes do not trigger optimistic refresh or access',
    () async {
      for (final (status, code) in [
        (409, 'ENROLLMENT_PENDING'),
        (409, 'ENROLLMENT_NOT_CONFIRMED'),
        (403, 'ACCESS_DENIED'),
        (409, 'OPERATION_IN_PROGRESS'),
        (503, 'DEPENDENCY_UNAVAILABLE'),
      ]) {
        final harness = _Harness(
          _script({
            CoursesRequests.enroll(101).fixtureKey:
                CoursesFixtureResponse.failure(status, code),
          }),
        );
        await harness.login();
        _error(await harness.controller.enroll(), status, code);
        expect(harness.controller.access, FixtureCourseAccess.unchecked);
        expect(harness.probe.calls, [CoursesOperation.enroll]);
      }
    },
  );

  for (final mode in FixtureDripMode.values) {
    test(
      '${mode.name} fixture distinguishes native lock, access and dependency failure',
      () async {
        for (final outcome in FixtureDripOutcome.values) {
          final harness = _Harness(
            createCourseAccessFixture(dripMode: mode, dripOutcome: outcome),
          );
          final controller = harness.controller;
          await harness.login();
          final curriculum = _data(await controller.loadCurriculum());
          expect(controller.coursePresentation?.dripMode, mode);
          expect(curriculum.items.map((item) => item.id), [
            201,
            202,
            203,
            204,
            205,
          ]);
          final lesson = curriculum.items[2];
          expect(lesson.mobileAvailable, isTrue);
          expect(lesson.completed, isFalse);
          expect(curriculum.items.last.type, CourseItemType.quiz);
          final result = await controller.readLesson(203);
          switch (outcome) {
            case FixtureDripOutcome.locked:
              expect(lesson.accessible, isFalse);
              _error(result, 403, 'CONTENT_LOCKED');
            case FixtureDripOutcome.accessible:
              expect(lesson.accessible, isTrue);
              expect(_data(result).id, 203);
            case FixtureDripOutcome.dependencyUnavailable:
              expect(lesson.accessible, isFalse);
              _error(result, 503, 'DEPENDENCY_UNAVAILABLE');
          }
          final status = _data(await controller.loadCompletion());
          expect(status.reason, 'DEPENDENCY_UNAVAILABLE');
          _error(
            await controller.completeCourse(),
            503,
            'DEPENDENCY_UNAVAILABLE',
          );
        }
      },
    );
  }

  test(
    'Video is a fixture annotation and never supplies reading or completion',
    () async {
      final harness = _Harness(
        createCourseAccessFixture(dripMode: FixtureDripMode.unlockByDate),
      );
      await harness.login();
      final controller = harness.controller;
      final items = _data(await controller.loadCurriculum()).items;
      expect(items[3].accessible, isTrue);
      expect(items[3].mobileAvailable, isFalse);
      expect(controller.isVideoPresentation(204), isTrue);
      expect(controller.isVideoPresentation(205), isFalse);
      _error(await controller.readLesson(204), 503, 'DEPENDENCY_UNAVAILABLE');
      _error(await controller.completeLesson(204), 403, 'ACCESS_DENIED');
      _error(await controller.readLesson(205), 404, 'RESOURCE_NOT_FOUND');
    },
  );

  test(
    'Reading acknowledgment refreshes configured progress without completing the course',
    () async {
      final harness = _Harness(createCourseAccessFixture());
      final controller = harness.controller;
      await harness.login();
      expect(
        _data(await controller.loadCompletion()).reason,
        'COMPLETION_REQUIREMENTS_UNMET',
      );
      _error(
        await controller.completeCourse(),
        403,
        'COMPLETION_REQUIREMENTS_UNMET',
      );
      harness.probe.calls.clear();
      expect(_data(await controller.completeLesson(202)).completed, isTrue);
      expect(harness.probe.calls, [
        CoursesOperation.entitlement,
        CoursesOperation.completeLesson,
        CoursesOperation.entitlement,
        CoursesOperation.curriculum,
        CoursesOperation.completion,
      ]);
      expect(controller.curriculum?.progressPercent, 100);
      expect(controller.curriculum?.nextLessonId, isNull);
      expect(controller.completion?.completed, isFalse);
      expect(controller.completion?.canComplete, isTrue);
      expect(_data(await controller.completeCourse()).completed, isTrue);
      expect(controller.completion?.completed, isTrue);
      expect(controller.completion?.canComplete, isFalse);
      expect(_data(await controller.completeCourse()).completed, isTrue);
    },
  );

  test(
    'An uncertain completion response preserves prior validated display data',
    () async {
      final harness = _Harness(createCourseAccessFixture());
      final controller = harness.controller;
      await harness.login();
      await controller.loadCurriculum();
      await controller.loadCompletion();
      for (final code in [
        'COMPLETION_NOT_CONFIRMED',
        'OPERATION_IN_PROGRESS',
      ]) {
        harness.probe.replacements[CoursesOperation.completeLesson] =
            CoursesFixtureResponse.failure(409, code);
        _error(await controller.completeLesson(202), 409, code);
        expect(controller.curriculum?.progressPercent, 25);
        expect(controller.completion?.completed, isFalse);
      }
      harness.probe.replacements[CoursesOperation.completeLesson] =
          CoursesFixtureResponse.success({
            'course_id': 101,
            'lesson_id': 999,
            'completed': true,
          });
      expect(await controller.completeLesson(202), isNull);
      expect(controller.curriculum?.progressPercent, 25);
    },
  );

  test(
    'An acknowledged completion does not replace a separately unconfirmed status',
    () async {
      final harness = _Harness(
        createCourseAccessFixture(alreadyCompleted: true),
      );
      await harness.login();
      harness.probe.replacements[CoursesOperation.completion] =
          CoursesFixtureResponse.success({
            'course_id': 101,
            'completed': false,
            'can_complete': true,
            'reason': null,
          });
      expect(
        _data(await harness.controller.completeCourse()).completed,
        isTrue,
      );
      expect(harness.controller.completion?.completed, isFalse);
      expect(harness.controller.curriculum?.progressPercent, 100);
    },
  );

  test(
    'Malformed or offline current access cannot use a previous positive result',
    () async {
      final harness = _Harness(createCourseAccessFixture());
      final controller = harness.controller;
      await harness.login();
      final original = _data(await controller.loadCurriculum());
      harness.probe.replacements[CoursesOperation.entitlement] =
          CoursesFixtureResponse.success({
            'course_id': 102,
            'entitled': true,
            'reason': null,
          });
      expect(await controller.readLesson(202), isNull);
      expect(controller.access, FixtureCourseAccess.unavailable);
      expect(controller.entitlement, isNull);
      expect(identical(controller.curriculum, original), isTrue);
      expect(
        harness.probe.calls.where(
          (op) => op == CoursesOperation.protectedLesson,
        ),
        isEmpty,
      );
      harness.probe.replacements[CoursesOperation.entitlement] = null;
      expect(await controller.checkEntitlement(), isNull);
      expect(controller.access, FixtureCourseAccess.offline);
      harness.probe.replacements[CoursesOperation.entitlement] =
          CoursesFixtureResponse.failure(503, 'DEPENDENCY_UNAVAILABLE');
      _error(
        await controller.checkEntitlement(),
        503,
        'DEPENDENCY_UNAVAILABLE',
      );
      expect(controller.access, FixtureCourseAccess.unavailable);
    },
  );

  test(
    'Wrong-course and wrong-lesson payloads fail closed before content is returned',
    () async {
      final harness = _Harness(createCourseAccessFixture());
      final controller = harness.controller;
      await harness.login();
      for (final (courseId, lessonId) in [(102, 202), (101, 201)]) {
        harness.probe.replacements[CoursesOperation.protectedLesson] =
            CoursesFixtureResponse.success({
              'id': lessonId,
              'course_id': courseId,
              'title': 'Mismatched fixture',
              'content_html': '<p>Should not be returned.</p>',
              'completed': false,
            });
        expect(await controller.readLesson(202), isNull);
      }
      harness.probe.replacements[CoursesOperation.preview] =
          CoursesFixtureResponse.success({
            'id': 201,
            'course_id': 102,
            'title': 'Mismatched fixture',
            'content_html': '<p>Should not be returned.</p>',
            'access_mode': 'preview',
            'can_complete': false,
          });
      expect(await controller.preview(201), isNull);
    },
  );

  test(
    'Delayed course reads cannot restore access after account switch or sign-out',
    () async {
      final harness = _Harness(createCourseAccessFixture());
      final controller = harness.controller;
      await harness.login();
      await controller.loadCurriculum();
      await controller.loadLearning();

      final gate = _Gate();
      harness.probe.gates[CoursesOperation.curriculum] = gate;
      final delayed = controller.loadCurriculum();
      await gate.arrived.future;
      await harness.login(other: true);
      expect(controller.curriculum, isNull);
      expect(controller.learning, isNull);
      expect(controller.access, FixtureCourseAccess.unchecked);
      gate.release.complete();
      expect(await delayed, isNull);
      expect(_data(await controller.checkEntitlement()).entitled, isFalse);

      final entitlementGate = _Gate();
      harness.probe.gates[CoursesOperation.entitlement] = entitlementGate;
      final pending = controller.checkEntitlement();
      await entitlementGate.arrived.future;
      await harness.session.signOut();
      entitlementGate.release.complete();
      expect(await pending, isNull);
      expect(controller.entitlement, isNull);
    },
  );

  test(
    'Returning to the same course cannot revive an earlier preview or entitlement',
    () async {
      final harness = _Harness(createCourseAccessFixture());
      final controller = harness.controller;
      await harness.login();
      final previewGate = _Gate();
      final entitlementGate = _Gate();
      harness.probe.gates[CoursesOperation.preview] = previewGate;
      harness.probe.gates[CoursesOperation.entitlement] = entitlementGate;
      final preview = controller.preview(201);
      final entitlement = controller.checkEntitlement();
      await Future.wait([
        previewGate.arrived.future,
        entitlementGate.arrived.future,
      ]);
      controller.selectCourse(102);
      controller.selectCourse(101);
      previewGate.release.complete();
      entitlementGate.release.complete();
      expect(await preview, isNull);
      expect(await entitlement, isNull);
      expect(controller.access, FixtureCourseAccess.unchecked);
    },
  );

  test(
    'A revoked actor cannot reuse protected state or recheck until a new session',
    () async {
      final harness = _Harness(createCourseAccessFixture());
      await harness.login();
      final controller = harness.controller;
      await controller.loadLearning();
      await controller.loadCurriculum();
      await controller.loadCompletion();
      harness.probe.replacements[CoursesOperation.protectedLesson] =
          CoursesFixtureResponse.failure(401, 'SESSION_REVOKED');
      _error(await controller.readLesson(202), 401, 'SESSION_REVOKED');
      expect(controller.access, FixtureCourseAccess.unavailable);
      expect(controller.entitlement, isNull);
      expect(controller.curriculum, isNull);
      expect(controller.completion, isNull);
      expect(controller.learning, isNull);
      harness.probe.calls.clear();
      expect(await controller.checkEntitlement(), isNull);
      expect(await controller.preview(201), isNull);
      expect(harness.probe.calls, isEmpty);
      await harness.login();
      expect(_data(await controller.checkEntitlement()).entitled, isTrue);
      harness.now = harness.now.add(const Duration(minutes: 15));
      expect(controller.access, FixtureCourseAccess.unavailable);
      _error(await controller.checkEntitlement(), 401, 'TOKEN_EXPIRED');
    },
  );

  test(
    'Non-reading availability without an explicit annotation is not video',
    () async {
      final harness = _Harness(
        _script({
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
                'title': 'Unsupported lesson',
                'type': 'lesson',
                'accessible': true,
                'reason': null,
                'mobile_available': false,
                'completed': false,
              },
            ],
            'next_lesson_id': null,
            'resume_strategy': 'first_incomplete_accessible',
            'progress_percent': 0,
          }),
        }),
      );
      await harness.login();
      expect(
        _data(
          await harness.controller.loadCurriculum(),
        ).items.single.mobileAvailable,
        isFalse,
      );
      expect(harness.controller.isVideoPresentation(204), isFalse);
      _error(
        await harness.controller.readLesson(204),
        503,
        'DEPENDENCY_UNAVAILABLE',
      );
    },
  );
}

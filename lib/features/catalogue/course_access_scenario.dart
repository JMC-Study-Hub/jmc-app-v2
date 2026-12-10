import '../courses_contract/course_fixture_adapter.dart';
import '../courses_contract/course_requests.dart';
import '../courses_repository/course_access_fixtures.dart';
import '../courses_repository/fixture_courses_repository.dart';

enum CourseAccessScenario {
  demo,
  entitled,
  locked,
  paidDenied,
  paidEntitled,
  unavailable,
  offline,
  malformed,
  acknowledgedDenied,
  acknowledgedUnavailable,
  pending,
  notConfirmed,
  accessDenied,
  operationInProgress,
  enrollmentUnavailable,
  unlockByDate,
  specificDays,
  unlockSequentially,
  afterFinishingPrerequisites;

  static CourseAccessScenario? fromEnvironment() {
    const selected = String.fromEnvironment('COURSE_ACCESS_FIXTURE_SCENARIO');
    return switch (selected) {
      'unlock_by_date' => unlockByDate,
      'specific_days' => specificDays,
      'unlock_sequentially' => unlockSequentially,
      'after_finishing_prerequisites' => afterFinishingPrerequisites,
      _ => values.where((value) => value.name == selected).firstOrNull,
    };
  }

  FixtureCoursesRepository createRepository() {
    if (this == demo || this == entitled) {
      return createCourseAccessFixture(initiallyEntitled: this == entitled);
    }
    final dripMode = switch (this) {
      unlockByDate => FixtureDripMode.unlockByDate,
      specificDays => FixtureDripMode.specificDays,
      unlockSequentially => FixtureDripMode.unlockSequentially,
      afterFinishingPrerequisites =>
        FixtureDripMode.afterFinishingPrerequisites,
      _ => null,
    };
    if (dripMode != null) {
      const outcome = String.fromEnvironment('COURSE_ACCESS_DRIP_OUTCOME');
      return createCourseAccessFixture(
        dripMode: dripMode,
        dripOutcome: switch (outcome) {
          'accessible' => FixtureDripOutcome.accessible,
          'dependency_unavailable' => FixtureDripOutcome.dependencyUnavailable,
          _ => FixtureDripOutcome.locked,
        },
      );
    }
    const courseId = 101;
    final entitlement = CoursesRequests.entitlement(courseId).fixtureKey;
    final enrollment = CoursesRequests.enroll(courseId).fixtureKey;
    final dependency = CoursesFixtureResponse.failure(
      503,
      'DEPENDENCY_UNAVAILABLE',
    );
    final access = switch (this) {
      locked => _entitlement(false, 'CONTENT_LOCKED'),
      paidDenied => _entitlement(false, 'ENTITLEMENT_UNCONFIRMED'),
      paidEntitled => _entitlement(true, null),
      unavailable => dependency,
      offline => null,
      malformed => const CoursesFixtureResponse(200, '{"success":true}'),
      _ => _entitlement(false, 'ENROLLMENT_REQUIRED'),
    };
    final enrollmentResponse = switch (this) {
      pending => CoursesFixtureResponse.failure(409, 'ENROLLMENT_PENDING'),
      notConfirmed => CoursesFixtureResponse.failure(
        409,
        'ENROLLMENT_NOT_CONFIRMED',
      ),
      accessDenied => CoursesFixtureResponse.failure(403, 'ACCESS_DENIED'),
      operationInProgress => CoursesFixtureResponse.failure(
        409,
        'OPERATION_IN_PROGRESS',
      ),
      enrollmentUnavailable => dependency,
      acknowledgedDenied ||
      acknowledgedUnavailable => CoursesFixtureResponse.success({
        'course_id': courseId,
        'enrollment_status': 'enrolled',
      }),
      _ => null,
    };
    return FixtureCoursesRepository(
      courses: {
        courseId: FixtureCoursePresentation(
          offerFreeEnrollment: enrollmentResponse != null,
          paid: this == paidDenied || this == paidEntitled,
        ),
      },
      learners: {
        101: FixtureLearnerPlan(
          responses: {
            entitlement: access,
            if (enrollmentResponse != null) enrollment: enrollmentResponse,
          },
          afterAcknowledgment: {
            if (this == acknowledgedUnavailable)
              enrollment: {entitlement: dependency},
          },
        ),
      },
    );
  }
}

CoursesFixtureResponse _entitlement(bool entitled, String? reason) =>
    CoursesFixtureResponse.success({
      'course_id': 101,
      'entitled': entitled,
      'reason': reason,
    });

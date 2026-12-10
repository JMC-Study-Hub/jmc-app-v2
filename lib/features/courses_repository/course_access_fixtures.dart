import '../courses_contract/course_fixture_adapter.dart';
import '../courses_contract/course_requests.dart';
import 'fixture_courses_repository.dart';

enum FixtureDripOutcome { locked, accessible, dependencyUnavailable }

/// Source-derived sample data. Drip outcomes are supplied, never calculated.
FixtureCoursesRepository createCourseAccessFixture({
  FixtureDripMode? dripMode,
  FixtureDripOutcome dripOutcome = FixtureDripOutcome.locked,
  bool alreadyCompleted = false,
  bool initiallyEntitled = true,
}) {
  const courseId = 101;
  final drip = dripMode != null;
  if (drip && alreadyCompleted) {
    throw ArgumentError('Use the separate all-reading completion fixture');
  }
  final entitlement = CoursesRequests.entitlement(courseId).fixtureKey;
  final curriculum = CoursesRequests.curriculum(courseId).fixtureKey;
  final learning = CoursesRequests.learning().fixtureKey;
  final enroll = CoursesRequests.enroll(courseId).fixtureKey;
  final completion = CoursesRequests.completion(courseId).fixtureKey;
  final completeCourse = CoursesRequests.completeCourse(courseId).fixtureKey;
  final completeLesson = CoursesRequests.completeLesson(
    courseId,
    202,
  ).fixtureKey;
  final coreReading = CoursesRequests.protectedLesson(courseId, 202).fixtureKey;
  final laterReading = CoursesRequests.protectedLesson(
    courseId,
    203,
  ).fixtureKey;
  final dripReason = switch (dripOutcome) {
    FixtureDripOutcome.locked => 'CONTENT_LOCKED',
    FixtureDripOutcome.accessible => null,
    FixtureDripOutcome.dependencyUnavailable => 'DEPENDENCY_UNAVAILABLE',
  };

  final initialCurriculum = _curriculum(
    completedReading: alreadyCompleted,
    progress: alreadyCompleted ? 100 : 25,
    drip: drip,
    dripReason: dripReason,
  );
  // The acknowledgment contains no progress. This is the configured next
  // curriculum response, independent of the write payload.
  final laterCurriculum = _curriculum(
    completedReading: true,
    progress: drip ? 65 : 100,
    drip: drip,
    dripReason: dripReason,
  );

  final enrolledResponse = CoursesFixtureResponse.success({
    'course_id': courseId,
    'enrollment_status': 'enrolled',
  });
  final completedResponse = _completion(completed: true, canComplete: false);
  final courseCompletionAcknowledgment = CoursesFixtureResponse.success({
    'course_id': courseId,
    'completed': true,
  });
  final responses = <CoursesFixtureKey, CoursesFixtureResponse>{
    entitlement: CoursesFixtureResponse.success({
      'course_id': courseId,
      'entitled': true,
      'reason': null,
    }),
    enroll: enrolledResponse,
    learning: _learning(page: 1, perPage: 20, total: 2, showCard: true),
    CoursesRequests.learning(page: 1, perPage: 1).fixtureKey: _learning(
      page: 1,
      perPage: 1,
      total: 2,
      showCard: true,
    ),
    CoursesRequests.learning(page: 2, perPage: 1).fixtureKey: _learning(
      page: 2,
      perPage: 1,
      total: 2,
      showCard: false,
    ),
    curriculum: initialCurriculum,
    coreReading: _reading(
      202,
      'Communication elements',
      completed: alreadyCompleted,
    ),
    if (drip) laterReading: _reading(203, 'Later reading', completed: false),
    completeLesson: CoursesFixtureResponse.success({
      'lesson_id': 202,
      'course_id': courseId,
      'completed': true,
    }),
    completion: alreadyCompleted
        ? completedResponse
        : drip
        ? _completion(
            completed: false,
            canComplete: false,
            reason: 'DEPENDENCY_UNAVAILABLE',
          )
        : _completion(
            completed: false,
            canComplete: false,
            reason: 'COMPLETION_REQUIREMENTS_UNMET',
          ),
    completeCourse: alreadyCompleted
        ? courseCompletionAcknowledgment
        : drip
        ? CoursesFixtureResponse.failure(503, 'DEPENDENCY_UNAVAILABLE')
        : CoursesFixtureResponse.failure(403, 'COMPLETION_REQUIREMENTS_UNMET'),
  };
  final completionTransitions = {
    completeLesson: {
      curriculum: laterCurriculum,
      coreReading: _reading(202, 'Communication elements', completed: true),
      if (!drip && !alreadyCompleted) ...{
        completion: _completion(completed: false, canComplete: true),
        completeCourse: courseCompletionAcknowledgment,
      },
    },
    if (!drip)
      completeCourse: {
        curriculum: laterCurriculum,
        completion: completedResponse,
      },
  };
  final unenrolledPlan = FixtureLearnerPlan(
    responses: {
      learning: _learning(page: 1, perPage: 20, total: 1, showCard: false),
      enroll: drip
          ? CoursesFixtureResponse.failure(403, 'ACCESS_DENIED')
          : enrolledResponse,
    },
    afterAcknowledgment: {enroll: responses, ...completionTransitions},
  );
  return FixtureCoursesRepository(
    courses: {
      courseId: FixtureCoursePresentation(
        dripMode: dripMode,
        offerFreeEnrollment: !drip,
        readingPreviewLessonId: drip ? null : 201,
        simulateCourseCompletion: !drip,
        simulateLessonCompletionId: 202,
        offerHomeResume: true,
        videoLessonIds: drip ? {204} : const {},
      ),
      102: FixtureCoursePresentation(),
    },
    publicResponses: {
      CoursesRequests.outline(
        courseId,
      ).fixtureKey: CoursesFixtureResponse.success({
        'course_id': courseId,
        'access_mode': 'outline_only',
        'topics': [
          {
            'id': 11,
            'title': 'Introduction',
            'items': [
              {'id': 201, 'title': 'Introduction', 'type': 'lesson'},
              {'id': 202, 'title': 'Communication elements', 'type': 'lesson'},
              if (drip) {'id': 203, 'title': 'Later reading', 'type': 'lesson'},
              if (drip)
                {'id': 204, 'title': 'Media presentation', 'type': 'lesson'},
              if (drip) {'id': 205, 'title': 'Sample quiz', 'type': 'quiz'},
            ],
          },
        ],
      }),
      if (!drip)
        CoursesRequests.preview(
          courseId,
          201,
        ).fixtureKey: CoursesFixtureResponse.success({
          'id': 201,
          'course_id': courseId,
          'title': 'Introduction',
          'content_html': '<p>Synthetic preview reading.</p>',
          'access_mode': 'preview',
          'can_complete': false,
        }),
    },
    learners: {
      101: initiallyEntitled
          ? FixtureLearnerPlan(
              responses: responses,
              afterAcknowledgment: completionTransitions,
            )
          : unenrolledPlan,
      102: unenrolledPlan,
    },
  );
}

CoursesFixtureResponse _reading(
  int id,
  String title, {
  required bool completed,
}) => CoursesFixtureResponse.success({
  'id': id,
  'course_id': 101,
  'title': title,
  'content_html': '<p>Synthetic protected reading.</p>',
  'completed': completed,
});

CoursesFixtureResponse _completion({
  required bool completed,
  required bool canComplete,
  String? reason,
}) => CoursesFixtureResponse.success({
  'course_id': 101,
  'completed': completed,
  'can_complete': canComplete,
  'reason': reason,
});

CoursesFixtureResponse _learning({
  required int page,
  required int perPage,
  required int total,
  required bool showCard,
}) => CoursesFixtureResponse.success({
  'items': [
    if (showCard)
      {
        'id': 101,
        'title': 'Algebra & Functions',
        'slug': 'algebra-and-functions',
        'thumbnail_url': null,
        'categories': <Object?>[],
        'tags': <Object?>[],
        'pricing': null,
      },
  ],
  'pagination': {
    'page': page,
    'per_page': perPage,
    'total_items': total,
    'total_pages': (total + perPage - 1) ~/ perPage,
    'counts_are_candidates': true,
  },
});

Map<String, Object?> _item(
  int id,
  String title, {
  bool? completed = false,
  bool mobileAvailable = true,
  String? reason,
  String type = 'lesson',
}) => {
  'id': id,
  'topic_id': 11,
  'title': title,
  'type': type,
  'accessible': reason == null,
  'reason': reason,
  'mobile_available': mobileAvailable,
  'completed': completed,
};

CoursesFixtureResponse _curriculum({
  required bool completedReading,
  required int progress,
  required bool drip,
  required String? dripReason,
}) => CoursesFixtureResponse.success({
  'course_id': 101,
  'items': [
    _item(201, 'Introduction', completed: true),
    _item(202, 'Communication elements', completed: completedReading),
    if (drip) _item(203, 'Later reading', reason: dripReason),
    if (drip) _item(204, 'Media presentation', mobileAvailable: false),
    if (drip)
      _item(
        205,
        'Sample quiz',
        type: 'quiz',
        mobileAvailable: false,
        completed: null,
      ),
  ],
  'next_lesson_id': !completedReading
      ? 202
      : drip && dripReason == null
      ? 203
      : null,
  'resume_strategy': 'first_incomplete_accessible',
  'progress_percent': progress,
});

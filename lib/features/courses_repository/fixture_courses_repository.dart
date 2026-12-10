import '../courses_contract/course_fixture_adapter.dart';
import '../courses_contract/course_requests.dart';
import '../courses_contract/course_responses.dart';

typedef FixtureCoursesActor = ({int accountId, bool expired});

enum FixtureDripMode {
  unlockByDate,
  specificDays,
  unlockSequentially,
  afterFinishingPrerequisites,
}

/// Display annotations stay outside the Courses wire responses.
final class FixtureCoursePresentation {
  FixtureCoursePresentation({
    this.dripMode,
    this.offerFreeEnrollment = false,
    this.paid = false,
    this.readingPreviewLessonId,
    this.simulateCourseCompletion = false,
    this.simulateLessonCompletionId,
    this.offerHomeResume = false,
    Set<int> videoLessonIds = const {},
  }) : videoLessonIds = Set.unmodifiable(videoLessonIds);

  final FixtureDripMode? dripMode;
  final bool offerFreeEnrollment;
  final bool paid;
  final int? readingPreviewLessonId;
  final bool simulateCourseCompletion;
  final int? simulateLessonCompletionId;
  final bool offerHomeResume;
  final Set<int> videoLessonIds;
}

final class FixtureCoursesOffline implements Exception {
  const FixtureCoursesOffline();
}

abstract interface class CoursesRepository {
  Future<CoursesResult<T>> send<T>(
    CoursesRequest<T> request, {
    FixtureCoursesActor? actor,
  });

  FixtureCoursePresentation? presentation(int courseId);
}

/// Explicit authoritative responses for one synthetic actor. A null fixture
/// value simulates an offline operation. Missing keys use repository defaults.
final class FixtureLearnerPlan {
  FixtureLearnerPlan({
    Map<CoursesFixtureKey, CoursesFixtureResponse?> responses = const {},
    Map<CoursesFixtureKey, Map<CoursesFixtureKey, CoursesFixtureResponse?>>
        afterAcknowledgment =
        const {},
  }) : responses = Map.unmodifiable(responses),
       afterAcknowledgment = Map.unmodifiable({
         for (final entry in afterAcknowledgment.entries)
           entry.key:
               Map<CoursesFixtureKey, CoursesFixtureResponse?>.unmodifiable(
                 entry.value,
               ),
       }) {
    for (final entry in this.afterAcknowledgment.entries) {
      if (!entry.key.operation.isWrite ||
          entry.value.keys.any(
            (key) =>
                key.operation != CoursesOperation.learning &&
                (!key.operation.requiresActor ||
                    key.courseId != entry.key.courseId),
          )) {
        throw ArgumentError(
          'Courses fixture transition crosses its write scope',
        );
      }
    }
  }

  final Map<CoursesFixtureKey, CoursesFixtureResponse?> responses;
  final Map<CoursesFixtureKey, Map<CoursesFixtureKey, CoursesFixtureResponse?>>
  afterAcknowledgment;
}

/// In-memory response scripts, scoped by actor and course. Acknowledgments can
/// advance a script to separately supplied snapshots without deriving access.
final class FixtureCoursesRepository implements CoursesRepository {
  FixtureCoursesRepository({
    required Map<int, FixtureCoursePresentation> courses,
    Map<CoursesFixtureKey, CoursesFixtureResponse?> publicResponses = const {},
    Map<int, FixtureLearnerPlan> learners = const {},
  }) : _courses = Map.unmodifiable(courses),
       _publicResponses = Map.unmodifiable(publicResponses),
       _learners = Map.unmodifiable(learners),
       _responses = {
         for (final entry in learners.entries)
           entry.key: Map.of(entry.value.responses),
       };

  final Map<int, FixtureCoursePresentation> _courses;
  final Map<CoursesFixtureKey, CoursesFixtureResponse?> _publicResponses;
  final Map<int, FixtureLearnerPlan> _learners;
  final Map<int, Map<CoursesFixtureKey, CoursesFixtureResponse?>> _responses;

  @override
  FixtureCoursePresentation? presentation(int courseId) => _courses[courseId];

  @override
  Future<CoursesResult<T>> send<T>(
    CoursesRequest<T> request, {
    FixtureCoursesActor? actor,
  }) async {
    final requiresActor = request.operation.requiresActor;
    final actorFailure = _actorFailure(actor, required: requiresActor);
    if (actorFailure != null) return request.parse(actorFailure);
    final courseId = request.courseId;
    if (courseId != null && !_courses.containsKey(courseId)) {
      return request.parse(
        CoursesFixtureResponse.failure(404, 'RESOURCE_NOT_FOUND'),
      );
    }
    if (!requiresActor) {
      return request.parse(
        _lookup(
          _publicResponses,
          request.fixtureKey,
          fallback: CoursesFixtureResponse.failure(404, 'RESOURCE_NOT_FOUND'),
        ),
      );
    }

    final actorId = actor!.accountId;
    final responses = _responses[actorId]!;
    final operation = request.operation;
    switch (operation) {
      case CoursesOperation.entitlement:
        return request.parse(_entitlement(responses, courseId!));
      case CoursesOperation.learning:
        return request.parse(
          _lookup(
            responses,
            request.fixtureKey,
            fallback:
                responses.keys.any(
                  (key) => key.operation == CoursesOperation.learning,
                )
                ? CoursesFixtureResponse.failure(503, 'DEPENDENCY_UNAVAILABLE')
                : _emptyLearning(request.page!, request.perPage!),
          ),
        );
      case CoursesOperation.enroll:
        break;
      default:
        final denied = _courseDenial(responses, courseId!);
        if (denied != null) return request.parse(denied);
        if (request.lessonId case final lessonId?) {
          final lessonDenied = _lessonDenial(
            responses,
            courseId,
            lessonId,
            operation,
          );
          if (lessonDenied != null) return request.parse(lessonDenied);
        }
    }

    final result = request.parse(
      _lookup(
        responses,
        request.fixtureKey,
        fallback: CoursesFixtureResponse.failure(503, 'DEPENDENCY_UNAVAILABLE'),
      ),
    );
    if (operation.isWrite && result is CoursesSuccess<T>) {
      final next = _learners[actorId]!.afterAcknowledgment[request.fixtureKey];
      if (next != null) responses.addAll(next);
    }
    return result;
  }

  CoursesFixtureResponse? _actorFailure(
    FixtureCoursesActor? actor, {
    required bool required,
  }) {
    if (actor == null)
      return required
          ? CoursesFixtureResponse.failure(401, 'AUTH_REQUIRED')
          : null;
    if (!_learners.containsKey(actor.accountId))
      return CoursesFixtureResponse.failure(401, 'SESSION_REVOKED');
    if (actor.expired)
      return CoursesFixtureResponse.failure(401, 'TOKEN_EXPIRED');
    return null;
  }

  CoursesFixtureResponse _entitlement(
    Map<CoursesFixtureKey, CoursesFixtureResponse?> responses,
    int courseId,
  ) => _lookup(
    responses,
    CoursesRequests.entitlement(courseId).fixtureKey,
    fallback: CoursesFixtureResponse.success({
      'course_id': courseId,
      'entitled': false,
      'reason': 'ENROLLMENT_REQUIRED',
    }),
  );

  CoursesFixtureResponse? _courseDenial(
    Map<CoursesFixtureKey, CoursesFixtureResponse?> responses,
    int courseId,
  ) {
    final response = _entitlement(responses, courseId);
    try {
      final result = CoursesRequests.entitlement(courseId).parse(response);
      return switch (result) {
        CoursesSuccess<EntitlementResponse>(:final data) =>
          data.entitled
              ? null
              : CoursesFixtureResponse.failure(403, data.reason!),
        CoursesFailure<EntitlementResponse>() => response,
      };
    } on FormatException {
      return CoursesFixtureResponse.failure(503, 'DEPENDENCY_UNAVAILABLE');
    }
  }

  CoursesFixtureResponse? _lessonDenial(
    Map<CoursesFixtureKey, CoursesFixtureResponse?> responses,
    int courseId,
    int lessonId,
    CoursesOperation operation,
  ) {
    final request = CoursesRequests.curriculum(courseId);
    final response = _lookup(
      responses,
      request.fixtureKey,
      fallback: CoursesFixtureResponse.failure(503, 'DEPENDENCY_UNAVAILABLE'),
    );
    final CoursesResult<CurriculumResponse> result;
    try {
      result = request.parse(response);
    } on FormatException {
      return CoursesFixtureResponse.failure(503, 'DEPENDENCY_UNAVAILABLE');
    }
    if (result is! CoursesSuccess<CurriculumResponse>) return response;
    final item = result.data.items
        .where((item) => item.id == lessonId)
        .firstOrNull;
    if (item == null || item.type != CourseItemType.lesson) {
      return CoursesFixtureResponse.failure(404, 'RESOURCE_NOT_FOUND');
    }
    if (!item.accessible) {
      return item.reason == 'CONTENT_LOCKED'
          ? CoursesFixtureResponse.failure(403, 'CONTENT_LOCKED')
          : CoursesFixtureResponse.failure(503, 'DEPENDENCY_UNAVAILABLE');
    }
    if (!item.mobileAvailable) {
      return operation == CoursesOperation.completeLesson
          ? CoursesFixtureResponse.failure(403, 'ACCESS_DENIED')
          : CoursesFixtureResponse.failure(503, 'DEPENDENCY_UNAVAILABLE');
    }
    return null;
  }
}

CoursesFixtureResponse _lookup(
  Map<CoursesFixtureKey, CoursesFixtureResponse?> fixtures,
  CoursesFixtureKey key, {
  required CoursesFixtureResponse fallback,
}) {
  if (!fixtures.containsKey(key)) return fallback;
  return fixtures[key] ?? (throw const FixtureCoursesOffline());
}

CoursesFixtureResponse _emptyLearning(int page, int perPage) =>
    CoursesFixtureResponse.success({
      'items': [],
      'pagination': {
        'page': page,
        'per_page': perPage,
        'total_items': 0,
        'total_pages': 0,
        'counts_are_candidates': true,
      },
    });

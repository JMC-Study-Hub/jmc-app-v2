import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_local/controlled_accounts_repository.dart'
    show
        approvedLocalStudents,
        localProgressAcceptanceStudentId,
        localQuizStudentId;
import '../accounts_session/fixture_session_controller.dart';
import '../../shared/debug_local_https_transport.dart';
import '../../shared/json_client.dart';
import '../catalogue/local_course_client.dart';
import '../courses_contract/course_requests.dart';
import '../courses_contract/course_responses.dart';
import 'protected_reading_repository.dart';
import 'protected_learning_repository.dart';
import 'session_courses_repository.dart';

const localReadingLessonIds = {26541, 26542};
const localCompletionStudentId = 8983;
const localVideoLessonId = 26541;
const localProgressAcceptanceCourseId = 26555;
const localProgressAcceptanceLessonIds = {26557, 26558};

SessionCoursesRepository controlledLocalCourses({
  required FixtureSessionController session,
  required JsonRequest request,
}) => SessionCoursesRepository(
  session: session,
  origin: Uri.https(localCoursesHost),
  request: request,
  allowsStudent: (id) =>
      id != localQuizStudentId && approvedLocalStudents.containsValue(id),
  // LocalWP applies entitlement before counting and paginating the results.
  learningCountsAreCandidates: false,
);

/// The same exact routes gate the LocalWP TLS transport and typed reader.
Set<DebugLocalRoute> localProtectedLearningRoutes({
  required bool completion,
  bool video = false,
  bool progressAcceptance = false,
}) => {
  ..._learningRoutes(localSyntheticCourseId, localReadingLessonIds, completion),
  if (progressAcceptance) ...[
    _route(CoursesRequests.entitlement(localProgressAcceptanceCourseId)),
    ..._learningRoutes(
      localProgressAcceptanceCourseId,
      localProgressAcceptanceLessonIds,
      completion,
    ),
  ],
  if (video)
    (
      path:
          '${CoursesRequest.namespace}${CoursesRequests.videoGrantPath(localVideoLessonId)}',
      method: 'POST',
      query: null,
      bearer: true,
      body: false,
    ),
};

Set<DebugLocalRoute> _learningRoutes(
  int courseId,
  Set<int> lessons,
  bool completion,
) => {
  _route(CoursesRequests.localCurriculum(courseId)),
  _route(CoursesRequests.localCompletion(courseId)),
  for (final id in lessons)
    _route(CoursesRequests.localReadingLesson(courseId, id)),
  if (completion) ...[
    _route(CoursesRequests.localCompletion(courseId, submit: true)),
    for (final id in lessons)
      _route(CoursesRequests.completeLesson(courseId, id)),
  ],
};

DebugLocalRoute _route(CoursesRequest<Object?> request) => (
  path: request.route,
  method: request.method,
  query: null,
  bearer: true,
  body: false,
);

final class LocalLearningRepository
    with RichLearningAccess, VerifiedVideoLearning
    implements VideoLearningRepository {
  LocalLearningRepository(
    SessionCoursesRepository courses, {
    required bool completionEnabled,
    bool videoEnabled = false,
    ProtectedReadingRequest? richReading,
  }) : this._(
         courses,
         completionEnabled: completionEnabled,
         videoEnabled: videoEnabled,
         richReading: richReading,
         progressAcceptance: false,
       );

  LocalLearningRepository.progressAcceptance(
    SessionCoursesRepository courses, {
    required bool completionEnabled,
    ProtectedReadingRequest? richReading,
  }) : this._(
         courses,
         completionEnabled: completionEnabled,
         videoEnabled: false,
         richReading: richReading,
         progressAcceptance: true,
       );

  LocalLearningRepository._(
    this.courses, {
    required this.completionEnabled,
    required this.videoEnabled,
    required ProtectedReadingRequest? richReading,
    required bool progressAcceptance,
  }) : _richReading = richReading,
       _progressAcceptance = progressAcceptance {
    if (courses.origin.origin != 'https://$localCoursesHost') {
      throw ArgumentError('Protected learning is limited to LocalWP.');
    }
  }

  final SessionCoursesRepository courses;
  final bool completionEnabled;
  final bool videoEnabled;
  final ProtectedReadingRequest? _richReading;
  final bool _progressAcceptance;
  bool _submitting = false;

  @override
  late final ProtectedReadingRepository? richReader = _richReading == null
      ? null
      : ProtectedReadingRepository(
          courses: courses,
          courseId: courseId,
          transport: _richReading,
          supportsLesson: (id) => canRead && supportsLesson(id),
        );

  int get courseId => _progressAcceptance
      ? localProgressAcceptanceCourseId
      : localSyntheticCourseId;
  Set<int> get _lessons => _progressAcceptance
      ? localProgressAcceptanceLessonIds
      : localReadingLessonIds;
  int? get _student => courses.session.presentation.identity?.id;
  bool get controlledLocal => true;
  bool get canRead => _progressAcceptance
      ? _student == localProgressAcceptanceStudentId
      : _student != localProgressAcceptanceStudentId &&
            _student != localQuizStudentId &&
            approvedLocalStudents.containsValue(_student);
  bool get canReadProgress => true;
  bool get canReadCompletion => true;
  bool get canSubmitLesson => canSubmit;
  bool get canSubmitCourse => canSubmit;
  bool supportsLesson(int id) => _lessons.contains(id);

  @override
  bool supportsVideoPlayback(int id) =>
      videoEnabled &&
      id == localVideoLessonId &&
      courses.session.authorizationContext != null &&
      _student == localCompletionStudentId;

  @override
  Uri videoPlayerPage(int id) => courses.videoPlayerPage(id);

  bool get canSubmit =>
      completionEnabled &&
      _student ==
          (_progressAcceptance
              ? localProgressAcceptanceStudentId
              : localCompletionStudentId);

  Future<AccountsResult<EntitlementResponse>?> entitlement() async {
    final authorization = courses.session.authorizationContext;
    final result = await _read(CoursesRequests.entitlement(courseId));
    if (authorization == courses.session.authorizationContext &&
        (const {401, 403, 404}.contains(result?.status) ||
            (result is AccountsSuccess<EntitlementResponse> &&
                !result.data.entitled))) {
      courses.recordNativeCurriculum(courseId, null);
    }
    return result;
  }

  Future<AccountsResult<LocalCurriculumResponse>?> curriculum() async {
    final scope = courses.session.accountScope;
    final authorization = courses.session.authorizationContext;
    final result = await _read(CoursesRequests.localCurriculum(courseId));
    if (scope != courses.session.accountScope) return null;
    if (authorization == courses.session.authorizationContext) {
      if (result is AccountsSuccess<LocalCurriculumResponse>) {
        courses.recordNativeCurriculum(courseId, result);
      } else if (!isTemporaryCoursesFailure(result)) {
        courses.recordNativeCurriculum(courseId, null);
      }
    }
    final reader = richReader;
    if (reader != null) {
      if (result is AccountsSuccess<LocalCurriculumResponse>) {
        final available = result.data.curriculum.items.where(
          isAccessibleReading,
        );
        for (final id in _lessons) {
          if (!available.any((item) => item.id == id))
            reader.invalidateLesson(id);
        }
      } else if (!isTemporaryCoursesFailure(result)) {
        reader.invalidate();
      }
    }
    return result;
  }

  Future<AccountsResult<LocalCourseCompletion>?> completion() =>
      _read(CoursesRequests.localCompletion(courseId));

  Future<AccountsResult<ProtectedLessonResponse>?> lesson(int id) {
    _approved(id);
    final reader = richReader;
    final reading = reader == null
        ? _read(CoursesRequests.localReadingLesson(courseId, id))
        : reader.lesson(id);
    return supportsVideoPlayback(id)
        ? verifyVideoFromReading(id, reading)
        : reading;
  }

  Future<AccountsResult<T>?> _read<T>(CoursesRequest<T> request) =>
      canRead ? courses.readProtected(request) : Future.value(null);

  Future<AccountsResult<LessonCompletionResponse>?> completeLesson(int id) =>
      _submit(CoursesRequests.completeLesson(courseId, _approved(id)));

  Future<AccountsResult<LocalCourseCompletion>?> completeCourse() =>
      _submit(CoursesRequests.localCompletion(courseId, submit: true));

  int _approved(int id) {
    if (!supportsLesson(id))
      throw ArgumentError('Lesson is outside the approved LocalWP scope.');
    return id;
  }

  Future<AccountsResult<T>?> _submit<T>(CoursesRequest<T> request) async {
    if (!canSubmit || courses.session.accessTokenExpired || _submitting)
      return null;
    _submitting = true;
    try {
      return await courses.submitCompletion(request);
    } finally {
      _submitting = false;
    }
  }
}

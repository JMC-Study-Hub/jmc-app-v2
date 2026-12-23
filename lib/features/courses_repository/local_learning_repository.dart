import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_local/controlled_accounts_repository.dart'
    show
        approvedLocalStudents,
        localProgressAcceptanceStudentId,
        localQuizStudentId,
        stageALocalStudents;
import '../accounts_session/fixture_session_controller.dart';
import '../../shared/debug_local_https_transport.dart';
import '../../shared/json_client.dart';
import '../catalogue/local_course_client.dart';
import '../courses_contract/course_requests.dart';
import '../courses_contract/academic_write_authorization.dart';
import '../courses_contract/course_responses.dart';
import '../courses_contract/quiz_overview.dart';
import 'protected_reading_repository.dart';
import 'local_quiz_repository.dart';
import 'protected_learning_repository.dart';
import 'session_courses_repository.dart';
import '../mock_tests/mock_test_repository.dart' show mockTestStudents;

const stageALocalCourses = {
  26576: 'Enrollment-based drip',
  26580: 'Sequential drip',
  26585: 'Prerequisite-based drip',
};

bool allowsStageALocalRead(DebugLocalRoute route, int? actor) =>
    stageALocalStudents.containsValue(actor) &&
    route.method == 'GET' &&
    route.query == null &&
    route.bearer &&
    !route.body &&
    const {
      '/wp-json/jmc-mobile/v1/courses/26576/curriculum/full',
      '/wp-json/jmc-mobile/v1/courses/26580/curriculum/full',
      '/wp-json/jmc-mobile/v1/courses/26585/curriculum/full',
      '/wp-json/jmc-mobile/v1/quizzes/26583',
      '/wp-json/jmc-mobile/v1/quizzes/26588',
    }.contains(route.path);

const localReadingLessonIds = {26541, 26542};
const localCompletionStudentId = 8983;
const localVideoLessonId = 26541;
const localProgressAcceptanceCourseId = 26555;
const localProgressAcceptanceLessonIds = {26557, 26558};

SessionCoursesRepository controlledLocalCourses({
  required FixtureSessionController session,
  required JsonRequest request,
  bool stageA = false,
}) => SessionCoursesRepository(
  session: session,
  origin: Uri.https(localCoursesHost),
  request: request,
  allowsStudent: (id) => stageA
      ? stageALocalStudents.containsValue(id)
      : id != localQuizStudentId &&
            !mockTestStudents.contains(id) &&
            approvedLocalStudents.containsValue(id),
  // LocalWP applies entitlement before counting and paginating the results.
  learningCountsAreCandidates: false,
);

/// The same exact routes gate the LocalWP TLS transport and typed reader.
Set<DebugLocalRoute> localProtectedLearningRoutes({
  required bool completion,
  bool video = false,
  bool progressAcceptance = false,
  bool fullCurriculum = false,
}) => {
  ..._learningRoutes(localSyntheticCourseId, localReadingLessonIds, completion),
  if (fullCurriculum)
    _route(CoursesRequests.localCurriculum(localSyntheticCourseId, full: true)),
  if (progressAcceptance) ...[
    _route(CoursesRequests.entitlement(localProgressAcceptanceCourseId)),
    if (fullCurriculum)
      _route(
        CoursesRequests.localCurriculum(
          localProgressAcceptanceCourseId,
          full: true,
        ),
      ),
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
    implements
        VideoLearningRepository,
        ReadOnlyQuizDiscovery,
        CompletionRecovery {
  LocalLearningRepository(
    SessionCoursesRepository courses, {
    required bool completionEnabled,
    bool videoEnabled = false,
    bool fullCurriculum = false,
    ProtectedReadingRequest? richReading,
  }) : this._(
         courses,
         completionEnabled: completionEnabled,
         videoEnabled: videoEnabled,
         richReading: richReading,
         progressAcceptance: false,
         fullCurriculum: fullCurriculum,
       );

  LocalLearningRepository.progressAcceptance(
    SessionCoursesRepository courses, {
    required bool completionEnabled,
    ProtectedReadingRequest? richReading,
    bool fullCurriculum = false,
  }) : this._(
         courses,
         completionEnabled: completionEnabled,
         videoEnabled: false,
         richReading: richReading,
         progressAcceptance: true,
         fullCurriculum: fullCurriculum,
       );

  LocalLearningRepository.academic(
    SessionCoursesRepository courses, {
    required int courseId,
    required bool writesEnabled,
    required LocalQuizRepository Function(int) quizFor,
  }) : this._(
         courses,
         completionEnabled: writesEnabled,
         videoEnabled: false,
         richReading: null,
         progressAcceptance: false,
         fullCurriculum: true,
         selectedCourse: courseId,
         academicQuizFor: quizFor,
       );

  LocalLearningRepository.stageA(SessionCoursesRepository courses, int courseId)
    : this._(
        courses,
        completionEnabled: false,
        videoEnabled: false,
        richReading: null,
        progressAcceptance: false,
        fullCurriculum: true,
        selectedCourse: courseId,
        stageA: true,
      );

  LocalLearningRepository._(
    this.courses, {
    required this.completionEnabled,
    required this.videoEnabled,
    required ProtectedReadingRequest? richReading,
    required bool progressAcceptance,
    required this.fullCurriculum,
    this.selectedCourse,
    this.academicQuizFor,
    this.stageA = false,
  }) : _richReading = richReading,
       _progressAcceptance = progressAcceptance {
    if (courses.origin.origin != 'https://$localCoursesHost') {
      throw ArgumentError('Protected learning is limited to LocalWP.');
    }
  }

  final SessionCoursesRepository courses;
  final bool completionEnabled;
  final bool videoEnabled;
  final bool fullCurriculum;
  final bool stageA;
  final ProtectedReadingRequest? _richReading;
  final bool _progressAcceptance;
  final int? selectedCourse;
  final LocalQuizRepository Function(int)? academicQuizFor;
  bool get academic => selectedCourse != null;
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

  int get courseId =>
      selectedCourse ??
      (_progressAcceptance
          ? localProgressAcceptanceCourseId
          : localSyntheticCourseId);
  Set<int> get _lessons => _progressAcceptance
      ? localProgressAcceptanceLessonIds
      : localReadingLessonIds;
  int? get _student => courses.session.presentation.identity?.id;
  bool get controlledLocal => true;
  bool get canRead => stageA
      ? stageALocalStudents.containsValue(_student) &&
            stageALocalCourses.containsKey(courseId)
      : academic
      ? _student == academicPhysicalActorId &&
            courses.hasRetainedEnrollment(courseId)
      : _progressAcceptance
      ? _student == localProgressAcceptanceStudentId
      : _student != localProgressAcceptanceStudentId &&
            _student != localQuizStudentId &&
            _student != academicPhysicalActorId &&
            !mockTestStudents.contains(_student) &&
            approvedLocalStudents.containsValue(_student);
  bool get canReadProgress => true;
  bool get canReadCompletion => canRead;
  bool get canSubmitLesson =>
      academic ? canRead && completionEnabled : canSubmit;
  bool get canSubmitCourse => !academic && canSubmit;
  @override
  bool completionNeedsReconciliation([int? lessonId]) =>
      courses.completionNeedsReconciliation(courseId, lessonId);
  bool supportsLesson(int id) =>
      !stageA &&
      (academic
          ? courses
                    .cachedNativeCurriculum(courseId)
                    ?.curriculum
                    .items
                    .any(
                      (item) => item.id == id && isAccessibleReading(item),
                    ) ==
                true
          : _lessons.contains(id));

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
    if (stageA) {
      final result = await curriculum(refreshStageA: true);
      return switch (result) {
        AccountsSuccess<LocalCurriculumResponse>(
          :final status,
          :final requestId,
        ) =>
          AccountsSuccess(status, requestId!, (
            courseId: courseId,
            entitled: true,
            reason: null,
          )),
        AccountsApiFailure<LocalCurriculumResponse>(
          :final status,
          :final requestId,
          :final envelope,
          :final code,
          :final wireCode,
          :final message,
        ) =>
          AccountsApiFailure(
            status,
            requestId,
            envelope: envelope,
            code: code,
            wireCode: wireCode,
            message: message,
          ),
        final failure? => InvalidAccountsResponse(
          failure.status,
          failure.requestId,
          InvalidAccountsResponseKind.malformed,
        ),
        _ => null,
      };
    }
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

  AccountsResult<LocalCurriculumResponse>? get stageACurriculum =>
      courses.cachedNativeCurriculum(courseId) == null ? null : _stageAOutline;
  AccountsSuccess<LocalCurriculumResponse>? _stageAOutline;

  @override
  bool canDiscoverQuiz(int id) =>
      stageA &&
      canRead &&
      (courses
              .cachedNativeCurriculum(courseId)
              ?.curriculum
              .items
              .any(
                (item) =>
                    item.id == id &&
                    item.type == CourseItemType.quiz &&
                    item.accessible,
              ) ??
          false);

  @override
  Future<AccountsResult<QuizOverview>?> quizOverview(int id) async {
    if (!canDiscoverQuiz(id)) return null;
    final scope = courses.session.authorizationContext;
    final result = await courses.readProtected(
      CoursesRequests.stageAQuizOverview(courseId, id),
      reportDependencyFailure: false,
    );
    return scope == courses.session.authorizationContext && canDiscoverQuiz(id)
        ? result
        : null;
  }

  Future<AccountsResult<LocalCurriculumResponse>?> curriculum({
    bool refreshStageA = false,
  }) async {
    final scope = courses.session.accountScope;
    final authorization = courses.session.authorizationContext;
    if (stageA && !refreshStageA) return stageACurriculum;
    final result = await _read(
      stageA
          ? CoursesRequests.stageAFullCurriculum(courseId)
          : CoursesRequests.localCurriculum(courseId, full: fullCurriculum),
    );
    if (scope != courses.session.accountScope) return null;
    if (authorization == courses.session.authorizationContext) {
      if (result is AccountsSuccess<LocalCurriculumResponse>) {
        if (stageA) _stageAOutline = result;
        courses.recordNativeCurriculum(courseId, result);
      } else if (stageA || !isTemporaryCoursesFailure(result)) {
        if (stageA) _stageAOutline = null;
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

  Future<AccountsResult<T>?> _read<T>(CoursesRequest<T> request) => canRead
      ? courses.readProtected(request, reportDependencyFailure: !stageA)
      : Future.value(null);

  Future<AccountsResult<LessonCompletionResponse>?> completeLesson(
    int id,
  ) async {
    if (!canSubmitLesson || !supportsLesson(id)) return null;
    return _submit(CoursesRequests.completeLesson(courseId, id), lessonId: id);
  }

  Future<AccountsResult<LocalCourseCompletion>?> completeCourse() =>
      canSubmitCourse
      ? _submit(CoursesRequests.localCompletion(courseId, submit: true))
      : Future.value(null);

  int _approved(int id) {
    if (!supportsLesson(id))
      throw ArgumentError('Lesson is outside the approved LocalWP scope.');
    return id;
  }

  Future<AccountsResult<T>?> _submit<T>(
    CoursesRequest<T> request, {
    int? lessonId,
  }) async {
    if (courses.session.accessTokenExpired || _submitting) return null;
    _submitting = true;
    try {
      final scope = courses.session.authorizationContext;
      final status = await completion();
      if (scope == null ||
          courses.session.authorizationContext != scope ||
          status is! AccountsSuccess<LocalCourseCompletion> ||
          !(lessonId == null
              ? canSubmitCourse && status.data.canComplete
              : canSubmitLesson &&
                    status.data.lessons[lessonId]?.canComplete == true))
        return null;
      if (!academic || lessonId == null)
        return await courses.submitCompletion(request);
      final outline = await curriculum();
      if (outline is! AccountsSuccess<LocalCurriculumResponse> ||
          !supportsLesson(lessonId))
        return null;
      final reading = await lesson(lessonId);
      bool eligible() =>
          courses.session.authorizationContext == scope &&
          canSubmitLesson &&
          supportsLesson(lessonId) &&
          reading is AccountsSuccess<ProtectedLessonResponse> &&
          !reading.data.completed;
      if (!eligible()) return null;
      return await courses.submitCompletion(
        request,
        academicEligible: eligible,
      );
    } finally {
      _submitting = false;
    }
  }
}

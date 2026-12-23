import 'course_fixture_adapter.dart';
import 'course_responses.dart';
import 'protected_rich_reading.dart';
import 'quiz_overview.dart';
import 'video_grant.dart';

enum CoursesOperation {
  outline,
  preview,
  entitlement,
  enroll,
  learning,
  curriculum,
  protectedLesson,
  videoGrant,
  completeLesson,
  completion,
  completeCourse,
  quizOverview;

  bool get requiresActor => this != outline && this != preview;
  bool get isWrite =>
      this == enroll ||
      this == completeLesson ||
      this == completeCourse ||
      this == videoGrant;
}

typedef CoursesFixtureKey = ({
  CoursesOperation operation,
  int? courseId,
  int? lessonId,
  int? page,
  int? perPage,
});

/// The course context on lesson routes only validates the response.
final class CoursesRequest<T> {
  CoursesRequest._(
    this.operation,
    this.path,
    this._parse, {
    this.courseId,
    this.lessonId,
    this.page,
    this.perPage,
  }) {
    for (final id in [courseId, lessonId]) {
      if (id != null && (id < 1 || id > 9999999999)) {
        throw ArgumentError('Invalid Courses path ID');
      }
    }
  }

  static const namespace = '/wp-json/jmc-mobile/v1';

  final CoursesOperation operation;
  final String path;
  final int? courseId;
  final int? lessonId;
  final int? page;
  final int? perPage;
  final CoursesResult<T> Function(CoursesFixtureAdapter) _parse;

  String get method => operation.isWrite ? 'POST' : 'GET';
  String get route => '$namespace$path';
  Never? get body => null;
  Map<String, String> get query =>
      page == null ? const {} : {'page': '$page', 'per_page': '$perPage'};

  CoursesFixtureKey get fixtureKey => (
    operation: operation,
    courseId: courseId,
    lessonId: lessonId,
    page: page,
    perPage: perPage,
  );

  CoursesResult<T> parseDecoded(int status, Object? payload) =>
      _parse(CoursesFixtureAdapter.decoded(status, payload));

  CoursesResult<T> parse(CoursesFixtureResponse response) =>
      _parse(CoursesFixtureAdapter(response));
}

abstract final class CoursesRequests {
  static CoursesRequest<QuizOverview> quizOverview(
    int courseId,
    int quizId, {
    bool academic = false,
    bool stageAReadOnly = false,
    bool stageCOverview = false,
  }) => CoursesRequest._(
    CoursesOperation.quizOverview,
    '/quizzes/$quizId',
    (adapter) => adapter.quizOverview(
      courseId: courseId,
      quizId: quizId,
      academic: academic,
      stageAReadOnly: stageAReadOnly,
      stageCOverview: stageCOverview,
    ),
    courseId: courseId,
    lessonId: quizId,
  );

  /// The Stage A discovery contract never enables attempt writes.
  static CoursesRequest<QuizOverview> stageAQuizOverview(
    int courseId,
    int quizId,
  ) => quizOverview(courseId, quizId, academic: true, stageAReadOnly: true);

  static String videoGrantPath(int id) => '/lessons/$id/video/grant';

  static Uri videoPlayerPage(Uri origin, int id) {
    if (origin.scheme != 'https' ||
        origin.host.isEmpty ||
        origin.port != 443 ||
        origin.authority.contains('@') ||
        origin.hasQuery ||
        origin.hasFragment ||
        (origin.path.isNotEmpty && origin.path != '/') ||
        id < 1 ||
        id > 9999999999) {
      throw ArgumentError('Invalid hosted video route');
    }
    return origin.replace(
      path: '${CoursesRequest.namespace}/lessons/$id/video/player',
    );
  }

  static CoursesRequest<VideoGrant> issueVideoGrant(
    Uri origin,
    int id,
    DateTime requestedAt,
  ) => CoursesRequest._(
    CoursesOperation.videoGrant,
    videoGrantPath(id),
    (adapter) => adapter.videoGrant(videoPlayerPage(origin, id), requestedAt),
    lessonId: id,
  );

  static CoursesRequest<LocalCurriculumResponse> localCurriculum(
    int courseId, {
    bool full = false,
    bool stageA = false,
    bool nativeQuizNavigation = false,
  }) => CoursesRequest._(
    CoursesOperation.curriculum,
    '/courses/$courseId/curriculum${full ? '/full' : ''}',
    (adapter) => adapter.localCurriculum(
      courseId: courseId,
      full: full,
      stageA: stageA,
      nativeQuizNavigation: nativeQuizNavigation,
    ),
    courseId: courseId,
  );

  /// Strict Stage A full curriculum; ordinary local academic flows are unchanged.
  static CoursesRequest<LocalCurriculumResponse> stageAFullCurriculum(
    int courseId, {
    bool nativeQuizNavigation = false,
  }) => localCurriculum(
    courseId,
    full: true,
    stageA: true,
    nativeQuizNavigation: nativeQuizNavigation,
  );

  static CoursesRequest<ProtectedLessonResponse> localReadingLesson(
    int courseId,
    int lessonId, {
    bool rich = false,
  }) => CoursesRequest._(
    CoursesOperation.protectedLesson,
    '/lessons/$lessonId',
    (adapter) => adapter.localReadingLesson(
      courseId: courseId,
      lessonId: lessonId,
      rich: rich,
    ),
    courseId: courseId,
    lessonId: lessonId,
  );

  static CoursesRequest<ProtectedReadingImage> protectedReadingImage(
    int courseId,
    int lessonId,
    ProtectedImageMetadata metadata,
  ) => CoursesRequest._(
    CoursesOperation.protectedLesson,
    '/lessons/$lessonId',
    (adapter) => adapter.protectedReadingImage(
      courseId: courseId,
      lessonId: lessonId,
      metadata: metadata,
    ),
    courseId: courseId,
    lessonId: lessonId,
  );

  static CoursesRequest<LocalCourseCompletion> localCompletion(
    int courseId, {
    bool submit = false,
  }) => CoursesRequest._(
    submit ? CoursesOperation.completeCourse : CoursesOperation.completion,
    '/courses/$courseId/${submit ? 'complete' : 'completion'}',
    (adapter) => adapter.localCourseCompletion(
      courseId: courseId,
      confirmedWrite: submit,
    ),
    courseId: courseId,
  );

  static CoursesRequest<NativeCompletionMutation> nativeCompletion(
    int courseId, {
    int? lessonId,
  }) => CoursesRequest._(
    lessonId == null
        ? CoursesOperation.completeCourse
        : CoursesOperation.completeLesson,
    lessonId == null
        ? '/courses/$courseId/complete'
        : '/lessons/$lessonId/complete',
    (adapter) =>
        adapter.nativeCompletion(courseId: courseId, lessonId: lessonId),
    courseId: courseId,
    lessonId: lessonId,
  );

  static CoursesRequest<PublicOutlineResponse> outline(int courseId) =>
      CoursesRequest._(
        CoursesOperation.outline,
        '/courses/$courseId/public-outline',
        (adapter) => adapter.outline(courseId: courseId),
        courseId: courseId,
      );

  static CoursesRequest<ReadingPreviewResponse> preview(
    int courseId,
    int lessonId,
  ) => CoursesRequest._(
    CoursesOperation.preview,
    '/lessons/$lessonId/preview',
    (adapter) => adapter.preview(courseId: courseId, lessonId: lessonId),
    courseId: courseId,
    lessonId: lessonId,
  );

  static CoursesRequest<EntitlementResponse> entitlement(int courseId) =>
      CoursesRequest._(
        CoursesOperation.entitlement,
        '/courses/$courseId/entitlement',
        (adapter) => adapter.entitlement(courseId: courseId),
        courseId: courseId,
      );

  static CoursesRequest<EnrollmentResponse> enroll(int courseId) =>
      CoursesRequest._(
        CoursesOperation.enroll,
        '/courses/$courseId/enroll',
        (adapter) => adapter.enroll(courseId: courseId),
        courseId: courseId,
      );

  static CoursesRequest<LearningResponse> learning({
    int page = 1,
    int perPage = 20,
    bool countsAreCandidates = true,
  }) {
    if (page < 1 || page > 500 || perPage < 1 || perPage > 50) {
      throw ArgumentError('Invalid Courses learning pagination');
    }
    return CoursesRequest._(
      CoursesOperation.learning,
      '/learning',
      (adapter) => adapter.learning(
        page: page,
        perPage: perPage,
        countsAreCandidates: countsAreCandidates,
      ),
      page: page,
      perPage: perPage,
    );
  }

  static CoursesRequest<CurriculumResponse> curriculum(int courseId) =>
      CoursesRequest._(
        CoursesOperation.curriculum,
        '/courses/$courseId/curriculum',
        (adapter) => adapter.curriculum(courseId: courseId),
        courseId: courseId,
      );

  static CoursesRequest<ProtectedLessonResponse> protectedLesson(
    int courseId,
    int lessonId,
  ) => CoursesRequest._(
    CoursesOperation.protectedLesson,
    '/lessons/$lessonId',
    (adapter) =>
        adapter.protectedLesson(courseId: courseId, lessonId: lessonId),
    courseId: courseId,
    lessonId: lessonId,
  );

  static CoursesRequest<LessonCompletionResponse> completeLesson(
    int courseId,
    int lessonId,
  ) => CoursesRequest._(
    CoursesOperation.completeLesson,
    '/lessons/$lessonId/complete',
    (adapter) => adapter.completeLesson(courseId: courseId, lessonId: lessonId),
    courseId: courseId,
    lessonId: lessonId,
  );

  static CoursesRequest<CourseCompletionStatus> completion(int courseId) =>
      CoursesRequest._(
        CoursesOperation.completion,
        '/courses/$courseId/completion',
        (adapter) => adapter.completion(courseId: courseId),
        courseId: courseId,
      );

  static CoursesRequest<CourseCompletionResponse> completeCourse(
    int courseId,
  ) => CoursesRequest._(
    CoursesOperation.completeCourse,
    '/courses/$courseId/complete',
    (adapter) => adapter.completeCourse(courseId: courseId),
    courseId: courseId,
  );
}

import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_local/controlled_accounts_repository.dart'
    show approvedLocalStudents;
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
const _courseId = localSyntheticCourseId;

/// The same exact routes gate the LocalWP TLS transport and typed reader.
Set<DebugLocalRoute> localProtectedLearningRoutes({required bool completion}) =>
    {
      _route(CoursesRequests.localCurriculum(_courseId)),
      _route(CoursesRequests.localCompletion(_courseId)),
      for (final id in localReadingLessonIds)
        _route(CoursesRequests.localReadingLesson(_courseId, id)),
      if (completion) ...[
        _route(CoursesRequests.localCompletion(_courseId, submit: true)),
        for (final id in localReadingLessonIds)
          _route(CoursesRequests.completeLesson(_courseId, id)),
      ],
    };

DebugLocalRoute _route(CoursesRequest<Object?> request) => (
  path: request.route,
  method: request.method,
  query: null,
  bearer: true,
  body: false,
);

final class LocalLearningRepository with RichLearningAccess {
  LocalLearningRepository(
    this.courses, {
    required this.completionEnabled,
    ProtectedReadingRequest? richReading,
  }) : _richReading = richReading {
    if (courses.origin.origin != 'https://$localCoursesHost') {
      throw ArgumentError('Protected learning is limited to LocalWP.');
    }
  }

  final SessionCoursesRepository courses;
  final bool completionEnabled;
  final ProtectedReadingRequest? _richReading;
  bool _submitting = false;

  @override
  late final ProtectedReadingRepository? richReader = _richReading == null
      ? null
      : ProtectedReadingRepository(
          courses: courses,
          courseId: courseId,
          transport: _richReading,
          supportsLesson: (id) =>
              supportsLesson(id) &&
              approvedLocalStudents.containsValue(
                courses.session.presentation.identity?.id,
              ),
        );

  int get courseId => _courseId;
  bool get controlledLocal => true;
  bool get canRead => true;
  bool get canReadProgress => true;
  bool get canReadCompletion => true;
  bool get canSubmitLesson => canSubmit;
  bool get canSubmitCourse => canSubmit;
  bool supportsLesson(int id) => localReadingLessonIds.contains(id);

  bool get canSubmit =>
      completionEnabled &&
      courses.session.presentation.identity?.id == localCompletionStudentId;

  Future<AccountsResult<EntitlementResponse>?> entitlement() =>
      _read(CoursesRequests.entitlement(_courseId));

  Future<AccountsResult<LocalCurriculumResponse>?> curriculum() =>
      _read(CoursesRequests.localCurriculum(_courseId));

  Future<AccountsResult<LocalCourseCompletion>?> completion() =>
      _read(CoursesRequests.localCompletion(_courseId));

  Future<AccountsResult<ProtectedLessonResponse>?> lesson(int id) {
    _approved(id);
    final reader = richReader;
    return reader == null
        ? _read(CoursesRequests.localReadingLesson(_courseId, id))
        : reader.lesson(id);
  }

  Future<AccountsResult<T>?> _read<T>(CoursesRequest<T> request) =>
      approvedLocalStudents.containsValue(
        courses.session.presentation.identity?.id,
      )
      ? courses.readProtected(request)
      : Future.value(null);

  Future<AccountsResult<LessonCompletionResponse>?> completeLesson(int id) =>
      _submit(CoursesRequests.completeLesson(_courseId, _approved(id)));

  Future<AccountsResult<LocalCourseCompletion>?> completeCourse() =>
      _submit(CoursesRequests.localCompletion(_courseId, submit: true));

  static int _approved(int id) {
    if (!localReadingLessonIds.contains(id))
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

import '../accounts_contract/accounts_endpoints.dart';
import '../courses_contract/course_responses.dart';
import 'session_courses_repository.dart';

/// A single course bound to the current environment's authenticated transport.
abstract interface class ProtectedLearningRepository {
  SessionCoursesRepository get courses;
  int get courseId;
  bool get controlledLocal;
  bool get canRead;
  bool get canReadProgress;
  bool get canReadCompletion;
  bool get canSubmitLesson;
  bool get canSubmitCourse;
  bool supportsLesson(int id);

  Future<AccountsResult<EntitlementResponse>?> entitlement();
  Future<AccountsResult<LocalCurriculumResponse>?> curriculum();
  Future<AccountsResult<LocalCourseCompletion>?> completion();
  Future<AccountsResult<ProtectedLessonResponse>?> lesson(int id);
  Future<AccountsResult<LessonCompletionResponse>?> completeLesson(int id);
  Future<AccountsResult<LocalCourseCompletion>?> completeCourse();
}

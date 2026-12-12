import 'dart:typed_data';

import '../accounts_contract/accounts_endpoints.dart';
import '../courses_contract/course_responses.dart';
import 'protected_reading_repository.dart';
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

/// Optional rich reading support for a configured, authorized lesson pathway.
abstract interface class RichLearningRepository
    implements ProtectedLearningRepository {
  Future<Uint8List?> image(ProtectedLessonResponse lesson, String key);
  double readingOffset(ProtectedLessonResponse lesson);
  void saveReadingOffset(ProtectedLessonResponse lesson, double offset);
  void invalidateReadingAccess();
  void disposeRichReading();
}

mixin RichLearningAccess implements RichLearningRepository {
  ProtectedReadingRepository? get richReader;

  @override
  Future<Uint8List?> image(ProtectedLessonResponse lesson, String key) =>
      richReader?.image(lesson, key) ?? Future.value(null);

  @override
  double readingOffset(ProtectedLessonResponse lesson) =>
      richReader?.readingOffset(lesson) ?? 0;

  @override
  void saveReadingOffset(ProtectedLessonResponse lesson, double offset) =>
      richReader?.saveReadingOffset(lesson, offset);

  @override
  void invalidateReadingAccess() => richReader?.invalidate();

  @override
  void disposeRichReading() => richReader?.dispose();
}

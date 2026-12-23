import 'dart:typed_data';

import '../accounts_contract/accounts_endpoints.dart';
import '../courses_contract/course_responses.dart';
import '../courses_contract/quiz_overview.dart';
import '../courses_contract/video_grant.dart';
import 'local_quiz_repository.dart';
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

abstract interface class ReadOnlyQuizDiscovery {
  bool canDiscoverQuiz(int id);
  Future<AccountsResult<QuizOverview>?> quizOverview(int id);
}

abstract interface class NativeQuizDiscovery {
  LocalQuizRepository? nativeQuiz(int id);
}

abstract interface class CompletionRecovery {
  bool completionNeedsReconciliation([int? lessonId]);
}

abstract interface class NativeCompletionLearning
    implements CompletionRecovery {
  LocalCourseCompletion? get nativeCompletionStatus;
  Future<AccountsResult<NativeCompletionMutation>?> submitNativeCompletion({
    int? lessonId,
  });
}

abstract interface class VideoLearningRepository
    implements ProtectedLearningRepository {
  bool canPlayVideo(int id);
  bool supportsVideoPlayback(int id);
  Future<AccountsResult<ProtectedLessonResponse>?> refreshVideoEligibility(
    int id, {
    bool forGrant = false,
  });
  void clearVideoEligibility();
  Uri videoPlayerPage(int id);
  Future<AccountsResult<VideoGrant>?> issueVideoGrant(int id);
}

mixin VerifiedVideoLearning implements VideoLearningRepository {
  ({int scope, int revision})? _videoAuthorization;
  int? _verifiedVideoLesson;
  int? _grantCheck;
  int? _grantRequest;
  int _videoRevision = 0;
  bool _issuing = false;

  @override
  bool canPlayVideo(int id) =>
      _verifiedVideoLesson == id &&
      _videoAuthorization == courses.session.authorizationContext &&
      supportsVideoPlayback(id);

  @override
  void clearVideoEligibility() {
    _videoRevision++;
    _videoAuthorization = null;
    _verifiedVideoLesson = null;
    _grantCheck = null;
    _grantRequest = null;
  }

  Future<AccountsResult<ProtectedLessonResponse>?> verifyVideoFromReading(
    int id,
    Future<AccountsResult<ProtectedLessonResponse>?> reading, {
    bool forGrant = false,
  }) async {
    final revision = ++_videoRevision;
    final authorization = courses.session.authorizationContext;
    _grantCheck = null;
    final result = await reading;
    if (revision != _videoRevision ||
        authorization == null ||
        authorization != courses.session.authorizationContext)
      return null;
    // A temporary preflight failure must block the grant without losing the
    // existing video controls. The next attempt must pass a new preflight.
    if (forGrant && isTemporaryCoursesFailure(result)) return result;
    final allowed =
        supportsVideoPlayback(id) &&
        result is AccountsSuccess<ProtectedLessonResponse> &&
        result.data.videoPlayback?.canPlay == true;
    _verifiedVideoLesson = allowed ? id : null;
    _videoAuthorization = allowed ? authorization : null;
    if (allowed && forGrant) _grantCheck = id;
    return result;
  }

  @override
  Future<AccountsResult<ProtectedLessonResponse>?> refreshVideoEligibility(
    int id, {
    bool forGrant = false,
  }) {
    if (!supportsVideoPlayback(id)) return Future.value(null);
    // The legacy negotiation returns the same eligibility without replacing a
    // live Rich Reader image lease.
    return verifyVideoFromReading(
      id,
      courses.readVideoEligibility(courseId, id),
      forGrant: forGrant,
    );
  }

  @override
  Future<AccountsResult<VideoGrant>?> issueVideoGrant(int id) async {
    if (_issuing || _grantCheck != id || !canPlayVideo(id)) return null;
    _grantCheck = null;
    _grantRequest = id;
    _issuing = true;
    try {
      return await courses.issueVideoGrant(id);
    } finally {
      _grantRequest = null;
      _issuing = false;
    }
  }

  bool takeVideoGrantAuthorization(int id) {
    if (_grantRequest != id || !canPlayVideo(id)) return false;
    _grantRequest = null;
    return true;
  }
}

abstract interface class PilotCurriculumNavigation
    implements ProtectedLearningRepository {
  Future<AccountsResult<EntitlementResponse>?> navigationEntitlement();
}

/// Optional rich reading support for a configured, authorized lesson pathway.
abstract interface class RichLearningRepository
    implements ProtectedLearningRepository {
  Future<Uint8List?> image(ProtectedLessonResponse lesson, String key);
  bool hasReadingAccess(ProtectedLessonResponse lesson);
  double readingOffset(ProtectedLessonResponse lesson);
  void saveReadingOffset(ProtectedLessonResponse lesson, double offset);
  void releaseReading(ProtectedLessonResponse lesson);
  void invalidateReadingAccess();
  void disposeRichReading();
}

mixin RichLearningAccess implements RichLearningRepository {
  ProtectedReadingRepository? get richReader;

  @override
  Future<Uint8List?> image(ProtectedLessonResponse lesson, String key) =>
      richReader?.image(lesson, key) ?? Future.value(null);

  @override
  bool hasReadingAccess(ProtectedLessonResponse lesson) =>
      richReader?.hasReadingAccess(lesson) == true;

  @override
  double readingOffset(ProtectedLessonResponse lesson) =>
      richReader?.readingOffset(lesson) ?? 0;

  @override
  void saveReadingOffset(ProtectedLessonResponse lesson, double offset) =>
      richReader?.saveReadingOffset(lesson, offset);

  @override
  void releaseReading(ProtectedLessonResponse lesson) =>
      richReader?.releaseLesson(lesson);

  @override
  void invalidateReadingAccess() => richReader?.invalidate();

  @override
  void disposeRichReading() => richReader?.dispose();
}

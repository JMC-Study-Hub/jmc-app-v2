import 'protected_rich_reading.dart';

enum PricingType { free, paid }

enum CourseItemType { lesson, quiz, assignment, meeting, other }

enum PreviewAccessMode { preview }

enum OutlineAccessMode { outlineOnly }

enum PricingBasis { nativeCatalogueNotCheckout }

enum ResumeStrategy { firstIncompleteAccessible }

typedef CourseTerm = ({int id, String name, String slug});

typedef CoursePricing = ({
  PricingType type,
  String currency,
  String regularPrice,
  String effectivePrice,
  String? salePrice,
  PricingBasis basis,
});

typedef AdvertisedPreview = ({
  int id,
  String title,
  PreviewAccessMode accessMode,
});

typedef CourseDetailsResponse = ({
  int id,
  String title,
  String slug,
  String? thumbnailUrl,
  List<CourseTerm> categories,
  List<CourseTerm> tags,
  CoursePricing? pricing,
  String descriptionHtml,
  List<AdvertisedPreview> previews,
});

typedef PublicOutlineItem = ({int id, String title, CourseItemType type});
typedef PublicOutlineTopic = ({
  int id,
  String title,
  List<PublicOutlineItem> items,
});
typedef PublicOutlineResponse = ({
  int courseId,
  OutlineAccessMode accessMode,
  List<PublicOutlineTopic> topics,
});

typedef ReadingPreviewResponse = ({
  int id,
  int courseId,
  String title,
  String contentHtml,
  PreviewAccessMode accessMode,
  bool canComplete,
});

typedef CurriculumItem = ({
  int id,
  int topicId,
  String title,
  CourseItemType type,
  bool accessible,
  String? reason,
  String? unlockMessage,
  bool mobileAvailable,
  bool? completed,
});

typedef CurriculumResponse = ({
  int courseId,
  List<CurriculumItem> items,
  int? nextLessonId,
  ResumeStrategy resumeStrategy,
  num progressPercent,
});

typedef LearningProgress = ({int completedItems, int totalItems, num percent});
typedef LocalCurriculumTopic = ({
  int id,
  String title,
  List<CurriculumItem> items,
});
typedef CurriculumQuizProgress = ({
  bool attempted,
  bool passed,
  bool completed,
  bool passRequired,
  bool? nativeAttemptCompleted,
});

typedef LocalCurriculumResponse = ({
  CurriculumResponse curriculum,
  List<LocalCurriculumTopic> topics,
  LearningProgress progress,
  String? dripMode,
  int? nextItemId,
  Map<int, CurriculumQuizProgress> quizProgress,
});

typedef LocalCourseCompletion = ({
  int courseId,
  bool completed,
  bool canComplete,
  LearningProgress progress,
  int? nextItemId,
  bool? reconciliationRequired,
  Map<int, ({bool completed, bool canComplete})> lessons,
});

typedef NativeCompletionMutation = ({
  bool alreadyCompleted,
  int courseId,
  int formalId,
  bool canComplete,
  LearningProgress progress,
  int? nextItemId,
  List<CurriculumItem> items,
  Map<int, CurriculumQuizProgress> quizProgress,
});

bool isAccessibleReading(CurriculumItem item) =>
    item.type == CourseItemType.lesson &&
    item.accessible &&
    item.mobileAvailable;

typedef EntitlementResponse = ({int courseId, bool entitled, String? reason});

typedef ProtectedLessonResponse = ({
  int id,
  int courseId,
  String title,
  String contentHtml,
  bool completed,
  ProtectedRichContent? richContent,
  VideoPlaybackEligibility? videoPlayback,
});

typedef VideoPlaybackEligibility = ({
  bool canPlay,
  bool? hasVideo,
  bool? hasSupportedVideo,
});

enum EnrollmentStatus { enrolled }

typedef EnrollmentResponse = ({
  int courseId,
  EnrollmentStatus enrollmentStatus,
});
typedef LearningCourseCard = ({
  int id,
  String title,
  String slug,
  String? thumbnailUrl,
  List<CourseTerm> categories,
  List<CourseTerm> tags,
  CoursePricing? pricing,
});
typedef LearningPagination = ({
  int page,
  int perPage,
  int totalItems,
  int totalPages,
  bool countsAreCandidates,
});
typedef LearningResponse = ({
  List<LearningCourseCard> items,
  LearningPagination pagination,
});
typedef PublicCatalogueResponse = LearningResponse;

typedef LessonCompletionResponse = ({
  int lessonId,
  int courseId,
  bool completed,
});
typedef CourseCompletionStatus = ({
  int courseId,
  bool completed,
  bool canComplete,
  String? reason,
});
typedef CourseCompletionResponse = ({int courseId, bool completed});

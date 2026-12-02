enum PricingType { free, paid }

enum CourseItemType { lesson, quiz }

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

typedef EntitlementResponse = ({int courseId, bool entitled, String? reason});

typedef ProtectedLessonResponse = ({
  int id,
  int courseId,
  String title,
  String contentHtml,
  bool completed,
});

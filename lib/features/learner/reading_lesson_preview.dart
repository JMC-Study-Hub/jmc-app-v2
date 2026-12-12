// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../shared/plain_fixture_text.dart';
import '../../shared/rich_content.dart';
import '../courses_contract/course_fixture_adapter.dart';
import '../courses_contract/course_responses.dart';

enum ReadingLessonScenario { preview, enrolled }

/// SCR-15 keeps the legacy projection and uses the shared native rich reader
/// for authorized rich lessons.
class ReadingLessonPreview extends StatelessWidget {
  const ReadingLessonPreview({
    super.key,
    required this.scenario,
    required this.courseId,
    required this.lessonId,
    this.fixture,
  }) : _verified = null,
       local = false,
       completionAction = null,
       completionCheckAction = null,
       completionNotice = null,
       loadReadingImage = null,
       protectedImageAccess = null,
       scrollController = null,
       _rich = false;

  ReadingLessonPreview.guarded({
    super.key,
    required ProtectedLessonResponse lesson,
    this.completionAction,
    this.completionCheckAction,
    this.completionNotice,
    this.local = false,
    this.loadReadingImage,
    this.protectedImageAccess,
    this.scrollController,
  }) : scenario = ReadingLessonScenario.enrolled,
       courseId = lesson.courseId,
       lessonId = lesson.id,
       fixture = null,
       _rich = lesson.richContent != null,
       _verified = (
         title: lesson.title,
         html: lesson.contentHtml,
         completed: lesson.completed,
       );

  ReadingLessonPreview.publicPreview({
    super.key,
    required ReadingPreviewResponse lesson,
  }) : scenario = ReadingLessonScenario.preview,
       courseId = lesson.courseId,
       lessonId = lesson.id,
       fixture = null,
       local = false,
       completionAction = null,
       completionCheckAction = null,
       completionNotice = null,
       loadReadingImage = null,
       protectedImageAccess = null,
       scrollController = null,
       _rich = false,
       _verified = (
         title: lesson.title,
         html: lesson.contentHtml,
         completed: null,
       );

  final ReadingLessonScenario scenario;
  final int courseId;
  final int lessonId;
  final CoursesFixtureResponse? fixture;
  final VoidCallback? completionAction;
  final VoidCallback? completionCheckAction;
  final bool local;
  final String? completionNotice;
  final RichProtectedImages? loadReadingImage;
  final RichImageAccess? protectedImageAccess;
  final ScrollController? scrollController;
  final bool _rich;
  final ({String title, String html, bool? completed})? _verified;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Reading lesson')),
    body: SafeArea(
      child: ListView(
        controller: scrollController,
        padding: const EdgeInsets.all(16),
        children: [
          if (!local)
            const Text('Synthetic reading lesson · Development fixture'),
          const SizedBox(height: 12),
          ..._lessonContent(context),
        ],
      ),
    ),
  );

  List<Widget> _lessonContent(BuildContext context) {
    if (_verified case final lesson?) {
      return _renderLesson(context, lesson);
    }
    final response = fixture;
    if (response == null)
      return const [Text('Reading lesson fixture is missing.')];
    final adapter = CoursesFixtureAdapter(response);
    try {
      return switch (scenario) {
        ReadingLessonScenario.preview => _present(
          context,
          adapter.preview(courseId: courseId, lessonId: lessonId),
          (data) =>
              (title: data.title, html: data.contentHtml, completed: null),
        ),
        ReadingLessonScenario.enrolled => _present(
          context,
          adapter.protectedLesson(courseId: courseId, lessonId: lessonId),
          (data) => (
            title: data.title,
            html: data.contentHtml,
            completed: data.completed,
          ),
        ),
      };
    } on FormatException {
      return const [Text('Reading lesson fixture could not be verified.')];
    }
  }

  List<Widget> _present<T>(
    BuildContext context,
    CoursesResult<T> result,
    ({String title, String html, bool? completed}) Function(T) project,
  ) {
    if (result case CoursesFailure<T>(:final status, :final code)) {
      return [
        Text(switch ((status, code)) {
          (401, 'AUTH_REQUIRED') => 'Authentication required.',
          (403, 'ENROLLMENT_REQUIRED') => 'Enrollment required.',
          (403, 'CONTENT_LOCKED') => 'Content locked.',
          (503, 'DEPENDENCY_UNAVAILABLE') =>
            'Reading lesson dependency unavailable.',
          _ => 'Reading lesson unavailable.',
        }),
      ];
    }
    return _renderLesson(context, project((result as CoursesSuccess<T>).data));
  }

  List<Widget> _renderLesson(
    BuildContext context,
    ({String title, String html, bool? completed}) lesson,
  ) {
    if (_rich) {
      return [
        ..._lessonHeader(context, lesson.title, lesson.completed, true),
        const SizedBox(height: 16),
        SelectionArea(
          child: RichContent(
            markup: lesson.html,
            loadProtectedImage: loadReadingImage,
            protectedImageAccess: protectedImageAccess,
            openLink: openRichContentLink,
          ),
        ),
      ];
    }
    final body = plainFixtureText(lesson.html, localReading: local);
    return [
      ..._lessonHeader(context, lesson.title, lesson.completed, body != null),
      const SizedBox(height: 16),
      Text(
        body ??
            (local
                ? 'Reading text is unavailable.'
                : 'Reading text is unavailable in this fixture.'),
      ),
    ];
  }

  List<Widget> _lessonHeader(
    BuildContext context,
    String title,
    bool? completed,
    bool hasReadingText,
  ) => [
    Text(title, style: Theme.of(context).textTheme.titleLarge),
    if (completed != null) ...[
      if (!local) const Text('Enrolled reading fixture'),
      Text(
        local
            ? (completed ? 'Completed' : 'Incomplete')
            : (completed
                  ? 'Sample completion: complete'
                  : 'Sample completion: incomplete'),
      ),
      if (_verified == null)
        const OutlinedButton(onPressed: null, child: Text('Mark complete')),
      if (completionAction != null && hasReadingText)
        OutlinedButton(
          onPressed: completionAction,
          child: Text(local ? 'Mark Complete' : 'Simulate Mark Complete'),
        ),
      if (completionNotice case final notice?)
        Semantics(liveRegion: true, child: Text(notice)),
      if (completionCheckAction != null)
        OutlinedButton(
          onPressed: completionCheckAction,
          child: const Text('Check completion status'),
        ),
    ] else ...[
      const Text('Reading preview fixture'),
      const Text('Completion is unavailable in this preview.'),
    ],
  ];
}

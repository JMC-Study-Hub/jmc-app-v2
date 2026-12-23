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
       savingCompletion = false,
       checkingCompletion = false,
       inlineVideo = null,
       onPrevious = null,
       onNext = null,
       topic = null,
       _hasProtectedImages = false,
       refreshAccess = null,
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
    this.savingCompletion = false,
    this.checkingCompletion = false,
    this.inlineVideo,
    this.onPrevious,
    this.onNext,
    this.topic,
    this.refreshAccess,
    this.local = false,
    this.loadReadingImage,
    this.protectedImageAccess,
    this.scrollController,
  }) : scenario = ReadingLessonScenario.enrolled,
       courseId = lesson.courseId,
       lessonId = lesson.id,
       fixture = null,
       _rich = lesson.richContent != null,
       _hasProtectedImages = lesson.richContent?.images.isNotEmpty == true,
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
       savingCompletion = false,
       checkingCompletion = false,
       inlineVideo = null,
       onPrevious = null,
       onNext = null,
       topic = null,
       _hasProtectedImages = false,
       refreshAccess = null,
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
  final bool savingCompletion;
  final bool checkingCompletion;
  final Widget? inlineVideo;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final String? topic;
  final VoidCallback? refreshAccess;
  final RichProtectedImages? loadReadingImage;
  final RichImageAccess? protectedImageAccess;
  final ScrollController? scrollController;
  final bool _rich;
  final bool _hasProtectedImages;
  final ({String title, String html, bool? completed})? _verified;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(local || inlineVideo != null ? 'Lesson' : 'Reading lesson'),
      actions: [
        if (refreshAccess != null)
          IconButton(
            tooltip: 'Refresh lesson access',
            onPressed: refreshAccess,
            icon: const Icon(Icons.refresh),
          ),
      ],
    ),
    body: SafeArea(
      // Keep the platform view mounted when it scrolls out of sight.
      child: local || inlineVideo != null
          ? SingleChildScrollView(
              controller: scrollController,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _lessonContent(context),
              ),
            )
          : ListView(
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
    final body = _rich
        ? null
        : plainFixtureText(lesson.html, localReading: local);
    if (local || inlineVideo != null) {
      final hasReading = _rich
          ? _hasProtectedImages || richContentPlainText(lesson.html).isNotEmpty
          : body != null;
      return [
        ..._lessonTitle(context, lesson.title),
        if (inlineVideo case final player?) ...[
          const SizedBox(height: 12),
          player,
        ],
        if (hasReading) ...[
          const SizedBox(height: 16),
          Semantics(
            header: true,
            child: Row(
              children: [
                Icon(
                  Icons.menu_book_outlined,
                  size: 18,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Study Material',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          const Divider(),
          const SizedBox(height: 8),
          if (_rich) _richBody(lesson.html) else Text(body!),
        ] else if (inlineVideo == null) ...[
          const SizedBox(height: 16),
          const Text('Reading text is unavailable.'),
        ],
        const SizedBox(height: 16),
        ..._lessonStatus(
          lesson.completed,
          hasReading || (local && inlineVideo != null),
        ),
        if (onPrevious != null || onNext != null) ...[
          const SizedBox(height: 16),
          const Divider(),
          Wrap(
            alignment: onPrevious == null
                ? WrapAlignment.end
                : WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 4,
            children: [
              if (onPrevious != null)
                OutlinedButton.icon(
                  onPressed: onPrevious,
                  icon: const Icon(Icons.chevron_left),
                  label: const Text('Previous Lesson'),
                ),
              if (onNext != null)
                OutlinedButton.icon(
                  onPressed: onNext,
                  icon: const Icon(Icons.chevron_right),
                  iconAlignment: IconAlignment.end,
                  label: const Text('Next Lesson'),
                ),
            ],
          ),
        ],
      ];
    }
    if (_rich) {
      return [
        ..._lessonHeader(context, lesson.title, lesson.completed, true),
        const SizedBox(height: 16),
        _richBody(lesson.html),
      ];
    }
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

  Widget _richBody(String markup) => SelectionArea(
    child: RichContent(
      markup: markup,
      loadProtectedImage: loadReadingImage,
      protectedImageAccess: protectedImageAccess,
      openLink: openRichContentLink,
    ),
  );

  List<Widget> _lessonTitle(BuildContext context, String title) => [
    if (topic case final topic?) ...[
      Text(topic, style: Theme.of(context).textTheme.labelMedium),
      const SizedBox(height: 4),
    ],
    Text(title, style: Theme.of(context).textTheme.titleLarge),
  ];

  List<Widget> _lessonHeader(
    BuildContext context,
    String title,
    bool? completed,
    bool hasReadingText,
  ) => [
    ..._lessonTitle(context, title),
    ..._lessonStatus(completed, hasReadingText),
  ];

  List<Widget> _lessonStatus(bool? completed, bool hasReadingText) => [
    if (completed != null) ...[
      if (local)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: _LessonCompletionStatus(completed: completed),
        )
      else ...[
        const Text('Enrolled reading fixture'),
        Text(
          completed
              ? 'Sample completion: complete'
              : 'Sample completion: incomplete',
        ),
      ],
      if (_verified == null)
        const OutlinedButton(onPressed: null, child: Text('Mark complete')),
      if (completionAction != null && hasReadingText && local) ...[
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: completionAction,
          icon: const Icon(Icons.check_rounded),
          label: const Text('Mark as Complete'),
        ),
      ] else if (completionAction != null && hasReadingText)
        OutlinedButton(
          onPressed: completionAction,
          child: const Text('Simulate Mark Complete'),
        ),
      if (savingCompletion)
        Semantics(
          liveRegion: true,
          child: OutlinedButton(
            onPressed: null,
            child: Text(
              checkingCompletion
                  ? 'Checking completion…'
                  : 'Saving completion…',
            ),
          ),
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

class _LessonCompletionStatus extends StatelessWidget {
  const _LessonCompletionStatus({required this.completed});

  final bool completed;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: completed
            ? Theme.of(context).colorScheme.tertiaryContainer
            : Theme.of(context).colorScheme.primaryContainer,
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              completed
                  ? Icons.check_circle_outline
                  : Icons.radio_button_unchecked,
              size: 18,
              color: completed
                  ? Theme.of(context).colorScheme.onTertiaryContainer
                  : Theme.of(context).colorScheme.onPrimaryContainer,
            ),
            const SizedBox(width: 8),
            Flexible(child: Text(completed ? 'Completed' : 'Incomplete')),
          ],
        ),
      ),
    ),
  );
}

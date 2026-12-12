part of 'enrolled_curriculum_page.dart';

String _progressLabel(LearningProgress progress) =>
    'Progress: ${progress.percent}% (${progress.completedItems} of ${progress.totalItems} items completed)';

class LocalLearningActions extends StatefulWidget {
  const LocalLearningActions({
    super.key,
    required this.courseTitle,
    required this.repository,
    this.resumeOnly = false,
    this.active = true,
    this.requiresListedEnrollment = false,
  });

  final String courseTitle;
  final ProtectedLearningRepository repository;
  final bool resumeOnly;
  final bool active;
  final bool requiresListedEnrollment;

  @override
  State<LocalLearningActions> createState() => _LocalLearningActionsState();
}

class _LocalLearningActionsState extends State<LocalLearningActions> {
  late LocalLearningController _controller;
  bool _navigating = false;

  @override
  void initState() {
    super.initState();
    _controller = _makeController();
    if (widget.active) unawaited(_controller.refresh(force: false));
  }

  @override
  void didUpdateWidget(LocalLearningActions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository ||
        oldWidget.requiresListedEnrollment != widget.requiresListedEnrollment) {
      _controller.dispose();
      _controller = _makeController();
      if (widget.active) unawaited(_controller.refresh(force: false));
    } else if (widget.active && !oldWidget.active) {
      unawaited(_controller.refresh(force: false));
    }
  }

  LocalLearningController _makeController() => LocalLearningController(
    widget.repository,
    requiresListedEnrollment: widget.requiresListedEnrollment,
  );

  Future<void> _open(Widget page) async {
    if (_navigating || _controller.busy || !_controller.sameAccount) return;
    setState(() => _navigating = true);
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => page));
    if (!mounted) return;
    setState(() => _navigating = false);
    await (page is _LocalReading
        ? _controller.afterReading()
        : _controller.refresh());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _controller,
    builder: (context, _) {
      final next = _controller.nextLessonId;
      final ready =
          !_navigating && !_controller.busy && _controller.sameAccount;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_controller.progress case final progress?)
              Text(_progressLabel(progress)),
            if (_controller.busy && _controller.curriculum == null)
              const LinearProgressIndicator(
                semanticsLabel: 'Checking learning progress',
              ),
            if (_controller.notice case final notice?) Text(notice),
            if (!_controller.active &&
                _controller.sameAccount &&
                !_controller.busy)
              TextButton(
                onPressed: _controller.refresh,
                child: const Text('Refresh session and progress'),
              ),
            Wrap(
              spacing: 8,
              children: [
                if (!widget.resumeOnly)
                  OutlinedButton(
                    onPressed: ready
                        ? () => _open(
                            _LocalCurriculum(
                              courseTitle: widget.courseTitle,
                              controller: _controller,
                            ),
                          )
                        : null,
                    child: const Text('Open curriculum'),
                  ),
                FilledButton(
                  onPressed: ready && next != null
                      ? () => _open(
                          _LocalReading(
                            controller: _controller,
                            lessonId: next,
                            resume: true,
                          ),
                        )
                      : null,
                  child: const Text('Continue Learning'),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

class _LocalCurriculum extends StatefulWidget {
  const _LocalCurriculum({required this.courseTitle, required this.controller});

  final String courseTitle;
  final LocalLearningController controller;

  @override
  State<_LocalCurriculum> createState() => _LocalCurriculumState();
}

class _LocalCurriculumState extends State<_LocalCurriculum> {
  bool _navigating = false;
  LocalLearningController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    unawaited(Future<void>.microtask(controller.refresh));
  }

  Future<void> _open(Widget page) async {
    if (_navigating || controller.busy || !controller.sameAccount) return;
    setState(() => _navigating = true);
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => page));
    if (!mounted) return;
    setState(() => _navigating = false);
    final timer = pilotTimer();
    if (page is _LocalReading) {
      final retained = controller.curriculum != null;
      pilotFrame(
        timer,
        retained ? 'curriculum.return_retained' : 'curriculum.return_waiting',
        valid: () => mounted,
      );
      await controller.afterReading();
    } else {
      await controller.refresh();
    }
  }

  void _read(int id, {bool resume = false}) => unawaited(
    _open(_LocalReading(controller: controller, lessonId: id, resume: resume)),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final ready = !_navigating && !controller.busy && controller.sameAccount;
      final next = controller.nextLessonId;
      return _CurriculumLayout(
        courseTitle: widget.courseTitle,
        data: null,
        local: true,
        sessionBound: true,
        localCurriculum: controller.curriculum,
        showNativeProgress: controller.repository.canReadProgress,
        loading: controller.busy && controller.curriculum == null,
        message: controller.sameAccount
            ? controller.notice
            : 'Sign in again and reopen the curriculum.',
        courseCompleted: controller.completion?.completed == true,
        courseCompletionIssue: controller.completionIssue,
        courseCompletionAction: ready && controller.canCompleteCourse
            ? controller.completeCourse
            : null,
        retry: ready && controller.curriculum == null
            ? controller.refresh
            : null,
        lessonAction: (item) => ready && controller.canOpenLesson(item.id)
            ? () => _read(item.id)
            : null,
        resume: ready && next != null ? () => _read(next, resume: true) : null,
        openProgress: ready
            ? () => _open(
                _LocalProgress(
                  controller: controller,
                  courseTitle: widget.courseTitle,
                ),
              )
            : null,
      );
    },
  );
}

class _LocalReading extends StatefulWidget {
  const _LocalReading({
    required this.controller,
    required this.lessonId,
    this.resume = false,
  });

  final LocalLearningController controller;
  final int lessonId;
  final bool resume;

  @override
  State<_LocalReading> createState() => _LocalReadingState();
}

class _LocalReadingState extends State<_LocalReading> {
  ScrollController? _readingScroll;
  Stopwatch? _pilotOpening;
  @override
  void initState() {
    super.initState();
    _pilotOpening = pilotTimer();
    unawaited(
      Future<void>.microtask(
        () => widget.controller.openLesson(
          widget.lessonId,
          resume: widget.resume,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => PopScope<void>(
        canPop: !controller.busy,
        child: switch (controller.lesson) {
          final lesson? when lesson.id == widget.lessonId => _reading(
            controller,
            lesson,
          ),
          _ => Scaffold(
            appBar: AppBar(title: const Text('Reading lesson')),
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: controller.busy
                  ? const LinearProgressIndicator(
                      semanticsLabel: 'Loading reading lesson',
                    )
                  : Text(
                      controller.notice ??
                          'Reopen the lesson from the curriculum.',
                    ),
            ),
          ),
        },
      ),
    );
  }

  Widget _reading(
    LocalLearningController controller,
    ProtectedLessonResponse lesson,
  ) {
    final rich = lesson.richContent;
    if (_pilotOpening case final timer?) {
      _pilotOpening = null;
      pilotFrame(
        timer,
        rich == null ? 'reader.legacy' : 'reader.rich',
        valid: () => mounted,
      );
    }
    if (rich != null) {
      _readingScroll ??=
          ScrollController(initialScrollOffset: controller.readingOffset)
            ..addListener(
              () => controller.saveReadingOffset(_readingScroll!.offset),
            );
    }
    return ReadingLessonPreview.guarded(
      key: rich == null ? null : ObjectKey(rich),
      lesson: lesson,
      local: true,
      completionAction: controller.canCompleteLesson
          ? controller.completeLesson
          : null,
      completionCheckAction: controller.canCheckLessonCompletion
          ? controller.checkLessonCompletion
          : null,
      completionNotice: controller.notice,
      scrollController: rich == null ? null : _readingScroll,
      loadReadingImage: rich == null ? null : controller.loadReadingImage,
      protectedImageAccess: rich == null
          ? null
          : (
              changes: controller,
              allowed: () => identical(controller.lesson?.richContent, rich),
            ),
    );
  }

  @override
  void dispose() {
    _readingScroll?.dispose();
    super.dispose();
  }
}

class _LocalProgress extends StatefulWidget {
  const _LocalProgress({required this.controller, required this.courseTitle});

  final LocalLearningController controller;
  final String courseTitle;

  @override
  State<_LocalProgress> createState() => _LocalProgressState();
}

class _LocalProgressState extends State<_LocalProgress> {
  @override
  void initState() {
    super.initState();
    unawaited(Future<void>.microtask(widget.controller.refresh));
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => PopScope<void>(
        canPop: !controller.busy,
        child: _LearningProgressPage(
          courseTitle: widget.courseTitle,
          curriculum: null,
          local: true,
          sessionBound: true,
          loading: controller.busy,
          nativeProgress: controller.progress,
          nativeCompletion: controller.completion,
          nativeCourseCompletionEnabled:
              controller.repository.controlledLocal ||
              controller.repository.canSubmitCourse,
          fixtureMessage: controller.sameAccount
              ? controller.completionIssue
              : 'Sign in again and reopen learning progress.',
          completionAction: controller.canCompleteCourse
              ? controller.completeCourse
              : null,
          completionNotice: controller.notice,
          refresh: !controller.busy && controller.sameAccount
              ? controller.refresh
              : null,
        ),
      ),
    );
  }
}

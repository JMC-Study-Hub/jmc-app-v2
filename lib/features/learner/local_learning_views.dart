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
    this.enrolledCard = false,
  });

  final String courseTitle;
  final ProtectedLearningRepository repository;
  final bool resumeOnly;
  final bool active;
  final bool requiresListedEnrollment;
  final bool enrolledCard;

  @override
  State<LocalLearningActions> createState() => _LocalLearningActionsState();
}

class _LocalLearningActionsState extends State<LocalLearningActions>
    with
        WidgetsBindingObserver,
        _NativeProgressLifecycle<LocalLearningActions> {
  late LocalLearningController _controller;
  bool _navigating = false;

  @override
  void initState() {
    super.initState();
    _controller = _makeController();
    if (widget.active) unawaited(_refreshCard());
  }

  Future<void> _refreshCard() => _controller.refresh(
    force: false,
    summary:
        widget.repository.controlledLocal ||
        (widget.repository.courses.productionRichReading &&
            (!widget.repository.courses.generalAcademicCompletion ||
                widget.enrolledCard)),
  );

  @override
  void syncNativeProgress() {
    if (widget.active && !_navigating) {
      unawaited(_controller.syncNativeProgress());
    }
  }

  @override
  void didUpdateWidget(LocalLearningActions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository ||
        oldWidget.requiresListedEnrollment != widget.requiresListedEnrollment) {
      _controller.dispose();
      _controller = _makeController();
      if (widget.active) unawaited(_refreshCard());
    } else if (widget.active && !oldWidget.active) {
      unawaited(_refreshCard());
    }
  }

  LocalLearningController _makeController() => LocalLearningController(
    widget.repository,
    requiresListedEnrollment: widget.requiresListedEnrollment,
    useNativeSummary: widget.repository.controlledLocal,
  );

  Future<void> _open(
    Widget Function(LocalLearningController) buildPage, {
    bool opensLesson = false,
  }) async {
    if (_navigating || _controller.busy || !_controller.sameAccount) return;
    setState(() => _navigating = true);
    final repository = widget.repository;
    final ownsRoute =
        repository.controlledLocal || repository.courses.productionRichReading;
    final requiresListing = widget.requiresListedEnrollment;
    final page = ownsRoute ? null : buildPage(_controller);
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ownsRoute
            ? _ProtectedLearningRoute(
                repository: repository,
                requiresListedEnrollment: requiresListing,
                buildPage: buildPage,
              )
            : page!,
      ),
    );
    if (!mounted) return;
    setState(() => _navigating = false);
    if (repository.courses.productionRichReading) {
      if (repository.courses.generalAcademicCompletion &&
          !widget.enrolledCard &&
          opensLesson) {
        await _controller.refreshProgress();
      }
      return;
    }
    if (repository.controlledLocal) {
      await _controller.refresh(force: opensLesson, summary: true);
      return;
    }
    await (page is _LocalReading
        ? _controller.afterReading()
        : _controller.refresh(
            force:
                !ownsRoute ||
                repository.canSubmitLesson ||
                repository.canSubmitCourse,
          ));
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
      final review = next == null && _controller.progress?.percent == 100;
      final ready =
          !_navigating && !_controller.busy && _controller.sameAccount;
      final curriculumButton = OutlinedButton(
        onPressed: ready
            ? () => _open(
                (controller) => _LocalCurriculum(
                  courseTitle: widget.courseTitle,
                  controller: controller,
                ),
              )
            : null,
        child: Text(
          widget.enrolledCard ? 'View Curriculum' : 'Open curriculum',
        ),
      );
      final continueButton = FilledButton.icon(
        icon: Icon(review ? Icons.menu_book_outlined : Icons.play_arrow),
        onPressed: ready && review
            ? () => _open(
                (controller) => _LocalCurriculum(
                  courseTitle: widget.courseTitle,
                  controller: controller,
                ),
              )
            : ready && next != null
            ? () => _open(
                (controller) => _LocalReading(
                  controller: controller,
                  lessonId: next,
                  resume: true,
                ),
                opensLesson: true,
              )
            : null,
        label: Text(review ? 'Review curriculum' : 'Continue Learning'),
      );
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_controller.progress case final progress?) ...[
              _EnrolledCourseProgress(progress: progress),
              if (_controller.completion?.completed == true)
                const Text(
                  'Course complete. Your completion has been recorded.',
                )
              else if (review)
                const Text(
                  'Learning items completed. Course completion is recorded separately.',
                ),
            ],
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
            if (widget.enrolledCard)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 12),
                  continueButton,
                  if (!widget.resumeOnly && !review) ...[
                    const SizedBox(height: 10),
                    curriculumButton,
                  ],
                ],
              )
            else
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Column(
                  spacing: 10,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!widget.resumeOnly && !review) curriculumButton,
                    continueButton,
                    if (widget.repository.courses.generalAcademicCompletion &&
                        (_controller.canCompleteCourse ||
                            _controller.submittingCourse))
                      OutlinedButton(
                        onPressed: _controller.canCompleteCourse
                            ? _controller.completeCourse
                            : null,
                        child: Text(
                          _controller.submittingCourse
                              ? 'Completing…'
                              : 'Complete Course',
                        ),
                      ),
                    if (_controller.canCheckCourseCompletion)
                      OutlinedButton(
                        onPressed: _controller.refreshProgress,
                        child: const Text('Check completion status'),
                      ),
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _EnrolledCourseProgress extends StatelessWidget {
  const _EnrolledCourseProgress({required this.progress});

  final LearningProgress progress;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          const Expanded(child: Text('Course progress')),
          Text('${progress.percent}%'),
        ],
      ),
      const SizedBox(height: 6),
      LinearProgressIndicator(
        value: (progress.percent / 100).clamp(0.0, 1.0),
        semanticsLabel: 'Course progress',
        minHeight: 6,
      ),
      const SizedBox(height: 6),
      Text(
        '${progress.completedItems} of ${progress.totalItems} items completed',
      ),
    ],
  );
}

// My Learning can drop its cards during revalidation while this route is open.
class _ProtectedLearningRoute extends StatefulWidget {
  const _ProtectedLearningRoute({
    required this.repository,
    required this.requiresListedEnrollment,
    required this.buildPage,
  });

  final ProtectedLearningRepository repository;
  final bool requiresListedEnrollment;
  final Widget Function(LocalLearningController) buildPage;

  @override
  State<_ProtectedLearningRoute> createState() =>
      _ProtectedLearningRouteState();
}

class _ProtectedLearningRouteState extends State<_ProtectedLearningRoute>
    with
        WidgetsBindingObserver,
        _NativeProgressLifecycle<_ProtectedLearningRoute> {
  late final _controller = LocalLearningController(
    widget.repository,
    requiresListedEnrollment: widget.requiresListedEnrollment,
    recoverNavigation: true,
  );

  @override
  Widget build(BuildContext context) => widget.buildPage(_controller);

  @override
  void syncNativeProgress() {
    unawaited(_controller.syncNativeProgress());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}

mixin _NativeProgressLifecycle<T extends StatefulWidget>
    on State<T>, WidgetsBindingObserver {
  bool _wasBackgrounded = false;

  void syncNativeProgress();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _wasBackgrounded = true;
    } else if (state == AppLifecycleState.resumed && _wasBackgrounded) {
      _wasBackgrounded = false;
      syncNativeProgress();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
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
    unawaited(Future<void>.microtask(() => _refresh(force: false)));
  }

  Future<void> _refresh({bool force = true}) => controller.refresh(
    force: force,
    summary:
        controller.repository.courses.productionRichReading &&
        !controller.repository.courses.generalAcademicCompletion,
  );

  Future<void> _open(Widget page, {bool refreshOnReturn = true}) async {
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
    } else if (refreshOnReturn &&
        !controller.repository.courses.productionRichReading &&
        !controller.repository.controlledLocal) {
      await controller.refresh();
    }
  }

  void _read(int id, {bool resume = false}) => unawaited(
    _open(_LocalReading(controller: controller, lessonId: id, resume: resume)),
  );

  LocalQuizRepository Function(int)? get _academicQuiz =>
      switch (controller.repository) {
        LocalLearningRepository(:final academicQuizFor) => academicQuizFor,
        _ => null,
      };

  Future<void> _openAcademicQuiz(int id) async {
    final quiz = _academicQuiz?.call(id);
    if (quiz == null) return;
    await _openNativeQuiz(quiz);
    if (mounted) await _refresh();
  }

  Future<void> _openNativeQuiz(LocalQuizRepository quiz) async {
    final student = controller.session.presentation.identity?.id;
    try {
      if (student == null) return;
      await _open(
        Scaffold(
          appBar: AppBar(title: const Text('Quiz overview')),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                LocalQuizOverview(
                  repository: quiz,
                  drafts: AndroidQuizDraftStore(
                    student: student,
                    quiz: quiz.quizId,
                    production: quiz.production,
                  ),
                ),
              ],
            ),
          ),
        ),
        refreshOnReturn: !quiz.production,
      );
    } finally {
      quiz.dispose();
    }
  }

  Future<void> _openReadOnlyQuiz(
    ReadOnlyQuizDiscovery repository,
    int id,
  ) async {
    final session = controller.session;
    final authorization = session.authorizationContext;
    if (authorization == null || !repository.canDiscoverQuiz(id)) return;
    if (repository is NativeQuizDiscovery) {
      final quiz = (repository as NativeQuizDiscovery).nativeQuiz(id);
      if (quiz != null) {
        await _openNativeQuiz(quiz);
        if (mounted && quiz.learningChanged) await _refresh();
        return;
      }
    }
    final request = repository.quizOverview(id);
    await _open(
      Scaffold(
        appBar: AppBar(title: const Text('Quiz overview')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              ListenableBuilder(
                listenable: controller,
                builder: (context, _) {
                  if (session.authorizationContext != authorization ||
                      !repository.canDiscoverQuiz(id)) {
                    return const StatusPanel(
                      message:
                          'Quiz access is no longer available. Reopen the quiz from the curriculum.',
                    );
                  }
                  return FutureBuilder<AccountsResult<QuizOverview>?>(
                    future: request,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const LinearProgressIndicator(
                          semanticsLabel: 'Loading quiz details',
                        );
                      }
                      final result = snapshot.data;
                      return switch (result) {
                        AccountsSuccess<QuizOverview>(:final data) =>
                          QuizOverviewPanel(quiz: data, summaryOnly: true),
                        _ => StatusPanel(
                          icon: Icons.info_outline,
                          message: result?.status == 403
                              ? 'This account does not have access to the quiz.'
                              : 'Quiz details could not be loaded. Reopen the quiz to try again.',
                        ),
                      };
                    },
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _canOpenAcademicQuiz(CurriculumItem item) =>
      _academicQuiz != null &&
      item.type == CourseItemType.quiz &&
      item.accessible &&
      item.mobileAvailable;

  bool _canOpenNextQuiz(CurriculumItem item) =>
      _canOpenAcademicQuiz(item) ||
      (item.type == CourseItemType.quiz &&
          item.accessible &&
          item.mobileAvailable &&
          controller.repository is NativeQuizDiscovery &&
          (controller.repository as ReadOnlyQuizDiscovery).canDiscoverQuiz(
            item.id,
          ));

  Future<void> _openNextQuiz(int id) {
    final repository = controller.repository;
    return repository is NativeQuizDiscovery &&
            repository is ReadOnlyQuizDiscovery
        ? _openReadOnlyQuiz(repository as ReadOnlyQuizDiscovery, id)
        : _openAcademicQuiz(id);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final ready = !_navigating && !controller.busy && controller.sameAccount;
      final next = controller.nextLessonId;
      final curriculum = controller.curriculum;
      final nextQuiz = curriculum?.curriculum.items
          .where(
            (item) =>
                item.id == controller.nextItemId && _canOpenNextQuiz(item),
          )
          .firstOrNull;
      return _CurriculumLayout(
        courseTitle: widget.courseTitle,
        data: null,
        local: true,
        sessionBound: true,
        localCurriculum: controller.curriculum,
        showNativeProgress: controller.repository.canReadProgress,
        loading:
            controller.busy &&
            controller.curriculum == null &&
            controller.session.accessRecoveryMessage == null,
        message: controller.sameAccount
            ? controller.session.accessRecoveryMessage ?? controller.notice
            : 'Sign in again and reopen the curriculum.',
        courseCompleted: controller.completion?.completed == true,
        courseCompletionIssue: controller.completionIssue,
        courseCompletionBusy: controller.submittingCourse,
        courseCompletionCheck: controller.canCheckCourseCompletion
            ? controller.refreshProgress
            : null,
        courseCompletionAction: ready && controller.canCompleteCourse
            ? controller.completeCourse
            : null,
        retry: ready && controller.curriculum == null ? controller.retry : null,
        refreshAccess:
            ready &&
                (controller.repository.controlledLocal ||
                    controller.repository.courses.productionRichReading)
            ? _refresh
            : null,
        isLocked: controller.isLessonLocked,
        lessonAvailable: (item) =>
            isAccessibleReading(item) &&
            controller.repository.supportsLesson(item.id),
        lessonMedia: (item) {
          final repository = controller.repository;
          final reading = item.mobileAvailable;
          final video =
              item.accessible &&
              !controller.isLessonLocked(item) &&
              repository is VideoLearningRepository &&
              controller.lesson?.id == item.id &&
              controller.lesson?.videoPlayback?.canPlay == true &&
              repository.canPlayVideo(item.id);
          return switch ((reading, video)) {
            (true, true) => CurriculumLessonMedia.readingAndVideo,
            (true, false) => CurriculumLessonMedia.reading,
            (false, true) => CurriculumLessonMedia.video,
            (false, false) => null,
          };
        },
        lessonAction: (item) {
          if (!ready) return null;
          if (_canOpenAcademicQuiz(item))
            return () => _openAcademicQuiz(item.id);
          if (controller.repository case final ReadOnlyQuizDiscovery discovery
              when item.type == CourseItemType.quiz &&
                  item.accessible &&
                  discovery.canDiscoverQuiz(item.id)) {
            return () => _openReadOnlyQuiz(discovery, item.id);
          }
          return controller.canOpenLesson(item.id)
              ? () => _read(item.id)
              : null;
        },
        resume: !ready
            ? null
            : nextQuiz != null
            ? () => _openNextQuiz(nextQuiz.id)
            : next != null
            ? () => _read(next, resume: true)
            : null,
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
  late int _lessonId = widget.lessonId;
  late bool _resume = widget.resume;

  @override
  Widget build(BuildContext context) => _LessonPage(
    key: ValueKey(_lessonId),
    controller: widget.controller,
    lessonId: _lessonId,
    resume: _resume,
    navigate: (id) {
      final adjacent = widget.controller.adjacentLessons;
      if (id != adjacent.previous && id != adjacent.next) return;
      setState(() {
        _lessonId = id;
        _resume = false;
      });
    },
  );
}

class _LessonPage extends StatefulWidget {
  const _LessonPage({
    super.key,
    required this.controller,
    required this.lessonId,
    required this.resume,
    required this.navigate,
  });

  final LocalLearningController controller;
  final int lessonId;
  final bool resume;
  final ValueChanged<int> navigate;

  @override
  State<_LessonPage> createState() => _LessonPageState();
}

class _LessonPageState extends State<_LessonPage> {
  ScrollController? _readingScroll;
  Stopwatch? _pilotOpening;
  VimeoRedemption? _video;
  ProtectedLessonResponse? _renderedLesson;
  Future<void> _refreshAccess() =>
      widget.controller.retry(lessonId: widget.lessonId, resume: widget.resume);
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
            appBar: AppBar(
              title: const Text('Lesson'),
              actions: [
                if (controller.sameAccount)
                  IconButton(
                    tooltip: 'Refresh lesson access',
                    onPressed:
                        controller.busy ||
                            controller.session.foregroundChecking ||
                            controller.session.coordinating ||
                            controller.session.refreshUncertain
                        ? null
                        : _refreshAccess,
                    icon: const Icon(Icons.refresh),
                  ),
              ],
            ),
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: controller.busy
                  ? const LinearProgressIndicator(
                      semanticsLabel: 'Loading reading lesson',
                    )
                  : Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: SingleChildScrollView(
                          child: StatusPanel(
                            icon: Icons.menu_book_outlined,
                            title: 'Lesson access',
                            message:
                                controller.session.accessRecoveryMessage ??
                                controller.notice ??
                                (controller.sameAccount
                                    ? 'Lesson access could not be verified. Try again.'
                                    : 'Sign in again and reopen the lesson.'),
                            action:
                                controller.sameAccount &&
                                    !controller.session.coordinating &&
                                    !controller.session.foregroundChecking &&
                                    !controller.session.refreshUncertain
                                ? FilledButton(
                                    onPressed: _refreshAccess,
                                    child: const Text('Retry lesson'),
                                  )
                                : null,
                          ),
                        ),
                      ),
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
    _renderedLesson = lesson;
    final repository = controller.repository;
    final video =
        repository is VideoLearningRepository &&
            lesson.videoPlayback?.canPlay == true &&
            repository.canPlayVideo(lesson.id)
        ? _video ??= _videoRedemption(controller, repository, lesson.id)
        : null;
    final videoUnavailable =
        video == null &&
        lesson.videoPlayback?.hasVideo != false &&
        repository is VideoLearningRepository &&
        repository.supportsVideoPlayback(lesson.id);
    final topic = controller.curriculum?.topics
        .where((topic) => topic.items.any((item) => item.id == lesson.id))
        .firstOrNull
        ?.title;
    final adjacent = controller.adjacentLessons;
    if (_pilotOpening case final timer?) {
      _pilotOpening = null;
      pilotFrame(
        timer,
        rich == null ? 'reader.legacy' : 'reader.rich',
        valid: () => mounted,
      );
    }
    if (rich != null) {
      if (_readingScroll case final detached?
          when !detached.hasClients &&
              detached.initialScrollOffset != controller.readingOffset) {
        detached.dispose();
        _readingScroll = null;
      }
      _readingScroll ??=
          ScrollController(initialScrollOffset: controller.readingOffset)
            ..addListener(
              () => controller.saveReadingOffset(_readingScroll!.offset),
            );
    }
    return ReadingLessonPreview.guarded(
      lesson: lesson,
      local: true,
      topic: topic,
      refreshAccess: repository.controlledLocal && !controller.busy
          ? _refreshAccess
          : null,
      inlineVideo: video != null
          ? ProtectedVimeoView.redeem(
              key: ValueKey(controller.session.authorizationContext),
              session: controller.session,
              redemption: video,
              startManually: true,
              revalidateBeforeGrant: () =>
                  controller.refreshVideoEligibility(lesson.id, forGrant: true),
              onPlaybackFailure: () async {
                if (mounted)
                  await controller.refreshVideoEligibility(lesson.id);
              },
            )
          : videoUnavailable
          ? Semantics(
              liveRegion: true,
              child: Card(
                margin: EdgeInsets.zero,
                child: ListTile(
                  leading: const Icon(Icons.videocam_off_outlined),
                  title: const Text('Video is currently unavailable.'),
                  subtitle: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: controller.busy
                          ? null
                          : () => controller.refreshVideoEligibility(lesson.id),
                      child: const Text('Retry video'),
                    ),
                  ),
                ),
              ),
            )
          : null,
      completionAction: controller.canCompleteLesson
          ? controller.completeLesson
          : null,
      completionCheckAction: controller.canCheckLessonCompletion
          ? controller.checkLessonCompletion
          : null,
      completionNotice: controller.notice,
      savingCompletion: controller.submittingLesson,
      checkingCompletion: controller.checkingLessonSubmission,
      onPrevious: adjacent.previous == null
          ? null
          : () => widget.navigate(adjacent.previous!),
      onNext: adjacent.next == null
          ? null
          : () => widget.navigate(adjacent.next!),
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

  VimeoRedemption _videoRedemption(
    LocalLearningController controller,
    VideoLearningRepository repository,
    int lessonId,
  ) {
    bool authorized() =>
        mounted &&
        controller.lesson?.id == lessonId &&
        repository.canPlayVideo(lessonId);
    return (
      page: repository.videoPlayerPage(lessonId),
      issue: () async {
        if (!authorized()) return null;
        final timer = repository.courses.productionRichReading
            ? pilotTimer()
            : null;
        final response = await repository.issueVideoGrant(lessonId);
        if (LocalLearningController.isContentLocked(response)) {
          await controller.lockOpenLesson(lessonId);
        }
        pilotResult(
          timer,
          response is AccountsSuccess<VideoGrant>
              ? 'video.grant_accepted'
              : 'video.grant_unavailable',
          status: response?.status,
        );
        return response;
      },
      authorized: authorized,
      changes: controller,
    );
  }

  @override
  void dispose() {
    if (widget.controller.repository case final VideoLearningRepository video) {
      video.clearVideoEligibility();
    }
    if (_renderedLesson case final lesson?) {
      if (widget.controller.repository
          case final RichLearningRepository reader) {
        reader.releaseReading(lesson);
      }
    }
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
    unawaited(Future<void>.microtask(widget.controller.refreshProgress));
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
          nativeProgress: controller.repository.courses.productionRichReading
              ? controller.detailedProgress
              : controller.progress,
          nativeCompletion: controller.completion,
          completionBusy: controller.submittingCourse,
          nativeCourseCompletionEnabled:
              controller.repository.controlledLocal ||
              controller.repository.canSubmitCourse,
          fixtureMessage: controller.sameAccount
              ? controller.session.accessRecoveryMessage ??
                    controller.completionIssue
              : 'Sign in again and reopen learning progress.',
          completionAction: controller.canCompleteCourse
              ? controller.completeCourse
              : null,
          completionNotice: controller.notice,
          refresh: !controller.busy && controller.sameAccount
              ? controller.refreshProgress
              : null,
          checkingCompletion: controller.canCheckCourseCompletion,
        ),
      ),
    );
  }
}

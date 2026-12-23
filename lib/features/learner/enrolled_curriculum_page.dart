import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../shared/recovery_status.dart';

import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_session/fixture_session_controller.dart';
import '../../shared/pilot_diagnostics.dart';
import '../courses_access/fixture_course_access_controller.dart';
import '../courses_access/local_learning_controller.dart';
import '../courses_contract/course_fixture_adapter.dart';
import '../courses_contract/course_responses.dart';
import '../courses_contract/quiz_overview.dart';
import '../courses_contract/video_grant.dart';
import '../courses_repository/fixture_courses_repository.dart';
import '../courses_repository/local_quiz_repository.dart';
import '../courses_repository/protected_learning_repository.dart';
import '../quiz/local_quiz_overview.dart';
import '../quiz/quiz_draft.dart';
import '../courses_repository/local_learning_repository.dart';
import 'guarded_fixture_lesson.dart';
import 'curriculum_lesson_card.dart';
import 'reading_lesson_preview.dart';
import 'protected_vimeo_view.dart';

part 'local_learning_views.dart';

const enrolledCurriculumFixtures = <int, CoursesFixtureResponse>{
  901: CoursesFixtureResponse(200, '''
{
  "success": true,
  "meta": {"request_id": "enrolled-fixture-901"},
  "data": {
    "course_id": 901,
    "items": [
      {"id": 911, "topic_id": 910, "title": "Sample introduction", "type": "lesson",
       "accessible": true, "reason": null, "mobile_available": true, "completed": true},
      {"id": 912, "topic_id": 910, "title": "Sample core lesson", "type": "lesson",
       "accessible": false, "reason": "CONTENT_LOCKED", "mobile_available": true, "completed": false},
      {"id": 913, "topic_id": 910, "title": "Sample practice quiz", "type": "quiz",
       "accessible": false, "reason": "DEPENDENCY_UNAVAILABLE", "mobile_available": false, "completed": null}
    ],
    "next_lesson_id": null,
    "resume_strategy": "first_incomplete_accessible",
    "progress_percent": 25
  }
}
'''),
};

class EnrolledCurriculumPage extends StatelessWidget {
  EnrolledCurriculumPage({
    super.key,
    required this.courseTitle,
    required int courseId,
    required CoursesFixtureResponse? fixture,
  }) : _presentation = _readCurriculum(courseId, fixture),
       _sessionView = null;

  EnrolledCurriculumPage.session({
    super.key,
    required this.courseTitle,
    required int courseId,
    required FixtureSessionController session,
    required CoursesRepository repository,
  }) : _presentation = (data: null, message: null),
       _sessionView = _SessionCurriculum(
         courseId: courseId,
         courseTitle: courseTitle,
         session: session,
         repository: repository,
       );

  final String courseTitle;
  final ({CurriculumResponse? data, String? message}) _presentation;
  final Widget? _sessionView;

  @override
  Widget build(BuildContext context) =>
      _sessionView ??
      _CurriculumLayout(
        courseTitle: courseTitle,
        data: _presentation.data,
        message: _presentation.message,
      );
}

Future<void> openFixtureCurriculum(
  BuildContext context, {
  required int courseId,
  required String courseTitle,
  required FixtureSessionController session,
  required CoursesRepository repository,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute<void>(
    builder: (_) => EnrolledCurriculumPage.session(
      courseId: courseId,
      courseTitle: courseTitle,
      session: session,
      repository: repository,
    ),
  ),
);

class _CurriculumLayout extends StatelessWidget {
  const _CurriculumLayout({
    required this.courseTitle,
    required this.data,
    this.message,
    this.sessionBound = false,
    this.loading = false,
    this.retry,
    this.refreshAccess,
    this.isLocked,
    this.lessonAction,
    this.lessonMedia,
    this.lessonAvailable,
    this.openProgress,
    this.local = false,
    this.localCurriculum,
    this.showNativeProgress = true,
    this.showContinue = true,
    this.quizEntry,
    this.resume,
    this.courseCompleted = false,
    this.courseCompletionAction,
    this.courseCompletionIssue,
    this.courseCompletionBusy = false,
    this.courseCompletionCheck,
  });

  final String courseTitle;
  final bool showContinue;
  final Widget? quizEntry;
  final CurriculumResponse? data;
  final String? message;
  final bool sessionBound;
  final bool loading;
  final VoidCallback? retry;
  final VoidCallback? refreshAccess;
  final bool Function(CurriculumItem)? isLocked;
  final VoidCallback? Function(CurriculumItem)? lessonAction;
  final CurriculumLessonMedia? Function(CurriculumItem)? lessonMedia;
  final bool Function(CurriculumItem)? lessonAvailable;
  final VoidCallback? openProgress;
  final bool local;
  final LocalCurriculumResponse? localCurriculum;
  final bool showNativeProgress;
  final VoidCallback? resume;
  final bool courseCompleted;
  final VoidCallback? courseCompletionAction;
  final String? courseCompletionIssue;
  final bool courseCompletionBusy;
  final VoidCallback? courseCompletionCheck;

  @override
  Widget build(BuildContext context) {
    final curriculum = data;
    var lessonNumber = 0;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Enrolled curriculum'),
        actions: [
          if (refreshAccess != null)
            IconButton(
              tooltip: 'Refresh curriculum access',
              onPressed: refreshAccess,
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(courseTitle, style: Theme.of(context).textTheme.titleLarge),
            if (!local)
              const Text('Synthetic curriculum · Development fixture'),
            if (!local)
              Text(
                sessionBound
                    ? 'Available lessons open a guarded fixture preview. Quiz actions are unavailable.'
                    : 'Lesson and quiz actions are unavailable in this preview.',
              ),
            if (!sessionBound)
              OutlinedButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => _LearningProgressPage(
                      courseTitle: courseTitle,
                      curriculum: curriculum,
                      fixtureMessage: message,
                    ),
                  ),
                ),
                child: const Text(
                  'Learning progress preview (development fixture)',
                ),
              ),
            if (openProgress != null)
              OutlinedButton(
                onPressed: openProgress,
                child: const Text('Learning progress'),
              ),
            if (openProgress != null &&
                local &&
                showContinue &&
                !(localCurriculum?.progress.percent == 100 && resume == null))
              const SizedBox(height: 10),
            if (local &&
                showContinue &&
                !(localCurriculum?.progress.percent == 100 && resume == null))
              FilledButton(
                onPressed: resume,
                child: const Text('Continue Learning'),
              ),
            if (loading)
              const LinearProgressIndicator(
                semanticsLabel: 'Checking access and loading curriculum',
              ),
            if (message case final text?)
              Semantics(liveRegion: true, child: Text(text)),
            if (retry != null)
              OutlinedButton(
                onPressed: retry,
                child: const Text('Retry curriculum'),
              ),
            if (localCurriculum case final native? when showNativeProgress)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: _EnrolledCourseProgress(progress: native.progress),
              ),
            if (courseCompleted && message != _courseCompletionConfirmed)
              const Text(_courseCompletionConfirmed),
            if (courseCompletionIssue case final issue?)
              if (issue != message && !loading) Text(issue),
            if (courseCompletionAction != null || courseCompletionBusy)
              OutlinedButton(
                onPressed: courseCompletionAction,
                child: Text(
                  courseCompletionBusy ? 'Completing…' : 'Complete Course',
                ),
              ),
            if (courseCompletionCheck != null)
              OutlinedButton(
                onPressed: courseCompletionCheck,
                child: const Text('Check completion status'),
              ),
            if (quizEntry case final entry?) entry,
            if (localCurriculum case final native?) ...[
              for (final topic in native.topics)
                ExpansionTile(
                  key: PageStorageKey((native.curriculum.courseId, topic.id)),
                  title: Semantics(
                    header: true,
                    child: Text(
                      topic.title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  subtitle: Text(
                    '${topic.items.length} ${topic.items.length == 1 ? 'activity' : 'activities'}',
                  ),
                  leading: const Icon(Icons.folder_open_outlined),
                  initiallyExpanded: true,
                  tilePadding: EdgeInsets.zero,
                  expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final item in topic.items)
                      if (item.type == CourseItemType.lesson)
                        CurriculumLessonCard(
                          lesson: item,
                          number: ++lessonNumber,
                          locked:
                              isLocked?.call(item) ??
                              item.reason == 'CONTENT_LOCKED',
                          available: lessonAvailable?.call(item) ?? false,
                          media: lessonMedia?.call(item),
                          onTap: lessonAction?.call(item),
                        )
                      else
                        _CurriculumRow(
                          item: item,
                          local: true,
                          locked:
                              (isLocked?.call(item) ?? false) ||
                              !item.accessible,
                          quizProgress: native.quizProgress[item.id],
                          onTap: lessonAction?.call(item),
                        ),
                  ],
                ),
            ] else if (curriculum != null) ...[
              Text('Sample progress ${curriculum.progressPercent}%'),
              if (sessionBound && curriculum.progressPercent == 100)
                const Text(
                  'Course completion and certificate eligibility are unverified.',
                ),
              if (curriculum.items.isEmpty)
                const Text('No curriculum items in this fixture.'),
              for (final item in curriculum.items)
                _CurriculumRow(
                  item: item,
                  showTopic: sessionBound,
                  onTap: lessonAction?.call(item),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class LocalQuizLearningCard extends StatefulWidget {
  const LocalQuizLearningCard({super.key, required this.repository});
  final LocalQuizRepository repository;

  @override
  State<LocalQuizLearningCard> createState() => _LocalQuizLearningCardState();
}

class _LocalQuizLearningCardState extends State<LocalQuizLearningCard> {
  late var _course = widget.repository.enrolledCourseTitle();

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    future: _course,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const LinearProgressIndicator(
          semanticsLabel: 'Loading enrolled course',
        );
      }
      final title = snapshot.data;
      if (title == null) {
        return OutlinedButton(
          onPressed: () =>
              setState(() => _course = widget.repository.enrolledCourseTitle()),
          child: const Text('Retry My Learning'),
        );
      }
      return Card(
        child: ListTile(
          title: Text(title),
          subtitle: const Text('View Quiz Curriculum'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () {
            if (!widget.repository.isApprovedStudent ||
                widget.repository.session.authorizationContext == null)
              return;
            Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => LocalQuizCurriculumPage(
                  repository: widget.repository,
                  courseTitle: title,
                ),
              ),
            );
          },
        ),
      );
    },
  );
}

class LocalQuizCurriculumPage extends StatelessWidget {
  const LocalQuizCurriculumPage({
    super.key,
    required this.repository,
    this.courseTitle = 'Course curriculum',
  });
  final LocalQuizRepository repository;
  final String courseTitle;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: repository.session,
    builder: (context, _) {
      final authorization = repository.session.authorizationContext;
      if (authorization == null || !repository.isApprovedStudent) {
        return const _CurriculumLayout(
          courseTitle: 'Course curriculum',
          data: null,
          sessionBound: true,
          message: 'Quiz curriculum access is unavailable.',
        );
      }
      return _QuizCurriculum(
        key: ValueKey(authorization),
        repository: repository,
        courseTitle: courseTitle,
      );
    },
  );
}

class _QuizCurriculum extends StatefulWidget {
  const _QuizCurriculum({
    super.key,
    required this.repository,
    required this.courseTitle,
  });
  final LocalQuizRepository repository;
  final String courseTitle;

  @override
  State<_QuizCurriculum> createState() => _QuizCurriculumState();
}

class _QuizCurriculumState extends State<_QuizCurriculum> {
  late var _request = _load();
  bool _opening = false;

  bool _mayOpen(CurriculumItem item) =>
      item.type == CourseItemType.quiz &&
      item.id == localQuizId &&
      item.topicId == localQuizTopicId &&
      item.accessible &&
      (!widget.repository.fullCurriculum || item.mobileAvailable) &&
      item.reason != 'CONTENT_LOCKED';

  Future<({LocalCurriculumResponse? curriculum, QuizOverview? quiz})>
  _load() async {
    final repository = widget.repository;
    final scope = repository.session.accountScope;
    final result = await repository.curriculum();
    final curriculum = result is AccountsSuccess<LocalCurriculumResponse>
        ? result.data
        : null;
    // A successful projection controls both membership and ordering. Never
    // insert a separately discovered quiz ahead of its native topics.
    if (curriculum != null || result?.status != 404) {
      return (curriculum: curriculum, quiz: null);
    }
    // This quiz-only course is outside the reading curriculum allowlist.
    // Discovery verifies the enrolled actor, exact quiz and course relationship.
    final quiz = await repository.overview();
    return (
      curriculum: curriculum,
      quiz:
          scope == repository.session.accountScope &&
              quiz is AccountsSuccess<QuizOverview>
          ? quiz.data
          : null,
    );
  }

  void _refresh() => setState(() => _request = _load());

  Future<void> _open() async {
    if (_opening || widget.repository.session.authorizationContext == null)
      return;
    setState(() => _opening = true);
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          appBar: AppBar(title: const Text('Quiz overview')),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [LocalQuizOverview(repository: widget.repository)],
            ),
          ),
        ),
      ),
    );
    if (mounted) {
      _opening = false;
      _refresh();
    }
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<
        ({LocalCurriculumResponse? curriculum, QuizOverview? quiz})
      >(
        future: _request,
        builder: (context, snapshot) {
          final loading = snapshot.connectionState != ConnectionState.done;
          final value = loading ? null : snapshot.data;
          final curriculum = value?.curriculum;
          final quiz = value?.quiz;
          final nextQuiz =
              curriculum?.curriculum.items.any(
                (item) => item.id == curriculum.nextItemId && _mayOpen(item),
              ) ??
              false;
          return _CurriculumLayout(
            courseTitle: widget.courseTitle,
            data: null,
            local: true,
            sessionBound: true,
            localCurriculum: curriculum,
            loading: loading,
            showContinue: nextQuiz,
            resume: !_opening && nextQuiz ? _open : null,
            retry: !loading && curriculum == null && quiz == null
                ? _refresh
                : null,
            message: !loading && curriculum == null && quiz == null
                ? 'Quiz curriculum is unavailable.'
                : null,
            quizEntry: quiz == null
                ? null
                : Card(
                    child: ListTile(
                      title: Text(quiz.title),
                      subtitle: const Text('Quiz'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _opening ? null : _open,
                    ),
                  ),
            lessonAction: (item) => !_opening && _mayOpen(item) ? _open : null,
          );
        },
      );
}

class _SessionCurriculum extends StatefulWidget {
  const _SessionCurriculum({
    required this.courseId,
    required this.courseTitle,
    required this.session,
    required this.repository,
  });

  final int courseId;
  final String courseTitle;
  final FixtureSessionController session;
  final CoursesRepository repository;

  @override
  State<_SessionCurriculum> createState() => _SessionCurriculumState();
}

class _SessionCurriculumState extends State<_SessionCurriculum> {
  late final FixtureCourseAccessController _controller;
  late final int? _scope;
  bool _loading = false;
  bool _invalidated = false;
  bool _openingLesson = false;
  CurriculumResponse? _data;
  String? _message;

  bool get _sessionValid =>
      !_invalidated &&
      _scope != null &&
      _scope == widget.session.accountScope &&
      !widget.session.accessTokenExpired &&
      !_controller.actorRevoked;

  @override
  void initState() {
    super.initState();
    _scope = widget.session.accountScope;
    _controller = FixtureCourseAccessController(
      repository: widget.repository,
      accounts: widget.session,
    )..selectCourse(widget.courseId);
    widget.session.addListener(_sessionChanged);
    if (_sessionValid) unawaited(_load());
  }

  void _sessionChanged() {
    if (_invalidated || _sessionValid) return;
    setState(() {
      _invalidated = true;
      _data = null;
      _loading = false;
    });
  }

  Future<void> _load() async {
    if (_loading || !_sessionValid) return;
    setState(() {
      _loading = true;
      _data = null;
      _message = null;
    });
    final result = await _controller.loadCurriculum();
    if (!mounted || _invalidated) return;
    setState(() {
      _loading = false;
      if (!_sessionValid) {
        _invalidated = true;
      } else if (result is CoursesSuccess<CurriculumResponse>) {
        _data = result.data;
      } else {
        _message = _curriculumFailure(result);
      }
    });
  }

  FixtureLessonKind? _navigationKind(CurriculumItem item) {
    if (_openingLesson ||
        _loading ||
        !_sessionValid ||
        _controller.access != FixtureCourseAccess.entitled ||
        !(_data?.items.contains(item) ?? false)) {
      return null;
    }
    return fixtureLessonKind(
      item,
      videoAnnotated: _controller.isVideoPresentation(item.id),
    );
  }

  Future<void> _openLesson(CurriculumItem item) async {
    final kind = _navigationKind(item);
    if (kind == null) return;
    setState(() => _openingLesson = true);
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => GuardedFixtureLesson(
          courseId: widget.courseId,
          lessonId: item.id,
          kind: kind,
          session: widget.session,
          controller: _controller,
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _openingLesson = false);
    if (_sessionValid) await _load();
  }

  Future<void> _openProgress() async {
    if (!_sessionValid || _openingLesson || _loading) return;
    setState(() => _openingLesson = true);
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _SessionProgress(
          courseTitle: widget.courseTitle,
          session: widget.session,
          controller: _controller,
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _openingLesson = false);
    if (_sessionValid) await _load();
  }

  String _curriculumFailure(CoursesResult<CurriculumResponse>? result) {
    final code = result is CoursesFailure<CurriculumResponse>
        ? result.code
        : switch (_controller.entitlement) {
            CoursesFailure<EntitlementResponse>(:final code) => code,
            CoursesSuccess<EntitlementResponse>(:final data) => data.reason,
            null => null,
          };
    return switch (code) {
      'AUTH_REQUIRED' ||
      'TOKEN_EXPIRED' ||
      'SESSION_REVOKED' => 'Sign in again and reopen the fixture curriculum.',
      'ENROLLMENT_REQUIRED' || 'ACCESS_DENIED' =>
        'This sample account does not have access to the course curriculum.',
      'CONTENT_LOCKED' => 'The course curriculum is locked.',
      'ENTITLEMENT_UNCONFIRMED' => 'Course entitlement could not be confirmed.',
      'DEPENDENCY_UNAVAILABLE' =>
        'A curriculum fixture dependency is unavailable.',
      'RESOURCE_NOT_FOUND' =>
        'The course curriculum is unavailable in the fixture.',
      _ => switch (_controller.readIssue) {
        FixtureCoursesReadIssue.offline => 'The curriculum fixture is offline.',
        FixtureCoursesReadIssue.malformed ||
        FixtureCoursesReadIssue.wrongLesson =>
          'The curriculum fixture response could not be verified.',
        FixtureCoursesReadIssue.wrongCourse =>
          'The fixture response was for a different course.',
        null => 'Course access could not be verified.',
      },
    };
  }

  @override
  void dispose() {
    widget.session.removeListener(_sessionChanged);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canShow = _sessionValid;
    return _CurriculumLayout(
      courseTitle: widget.courseTitle,
      data: canShow ? _data : null,
      sessionBound: true,
      loading: canShow && _loading,
      message: canShow
          ? _message
          : 'Sign in again and reopen the fixture curriculum.',
      retry: canShow && !_loading && _message != null ? _load : null,
      lessonAction: (item) =>
          _navigationKind(item) == null ? null : () => _openLesson(item),
      openProgress: canShow && !_openingLesson && !_loading
          ? _openProgress
          : null,
    );
  }
}

const _courseCompletionConfirmed = 'Course completion confirmed.';

class _LearningProgressPage extends StatelessWidget {
  const _LearningProgressPage({
    required this.courseTitle,
    required this.curriculum,
    required this.fixtureMessage,
    this.completion,
    this.completionAction,
    this.completionNotice,
    this.loading = false,
    this.sessionBound = false,
    this.local = false,
    this.nativeProgress,
    this.nativeCompletion,
    this.nativeCourseCompletionEnabled = true,
    this.refresh,
    this.completionBusy = false,
    this.checkingCompletion = false,
  });

  final String courseTitle;
  final CurriculumResponse? curriculum;
  final String? fixtureMessage;
  final CourseCompletionStatus? completion;
  final VoidCallback? completionAction;
  final String? completionNotice;
  final bool loading;
  final bool sessionBound;
  final bool local;
  final LearningProgress? nativeProgress;
  final LocalCourseCompletion? nativeCompletion;
  final bool nativeCourseCompletionEnabled;
  final VoidCallback? refresh;
  final bool completionBusy;
  final bool checkingCompletion;

  @override
  Widget build(BuildContext context) {
    final data = curriculum;
    return Scaffold(
      appBar: AppBar(title: const Text('Learning progress')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(courseTitle, style: Theme.of(context).textTheme.titleLarge),
            if (!local)
              const Text('Synthetic learning progress · Development fixture'),
            if (!sessionBound)
              const Text(
                'Learning progress synchronization is unavailable in this fixture.',
              ),
            if (loading)
              const LinearProgressIndicator(
                semanticsLabel: 'Loading learning progress',
              ),
            const SizedBox(height: 12),
            if (local) ...[
              if (nativeProgress case final progress?)
                Text(_progressLabel(progress)),
              if (fixtureMessage case final message?) Text(message),
              if (!loading)
                Text(switch (nativeCompletion) {
                  final status? when status.completed =>
                    _courseCompletionConfirmed,
                  final status?
                      when status.canComplete &&
                          nativeCourseCompletionEnabled =>
                    'Eligible for course completion.',
                  final status? when status.canComplete =>
                    'Course completion is unavailable in this preview.',
                  _? => 'Course completion requirements are unmet.',
                  null => 'Course completion status unavailable.',
                }),
              if (refresh != null)
                OutlinedButton(
                  onPressed: refresh,
                  child: Text(
                    checkingCompletion
                        ? 'Check completion status'
                        : 'Refresh learning progress',
                  ),
                ),
            ] else if (data == null) ...[
              const Text('Sample progress unavailable.'),
              if (fixtureMessage case final message?) Text(message),
            ] else ...[
              Text('Sample progress ${data.progressPercent}%'),
              if (data.progressPercent == 100 && completion?.completed != true)
                const Text(
                  'Course completion and certificate eligibility are unverified.',
                ),
              if (data.items.isEmpty)
                const Text('No curriculum items in this fixture.'),
              for (final item in data.items)
                _CurriculumRow(item: item, showTopic: sessionBound),
            ],
            if (!local && sessionBound && !loading)
              Text(switch (completion) {
                final status? when status.completed =>
                  'Fixture course completion confirmed.',
                final status? when status.canComplete =>
                  'Eligible for simulated course completion.',
                final status?
                    when status.reason == 'COMPLETION_REQUIREMENTS_UNMET' =>
                  'Course completion requirements are unmet.',
                final status? when status.reason == 'DEPENDENCY_UNAVAILABLE' =>
                  'Course completion dependency unavailable.',
                _ => 'Fixture course completion status unavailable.',
              }),
            if (completionAction != null || completionBusy)
              OutlinedButton(
                onPressed: completionAction,
                child: Text(
                  completionBusy
                      ? 'Completing…'
                      : local
                      ? 'Complete Course'
                      : 'Simulate course completion',
                ),
              ),
            if (completionNotice case final notice?
                when !local ||
                    notice != _courseCompletionConfirmed ||
                    nativeCompletion?.completed != true)
              Semantics(liveRegion: true, child: Text(notice)),
          ],
        ),
      ),
    );
  }
}

class _SessionProgress extends StatefulWidget {
  const _SessionProgress({
    required this.courseTitle,
    required this.session,
    required this.controller,
  });

  final String courseTitle;
  final FixtureSessionController session;
  final FixtureCourseAccessController controller;

  @override
  State<_SessionProgress> createState() => _SessionProgressState();
}

class _SessionProgressState extends State<_SessionProgress> {
  late final int? _scope = widget.session.accountScope;
  late final int _selection = widget.controller.selection.value;
  bool _invalid = false;
  bool _busy = true;
  bool _attempted = false;
  CurriculumResponse? _data;
  CourseCompletionStatus? _status;
  String? _notice;
  String? _progressIssue;

  bool get _valid =>
      !_invalid &&
      _scope != null &&
      _scope == widget.session.accountScope &&
      _selection == widget.controller.selection.value &&
      !widget.session.accessTokenExpired &&
      !widget.controller.actorRevoked;

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_changed);
    widget.controller.selection.addListener(_changed);
    if (_valid) unawaited(_load());
  }

  void _changed() {
    if (_valid || _invalid) return;
    setState(() {
      _invalid = true;
      _data = null;
      _status = null;
      _notice = null;
    });
  }

  Future<void> _load() async {
    final curriculum = await widget.controller.loadCurriculum();
    if (!mounted || !_valid) return;
    final issue = widget.controller.readIssue;
    final completion = await widget.controller.loadCompletion();
    if (!mounted || !_valid) return;
    setState(() {
      _busy = false;
      _data = curriculum is CoursesSuccess<CurriculumResponse>
          ? curriculum.data
          : null;
      _progressIssue = switch (issue) {
        FixtureCoursesReadIssue.wrongCourse =>
          'The progress response was for a different course.',
        FixtureCoursesReadIssue.malformed =>
          'The progress response could not be verified.',
        FixtureCoursesReadIssue.offline => 'The progress fixture is offline.',
        _ => null,
      };
      _status = completion is CoursesSuccess<CourseCompletionStatus>
          ? completion.data
          : null;
    });
  }

  bool get _canComplete =>
      _valid &&
      !_busy &&
      !_attempted &&
      widget.controller.access == FixtureCourseAccess.entitled &&
      widget.controller.coursePresentation?.simulateCourseCompletion == true &&
      widget.controller.coursePresentation?.dripMode == null &&
      _data?.items.isNotEmpty == true &&
      _data!.items.every(
        (item) => item.type == CourseItemType.lesson && item.mobileAvailable,
      ) &&
      _status?.canComplete == true;

  Future<void> _complete() async {
    if (!_canComplete) return;
    setState(() {
      _busy = true;
      _attempted = true;
    });
    final controller = widget.controller;
    final current = await controller.loadCompletion();
    if (!mounted || !_valid) return;
    if (current is! CoursesSuccess<CourseCompletionStatus> ||
        !current.data.canComplete) {
      setState(() {
        _busy = false;
        _status = current is CoursesSuccess<CourseCompletionStatus>
            ? current.data
            : null;
        _notice = 'Course completion could not be confirmed for submission.';
      });
      return;
    }
    final result = await controller.completeCourse();
    if (!mounted || !_valid) return;
    setState(() {
      _busy = false;
      if (result is CoursesSuccess<CourseCompletionResponse>) {
        _data = controller.curriculum;
        _status = controller.completion;
        _notice = 'Simulated course completion acknowledged.';
      } else {
        _notice =
            fixtureCompletionNotice(result, controller.readIssue) ??
            'Simulated course completion could not be verified.';
      }
    });
  }

  @override
  void dispose() {
    widget.session.removeListener(_changed);
    widget.controller.selection.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final valid = _valid;
    final entitled =
        valid && widget.controller.access == FixtureCourseAccess.entitled;
    return _LearningProgressPage(
      courseTitle: widget.courseTitle,
      curriculum: entitled && !_busy ? _data : null,
      fixtureMessage: valid
          ? _progressIssue
          : 'Sign in again and reopen fixture progress.',
      completion: entitled && !_busy ? _status : null,
      completionAction: _canComplete ? _complete : null,
      completionNotice: valid ? _notice : null,
      loading: valid && _busy,
      sessionBound: true,
    );
  }
}

({CurriculumResponse? data, String? message}) _readCurriculum(
  int courseId,
  CoursesFixtureResponse? fixture,
) {
  if (fixture == null) {
    return (data: null, message: 'Curriculum fixture is missing.');
  }
  try {
    return switch (CoursesFixtureAdapter(
      fixture,
    ).curriculum(courseId: courseId)) {
      CoursesSuccess<CurriculumResponse>(:final data) => (
        data: data,
        message: null,
      ),
      CoursesFailure<CurriculumResponse>() => (
        data: null,
        message: 'Curriculum is unavailable in this fixture.',
      ),
    };
  } on FormatException {
    return (data: null, message: 'Curriculum fixture could not be verified.');
  }
}

class _CurriculumRow extends StatelessWidget {
  const _CurriculumRow({
    required this.item,
    this.showTopic = false,
    this.onTap,
    this.local = false,
    this.locked = false,
    this.quizProgress,
  });

  final CurriculumItem item;
  final bool showTopic;
  final VoidCallback? onTap;
  final bool local;
  final bool locked;
  final CurriculumQuizProgress? quizProgress;

  @override
  Widget build(BuildContext context) {
    if (local) {
      final kind = switch (item.type) {
        CourseItemType.lesson => 'Lesson',
        CourseItemType.quiz => 'Quiz',
        CourseItemType.assignment => 'Assignment',
        CourseItemType.meeting => 'Meeting',
        CourseItemType.other => 'Course activity',
      };
      final status = locked || !item.accessible
          ? 'Locked'
          : quizProgress?.passed == true
          ? 'Passed'
          : item.completed == true
          ? 'Completed'
          : quizProgress?.nativeAttemptCompleted == true
          ? 'Attempt completed'
          : quizProgress?.attempted == true
          ? 'Attempted'
          : onTap != null
          ? 'Available'
          : 'View on the website';
      final icon = locked || !item.accessible
          ? Icons.lock_outline
          : quizProgress?.passed == true || item.completed == true
          ? Icons.check_circle_outline
          : switch (item.type) {
              CourseItemType.quiz => Icons.quiz_outlined,
              CourseItemType.assignment => Icons.assignment_outlined,
              CourseItemType.meeting => Icons.event_outlined,
              _ => Icons.description_outlined,
            };
      return Card(
        margin: const EdgeInsets.symmetric(vertical: 6),
        child: ListTile(
          leading: Icon(icon),
          title: Text(item.title),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$kind · $status'),
              if (item.unlockMessage case final reason? when locked)
                Text(reason),
            ],
          ),
          onTap: locked || !item.accessible ? null : onTap,
          trailing: !locked && item.accessible && onTap != null
              ? const Icon(Icons.chevron_right)
              : null,
        ),
      );
    }
    final tile = ListTile(
      contentPadding: local
          ? const EdgeInsets.symmetric(horizontal: 16, vertical: 6)
          : EdgeInsets.zero,
      title: Text(item.title),
      leading: local && item.type == CourseItemType.quiz
          ? const Icon(Icons.quiz_outlined)
          : null,
      onTap: locked || !item.accessible ? null : onTap,
      trailing: locked
          ? const Icon(Icons.lock_outline)
          : local && onTap != null
          ? const Icon(Icons.chevron_right)
          : null,
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(switch (item.type) {
            CourseItemType.lesson => 'Lesson',
            CourseItemType.quiz => 'Quiz',
            CourseItemType.assignment => 'Assignment',
            CourseItemType.meeting => 'Meeting',
            CourseItemType.other => 'Course activity',
          }),
          if (showTopic) Text('Topic ${item.topicId}'),
          Text(
            local
                ? (locked
                      ? 'Locked'
                      : item.accessible
                      ? 'Available'
                      : 'Restricted')
                : (item.accessible
                      ? 'Sample access: accessible'
                      : 'Sample access: restricted'),
          ),
          if (!locked &&
              !(local && item.type == CourseItemType.quiz && onTap != null))
            Text(
              item.mobileAvailable ? 'Mobile available' : 'Mobile unavailable',
            ),
          if (quizProgress case final progress?)
            Text(
              progress.passed
                  ? 'Passed'
                  : progress.attempted
                  ? 'Attempted'
                  : 'No attempts yet',
            )
          else
            Text(switch (item.completed) {
              true => 'Completed',
              false => 'Incomplete',
              null => 'Completion unavailable',
            }),
          if (item.unlockMessage case final message? when locked)
            Text(message)
          else if (item.reason case final reason? when !locked)
            Text(switch (reason) {
              'CONTENT_LOCKED' => 'Content locked',
              'DEPENDENCY_UNAVAILABLE' => 'Dependency unavailable',
              _ => 'Reason unavailable',
            }),
        ],
      ),
    );
    return local
        ? Card(
            margin: const EdgeInsets.only(top: 6, bottom: 6),
            clipBehavior: Clip.antiAlias,
            child: tile,
          )
        : tile;
  }
}

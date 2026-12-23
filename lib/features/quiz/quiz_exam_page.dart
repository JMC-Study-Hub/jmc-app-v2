// ignore_for_file: deprecated_member_use
import 'dart:async';

import 'package:flutter/material.dart';

import '../../shared/jmc_theme.dart';
import '../../shared/recovery_status.dart';
import '../courses_contract/quiz_attempt.dart';
import '../courses_contract/quiz_overview.dart';
import 'quiz_attempt_flow.dart';
import 'quiz_practice_question.dart';
import 'quiz_review_page.dart';
import '../courses_repository/local_quiz_repository.dart';

Future<bool> confirmQuizAction(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(message)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

class QuizExamPage extends StatefulWidget {
  const QuizExamPage({super.key, required this.quiz, required this.flow});
  final QuizOverview quiz;
  final QuizAttemptFlow flow;

  @override
  State<QuizExamPage> createState() => _QuizExamPageState();
}

class _QuizExamPageState extends State<QuizExamPage>
    with WidgetsBindingObserver {
  late final Timer _ticks;
  bool _background = false;
  bool _refreshNeeded = false;
  bool _resyncing = false;
  bool _dialogOpen = false;
  int? _elapsedAttempt;
  int _index = 0;
  late final _scroll = ScrollController(
    initialScrollOffset: flow.journal.scrollOffset,
  );
  QuizAttemptFlow get flow => widget.flow;
  bool get _canEdit =>
      flow.canEdit && !_background && !_refreshNeeded && !_resyncing;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    flow.addListener(_flowChanged);
    if (flow.current case ActiveQuizAttempt(:final questions)) {
      final savedIndex = questions.indexWhere(
        (question) => question.id == flow.journal.questionId,
      );
      if (savedIndex >= 0) _index = savedIndex;
    }
    _ticks = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_background &&
          flow.authorized &&
          flow.current is ActiveQuizAttempt) {
        _checkDeadline();
        if (mounted) setState(() {});
      }
    });
  }

  void _flowChanged() {
    if (flow.repository.production &&
        !flow.attemptVerified &&
        flow.current != null &&
        !_resyncing) {
      _refreshNeeded = true;
    }
    if (_refreshNeeded && !_background && flow.authorized && !flow.busy) {
      _refreshNeeded = false;
      _resyncing = true;
      scheduleMicrotask(() async {
        if (!mounted) return;
        try {
          await flow.refreshAttempt();
        } finally {
          if (mounted) setState(() => _resyncing = false);
        }
      });
    }
  }

  void _checkDeadline() {
    final attempt = flow.current;
    if (attempt is ActiveQuizAttempt &&
        flow.remainingSeconds == 0 &&
        _elapsedAttempt != attempt.id &&
        !flow.busy &&
        !flow.needsReconciliation) {
      _elapsedAttempt = attempt.id;
      unawaited(flow.refreshAttempt());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      if (!_background) _rememberPosition();
      _background = true;
      _refreshNeeded = true;
    } else if (state == AppLifecycleState.resumed && _background) {
      _background = false;
      _flowChanged();
    }
    setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    flow.removeListener(_flowChanged);
    _ticks.cancel();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: flow,
    builder: (context, _) {
      final visible =
          flow.authorized && (flow.attemptVerified || flow.current == null);
      final attempt = visible ? flow.current : null;
      final active = attempt is ActiveQuizAttempt && !flow.needsReconciliation;
      return Scaffold(
        appBar: AppBar(
          title: Text(
            widget.quiz.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            if (active && attempt.timerVisible)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  spacing: 6,
                  children: [
                    const Icon(Icons.timer_outlined, color: JmcColors.yellow),
                    Text(
                      _formatClock(flow.remainingSeconds),
                      semanticsLabel:
                          '${flow.remainingSeconds} seconds remaining',
                    ),
                  ],
                ),
              ),
          ],
        ),
        body: SafeArea(
          child: NotificationListener<ScrollEndNotification>(
            onNotification: (notification) {
              if (notification.depth == 0) _rememberPosition();
              return false;
            },
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.all(16),
              children: [
                if (!visible)
                  const StatusPanel(
                    icon: Icons.lock_outline,
                    title: 'Quiz access unavailable',
                    message:
                        'Quiz state will only appear after your access is verified.',
                  )
                else if (flow.needsReconciliation)
                  _statusPanel(
                    'Quiz status needs verification',
                    flow.notice ?? 'Check the latest quiz status.',
                  )
                else if (attempt is QuizResult)
                  QuizResultPanel(
                    quiz: widget.quiz,
                    result: attempt,
                    history: flow.history,
                    repository: flow.repository.reviewRoutesEnabled
                        ? flow.repository
                        : null,
                    onReturn: () => Navigator.pop(context),
                  )
                else if (attempt is ExpiredQuizAttempt ||
                    (active && flow.remainingSeconds == 0))
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _statusPanel(
                        'Time is up',
                        'This attempt can no longer accept answers. Check its status for updates.',
                      ),
                      if (attempt is ExpiredQuizAttempt &&
                          flow.canFinalizeExpiry)
                        OutlinedButton(
                          onPressed: flow.busy
                              ? null
                              : flow.expireForDevelopment,
                          child: const Text('Finalize expired attempt'),
                        ),
                    ],
                  )
                else if (active)
                  _question(attempt)
                else
                  _statusPanel(
                    'Quiz unavailable',
                    flow.notice ?? 'Check the latest quiz status.',
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _statusPanel(String title, String message) => StatusPanel(
    icon: Icons.info_outline,
    title: title,
    message: message,
    action: OutlinedButton(
      onPressed: flow.busy ? null : flow.refreshAttempt,
      child: Text(flow.busy ? 'Checking status…' : 'Check status'),
    ),
  );

  void _go(int index) {
    setState(() => _index = index);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _rememberPosition();
  }

  void _rememberPosition() {
    final current = flow.current;
    if (current is ActiveQuizAttempt && _index < current.questions.length) {
      flow.rememberQuestion(
        current.questions[_index].id,
        _scroll.hasClients ? _scroll.offset.clamp(0.0, double.infinity) : 0,
      );
    }
  }

  Widget _question(ActiveQuizAttempt attempt) {
    if (_index >= attempt.questions.length) _index = 0;
    final question = attempt.questions[_index];
    final states = [
      for (final item in attempt.questions)
        quizAnswerState(item, flow.journal.answers[item.id]),
    ];
    final answered = states
        .where((state) => state == QuizAnswerState.complete)
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          children: [
            Text('Question ${_index + 1} of ${states.length}'),
            Text(question.required ? 'Required' : 'Optional'),
            Text('$answered answered'),
          ],
        ),
        LinearProgressIndicator(
          value: answered / states.length,
          semanticsLabel: '$answered of ${states.length} questions answered',
        ),
        if (_resyncing)
          const LinearProgressIndicator(
            semanticsLabel: 'Checking attempt status',
          ),
        QuizQuestionCard(
          key: ValueKey(question.id),
          question: question,
          answer: flow.journal.answers[question.id],
          onChanged: _canEdit
              ? (answer) => flow.answer(question, answer)
              : null,
        ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            TextButton(
              onPressed:
                  _canEdit && flow.journal.answers.containsKey(question.id)
                  ? () => flow.answer(question, null)
                  : null,
              child: const Text('Clear answer'),
            ),
            TextButton.icon(
              onPressed: _canEdit
                  ? () => flow.markForReview(question.id)
                  : null,
              icon: Icon(
                flow.journal.review.contains(question.id)
                    ? Icons.bookmark
                    : Icons.bookmark_border,
              ),
              label: Text(
                flow.journal.review.contains(question.id)
                    ? 'Marked for review'
                    : 'Mark for review',
              ),
            ),
          ],
        ),
        const Divider(),
        Text(
          'Question navigator',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < states.length; i++)
              _QuestionButton(
                number: i + 1,
                state: states[i],
                selected: i == _index,
                review: flow.journal.review.contains(attempt.questions[i].id),
                onPressed: () => _go(i),
              ),
          ],
        ),
        const Text(
          'Filled = answered · Outline = unanswered · Yellow = current',
        ),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _index == 0 ? null : () => _go(_index - 1),
                child: const Text('Previous'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton(
                onPressed: _index + 1 == states.length
                    ? null
                    : () => _go(_index + 1),
                child: const Text('Next'),
              ),
            ),
          ],
        ),
        if (flow.notice case final notice?)
          Semantics(liveRegion: true, child: Text(notice)),
        if (flow.notice != null && !_canEdit)
          OutlinedButton(
            onPressed: flow.busy ? null : flow.refreshAttempt,
            child: const Text('Check status'),
          ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: JmcColors.yellow,
            foregroundColor: JmcColors.navy,
          ),
          onPressed: _canEdit && !_dialogOpen ? () => _confirm(states) : null,
          child: Text(flow.busy ? 'Submitting…' : 'Submit Quiz'),
        ),
      ],
    );
  }

  Future<void> _confirm(List<QuizAnswerState> states) async {
    final attempt = flow.current;
    if (attempt is! ActiveQuizAttempt) return;
    final incomplete = [
      for (var i = 0; i < states.length; i++)
        if (states[i] == QuizAnswerState.partial ||
            (states[i] == QuizAnswerState.unanswered &&
                attempt.questions[i].required))
          i + 1,
    ];
    if (incomplete.isNotEmpty) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Incomplete answers'),
          content: Text(
            'Complete required questions and complete or clear partial answers. Check questions ${incomplete.join(', ')}.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Return to quiz'),
            ),
          ],
        ),
      );
      return;
    }
    final skipped = [
      for (var i = 0; i < states.length; i++)
        if (states[i] == QuizAnswerState.unanswered) i + 1,
    ];
    setState(() => _dialogOpen = true);
    final confirm = await confirmQuizAction(
      context,
      title: 'Submit quiz?',
      message:
          '${skipped.isEmpty ? 'All questions are answered. ' : ''}'
          '${states.length - skipped.length} of ${states.length} answered.'
          '${skipped.isEmpty ? '' : '\n\nUnanswered questions: ${skipped.join(', ')}.'}'
          '\n\nSubmit your answers for grading?',
      action: 'Submit Quiz',
    );
    if (!mounted) return;
    setState(() => _dialogOpen = false);
    if (confirm && !_refreshNeeded && !_resyncing && !_background)
      await flow.submit();
  }
}

class _QuestionButton extends StatelessWidget {
  const _QuestionButton({
    required this.number,
    required this.state,
    required this.selected,
    required this.review,
    required this.onPressed,
  });
  final int number;
  final QuizAnswerState state;
  final bool selected, review;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final answered = state == QuizAnswerState.complete;
    final label = switch (state) {
      QuizAnswerState.complete => 'answered',
      QuizAnswerState.partial => 'incomplete',
      _ => 'unanswered',
    };
    return Semantics(
      label: 'Question $number, $label${review ? ', marked for review' : ''}',
      selected: selected,
      excludeSemantics: true,
      button: true,
      onTap: onPressed,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.all(8),
          backgroundColor: selected
              ? JmcColors.yellow
              : answered
              ? JmcColors.navy
              : JmcColors.white,
          foregroundColor: answered && !selected
              ? JmcColors.white
              : JmcColors.navy,
        ),
        onPressed: onPressed,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('$number'),
            if (review) const Icon(Icons.bookmark, size: 14),
          ],
        ),
      ),
    );
  }
}

class QuizResultPanel extends StatelessWidget {
  const QuizResultPanel({
    super.key,
    required this.quiz,
    required this.result,
    required this.history,
    required this.onReturn,
    this.repository,
  });

  final QuizOverview quiz;
  final QuizResult result;
  final QuizHistory? history;
  final VoidCallback onReturn;
  final LocalQuizRepository? repository;

  @override
  Widget build(BuildContext context) {
    final passed = result.outcome == 'pass';
    final theme = Theme.of(context);
    final color = passed
        ? (theme.brightness == Brightness.dark
              ? theme.colorScheme.onTertiaryContainer
              : const Color(0xFF208049))
        : theme.colorScheme.onSurface;
    final metrics = [
      ('Marks obtained', '${result.earned} / ${result.total}'),
      ('Questions answered', '${result.answered} / ${result.questionCount}'),
      ('Passing grade', '${quiz.passingGrade}%'),
      if (history case final history?)
        ('Attempts remaining', '${history.remaining} of ${quiz.attemptLimit}'),
      ('Duration', _formatClock(result.duration)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              spacing: 10,
              children: [
                Icon(
                  passed
                      ? Icons.check_circle
                      : Icons.assignment_turned_in_outlined,
                  color: color,
                  size: 30,
                ),
                Text(switch (result.status) {
                  'attempt_timeout' => 'Time expired',
                  'review_required' => 'Awaiting review',
                  _ when result.outcome == 'pending' => 'Awaiting review',
                  _ => 'Quiz completed',
                }, style: theme.textTheme.titleLarge),
                Text(
                  '${result.percent}%',
                  style: theme.textTheme.headlineSmall?.copyWith(color: color),
                ),
                if (result.outcome == 'pass' || result.outcome == 'fail')
                  Text(
                    passed ? 'Passed' : 'Did not pass',
                    style: TextStyle(color: color),
                  ),
                Text(quiz.title, textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final twoColumns =
                constraints.maxWidth >= 300 &&
                MediaQuery.textScalerOf(context).scale(14) < 20;
            final width = twoColumns
                ? (constraints.maxWidth - 8) / 2
                : constraints.maxWidth;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (label, value) in metrics)
                  SizedBox(
                    width: width,
                    child: Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 6,
                          children: [
                            Text(label),
                            Text(value, style: theme.textTheme.titleMedium),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        if (repository case final source?)
          QuizResultReview(
            key: ValueKey((result.id, source.session.authorizationContext)),
            repository: source,
            attemptId: result.id,
            quizTitle: quiz.title,
          ),
        FilledButton(
          onPressed: onReturn,
          child: const Text('Return to Quiz Overview'),
        ),
      ],
    );
  }
}

String _formatClock(int seconds) =>
    '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';

// ignore_for_file: deprecated_member_use
import 'dart:async';

import 'package:flutter/material.dart';

import '../../shared/jmc_theme.dart';
import '../../shared/recovery_status.dart';
import '../courses_contract/quiz_attempt.dart';
import '../courses_contract/quiz_overview.dart';
import 'quiz_attempt_flow.dart';
import 'quiz_practice_question.dart';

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
  final _scroll = ScrollController();
  QuizAttemptFlow get flow => widget.flow;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    flow.addListener(_flowChanged);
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
    if (_refreshNeeded && !_background && flow.authorized && !flow.busy) {
      _refreshNeeded = false;
      _resyncing = true;
      scheduleMicrotask(() async {
        if (!mounted) return;
        await flow.refreshAttempt();
        if (mounted) setState(() => _resyncing = false);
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
          flow.authorized && !_background && !_refreshNeeded && !_resyncing;
      final attempt = visible ? flow.current : null;
      final active = attempt is ActiveQuizAttempt && !flow.needsReconciliation;
      return Scaffold(
        appBar: AppBar(
          title: Text(widget.quiz.title),
          actions: [
            if (active)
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
                        flow.repository.expiryDevelopmentEnabled)
                      OutlinedButton(
                        onPressed: flow.busy ? null : flow.expireForDevelopment,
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
  }

  Widget _question(ActiveQuizAttempt attempt) {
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
            Text('$answered answered'),
          ],
        ),
        LinearProgressIndicator(
          value: (_index + 1) / states.length,
          semanticsLabel: 'Question position',
        ),
        QuizQuestionCard(
          key: ValueKey(question.id),
          question: question,
          answer: flow.journal.answers[question.id],
          onChanged: flow.canEdit
              ? (answer) => flow.answer(question, answer)
              : null,
        ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            TextButton(
              onPressed:
                  flow.canEdit && flow.journal.answers.containsKey(question.id)
                  ? () => flow.answer(question, null)
                  : null,
              child: const Text('Clear answer'),
            ),
            TextButton.icon(
              onPressed: flow.canEdit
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
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: JmcColors.yellow,
            foregroundColor: JmcColors.navy,
          ),
          onPressed: flow.canEdit && !_dialogOpen
              ? () => _confirm(states)
              : null,
          child: Text(flow.busy ? 'Submitting…' : 'Submit Quiz'),
        ),
      ],
    );
  }

  Future<void> _confirm(List<QuizAnswerState> states) async {
    final incomplete = [
      for (var i = 0; i < states.length; i++)
        if (states[i] == QuizAnswerState.partial) i + 1,
    ];
    if (incomplete.isNotEmpty) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Incomplete answers'),
          content: Text(
            'Complete or clear questions ${incomplete.join(', ')} before submitting.',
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
      message: skipped.isEmpty
          ? 'All questions are answered. Submit your answers for grading?'
          : 'Unanswered questions: ${skipped.join(', ')}. Submit without answers for these questions?',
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
  });

  final QuizOverview quiz;
  final QuizResult result;
  final QuizHistory? history;
  final VoidCallback onReturn;

  @override
  Widget build(BuildContext context) {
    final passed = result.outcome == 'pass';
    final color = passed ? const Color(0xFF208049) : JmcColors.navy;
    final theme = Theme.of(context);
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
                Text(
                  result.outcome == null ? 'Time expired' : 'Quiz completed',
                  style: theme.textTheme.titleLarge,
                ),
                Text(
                  '${result.percent}%',
                  style: theme.textTheme.headlineSmall?.copyWith(color: color),
                ),
                if (result.outcome != null)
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
        const Card(
          color: JmcColors.paleLemon,
          margin: EdgeInsets.zero,
          child: ListTile(
            leading: Icon(Icons.info_outline),
            title: Text(
              'Answer review is unavailable according to the quiz settings.',
            ),
          ),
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

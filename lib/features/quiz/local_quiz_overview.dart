// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../shared/jmc_theme.dart';
import '../../shared/recovery_status.dart';
import '../accounts_contract/accounts_endpoints.dart';
import '../courses_contract/quiz_attempt.dart';
import '../courses_contract/quiz_overview.dart';
import '../courses_repository/local_quiz_repository.dart';
import 'quiz_attempt_flow.dart';
import 'quiz_draft.dart';
import 'quiz_exam_page.dart';
import 'quiz_review_page.dart';

class LocalQuizOverview extends StatelessWidget {
  const LocalQuizOverview({
    super.key,
    required this.repository,
    this.drafts = const AndroidQuizDraftStore(),
  });

  final LocalQuizRepository repository;
  final QuizDraftStore drafts;

  @override
  Widget build(BuildContext context) {
    final session = repository.session;
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final authorization = session.authorizationContext;
        if (session.accountScope == null || !repository.isApprovedStudent) {
          return StatusPanel(
            icon: Icons.lock_outline,
            title: 'Quiz access unavailable',
            message: repository.production
                ? 'Quiz access is no longer available. Reopen the quiz from the curriculum.'
                : 'Sign in with an account that has access to this quiz.',
          );
        }
        return _QuizRequest(
          key: ValueKey(session.accountScope),
          repository: repository,
          drafts: drafts,
          authorization: authorization,
        );
      },
    );
  }
}

class _QuizRequest extends StatefulWidget {
  const _QuizRequest({
    super.key,
    required this.repository,
    required this.drafts,
    required this.authorization,
  });

  final LocalQuizRepository repository;
  final QuizDraftStore drafts;
  final ({int scope, int revision})? authorization;
  bool get authorized => authorization != null;

  @override
  State<_QuizRequest> createState() => _QuizRequestState();
}

class _QuizRequestState extends State<_QuizRequest> {
  late Future<AccountsResult<QuizOverview>?> _result = widget.repository
      .overview();
  late final _flow = QuizAttemptFlow(widget.repository, widget.drafts);
  bool _hasFlow = false;
  bool _opening = false;

  @override
  void dispose() {
    if (_hasFlow) _flow.dispose();
    super.dispose();
  }

  void _retry() {
    final pending = widget.repository.overview();
    setState(() {
      _result = pending;
    });
  }

  @override
  void didUpdateWidget(_QuizRequest oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository ||
        (!oldWidget.authorized && widget.authorized) ||
        (widget.repository.production &&
            oldWidget.authorization != widget.authorization)) {
      _result = widget.repository.overview();
      if (_hasFlow) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _flow.initialize().ignore();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => !widget.authorized
      ? const StatusPanel(
          icon: Icons.lock_outline,
          title: 'Verifying quiz access',
          message:
              'Quiz information will appear after your access is verified.',
        )
      : FutureBuilder<AccountsResult<QuizOverview>?>(
          future: _result,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const JmcCardSkeleton(label: 'Loading quiz details…');
            }
            final result = snapshot.data;
            if (result is AccountsSuccess<QuizOverview>) {
              if (!widget.repository.attemptRoutesEnabled) {
                return QuizOverviewPanel(
                  quiz: result.data,
                  actions: widget.repository.reviewRoutesEnabled
                      ? _reviewAction(result.data)
                      : null,
                );
              }
              if (!_hasFlow) {
                _hasFlow = true;
                final flow = _flow;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) flow.initialize().ignore();
                });
              }
              return ListenableBuilder(
                listenable: _flow,
                builder: (context, _) {
                  final production = widget.repository.production;
                  final history = _flow.historyVerified ? _flow.history : null;
                  final interactive =
                      !production || history?.interactive == true;
                  return QuizOverviewPanel(
                    quiz: result.data,
                    interactive: interactive,
                    summaryOnly: production,
                    history: history,
                    actions:
                        production &&
                            history == null &&
                            _flow.notice == null &&
                            !_flow.needsReconciliation
                        ? null
                        : _actions(result.data),
                  );
                },
              );
            }
            final code = result is AccountsApiFailure<QuizOverview>
                ? result.wireCode
                : null;
            if (result?.status == 403 && code == 'CONTENT_LOCKED') {
              return StatusPanel(
                icon: Icons.lock_outline,
                title: 'Quiz locked',
                message:
                    'This quiz is not available yet. Check the course for unlock requirements.',
                action: OutlinedButton(
                  onPressed: _retry,
                  child: const Text('Check access'),
                ),
              );
            }
            if (result?.status == 401 || result?.status == 403) {
              return const StatusPanel(
                icon: Icons.lock_outline,
                title: 'Quiz access unavailable',
                message:
                    'Your current session does not have access to this quiz.',
              );
            }
            if (result?.status == 404 || result?.status == 503) {
              return StatusPanel(
                icon: Icons.assignment_outlined,
                title: 'Quiz unavailable',
                message: 'Quiz details are currently unavailable.',
                action: OutlinedButton(
                  onPressed: _retry,
                  child: const Text('Check availability'),
                ),
              );
            }
            return RecoveryStatus(
              message: 'Quiz details could not be loaded.',
              onRetry: _retry,
            );
          },
        );

  Widget _actions(QuizOverview quiz) {
    final history = _flow.historyVerified ? _flow.history : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (widget.repository.reviewRoutesEnabled &&
            (!widget.repository.production || history != null))
          _reviewAction(quiz),
        if (_flow.busy)
          const LinearProgressIndicator(semanticsLabel: 'Checking quiz status'),
        if (history != null)
          Text('${history.used} used · ${history.remaining} remaining'),
        if (_flow.notice case final notice?)
          Semantics(liveRegion: true, child: Text(notice)),
        if (_flow.canStart)
          FilledButton(
            onPressed: _opening ? null : () => _open(quiz, start: true),
            child: const Text('Start Quiz'),
          ),
        if (history?.activeId case final id?)
          if (!_flow.needsReconciliation && history?.interactive == true)
            FilledButton(
              onPressed: _flow.busy || _opening
                  ? null
                  : () => _open(quiz, attemptId: id),
              child: const Text('Resume Quiz'),
            ),
        if (history?.remaining == 0 && history?.activeId == null)
          const Text('You have used all available attempts.'),
        if (history != null &&
            history.remaining > 0 &&
            history.activeId == null &&
            !_flow.busy &&
            !_flow.needsReconciliation &&
            !_flow.canStart)
          const Text('New attempts are temporarily unavailable.'),
        if (_flow.needsReconciliation || history == null)
          OutlinedButton(
            onPressed: _flow.busy || _opening ? null : () => _open(quiz),
            child: const Text('Check status'),
          ),
        if (history != null &&
            history.entries.any((entry) => entry.terminal)) ...[
          const Divider(),
          Text(
            'Attempt history',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          for (final entry in history.entries.where((entry) => entry.terminal))
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                title: Text('Attempt ${entry.id}'),
                subtitle: Text(
                  [
                    switch (entry.outcome) {
                      'pass' => 'Passed',
                      'fail' => 'Did not pass',
                      'pending' => 'Awaiting review',
                      _ when entry.status == 'review_required' =>
                        'Awaiting review',
                      _ =>
                        entry.status == 'attempt_timeout'
                            ? 'Time expired'
                            : 'Completed',
                    },
                    if (entry.percent != null) '${entry.percent}%',
                  ].join(' · '),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: _flow.busy || _opening || _flow.needsReconciliation
                    ? null
                    : () => _open(quiz, attemptId: entry.id, result: true),
              ),
            ),
        ],
      ],
    );
  }

  Widget _reviewAction(QuizOverview quiz) => OutlinedButton.icon(
    icon: const Icon(Icons.history),
    onPressed: () =>
        openQuizReviewHistory(context, widget.repository, quiz.title),
    label: const Text('Review previous attempts'),
  );

  Future<void> _open(
    QuizOverview quiz, {
    bool start = false,
    int? attemptId,
    bool result = false,
  }) async {
    if (_opening || !_flow.authorized) return;
    setState(() => _opening = true);
    try {
      if (start) {
        final confirmed = await confirmQuizAction(
          context,
          title: 'Start quiz?',
          message:
              'Starting uses one attempt and starts the timer. You can return to an active attempt while time remains.',
          action: 'Start Quiz',
        );
        if (!mounted || !confirmed) return;
        await _flow.start();
      } else if (attemptId != null) {
        await _flow.open(attemptId, resultOnly: result);
      } else {
        await _flow.initialize();
      }
      if (!mounted ||
          !_flow.authorized ||
          _flow.current == null ||
          (!start && attemptId == null && _flow.needsReconciliation))
        return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => QuizExamPage(quiz: quiz, flow: _flow),
        ),
      );
      if (mounted && _flow.authorized) await _flow.initialize();
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }
}

class QuizOverviewPanel extends StatelessWidget {
  const QuizOverviewPanel({
    super.key,
    required this.quiz,
    this.interactive = false,
    this.summaryOnly = false,
    this.history,
    this.actions,
  });

  final QuizOverview quiz;
  final bool interactive;
  final bool summaryOnly;
  final QuizHistory? history;
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final minutes = quiz.timeLimitSeconds ~/ 60;
    final seconds = quiz.timeLimitSeconds % 60;
    final duration = [
      if (minutes > 0) '$minutes ${minutes == 1 ? 'minute' : 'minutes'}',
      if (seconds > 0) '$seconds ${seconds == 1 ? 'second' : 'seconds'}',
    ].join(' ');
    final stats = [
      (Icons.format_list_numbered, 'Total questions', '${quiz.questionCount}'),
      (Icons.schedule_outlined, 'Time limit', duration),
      (Icons.star_border, 'Total marks', '${quiz.totalMarks}'),
      (Icons.flag_outlined, 'Passing grade', '${quiz.passingGrade}%'),
      if (!interactive || history != null)
        (
          Icons.replay_outlined,
          'Attempts remaining',
          '${history?.remaining ?? quiz.attemptsRemaining} of ${quiz.attemptLimit}',
        ),
    ];
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            Card(
              margin: EdgeInsets.zero,
              color: Theme.of(context).colorScheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  spacing: 12,
                  children: [
                    const CircleAvatar(
                      radius: 28,
                      backgroundColor: JmcColors.yellow,
                      foregroundColor: JmcColors.navy,
                      child: Icon(Icons.assignment_outlined),
                    ),
                    Semantics(
                      header: true,
                      child: Text(
                        quiz.title,
                        style: theme.textTheme.headlineSmall,
                        textAlign: TextAlign.center,
                      ),
                    ),
                    if (!interactive)
                      Text(
                        summaryOnly
                            ? 'Attempt details are read-only in the app.'
                            : quiz.activeAttemptExists
                            ? 'You have an active attempt. Previous answers can be reviewed after it ends.'
                            : quiz.attemptsRemaining == 0
                            ? 'You have used all available attempts.'
                            : 'New attempts are temporarily unavailable.',
                        textAlign: TextAlign.center,
                      ),
                  ],
                ),
              ),
            ),
            if (actions case final controls?) controls,
            if (!interactive && quiz.attemptHistory.isNotEmpty)
              Card(
                margin: EdgeInsets.zero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
                      child: Text('Your previous attempts'),
                    ),
                    for (final attempt in quiz.attemptHistory)
                      ListTile(
                        title: Text('Attempt ${attempt.id}'),
                        subtitle: Text(switch (attempt.status) {
                          'attempt_started' => 'In progress',
                          'attempt_timeout' => 'Time expired',
                          'review_required' => 'Awaiting review',
                          _ => switch (attempt.result) {
                            'pass' => 'Passed',
                            'fail' => 'Did not pass',
                            _ => 'Completed',
                          },
                        }),
                        trailing:
                            attempt.totalMarks == null ||
                                attempt.earnedMarks == null
                            ? null
                            : Text(
                                '${attempt.earnedMarks} / ${attempt.totalMarks}',
                              ),
                      ),
                  ],
                ),
              ),
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < stats.length; i++) ...[
                      if (i != 0) const Divider(height: 1),
                      _Metric(
                        icon: stats[i].$1,
                        label: stats[i].$2,
                        value: stats[i].$3,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: Theme.of(context).colorScheme.onSurface),
        const SizedBox(width: 10),
        Expanded(child: Text(label)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: Theme.of(context).textTheme.labelLarge,
          ),
        ),
      ],
    ),
  );
}

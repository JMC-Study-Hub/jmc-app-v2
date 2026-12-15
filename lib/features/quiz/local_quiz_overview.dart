// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../shared/jmc_theme.dart';
import '../../shared/recovery_status.dart';
import '../accounts_contract/accounts_endpoints.dart';
import '../courses_contract/quiz_overview.dart';
import '../courses_repository/local_quiz_repository.dart';

class LocalQuizOverview extends StatelessWidget {
  const LocalQuizOverview({super.key, required this.repository});

  final LocalQuizRepository repository;

  @override
  Widget build(BuildContext context) {
    final session = repository.session;
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final authorization = session.authorizationContext;
        if (authorization == null || !repository.isApprovedStudent) {
          return const StatusPanel(
            icon: Icons.lock_outline,
            title: 'Quiz access unavailable',
            message: 'Sign in with an account that has access to this quiz.',
          );
        }
        return _QuizRequest(
          key: ValueKey(authorization),
          repository: repository,
        );
      },
    );
  }
}

class _QuizRequest extends StatefulWidget {
  const _QuizRequest({super.key, required this.repository});

  final LocalQuizRepository repository;

  @override
  State<_QuizRequest> createState() => _QuizRequestState();
}

class _QuizRequestState extends State<_QuizRequest> {
  late Future<AccountsResult<QuizOverview>?> _result = widget.repository
      .overview();

  void _retry() {
    final pending = widget.repository.overview();
    setState(() {
      _result = pending;
    });
  }

  @override
  void didUpdateWidget(_QuizRequest oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      _result = widget.repository.overview();
    }
  }

  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<AccountsResult<QuizOverview>?>(
    future: _result,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const StatusPanel(
          message: 'Loading quiz details…',
          action: LinearProgressIndicator(
            semanticsLabel: 'Loading quiz details',
          ),
        );
      }
      final result = snapshot.data;
      if (result is AccountsSuccess<QuizOverview>) {
        return QuizOverviewPanel(quiz: result.data);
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
          message: 'Your current session does not have access to this quiz.',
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
}

class QuizOverviewPanel extends StatelessWidget {
  const QuizOverviewPanel({super.key, required this.quiz});

  final QuizOverview quiz;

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
      (
        Icons.replay_outlined,
        'Attempts remaining',
        '${quiz.attemptsRemaining} of ${quiz.attemptLimit}',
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
              color: JmcColors.paleLemon,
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
                    Text(
                      quiz.activeAttemptExists
                          ? 'An attempt is already active. Mobile attempt actions are unavailable.'
                          : 'Read-only quiz preview. Attempts are currently unavailable in the app.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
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
        Icon(icon, size: 20, color: JmcColors.navy),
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

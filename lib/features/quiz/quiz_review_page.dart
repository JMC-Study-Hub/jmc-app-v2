// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../shared/jmc_theme.dart';
import '../../shared/recovery_status.dart';
import '../accounts_contract/accounts_endpoints.dart';
import '../courses_contract/quiz_attempt.dart';
import '../courses_contract/quiz_overview.dart';
import '../courses_repository/local_quiz_repository.dart';
import '../student_resources/resource_page.dart';

Future<void> openQuizReviewHistory(
  BuildContext context,
  LocalQuizRepository repository,
  String quizTitle,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => _QuizReviewRead<QuizReviewHistory>(
      title: 'Attempt history',
      repository: repository,
      load: repository.reviewHistory,
      content: (context, history, reload) => [
        _ReviewSummary(
          title: quizTitle,
          detail:
              '${history.used} ${history.used == 1 ? 'attempt' : 'attempts'} used · ${history.remaining} remaining',
          icon: Icons.history,
        ),
        if (history.activeId == null &&
            history.entries.any((entry) => entry.result.outcome != null))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'Best score: ${history.entries.where((entry) => entry.result.outcome != null).map((entry) => entry.result.percent).reduce((a, b) => a > b ? a : b)}%',
            ),
          ),
        if (history.activeId != null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'Finish the active attempt to review previous answers.',
            ),
          ),
        if (history.entries.isEmpty)
          const StatusPanel(
            message: 'Your completed attempts will appear here.',
          ),
        for (final (index, entry) in history.entries.indexed)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Text(
                    'Attempt ${history.entries.length - index}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    MaterialLocalizations.of(
                      context,
                    ).formatFullDate(entry.startedAt.toLocal()),
                  ),
                  Text(
                    _resultText(entry.result),
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  if (entry.reviewAvailable)
                    FilledButton(
                      onPressed: () async {
                        await _openAnswers(
                          context,
                          repository,
                          entry.result.id,
                          quizTitle,
                        );
                        if (context.mounted) reload();
                      },
                      child: const Text('Review answers'),
                    )
                  else if (history.activeId == null)
                    const Text(
                      'Answer review is unavailable for this attempt.',
                    ),
                ],
              ),
            ),
          ),
      ],
    ),
  ),
);

Future<void> _openAnswers(
  BuildContext context,
  LocalQuizRepository repository,
  int attemptId,
  String quizTitle,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => _QuizReviewRead<QuizReview>(
      title: 'Answer review',
      repository: repository,
      load: () => repository.review(attemptId),
      page: (review) => _AnswerReview(quizTitle: quizTitle, review: review),
    ),
  ),
);

String _resultText(QuizResult result) {
  final outcome = switch (result.outcome) {
    'pass' => 'Passed',
    'fail' => 'Did not pass',
    _ => 'Time expired',
  };
  return '$outcome · ${result.earned} / ${result.total} marks · ${result.percent}%';
}

bool _hasText(String? value) => value != null && value.trim().isNotEmpty;

class _QuizReviewRead<T> extends StatefulWidget {
  const _QuizReviewRead({
    required this.title,
    required this.repository,
    required this.load,
    this.content,
    this.page,
  });

  final String title;
  final LocalQuizRepository repository;
  final Future<AccountsResult<T>?> Function() load;
  final List<Widget> Function(BuildContext, T, VoidCallback)? content;
  final Widget Function(T)? page;

  @override
  State<_QuizReviewRead<T>> createState() => _QuizReviewReadState<T>();
}

class _QuizReviewReadState<T> extends State<_QuizReviewRead<T>>
    with WidgetsBindingObserver {
  late final _scope = widget.repository.session.accountScope;
  Future<AccountsResult<T>?>? _request;

  bool get _authorized =>
      _scope != null &&
      widget.repository.session.accountScope == _scope &&
      widget.repository.isApprovedStudent &&
      widget.repository.session.authorizationContext != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reload();
  }

  void _reload() => setState(() => _request = null);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.repository.session,
    builder: (context, _) {
      if (!_authorized) {
        _request = null;
        return ResourcePage(
          title: widget.title,
          children: const [
            StatusPanel(
              message: 'Sign in with an account that has access to this quiz.',
            ),
          ],
        );
      }
      return FutureBuilder<AccountsResult<T>?>(
        future: _request ??= widget.load(),
        builder: (context, snapshot) {
          final result = snapshot.data;
          if (snapshot.connectionState == ConnectionState.done &&
              result is AccountsSuccess<T> &&
              widget.page != null) {
            return widget.page!(result.data);
          }
          return ResourcePage(
            title: widget.title,
            children: [
              if (snapshot.connectionState != ConnectionState.done)
                const LinearProgressIndicator(
                  semanticsLabel: 'Loading quiz records',
                )
              else if (result is AccountsSuccess<T>)
                ...widget.content!(context, result.data, _reload)
              else if (result?.status == 401)
                const StatusPanel(
                  message: 'Sign in again to view quiz records.',
                )
              else if (result?.status == 403 || result?.status == 404)
                const StatusPanel(
                  message: 'You cannot view the requested quiz records.',
                )
              else
                RecoveryStatus(
                  message: result?.status == 409
                      ? 'Answer review is unavailable while an attempt is active or after a timeout.'
                      : 'Quiz records are currently unavailable.',
                  onRetry: _reload,
                ),
            ],
          );
        },
      );
    },
  );
}

class _ReviewSummary extends StatelessWidget {
  const _ReviewSummary({
    required this.title,
    required this.detail,
    required this.icon,
  });
  final String title, detail;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Card(
    color: JmcColors.paleLemon,
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Icon(icon, color: JmcColors.navy),
          Semantics(
            header: true,
            child: Text(title, style: Theme.of(context).textTheme.titleLarge),
          ),
          Text(detail),
        ],
      ),
    ),
  );
}

class _AnswerReview extends StatefulWidget {
  const _AnswerReview({required this.quizTitle, required this.review});
  final String quizTitle;
  final QuizReview review;

  @override
  State<_AnswerReview> createState() => _AnswerReviewState();
}

class _AnswerReviewState extends State<_AnswerReview> {
  QuizReviewStatus? _filter;

  @override
  Widget build(BuildContext context) {
    final review = widget.review;
    final counts = <QuizReviewStatus, int>{};
    for (final question in review.questions) {
      counts.update(question.status, (count) => count + 1, ifAbsent: () => 1);
    }
    final rows = review.questions.indexed
        .where((entry) => _filter == null || entry.$2.status == _filter)
        .toList(growable: false);
    return Scaffold(
      appBar: AppBar(title: const Text('Answer review')),
      body: SafeArea(
        child: ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: rows.isEmpty ? 2 : rows.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  _ReviewSummary(
                    title: widget.quizTitle,
                    detail: _resultText(review.result),
                    icon: Icons.fact_check_outlined,
                  ),
                  Text(
                    '${review.result.answered} of ${review.result.questionCount} answered',
                  ),
                  if (!review.canReveal)
                    const Text(
                      'Correct answers and explanations are hidden for this attempt.',
                    ),
                  if (_hasText(review.feedback))
                    _ReviewNote(
                      label: 'Instructor feedback',
                      value: review.feedback!,
                    ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final (value, label) in const [
                        (null, 'All'),
                        (QuizReviewStatus.correct, 'Correct'),
                        (QuizReviewStatus.incorrect, 'Incorrect'),
                        (QuizReviewStatus.skipped, 'Skipped'),
                      ])
                        ChoiceChip(
                          label: Text(
                            '$label (${value == null ? review.questions.length : counts[value] ?? 0})',
                          ),
                          selected: _filter == value,
                          onSelected: (_) => setState(() => _filter = value),
                        ),
                    ],
                  ),
                ],
              );
            }
            if (rows.isEmpty)
              return const StatusPanel(message: 'No questions in this group.');
            final (position, question) = rows[index - 1];
            return _QuestionReview(
              number: position + 1,
              question: question,
              canReveal: review.canReveal,
            );
          },
        ),
      ),
    );
  }
}

class _QuestionReview extends StatelessWidget {
  const _QuestionReview({
    required this.number,
    required this.question,
    required this.canReveal,
  });

  final int number;
  final QuizReviewQuestion question;
  final bool canReveal;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final status = switch (question.status) {
      QuizReviewStatus.correct => 'Correct',
      QuizReviewStatus.incorrect => 'Incorrect',
      QuizReviewStatus.skipped => 'Skipped',
    };
    final partial =
        question.awarded > 0 && question.awarded < question.possible;
    final icon = switch (question.status) {
      QuizReviewStatus.correct => Icons.check_circle_outline,
      QuizReviewStatus.incorrect => Icons.cancel_outlined,
      QuizReviewStatus.skipped => Icons.remove_circle_outline,
    };
    final statusColor = partial
        ? const Color(0xFF795400)
        : switch (question.status) {
            QuizReviewStatus.correct => const Color(0xFF246341),
            QuizReviewStatus.incorrect => Theme.of(context).colorScheme.error,
            QuizReviewStatus.skipped => Theme.of(
              context,
            ).colorScheme.onSurfaceVariant,
          };
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Semantics(
              header: true,
              child: Text(
                '$number. ${question.title}',
                style: text.titleMedium,
              ),
            ),
            if (question.description.isNotEmpty) Text(question.description),
            Row(
              spacing: 8,
              children: [
                Icon(icon, size: 20, color: statusColor),
                Expanded(
                  child: Text(
                    style: TextStyle(color: statusColor),
                    '$status${partial ? ' · Partial marks' : ''} · ${question.awarded} / ${question.possible} marks',
                  ),
                ),
              ],
            ),
            _Answers(
              label: 'Your answer',
              items: question.submitted,
              kind: question.kind,
            ),
            if (canReveal) ...[
              _Answers(
                label: 'Correct answer',
                items: question.correct,
                kind: question.kind,
              ),
              if (_hasText(question.explanation))
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: JmcColors.paleLemon,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: _ReviewNote(
                      label: 'Teacher explanation',
                      value: question.explanation!,
                    ),
                  ),
                )
              else
                const Text('No teacher explanation was supplied.'),
              if (_hasText(question.feedback))
                _ReviewNote(
                  label: 'Instructor feedback',
                  value: question.feedback!,
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Answers extends StatelessWidget {
  const _Answers({
    required this.label,
    required this.items,
    required this.kind,
  });

  final String label;
  final List<QuizReviewAnswerItem>? items;
  final QuizQuestionKind kind;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 4,
    children: [
      Text(label, style: Theme.of(context).textTheme.labelLarge),
      if (items case final values?)
        for (final (index, item) in values.indexed)
          if (kind == QuizQuestionKind.matching)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text(item.left!)),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Icon(Icons.arrow_forward, size: 16),
                ),
                Expanded(child: Text(item.text)),
              ],
            )
          else
            Text(switch (kind) {
              QuizQuestionKind.ordering => '${index + 1}. ${item.text}',
              QuizQuestionKind.multipleChoice => '• ${item.text}',
              _ => item.text,
            })
      else
        const Text('No answer submitted.'),
    ],
  );
}

class _ReviewNote extends StatelessWidget {
  const _ReviewNote({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 4,
    children: [
      Text(label, style: Theme.of(context).textTheme.labelLarge),
      Text(
        value,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.45),
      ),
    ],
  );
}

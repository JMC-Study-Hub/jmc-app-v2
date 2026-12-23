// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';

import '../../shared/recovery_status.dart';
import '../../shared/rich_content.dart';
import 'mock_draft_storage.dart';
import 'mock_examination.dart';
import 'mock_test_models.dart';
import 'mock_test_repository.dart';

String _problem(Object? issue) => switch (issue is MockFailure
    ? issue.code
    : issue) {
  'RESULT_NOT_READY' => 'The native result is still being prepared.',
  'RESULT_NOT_RELEASED' => 'This result has not been released.',
  'SESSION_REVOKED' ||
  'TOKEN_EXPIRED' ||
  'AUTH_REQUIRED' => 'Sign in again to open Mock Test PRO.',
  'ACCESS_DENIED' ||
  'RESOURCE_NOT_FOUND' => 'This test is unavailable for your account.',
  'DEPENDENCY_UNAVAILABLE' => 'Mock tests are currently unavailable.',
  'WRITE_CAPABILITY_UNAVAILABLE' || 'MTP_WRITE_DISABLED' =>
    'Examination changes are unavailable. Your pending request is retained.',
  'ATTEMPT_COUNT_CHANGED' || 'NO_ACTIVE_ATTEMPT' =>
    'Attempt availability changed. Return to the overview to check again.',
  'SAVE_CONFLICT' || 'SAVE_SEQUENCE_CHANGED' =>
    'The server save sequence changed. Your pending save is retained. Check status before continuing.',
  'SAVE_OUTCOME_UNKNOWN' ||
  'MUTATION_OUTCOME_UNKNOWN' ||
  'ATTEMPT_STATE_CHANGED' ||
  'UNVERIFIED_RESPONSE' ||
  'REQUEST_BUSY' ||
  'RESUME_REQUIRED' =>
    'The server outcome is unconfirmed. Check status before continuing.',
  'DRAFT_STORAGE_UNAVAILABLE' ||
  'UNVERIFIED_DRAFT' => 'The secure draft could not be verified.',
  'SECTION_DRAFT_CLOSED' =>
    'The server closed the section. Its unfinished sequence draft could not be saved.',
  'REFRESH_REQUIRED' => 'The timer ended. Check the latest attempt status.',
  _ => 'The mock test could not be loaded. Try again.',
};

class MockTestCatalogue extends StatelessWidget {
  const MockTestCatalogue({super.key, required this.repository});
  final MockTestRepository repository;

  @override
  Widget build(BuildContext context) => _ReadPane(
    repository: repository,
    load: repository.catalogue,
    content: (context, List<MockTest> tests, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Text('Mock tests', style: Theme.of(context).textTheme.headlineSmall),
        OutlinedButton.icon(
          icon: const Icon(Icons.history),
          label: const Text('Attempt history'),
          onPressed: () => _show(
            context,
            'Attempt history',
            _ReadPane(
              repository: repository,
              load: repository.history,
              content: (context, List<MockHistory> attempts, _) => Column(
                children: [
                  if (attempts.isEmpty)
                    const StatusPanel(message: 'No mock test attempts yet.'),
                  for (final attempt in attempts)
                    Card(
                      child: ListTile(
                        title: Text(attempt.title),
                        subtitle: Text(
                          'Attempt ${attempt.number} · ${_status(attempt.status)}${attempt.finished && !attempt.released ? ' · Result pending release' : ''}${attempt.summary == null ? '' : ' · ${attempt.summary!.score} / ${attempt.summary!.maximum}'}',
                        ),
                        trailing: attempt.released && attempt.finished
                            ? const Icon(Icons.chevron_right)
                            : null,
                        onTap: attempt.released && attempt.finished
                            ? () => _openResult(
                                context,
                                repository,
                                attempt.id,
                                attempt.testId,
                              )
                            : null,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (tests.isEmpty)
          const StatusPanel(
            message: 'No mock tests are available for this account.',
          ),
        for (final test in tests)
          Card(
            child: ListTile(
              title: Text(test.title),
              subtitle: Text(
                '${test.minutes} min · ${test.marks} marks · ${_availability(test.availability)}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _show(
                context,
                'Mock test overview',
                _ReadPane(
                  repository: repository,
                  load: () => repository.overview(test.id),
                  content: (context, MockTest value, reload) => _Overview(
                    repository: repository,
                    test: value,
                    reload: reload,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _Overview extends StatefulWidget {
  const _Overview({
    required this.repository,
    required this.test,
    required this.reload,
  });
  final MockTestRepository repository;
  final MockTest test;
  final VoidCallback reload;

  @override
  State<_Overview> createState() => _OverviewState();
}

class _OverviewState extends State<_Overview> {
  bool _opening = false;

  Future<void> _inspectRecovery() async {
    final session = widget.repository.session;
    final authorization = session.authorizationContext;
    final student = session.presentation.identity?.id;
    if (authorization == null || student == null) return;
    String message;
    try {
      final report = await AndroidMockDraftStorage(
        student,
        widget.test.id,
      ).inspectLocalRecovery();
      message = report.attempt == null
          ? report.status
          : 'Attempt ${report.attempt} · ${report.status}';
    } on Exception {
      message =
          'The journal could not be verified. Recovery evidence is preserved.';
    }
    if (!mounted || authorization != session.authorizationContext) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Local recovery'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _open() async {
    if (_opening) return;
    final repository = widget.repository;
    final test = widget.test;
    final scope = repository.session.accountScope;
    setState(() => _opening = true);
    try {
      if (!test.active &&
          !await _confirm(
            context,
            'Start mock test?',
            'The examination timer starts immediately.',
            'Start',
          ))
        return;
      if (!mounted ||
          repository.session.accountScope != scope ||
          !repository.canWriteTest(test.id))
        return;
      final actor = repository.session.presentation.identity!.id;
      final flow = MockExamination(
        repository,
        test,
        AndroidMockDraftStorage(
          actor,
          test.id,
          production: repository.production,
        ),
      );
      try {
        unawaited(flow.open(resume: test.active));
        await Navigator.of(context).push<void>(
          MaterialPageRoute(builder: (_) => MockExamPage(flow: flow)),
        );
      } finally {
        flow.dispose();
        if (mounted && repository.canWriteTest(test.id)) widget.reload();
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final repository = widget.repository;
    final test = widget.test;
    final resume = test.active;
    final operations = test.operations && repository.canWriteTest(test.id);
    return Column(
      spacing: 12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(test.title, style: Theme.of(context).textTheme.headlineSmall),
        Card(
          child: Column(
            children: [
              _metric('Availability', _availability(test.availability)),
              if (test.opens != null) _metric('Opens (UTC)', test.opens!),
              if (test.closes != null) _metric('Closes (UTC)', test.closes!),
              _metric('Duration', '${test.minutes} minutes'),
              _metric('Maximum score', '${test.marks}'),
              _metric('Sections', '${test.sectionCount}'),
              _metric('Languages', test.languages.map(_language).join(', ')),
              _metric('Attempts used', '${test.used} of ${test.maxAttempts}'),
              if (test.remaining != null)
                _metric('Attempts remaining', '${test.remaining}'),
              _metric('Results', test.resultsOpen ? 'Open' : 'Unavailable'),
              if (test.releaseAt != null)
                _metric('Result release (UTC)', test.releaseAt!),
            ],
          ),
        ),
        if (operations && !resume && test.canStart)
          const Card(
            child: ListTile(
              title: Text('Before you begin'),
              subtitle: Text(
                'The timer starts immediately and keeps running if you leave. '
                'Wait for autosave acknowledgement before moving on. '
                'Continuing to the next section closes the current section.',
              ),
            ),
          ),
        if (!operations)
          const Text('Examination operations are unavailable in this preview.')
        else if (resume || test.canStart)
          FilledButton(
            onPressed: _opening ? null : _open,
            child: Text(resume ? 'Resume test' : 'Start test'),
          )
        else
          Text(
            test.remaining == 0
                ? 'No attempts remaining.'
                : 'A new attempt is unavailable.',
          ),
        if (kDebugMode && repository.dynamicLocalDemo && !repository.production)
          TextButton(
            onPressed: _inspectRecovery,
            child: const Text('Inspect local recovery'),
          ),
      ],
    );
  }
}

Widget _metric(String label, String value) =>
    ListTile(title: Text(label), subtitle: Text(value));
String _language(String value) => switch (value.toLowerCase()) {
  'en' || 'en-us' || 'en-in' => 'English',
  'hi' || 'hi-in' => 'Hindi (हिन्दी)',
  _ => value,
};
String _availability(String value) => switch (value) {
  'open' || 'available' => 'Available',
  'not_open' || 'upcoming' || 'scheduled' => 'Opens later',
  'closed' || 'ended' => 'Closed',
  _ =>
    value.isEmpty
        ? 'Unavailable'
        : '${value[0].toUpperCase()}${value.substring(1).replaceAll('_', ' ')}',
};
String _status(String value) => switch (value) {
  'in_progress' => 'In progress',
  'completed' => 'Completed',
  'auto_submitted' => 'Automatically submitted',
  _ => 'Unavailable',
};
Future<void> _show(BuildContext context, String title, Widget child) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [child],
            ),
          ),
        ),
      ),
    );
Future<bool> _confirm(
  BuildContext context,
  String title,
  String detail,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(detail)),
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

class _ReadPane<T> extends StatefulWidget {
  const _ReadPane({
    required this.repository,
    required this.load,
    required this.content,
  });
  final MockTestRepository repository;
  final Future<T> Function() load;
  final Widget Function(BuildContext, T, VoidCallback reload) content;

  @override
  State<_ReadPane<T>> createState() => _ReadPaneState<T>();
}

class _ReadPaneState<T> extends State<_ReadPane<T>> {
  late final _scope = widget.repository.session.accountScope;
  late var _load = widget.load();
  void _reload() => setState(() => _load = widget.load());
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.repository.session,
    builder: (context, _) {
      if (_scope == null ||
          widget.repository.session.accountScope != _scope ||
          widget.repository.session.authorizationContext == null) {
        return const StatusPanel(message: 'Sign in to access mock tests.');
      }
      return FutureBuilder<T>(
        future: _load,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const LinearProgressIndicator(
              semanticsLabel: 'Loading mock tests',
            );
          }
          final value = snapshot.data;
          if (value == null)
            return StatusPanel(
              message: _problem(snapshot.error),
              action: OutlinedButton(
                onPressed: _reload,
                child: const Text('Try again'),
              ),
            );
          return widget.content(context, value, _reload);
        },
      );
    },
  );
}

Future<void> _openResult(
  BuildContext context,
  MockTestRepository repository,
  int id,
  int test,
) => _show(
  context,
  'Mock test result',
  _ReadPane(
    repository: repository,
    load: () async {
      final result = await repository.result(id);
      if (result.testId != test)
        throw const MockFailure(404, 'RESOURCE_NOT_FOUND');
      return result;
    },
    content: (_, MockResult result, _) => MockResultPanel(result: result),
  ),
);

class MockExamPage extends StatefulWidget {
  const MockExamPage({super.key, required this.flow});
  final MockExamination flow;
  @override
  State<MockExamPage> createState() => _MockExamPageState();
}

class _MockExamPageState extends State<MockExamPage>
    with WidgetsBindingObserver {
  MockExamination get flow => widget.flow;
  late final Timer _tick;
  (int, int?)? _expiryCheck;
  bool _suspended = false;
  bool _resuming = false;
  int _answerReset = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_suspended || !flow.authorized) return;
      final state = flow.state;
      if (state != null &&
          !state.finished &&
          !flow.busy &&
          (flow.overall == 0 || flow.section == 0) &&
          _expiryCheck != (state.id, state.sectionId)) {
        _expiryCheck = (state.id, state.sectionId);
        unawaited(flow.refresh(allowSaveReplay: false));
      }
      setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      flow.suspendSync(true);
      setState(() => _suspended = true);
    } else if (_suspended) {
      unawaited(_resume());
    }
  }

  Future<void> _resume() async {
    if (!flow.authorized || _resuming) return;
    _resuming = true;
    try {
      await flow.settled;
      if (!mounted ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed)
        return;
      await flow.refresh(allowSaveReplay: false);
      if (mounted &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        flow.suspendSync(false);
        setState(() => _suspended = false);
      }
    } finally {
      _resuming = false;
    }
  }

  @override
  void dispose() {
    _tick.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: flow,
    builder: (context, _) {
      final state = flow.state;
      final activeState =
          flow.authorized &&
              !_suspended &&
              state != null &&
              !state.finished &&
              flow.result == null &&
              (flow.canPresentActiveState ||
                  flow.repository.dynamicLocalDemo) &&
              !state.refreshRequired &&
              flow.overall > 0 &&
              flow.section > 0 &&
              state.sections.isNotEmpty
          ? state
          : null;
      return Scaffold(
        appBar: AppBar(title: Text(flow.test.title)),
        body: SafeArea(
          child: Column(
            children: [
              if (flow.authorized &&
                  !_suspended &&
                  state != null &&
                  !state.finished)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: _timerCard(
                          context,
                          'Overall time',
                          flow.overall,
                          false,
                        ),
                      ),
                      if (state.sectionRemaining != null &&
                          state.sections.length <= 1)
                        Expanded(
                          child: _timerCard(
                            context,
                            'Section time',
                            flow.section,
                            true,
                          ),
                        ),
                    ],
                  ),
                ),
              // Status has a fixed, separate slot during an active attempt.
              // Busy/ack/error changes cannot insert children before the
              // question, move the scroll offset, or recreate its editors.
              if (activeState != null) _activeSyncStatus(context),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (activeState != null)
                      _active(context, activeState)
                    else if (!flow.authorized)
                      StatusPanel(
                        message: _problem(flow.issue ?? 'ACCESS_DENIED'),
                      )
                    else if (_suspended)
                      StatusPanel(
                        message: 'Checking examination access.',
                        action: OutlinedButton(
                          onPressed: _resume,
                          child: const Text('Check status'),
                        ),
                      )
                    else if (flow.result case final result?)
                      MockResultPanel(
                        result: result,
                        language: state?.language ?? 'en',
                      )
                    else if (state?.finished == true)
                      StatusPanel(
                        message: flow.issue == null
                            ? 'The examination has ended.'
                            : _problem(flow.issue),
                        action: OutlinedButton(
                          onPressed: flow.busy ? null : flow.refresh,
                          child: const Text('Check result'),
                        ),
                      )
                    else ...[
                      if (flow.busy)
                        const LinearProgressIndicator(
                          semanticsLabel: 'Checking examination state',
                        ),
                      Semantics(liveRegion: true, child: Text(_syncMessage)),
                      if (_needsCheck)
                        OutlinedButton(
                          onPressed: flow.busy ? null : _checkStatus,
                          child: const Text('Check status'),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  bool get _needsCheck =>
      (!flow.syncingAnswers && flow.awaitingReconciliation) ||
      flow.state?.refreshRequired == true ||
      flow.issue != null;

  String get _syncMessage {
    if (flow.issue case final issue?) return _problem(issue);
    if (flow.syncingAnswers) return 'Saving answers…';
    if (flow.awaitingReconciliation) {
      return flow.busy
          ? 'Checking pending save or examination status…'
          : 'Pending changes need reconciliation.';
    }
    if (flow.hasQueuedAnswers) return 'Changes waiting to sync.';
    if (flow.hasNumericalDraft) return 'Numerical draft awaiting save';
    if (flow.acknowledgedSaveSequence != null) return 'Autosave acknowledged';
    return 'Autosave ready';
  }

  void _checkStatus() {
    if (flow.state == null && flow.awaitingReconciliation) {
      unawaited(flow.open(resume: true));
    } else {
      unawaited(flow.refresh());
    }
  }

  Widget _activeSyncStatus(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall!;
    final lineHeight = MediaQuery.textScalerOf(
      context,
    ).scale(style.fontSize ?? 14);
    final height = (lineHeight * 3.8).clamp(48.0, double.infinity).toDouble();
    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                liveRegion: _needsCheck && !flow.busy,
                child: Tooltip(
                  message: _syncMessage,
                  child: Text(
                    _syncMessage,
                    style: style,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
            // Reserve the same action footprint even when nothing needs
            // reconciliation. Normal saves never display a recovery button.
            Visibility(
              visible: _needsCheck,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: TextButton(
                onPressed: flow.busy ? null : _checkStatus,
                child: const Text('Check status'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _active(BuildContext context, MockAttempt state) {
    final questions = state.questions;
    final question =
        questions.where((q) => q.id == flow.selectedQuestion).firstOrNull ??
        questions.first;
    final section = state.sections.firstWhere(
      (section) => section.questions.contains(question),
    );
    final response = flow.presentationResponse(question.id);
    final canEdit = flow.editing;
    final numericDirty = flow.hasNumericalDraft;
    final index = questions.indexOf(question);
    final answered = questions
        .where((item) => _answered(flow.presentationResponse(item.id)))
        .length;
    void navigate(MockQuestion target) => flow.selectQuestion(target.id);
    void save(Json item) => flow.queueEdit(question.id, item);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Text(section.name, style: Theme.of(context).textTheme.titleLarge),
        Text('Question ${index + 1} of ${questions.length}'),
        if (question.passage.isNotEmpty) RichContent(markup: question.passage),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: RichContent(
              markup: localized(question.texts, state.language),
            ),
          ),
        ),
        _Answers(
          key: ValueKey((question.id, _answerReset)),
          question: question,
          response: response,
          language: state.language,
          enabled: canEdit,
          onAnswer: save,
          numericalDraft: flow.numericalDraft(question.id),
          onNumericDraft: (value) => flow.stageNumerical(question.id, value),
          partial: flow.partialSequences[question.id],
          onPartial: (ids) =>
              unawaited(flow.setPartialSequence(question.id, ids)),
        ),
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              onPressed: canEdit
                  ? () {
                      setState(() {
                        _answerReset++;
                      });
                      save(
                        question.kind.selects
                            ? {'selected': <int>[]}
                            : {'text': ''},
                      );
                    }
                  : null,
              child: const Text('Clear answer'),
            ),
            TextButton(
              onPressed: canEdit
                  ? () => save({'marked': !(response?.marked ?? false)})
                  : null,
              child: Text(
                response?.marked == true
                    ? 'Remove review mark'
                    : 'Mark for review',
              ),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final (index, target) in questions.indexed)
              Tooltip(
                message:
                    'Question ${index + 1}, ${_questionStatus(flow.presentationResponse(target.id))}',
                child: OutlinedButton(
                  onPressed: canEdit ? () => navigate(target) : null,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    backgroundColor: target.id == question.id
                        ? Theme.of(context).colorScheme.secondaryContainer
                        : _answered(flow.presentationResponse(target.id))
                        ? Theme.of(context).colorScheme.primaryContainer
                        : null,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('${index + 1}'),
                      if (flow.presentationResponse(target.id)?.marked == true)
                        const Icon(Icons.bookmark, size: 14),
                      if (flow.presentationResponse(target.id)?.visited ==
                              true &&
                          !_answered(flow.presentationResponse(target.id)))
                        const Icon(Icons.visibility_outlined, size: 14),
                    ],
                  ),
                ),
              ),
          ],
        ),
        Wrap(
          spacing: 12,
          children: [
            OutlinedButton(
              onPressed: canEdit && index > 0
                  ? () => navigate(questions[index - 1])
                  : null,
              child: const Text('Previous'),
            ),
            OutlinedButton(
              onPressed: canEdit && index + 1 < questions.length
                  ? () => navigate(questions[index + 1])
                  : null,
              child: const Text('Next'),
            ),
          ],
        ),
        if (numericDirty)
          const Text(
            'Save or clear the numerical draft before leaving this section.',
          ),
        if (flow.partialSequences.isNotEmpty)
          const Text(
            'Complete or clear unfinished sequences before continuing.',
          ),
        if (flow.writesAvailable && (state.nextEnabled || state.submitEnabled))
          FilledButton(
            onPressed: canEdit && !numericDirty && flow.partialSequences.isEmpty
                ? () async {
                    final submit = state.submitEnabled;
                    final accepted = await _confirm(
                      context,
                      submit ? 'Submit examination?' : 'Finish this section?',
                      state.sections.length > 1
                          ? 'This examination has $answered answered and ${questions.length - answered} unanswered.'
                          : 'This section has $answered answered and ${questions.length - answered} unanswered.\n\n'
                                '${submit ? 'This submits the examination. Counts from earlier sections are unavailable.' : 'This section closes permanently and cannot be reopened. Unused section time may be lost.'}',
                      submit ? 'Submit' : 'Next section',
                    );
                    if (accepted && context.mounted)
                      await flow.finish(submit: submit);
                  }
                : null,
            child: Text(
              state.submitEnabled ? 'Submit examination' : 'Next section',
            ),
          ),
      ],
    );
  }
}

String _clock(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

bool _answered(MockResponse? response) =>
    response != null &&
    (response.selected.isNotEmpty || response.text.isNotEmpty);
String _questionStatus(MockResponse? response) => [
  _answered(response) ? 'answered' : 'unanswered',
  response?.visited == true ? 'visited' : 'not visited',
  if (response?.marked == true) 'marked for review',
].join(', ');

Widget _timerCard(
  BuildContext context,
  String label,
  int seconds,
  bool section,
) {
  final theme = Theme.of(context);
  return Card(
    color: section
        ? theme.colorScheme.secondaryContainer
        : theme.colorScheme.surfaceContainerHighest,
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        children: [
          Text(
            label,
            textAlign: TextAlign.center,
            style: section
                ? TextStyle(color: theme.colorScheme.onSecondaryContainer)
                : null,
          ),
          Text(
            _clock(seconds),
            style: section
                ? theme.textTheme.titleLarge?.copyWith(
                    color: theme.colorScheme.onSecondaryContainer,
                  )
                : theme.textTheme.titleLarge,
          ),
        ],
      ),
    ),
  );
}

class _Answers extends StatefulWidget {
  const _Answers({
    super.key,
    required this.question,
    required this.response,
    required this.language,
    required this.enabled,
    required this.onAnswer,
    required this.numericalDraft,
    required this.onNumericDraft,
    required this.partial,
    required this.onPartial,
  });
  final MockQuestion question;
  final MockResponse? response;
  final String language;
  final bool enabled;
  final List<int>? partial;
  final ValueChanged<Json> onAnswer;
  final String? numericalDraft;
  final ValueChanged<String> onNumericDraft;
  final ValueChanged<List<int>> onPartial;

  @override
  State<_Answers> createState() => _AnswersState();
}

class _AnswersState extends State<_Answers> {
  late final _number = TextEditingController(text: _numberText(widget));
  bool _validNumber = true;
  void _saveNumber() {
    if (!mounted || !widget.enabled) return;
    final item = {'text': _number.text};
    if (!widget.question.accepts(item)) {
      setState(() => _validNumber = false);
      return;
    }
    widget.onAnswer(item);
  }

  String _numberText(_Answers value) =>
      value.numericalDraft ?? value.response?.text ?? '';

  @override
  void didUpdateWidget(_Answers oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_number.text != _numberText(widget) &&
        widget.question.kind == MockQuestionKind.numerical) {
      _number.text = _numberText(widget);
      _validNumber = true;
    }
  }

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  Object? _decode() {
    try {
      return jsonDecode(widget.response?.text ?? '');
    } on FormatException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final question = widget.question;
    final selected = widget.response?.selected ?? const <int>[];
    if (question.kind.selects) {
      final multiple = question.kind == MockQuestionKind.multiple_select;
      if (!multiple) {
        return RadioGroup<int>(
          groupValue: selected.firstOrNull,
          onChanged: (id) {
            if (widget.enabled && id != null)
              widget.onAnswer({
                'selected': [id],
              });
          },
          child: Column(
            children: [
              for (final option in question.options)
                RadioListTile<int>(
                  value: option.id,
                  enabled: widget.enabled,
                  title: RichContent(
                    markup: localized(option.texts, widget.language),
                  ),
                ),
            ],
          ),
        );
      }
      return Column(
        children: [
          for (final option in question.options)
            CheckboxListTile(
              title: RichContent(
                markup: localized(option.texts, widget.language),
              ),
              value: selected.contains(option.id),
              onChanged: widget.enabled
                  ? (checked) => widget.onAnswer({
                      'selected': [
                        for (final candidate in question.options)
                          if (candidate.id == option.id
                              ? checked == true
                              : selected.contains(candidate.id))
                            candidate.id,
                      ],
                    })
                  : null,
            ),
        ],
      );
    }
    if (question.kind == MockQuestionKind.numerical)
      return Column(
        children: [
          TextField(
            controller: _number,
            maxLength: 40,
            enabled: widget.enabled,
            decoration: InputDecoration(
              labelText: 'Numerical answer',
              errorText: _validNumber ? null : 'Enter a finite number.',
            ),
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            onChanged: (value) {
              final valid = question.accepts({'text': value});
              setState(() => _validNumber = valid);
              if (valid) {
                widget.onAnswer({'text': value});
              } else {
                widget.onNumericDraft(value);
              }
            },
            onSubmitted: (_) => _saveNumber(),
          ),
          TextButton(
            onPressed: widget.enabled ? _saveNumber : null,
            child: const Text('Save number'),
          ),
        ],
      );
    if (question.kind == MockQuestionKind.match_following) {
      final decoded = _decode();
      final mapping = decoded is Json ? decoded : <String, Object?>{};
      return Column(
        spacing: 10,
        children: [
          for (final option in question.options) ...[
            RichContent(markup: localized(option.texts, widget.language)),
            DropdownButton<String>(
              isExpanded: true,
              hint: const Text('Choose match'),
              value: mapping['${option.id}'] as String?,
              items: [
                const DropdownMenuItem(value: '', child: Text('Clear match')),
                for (final choice in question.choices)
                  DropdownMenuItem(
                    value: choice.key,
                    enabled:
                        !mapping.values.contains(choice.key) ||
                        mapping['${option.id}'] == choice.key,
                    child: RichContent(
                      markup: localized(choice.texts, widget.language),
                    ),
                  ),
              ],
              onChanged: widget.enabled
                  ? (value) {
                      final updated = {...mapping}..remove('${option.id}');
                      if (value != null && value.isNotEmpty)
                        updated['${option.id}'] = value;
                      widget.onAnswer({
                        'text': updated.isEmpty ? '' : jsonEncode(updated),
                      });
                    }
                  : null,
            ),
          ],
        ],
      );
    }
    final decoded = _decode();
    final order =
        widget.partial ??
        (decoded is List ? decoded.cast<int>() : const <int>[]);
    final options = {
      for (final option in question.options) option.id: option.texts,
    };
    void update(List<int> ids) {
      if (ids.length == options.length) {
        widget.onAnswer({'text': jsonEncode(ids)});
      } else {
        widget.onPartial(ids);
      }
    }

    return Column(
      children: [
        const Text(
          'Select items in the required order. Tap a selected item to remove it.',
        ),
        for (final id in order)
          ListTile(
            title: RichContent(
              markup: localized(options[id]!, widget.language),
            ),
            leading: Text('${order.indexOf(id) + 1}'),
            onTap: widget.enabled
                ? () => update(order.where((value) => value != id).toList())
                : null,
          ),
        for (final id in options.keys.where((id) => !order.contains(id)))
          ListTile(
            title: RichContent(
              markup: localized(options[id]!, widget.language),
            ),
            trailing: const Icon(Icons.add),
            onTap: widget.enabled ? () => update([...order, id]) : null,
          ),
      ],
    );
  }
}

class MockResultPanel extends StatelessWidget {
  const MockResultPanel({
    super.key,
    required this.result,
    this.language = 'en',
  });
  final MockResult result;
  final String language;
  @override
  Widget build(BuildContext context) {
    final summary = result.summary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Text(
          _status(result.status),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        Card(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
                child: Column(
                  children: [
                    const Text('Native score'),
                    Text(
                      '${summary.score} / ${summary.maximum}',
                      style: Theme.of(context).textTheme.displaySmall,
                    ),
                  ],
                ),
              ),
              if (summary.percent case final percent?)
                _metric('Percentage', '${percent.toStringAsFixed(1)}%'),
              _metric('Correct', '${summary.correct}'),
              _metric('Incorrect', '${summary.incorrect}'),
              _metric('Unanswered', '${summary.unanswered}'),
            ],
          ),
        ),
        if (result.sections.isNotEmpty)
          Text(
            'Section performance',
            style: Theme.of(context).textTheme.titleLarge,
          ),
        for (final section in result.sections)
          Card(
            child: ExpansionTile(
              title: Text(section.name),
              subtitle: Text(
                '${section.score} marks · ${section.correct} correct · ${section.incorrect} incorrect · ${section.attempted} of ${section.total} attempted',
              ),
              children: [
                for (final question in section.questions)
                  ListTile(
                    title: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (question.passage.isNotEmpty)
                          RichContent(markup: question.passage),
                        RichContent(
                          markup: localized(question.texts, language),
                        ),
                        Text('Marks ${question.response['marks']}'),
                        for (final option in question.options)
                          Row(
                            children: [
                              if ((question.response['selected'] as List?)
                                      ?.contains(option.id) ==
                                  true)
                                const Icon(
                                  Icons.check_circle_outline,
                                  semanticLabel: 'Your selection',
                                ),
                              if (option.correct == true)
                                const Icon(
                                  Icons.check,
                                  semanticLabel: 'Correct option',
                                ),
                              Expanded(
                                child: RichContent(
                                  markup: localized(option.texts, language),
                                ),
                              ),
                            ],
                          ),
                        if (question.type == 'numerical' ||
                            question.type == 'sequence')
                          Text(
                            'Your answer: ${question.response['text'] ?? ''}',
                          ),
                        if (question.numericMin != null &&
                            question.numericMax != null)
                          Text(
                            'Accepted range: ${question.numericMin} to ${question.numericMax}',
                          ),
                        if (question.solutions case final solutions?)
                          RichContent(markup: localized(solutions, language)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../accounts_contract/accounts_endpoints.dart';
import '../courses_contract/quiz_attempt.dart';
import '../courses_repository/local_quiz_repository.dart';
import 'quiz_draft.dart';

final class QuizAttemptFlow extends ChangeNotifier {
  QuizAttemptFlow(this.repository, this.store, {Duration Function()? elapsed})
    : _scope = repository.session.accountScope,
      _elapsed = elapsed ?? _monotonicClock() {
    repository.session.addListener(_sessionChanged);
  }

  final LocalQuizRepository repository;
  final QuizDraftStore store;
  final int? _scope;
  QuizJournal journal = QuizJournal();
  QuizHistory? history;
  QuizAttempt? current;
  String? notice;
  bool busy = false;
  bool blocked = false;
  bool _loaded = false;
  bool _disposed = false;
  bool _invalidated = false;
  bool _storageHealthy = true;
  bool _attemptNeedsRefresh = false;
  int? _lastRequestedId;
  bool _lastRequestedResultOnly = false;
  Future<void> _saved = Future.value();
  final Duration Function() _elapsed;
  Duration? _timerOrigin;
  int _initialMilliseconds = 0;
  ({int scope, int revision})? _attemptAuthorization;
  ({int scope, int revision})? _historyAuthorization;
  bool get attemptVerified =>
      !repository.production ||
      _attemptAuthorization != null &&
          _attemptAuthorization == repository.session.authorizationContext;
  bool get historyVerified =>
      !repository.production ||
      _historyAuthorization != null &&
          _historyAuthorization == repository.session.authorizationContext;

  bool get authorized =>
      !_disposed &&
      !_invalidated &&
      _scope != null &&
      repository.session.accountScope == _scope &&
      repository.session.authorizationContext != null &&
      repository.isApprovedStudent;
  bool get needsReconciliation =>
      journal.pending != null || blocked || journal.requiresSupport;
  bool get canStart =>
      authorized &&
      !busy &&
      _storageHealthy &&
      !needsReconciliation &&
      historyVerified &&
      history?.canStart == true;
  bool get canEdit =>
      authorized &&
      !busy &&
      _storageHealthy &&
      !needsReconciliation &&
      history != null &&
      historyVerified &&
      attemptVerified &&
      !_attemptNeedsRefresh &&
      current is ActiveQuizAttempt &&
      (current as ActiveQuizAttempt).canSubmit &&
      (!repository.production ||
          history?.interactive == true && history?.activeId == current?.id) &&
      remainingSeconds > 0;

  bool get canFinalizeExpiry =>
      repository.expiryEnabled &&
      authorized &&
      historyVerified &&
      attemptVerified &&
      !_attemptNeedsRefresh &&
      !busy &&
      !needsReconciliation &&
      _storageHealthy &&
      current is ExpiredQuizAttempt &&
      (current as ExpiredQuizAttempt).canExpire &&
      (!repository.production ||
          history?.interactive == true && history?.activeId == current?.id);
  int get remainingSeconds => max(
    0,
    (_initialMilliseconds -
            (_timerOrigin == null
                ? 0
                : (_elapsed() - _timerOrigin!).inMilliseconds) +
            999) ~/
        1000,
  );

  static Duration Function() _monotonicClock() {
    final clock = Stopwatch()..start();
    return () => clock.elapsed;
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void _sessionChanged() {
    if (repository.session.accountScope != _scope && !_invalidated) {
      _invalidated = true;
      history = null;
      current = null;
      final preserve = repository.preservesPending && journal.pending != null;
      journal = QuizJournal();
      if (!preserve && (!repository.production || _loaded)) {
        _save(clear: true).ignore();
      }
    }
    _changed();
  }

  Future<void> _save({bool clear = false}) {
    final payload = clear ? null : journal.encode(quiz: repository.quizId);
    return _saved = _saved
        .then((_) async {
          if (payload == null) {
            await store.clear();
          } else if (!_invalidated) {
            await store.write(payload);
          }
        })
        .then<void>(
          (_) {},
          onError: (Object _, StackTrace _) {
            _storageHealthy = false;
            if (!_invalidated)
              notice =
                  'Quiz draft storage is unavailable. Reopen the quiz to try again.';
            _changed();
          },
        );
  }

  Future<void> _run(Future<void> Function() operation) async {
    if (!authorized || busy) return;
    busy = true;
    _changed();
    try {
      await operation();
    } finally {
      busy = false;
      _changed();
    }
  }

  Future<void> initialize() => _run(() async {
    final listing = repository.production ? repository.history() : null;
    if (!_loaded) {
      try {
        final restored = QuizJournal.decode(
          await store.read(),
          quiz: repository.quizId,
        );
        if (!authorized) return;
        journal = restored;
        _loaded = true;
      } on PlatformException {
        _storageHealthy = false;
      } on MissingPluginException {
        _storageHealthy = false;
      } on FormatException {
        _storageHealthy = false;
      }
      if (!_storageHealthy) {
        if (repository.production) await _history(pending: listing);
        if (!repository.production || history?.interactive == true) {
          notice =
              'The saved quiz state could not be verified. Contact support before starting an attempt.';
        }
        return;
      }
    }
    await _history(pending: listing);
    if ((history != null || repository.academic) && journal.pending != null)
      await _reconcile(readHistory: false);
  });

  Future<void> _history({Future<AccountsResult<QuizHistory>?>? pending}) async {
    final response = await (pending ?? repository.history());
    if (!authorized) return;
    history = response is AccountsSuccess<QuizHistory> ? response.data : null;
    _historyAuthorization = history == null
        ? null
        : repository.session.authorizationContext;
    blocked =
        journal.requiresSupport ||
        history?.reconciliationRequired == true ||
        _requiresVerification(response);
    if (blocked && !journal.requiresSupport && _storageHealthy) {
      journal.requiresSupport = true;
      await _save();
      if (!authorized) return;
    }
    if (response is AccountsSuccess<QuizHistory>) {
      notice = blocked
          ? 'Your quiz status needs verification. Contact support before making changes.'
          : null;
      return;
    }
    if (!_retainDuringRetry(response)) current = null;
    if (repository.production &&
        response?.status == 404 &&
        journal.pending == null) {
      notice = null;
      return;
    }
    await _unavailable(response);
  }

  Future<void> open(int id, {bool resultOnly = false}) async {
    await _run(() async {
      if (repository.production) await _history();
      if (!authorized || !historyVerified) return;
      final listed =
          history?.activeId == id ||
          history?.entries.any((entry) => entry.id == id && entry.terminal) ==
              true;
      if (!listed || blocked || needsReconciliation) return;
      await _attempt(id, resultOnly: resultOnly);
    });
  }

  Future<void> refreshAttempt() async {
    await _run(() async {
      final id = current?.id ?? _lastRequestedId ?? journal.attemptId;
      final terminal =
          current is QuizResult ||
          (current == null &&
              id == _lastRequestedId &&
              _lastRequestedResultOnly);
      if (journal.pending != null) {
        await _reconcile();
      } else if (id != null) {
        if (repository.production) {
          await _history();
          if (!authorized || !historyVerified || blocked) return;
        }
        await _attempt(id, resultOnly: terminal);
      }
    });
  }

  Future<void> _attempt(int id, {bool resultOnly = false}) async {
    _lastRequestedId = id;
    _lastRequestedResultOnly = resultOnly;
    final started = _elapsed();
    final response = await (resultOnly
        ? repository.result(id)
        : repository.attempt(id));
    if (!authorized) return;
    if (response is AccountsSuccess<QuizAttempt>) {
      await _accept(response.data, started);
    } else if (resultOnly && _code(response) == 'RESULT_NOT_AVAILABLE') {
      await _attempt(id);
    } else {
      if (!_retainDuringRetry(response)) current = null;
      _attemptNeedsRefresh = true;
      await _unavailable(response);
    }
  }

  bool _retainDuringRetry(AccountsResult<Object?>? response) =>
      repository.production &&
      !_requiresVerification(response) &&
      (response?.status == 0 ||
          response?.status == 503 ||
          response?.status == 429 ||
          _code(response) == 'QUIZ_BUSY');

  void rememberQuestion(int id, double offset) {
    if (!authorized ||
        current is! ActiveQuizAttempt ||
        !(current as ActiveQuizAttempt).questions.any((q) => q.id == id))
      return;
    journal.questionId = id;
    journal.scrollOffset = offset;
    _save().ignore();
  }

  Future<void> _accept(QuizAttempt attempt, Duration started) async {
    if (!authorized) return;
    final authorization = repository.session.authorizationContext;
    final deadline = switch (attempt) {
      ActiveQuizAttempt(:final deadline) => deadline,
      ExpiredQuizAttempt(:final deadline) => deadline,
      QuizResult() => null,
    };
    if (deadline != null &&
        journal.attemptId == attempt.id &&
        journal.deadline != null &&
        journal.deadline != deadline) {
      current = null;
      blocked = true;
      journal.requiresSupport = true;
      await _save();
      notice = 'The quiz deadline could not be verified. Contact support.';
      return;
    }
    switch (attempt) {
      case ActiveQuizAttempt():
        if (!attempt.canSubmit) {
          current = null;
          notice = 'This quiz attempt is currently unavailable.';
          return;
        }
        journal.validate(attempt, production: repository.production);
        final previous = current;
        final previousRemaining =
            previous is ActiveQuizAttempt && previous.id == attempt.id
            ? max(
                0,
                _initialMilliseconds -
                    (_elapsed() - _timerOrigin!).inMilliseconds,
              )
            : attempt.remainingSeconds * 1000;
        final received = min(
          attempt.remainingSeconds * 1000,
          attempt.deadline.difference(attempt.serverNow).inMilliseconds,
        );
        _initialMilliseconds = min(
          previousRemaining,
          received - (_elapsed() - started).inMilliseconds,
        );
        _timerOrigin = _elapsed();
        if (journal.pending?.kind == QuizOperationKind.start) {
          journal.pending = null;
          journal.usedBeforeStart = null;
          journal.priorAttemptIds.clear();
        }
        await _save();
      case QuizResult():
        if (repository.production &&
            (journal.attemptId == attempt.id ||
                journal.pending?.kind == QuizOperationKind.start ||
                (current?.id == attempt.id && current is! QuizResult))) {
          repository.markLearningChanged();
        }
        if (journal.attemptId == attempt.id ||
            journal.pending?.kind == QuizOperationKind.start) {
          journal = QuizJournal();
          await _save(clear: true);
        }
      case ExpiredQuizAttempt():
        _initialMilliseconds = 0;
        _timerOrigin = null;
        if (journal.pending?.kind == QuizOperationKind.start) {
          // The owned expired attempt confirms that the start was committed.
          // Native finalization remains a separate, authorized operation.
          journal.attemptId = attempt.id;
          journal.deadline = attempt.deadline;
          journal.pending = null;
          journal.usedBeforeStart = null;
          journal.priorAttemptIds.clear();
          await _save();
        }
    }
    if (authorized &&
        (!repository.production ||
            authorization == repository.session.authorizationContext)) {
      current = attempt;
      _attemptNeedsRefresh = false;
      _attemptAuthorization = authorization;
      if (!blocked && _storageHealthy) notice = null;
    }
  }

  void answer(QuizQuestion question, Object? value) {
    if (!canEdit ||
        !(current as ActiveQuizAttempt).questions.contains(question) ||
        quizAnswerState(question, value) == QuizAnswerState.invalid)
      return;
    if (value == null) {
      journal.answers.remove(question.id);
    } else {
      journal.answers[question.id] = value;
    }
    _save().ignore();
    _changed();
  }

  void markForReview(int questionId) {
    if (!canEdit) return;
    if (!journal.review.remove(questionId)) journal.review.add(questionId);
    _save().ignore();
    _changed();
  }

  Future<void> start() async {
    if (!canStart) return;
    await _run(() async {
      await _history();
      if (!authorized ||
          blocked ||
          history?.canStart != true ||
          journal.pending != null)
        return;
      final operation = (
        kind: QuizOperationKind.start,
        key: newQuizRequestId(),
        attemptId: null,
      );
      journal = QuizJournal()
        ..pending = operation
        ..usedBeforeStart = history!.used
        ..priorAttemptIds.addAll(history!.entries.map((entry) => entry.id));
      await _save();
      if (!_storageHealthy || !authorized) return;
      final started = _elapsed();
      final response = await repository.start(operation.key);
      if (!authorized) return;
      if (response is AccountsSuccess<QuizAttempt>) {
        await _accept(response.data, started);
        await _history();
        return;
      }
      await _afterMutationFailure(response);
    });
  }

  Future<void> submit() async {
    final attempt = current;
    if (!canEdit || attempt is! ActiveQuizAttempt) return;
    try {
      quizSubmission(attempt, journal.answers);
    } on FormatException {
      notice =
          'Answer required questions and complete or clear partial answers before submitting.';
      _changed();
      return;
    }
    await _run(() async {
      final operation = (
        kind: QuizOperationKind.submit,
        key: newQuizRequestId(),
        attemptId: attempt.id,
      );
      journal.pending = operation;
      journal.submissionPayload = jsonEncode(
        quizSubmitPayload(attempt, operation.key, journal.answers),
      );
      await _save();
      if (!_storageHealthy || !authorized) return;
      if (remainingSeconds == 0) {
        journal.pending = null;
        journal.submissionPayload = null;
        await _save();
        await _attempt(attempt.id);
        return;
      }
      final response = await repository.submit(
        attempt,
        operation.key,
        journal.answers,
        savedPayload: journal.submissionPayload,
      );
      if (!authorized) return;
      if (response is AccountsSuccess<QuizResult>) {
        await _accept(response.data, _elapsed());
        if (!repository.production) repository.markLearningChanged();
        await _history();
        return;
      }
      await _afterMutationFailure(response);
    });
  }

  /// A verified expired state is required before an explicitly enabled write.
  Future<void> expireForDevelopment() async {
    final attempt = current;
    if (!canFinalizeExpiry || attempt is! ExpiredQuizAttempt) return;
    await _run(() async {
      final operation = (
        kind: QuizOperationKind.expire,
        key: newQuizRequestId(),
        attemptId: attempt.id,
      );
      journal.attemptId = attempt.id;
      journal.deadline ??= attempt.deadline;
      journal.pending = operation;
      await _save();
      if (!_storageHealthy || !authorized) return;
      final response = await repository.expireDevelopment(
        attempt,
        operation.key,
      );
      if (!authorized) return;
      if (response is AccountsSuccess<QuizResult>) {
        await _accept(response.data, _elapsed());
        if (!repository.production) repository.markLearningChanged();
        await _history();
      } else {
        await _afterMutationFailure(response);
      }
    });
  }

  Future<void> _afterMutationFailure(AccountsResult<Object?>? response) async {
    if (response is AccountsMutationNotDispatched<Object?>) {
      journal.pending = null;
      journal.submissionPayload = null;
      journal.usedBeforeStart = null;
      journal.priorAttemptIds.clear();
      await _save();
      if (repository.production) {
        final id = current?.id;
        current = null;
        await _history();
        if (id != null && history?.activeId == id && !blocked)
          await _attempt(id);
      }
      notice = 'This quiz action is currently unavailable.';
      return;
    }
    final code = _code(response);
    final noWrite = switch ((response?.status, code)) {
      (400, 'INVALID_REQUEST') ||
      (422, 'INVALID_ANSWERS') ||
      (409, 'ATTEMPT_LIMIT_REACHED') ||
      (409, 'ATTEMPT_EXPIRED') ||
      (409, 'QUIZ_ACTIVE_ATTEMPT') => true,
      (409, 'QUIZ_BUSY') when repository.production => true,
      (409, 'ATTEMPT_NOT_EXPIRED') => true,
      _ => false,
    };
    if (noWrite) {
      final attemptId = journal.pending?.attemptId;
      journal.pending = null;
      journal.submissionPayload = null;
      await _save();
      await _history();
      if (authorized && attemptId != null) {
        if (code == 'ATTEMPT_EXPIRED') _initialMilliseconds = 0;
        if (code == 'ATTEMPT_EXPIRED' || code == 'ATTEMPT_NOT_EXPIRED') {
          await _attempt(attemptId);
        }
      }
      if (code == 'INVALID_ANSWERS' || code == 'INVALID_REQUEST') {
        notice =
            'Your answers could not be accepted. Review them before trying again.';
      }
      return;
    }
    if (response?.status == 409 && code == 'ATTEMPT_FINALIZED') {
      final id = journal.pending?.attemptId;
      if (id != null) {
        final finalized = await repository.result(id);
        if (!authorized) return;
        if (finalized is AccountsSuccess<QuizResult>) {
          await _accept(finalized.data, _elapsed());
          if (!repository.production) repository.markLearningChanged();
          await _history();
          return;
        }
      }
    }
    if (_requiresVerification(response)) {
      blocked = true;
      journal.requiresSupport = true;
      await _save();
    }
    await _reconcile(stopWrites: blocked);
  }

  Future<void> _reconcile({
    bool stopWrites = false,
    bool readHistory = true,
  }) async {
    final operation = journal.pending;
    if (operation == null) return;
    if (readHistory) await _history();
    if (!authorized) return;
    blocked = blocked || stopWrites;
    if (history != null && !blocked) {
      if (operation.attemptId case final id?) {
        final response = await repository.result(id);
        if (!authorized) return;
        if (response is AccountsSuccess<QuizResult>) {
          await _accept(response.data, _elapsed());
          if (!repository.production) repository.markLearningChanged();
          return;
        }
        await _attempt(id);
      } else if (history?.activeId case final id?) {
        if (!repository.production ||
            (history!.used == (journal.usedBeforeStart ?? -2) + 1 &&
                journal.priorAttemptIds.length == journal.usedBeforeStart &&
                !journal.priorAttemptIds.contains(id))) {
          await _attempt(id);
        }
      } else if (history!.used == (journal.usedBeforeStart ?? -2) + 1 &&
          journal.priorAttemptIds.length == journal.usedBeforeStart) {
        final newResults = history!.entries
            .where(
              (entry) =>
                  entry.terminal && !journal.priorAttemptIds.contains(entry.id),
            )
            .toList();
        if (newResults.length == 1) {
          await _attempt(newResults.single.id, resultOnly: true);
        }
      }
    }
    if (repository.academic && journal.pending != null && !blocked) {
      final reviewed = await repository.reviewHistory();
      if (!authorized) return;
      if (reviewed is AccountsSuccess<QuizReviewHistory>) {
        final matches = reviewed.data.entries.where((entry) {
          final id = entry.result.id;
          return operation.attemptId == id ||
              operation.kind == QuizOperationKind.start &&
                  reviewed.data.used == (journal.usedBeforeStart ?? -2) + 1 &&
                  journal.priorAttemptIds.length == journal.usedBeforeStart &&
                  !journal.priorAttemptIds.contains(id);
        }).toList();
        if (matches.length == 1) {
          await _accept(matches.single.result, _elapsed());
          if (!repository.production) repository.markLearningChanged();
          return;
        }
      }
    }
    if (journal.pending != null) {
      notice = blocked
          ? 'Your quiz status needs verification. Contact support before making changes.'
          : 'We could not confirm your quiz status. Check status before taking another action.';
    }
  }

  Future<void> _unavailable(AccountsResult<Object?>? result) async {
    final code = _code(result);
    if (result?.status == 403 || code == 'SESSION_REVOKED') {
      current = null;
      if (!repository.production &&
          (!repository.academic || journal.pending == null)) {
        journal = QuizJournal();
        await _save(clear: true);
      }
    }
    if (_requiresVerification(result)) {
      blocked = true;
      journal.requiresSupport = true;
      if (_storageHealthy) await _save();
    }
    notice = switch ((result?.status, code)) {
      (403, 'CONTENT_LOCKED') => 'This quiz is locked.',
      (401 || 403, _) => 'Quiz access is unavailable for this account.',
      (404, _) => 'This quiz attempt is unavailable.',
      (_, 'QUIZ_RECONCILIATION_REQUIRED') =>
        'Your quiz status needs verification. Contact support before making changes.',
      _ =>
        'Quiz attempts are currently unavailable. Check status to try again.',
    };
  }

  static String? _code(AccountsResult<Object?>? result) =>
      result is AccountsApiFailure<Object?> ? result.wireCode : null;

  static bool _requiresVerification(AccountsResult<Object?>? result) => const {
    'QUIZ_RECONCILIATION_REQUIRED',
    'COURSE_RECONCILIATION_REQUIRED',
  }.contains(_code(result));

  @override
  void dispose() {
    _disposed = true;
    repository.session.removeListener(_sessionChanged);
    super.dispose();
  }
}

import 'dart:math';

import 'quiz_overview.dart';

part 'quiz_review.dart';

typedef QuizOption = ({String id, String text});
typedef QuizQuestion = ({
  int id,
  QuizQuestionKind kind,
  String title,
  String description,
  String instruction,
  List<QuizOption> options,
  List<QuizOption> left,
});

const quizAttemptCount = 3;
const quizQuestionCount = 5;
const _quizMatchingSizes = {3, 4};
const quizDurationSeconds = 300;
final quizRequestIdPattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);
final _optionId = RegExp(r'^[0-9a-f]{64}$');

String newQuizRequestId() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

T _field<T>(Map<String, Object?> data, String key) {
  final value = data[key];
  if (!data.containsKey(key) || value is! T) throw const FormatException();
  return value;
}

Map<String, Object?> _object(Object? value) =>
    value is Map<String, Object?> ? value : throw const FormatException();

int _integer(Map<String, Object?> data, String key, int min, [int? max]) {
  final value = _field<int>(data, key);
  if (value < min || (max != null && value > max))
    throw const FormatException();
  return value;
}

num _number(Map<String, Object?> data, String key, num max) {
  final value = _field<num>(data, key);
  if (!value.isFinite || value < 0 || value > max)
    throw const FormatException();
  return value;
}

DateTime _utc(Map<String, Object?> data, String key) {
  final source = _field<String>(data, key);
  final date = DateTime.tryParse(source);
  if (date == null || !date.isUtc) throw const FormatException();
  return date;
}

void _requireHiddenAnswers(Map<String, Object?> data) {
  if (_field<bool>(data, 'answer_reveal')) throw const FormatException();
}

sealed class QuizAttempt {
  const QuizAttempt(this.id);
  final int id;

  static QuizAttempt parse(
    Map<String, Object?> data, {
    int timeLimitSeconds = quizDurationSeconds,
    num totalMarks = 5,
  }) {
    _requireHiddenAnswers(data);
    final id = _integer(data, 'attempt_id', 1);
    switch (_field<String>(data, 'status')) {
      case 'attempt_started':
        final serverNow = _utc(data, 'server_now');
        final deadline = _utc(data, 'deadline');
        final remaining = _integer(
          data,
          'remaining_seconds',
          0,
          timeLimitSeconds,
        );
        final questions = _field<List<Object?>>(
          data,
          'questions',
        ).map(_parseQuestion).toList(growable: false);
        if (questions.length != quizQuestionCount ||
            questions.map((q) => q.id).toSet().length != quizQuestionCount ||
            !_field<bool>(data, 'can_submit') ||
            _field<bool>(data, 'can_expire'))
          throw const FormatException();
        return ActiveQuizAttempt(id, serverNow, deadline, remaining, questions);
      case 'expired_pending':
        if (_integer(data, 'remaining_seconds', 0, 0) != 0 ||
            _field<bool>(data, 'can_submit') ||
            !_field<bool>(data, 'can_expire'))
          throw const FormatException();
        return ExpiredQuizAttempt(id);
      case 'attempt_ended':
      case 'attempt_timeout':
        return QuizResult.parse(data, totalMarks: totalMarks);
      default:
        throw const FormatException();
    }
  }
}

final class ActiveQuizAttempt extends QuizAttempt {
  const ActiveQuizAttempt(
    super.id,
    this.serverNow,
    this.deadline,
    this.remainingSeconds,
    this.questions,
  );
  final DateTime serverNow;
  final DateTime deadline;
  final int remainingSeconds;
  final List<QuizQuestion> questions;
}

final class ExpiredQuizAttempt extends QuizAttempt {
  const ExpiredQuizAttempt(super.id);
}

final class QuizResult extends QuizAttempt {
  const QuizResult._(
    super.id,
    this.outcome,
    this.earned,
    this.total,
    this.percent,
    this.answered,
    this.questionCount,
    this.duration,
  );
  final String? outcome;
  final num earned, total, percent;
  final int answered, questionCount, duration;

  static QuizResult parse(Map<String, Object?> data, {num totalMarks = 5}) {
    _requireHiddenAnswers(data);
    return _parse(data, totalMarks: totalMarks);
  }

  static QuizResult _parse(
    Map<String, Object?> data, {
    required num totalMarks,
  }) {
    final status = _field<String>(data, 'status');
    final outcome = _field<String?>(data, 'result');
    if (!(status == 'attempt_ended' &&
            (outcome == 'pass' || outcome == 'fail') ||
        status == 'attempt_timeout' && outcome == null))
      throw const FormatException();
    final total = _number(data, 'total_marks', totalMarks);
    final count = _integer(
      data,
      'total_questions',
      quizQuestionCount,
      quizQuestionCount,
    );
    final earned = _number(data, 'earned_marks', total);
    final percent = _number(data, 'percent', 100);
    final answered = _integer(data, 'answered', 0, count);
    if (total <= 0 ||
        total != totalMarks ||
        (outcome == null && (earned != 0 || answered != 0 || percent != 0))) {
      throw const FormatException();
    }
    _utc(data, 'started_at');
    _utc(data, 'ended_at');
    _utc(data, 'deadline');
    return QuizResult._(
      _integer(data, 'attempt_id', 1),
      outcome,
      earned,
      total,
      percent,
      answered,
      count,
      _integer(data, 'duration_seconds', 0),
    );
  }
}

final class QuizHistory {
  const QuizHistory._(
    this.used,
    this.remaining,
    this.activeId,
    this.canStart,
    this.reconciliationRequired,
    this.entries,
  );
  final int used, remaining;
  final int? activeId;
  final bool canStart, reconciliationRequired;
  final List<QuizHistoryEntry> entries;

  static QuizHistory parse(
    Map<String, Object?> data, {
    int quizId = 26553,
    int courseId = 26551,
  }) {
    _requireHiddenAnswers(data);
    if (_integer(data, 'quiz_id', 1) != quizId ||
        _integer(data, 'course_id', 1) != courseId)
      throw const FormatException();
    final used = _integer(data, 'attempts_used', 0, quizAttemptCount);
    final remaining = _integer(data, 'attempts_remaining', 0, quizAttemptCount);
    final active = _field<int?>(data, 'active_attempt_id');
    final canStart = _field<bool>(data, 'can_start');
    final reconciliation = _field<bool>(data, 'reconciliation_required');
    final entries = _field<List<Object?>>(data, 'attempt_history')
        .map((raw) {
          final row = _object(raw);
          if (row['answer_reveal'] == true) throw const FormatException();
          final status = _field<String>(row, 'status');
          if (!const {
            'attempt_started',
            'expired_pending',
            'attempt_ended',
            'attempt_timeout',
          }.contains(status))
            throw const FormatException();
          final outcome = row['result'];
          if (outcome != null && outcome != 'pass' && outcome != 'fail') {
            throw const FormatException();
          }
          return QuizHistoryEntry(
            _integer(row, 'attempt_id', 1),
            status,
            outcome as String?,
            row.containsKey('percent') && row['percent'] != null
                ? _number(row, 'percent', 100)
                : null,
          );
        })
        .toList(growable: false);
    if (used + remaining != quizAttemptCount ||
        (active != null && (active < 1 || used == 0)) ||
        entries.map((row) => row.id).toSet().length != entries.length ||
        entries.length > used)
      throw const FormatException();
    return QuizHistory._(
      used,
      remaining,
      active,
      canStart && active == null && remaining > 0 && !reconciliation,
      reconciliation,
      entries,
    );
  }
}

final class QuizHistoryEntry {
  const QuizHistoryEntry(this.id, this.status, this.outcome, this.percent);
  final int id;
  final String status;
  final String? outcome;
  final num? percent;
  bool get terminal => status == 'attempt_ended' || status == 'attempt_timeout';
}

QuizQuestion _parseQuestion(Object? raw) {
  final data = _object(raw);
  final kind = switch (_field<String>(data, 'type')) {
    'single_choice' => QuizQuestionKind.singleChoice,
    'multiple_choice' => QuizQuestionKind.multipleChoice,
    'matching' => QuizQuestionKind.matching,
    'ordering' => QuizQuestionKind.ordering,
    _ => throw const FormatException(),
  };
  List<QuizOption> options(String key) {
    final values = _field<List<Object?>>(data, key)
        .map((raw) {
          final option = _object(raw);
          final id = _field<String>(option, 'id');
          if (!_optionId.hasMatch(id)) throw const FormatException();
          return (id: id, text: _field<String>(option, 'text'));
        })
        .toList(growable: false);
    if (values.length < 2 ||
        values.map((item) => item.id).toSet().length != values.length) {
      throw const FormatException();
    }
    return values;
  }

  if (_field<bool>(data, 'required')) throw const FormatException();
  final matching = kind == QuizQuestionKind.matching;
  final left = matching ? options('left') : const <QuizOption>[];
  final choices = options(matching ? 'right' : 'options');
  if (matching &&
          (!_quizMatchingSizes.contains(left.length) ||
              choices.length != left.length ||
              left.any(
                (item) => choices.any((right) => right.id == item.id),
              )) ||
      kind == QuizQuestionKind.ordering && choices.length != 4) {
    throw const FormatException();
  }
  return (
    id: _integer(data, 'question_id', 1),
    kind: kind,
    title: _field<String>(data, 'title'),
    description: _field<String>(data, 'description'),
    instruction: _field<String>(data, 'instruction'),
    options: choices,
    left: left,
  );
}

enum QuizAnswerState { unanswered, partial, complete, invalid }

QuizAnswerState quizAnswerState(QuizQuestion question, Object? answer) {
  if (answer == null) return QuizAnswerState.unanswered;
  final allowed = question.options.map((option) => option.id).toSet();
  if (question.kind == QuizQuestionKind.matching) {
    if (answer is! Map<String, String> ||
        answer.isEmpty ||
        !question.left
            .map((option) => option.id)
            .toSet()
            .containsAll(answer.keys) ||
        !allowed.containsAll(answer.values) ||
        answer.values.toSet().length != answer.length)
      return QuizAnswerState.invalid;
    return answer.length == question.left.length
        ? QuizAnswerState.complete
        : QuizAnswerState.partial;
  }
  if (answer is! List<String> ||
      answer.isEmpty ||
      !allowed.containsAll(answer) ||
      answer.toSet().length != answer.length ||
      question.kind == QuizQuestionKind.singleChoice && answer.length != 1) {
    return QuizAnswerState.invalid;
  }
  return question.kind == QuizQuestionKind.ordering &&
          answer.length != allowed.length
      ? QuizAnswerState.partial
      : QuizAnswerState.complete;
}

List<Map<String, Object?>> quizSubmission(
  ActiveQuizAttempt attempt,
  Map<int, Object> draft,
) => [
  for (final question in attempt.questions)
    {
      'question_id': question.id,
      'answer': switch (quizAnswerState(question, draft[question.id])) {
        QuizAnswerState.unanswered => null,
        QuizAnswerState.complete
            when question.kind == QuizQuestionKind.matching =>
          [
            for (final entry
                in (draft[question.id]! as Map<String, String>).entries)
              {'left_id': entry.key, 'right_id': entry.value},
          ],
        QuizAnswerState.complete => draft[question.id],
        _ => throw const FormatException('Incomplete quiz response'),
      },
    },
];

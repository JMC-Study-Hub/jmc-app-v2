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
  bool required,
});

const quizAttemptCount = 3;
const quizQuestionCount = 5;
const _quizMatchingSizes = {3, 4};
const quizDurationSeconds = 300;
const _nativeQuestionLimit = 50;
const _nativeOptionLimit = 12;
const _nativeAttemptLimit = 100;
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
    num? totalMarks = 5,
    int? questionCount,
    bool production = false,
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
          timeLimitSeconds + (production ? 3 : 0),
        );
        final canSubmit = _field<bool>(data, 'can_submit');
        final timerVisible = production
            ? _field<bool>(data, 'timer_visible')
            : true;
        final questions =
            production && !canSubmit && !data.containsKey('questions')
            ? const <QuizQuestion>[]
            : List<QuizQuestion>.unmodifiable(
                _field<List<Object?>>(
                  data,
                  'questions',
                ).map((raw) => _parseQuestion(raw, production: production)),
              );
        if ((!production && questions.length != quizQuestionCount) ||
            (production &&
                (questions.length > _nativeQuestionLimit ||
                    ((canSubmit || questions.isNotEmpty) &&
                        questions.length != questionCount) ||
                    (canSubmit &&
                        (remaining == 0 ||
                            remaining !=
                                deadline.difference(serverNow).inSeconds)))) ||
            questions.map((q) => q.id).toSet().length != questions.length ||
            (!production && !canSubmit) ||
            _field<bool>(data, 'can_expire'))
          throw const FormatException();
        return ActiveQuizAttempt(
          id,
          serverNow,
          deadline,
          remaining,
          canSubmit ? questions : const [],
          timerVisible: timerVisible,
          canSubmit: canSubmit,
        );
      case 'expired_pending':
        final canExpire = _field<bool>(data, 'can_expire');
        DateTime? deadline;
        if (production) {
          _field<bool>(data, 'timer_visible');
          deadline = _utc(data, 'deadline');
          if (_utc(data, 'server_now').isBefore(deadline)) {
            throw const FormatException();
          }
        }
        if (_integer(data, 'remaining_seconds', 0, 0) != 0 ||
            _field<bool>(data, 'can_submit') ||
            (!production && !canExpire))
          throw const FormatException();
        return ExpiredQuizAttempt(id, canExpire: canExpire, deadline: deadline);
      case 'attempt_ended':
      case 'attempt_timeout':
      case 'review_required':
        return QuizResult.parse(
          data,
          totalMarks: totalMarks,
          production: production,
        );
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
    this.questions, {
    this.timerVisible = true,
    this.canSubmit = true,
  });
  final DateTime serverNow;
  final DateTime deadline;
  final int remainingSeconds;
  final List<QuizQuestion> questions;
  final bool timerVisible, canSubmit;
}

final class ExpiredQuizAttempt extends QuizAttempt {
  const ExpiredQuizAttempt(super.id, {this.canExpire = true, this.deadline});
  final bool canExpire;
  final DateTime? deadline;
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
    this.status,
  );
  final String? outcome;
  final num earned, total, percent;
  final int answered, questionCount, duration;
  final String status;

  static QuizResult parse(
    Map<String, Object?> data, {
    num? totalMarks = 5,
    bool production = false,
  }) {
    _requireHiddenAnswers(data);
    return _parse(data, totalMarks: totalMarks, production: production);
  }

  static QuizResult _parse(
    Map<String, Object?> data, {
    required num? totalMarks,
    bool production = false,
  }) {
    final status = _field<String>(data, 'status');
    final outcome = _field<String?>(data, 'result');
    if (!(status == 'attempt_ended' &&
            (outcome == 'pass' ||
                outcome == 'fail' ||
                production && outcome == 'pending') ||
        status == 'attempt_timeout' && outcome == null ||
        production && status == 'review_required' && outcome == null))
      throw const FormatException();
    final total = _number(
      data,
      'total_marks',
      production ? double.maxFinite : totalMarks!,
    );
    final count = _integer(
      data,
      'total_questions',
      production ? 1 : quizQuestionCount,
      production ? null : quizQuestionCount,
    );
    final earned = _number(data, 'earned_marks', total);
    final percent = _number(data, 'percent', 100);
    final answered = _integer(data, 'answered', 0, count);
    if (!production &&
        (total <= 0 ||
            total != totalMarks ||
            (outcome == null &&
                (earned != 0 || answered != 0 || percent != 0)))) {
      throw const FormatException();
    }
    _utc(data, 'started_at');
    _utc(data, 'ended_at');
    if (!production || _field<String?>(data, 'deadline') != null)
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
      status,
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
    this.nativeSettings,
    this.interactive,
  );
  final int used, remaining;
  final int? activeId;
  final bool canStart, reconciliationRequired;
  final List<QuizHistoryEntry> entries;
  final ({int questionCount, int timeLimitSeconds, bool timerVisible})?
  nativeSettings;
  final bool interactive;

  static QuizHistory parse(
    Map<String, Object?> data, {
    int quizId = 26553,
    int courseId = 26551,
    bool production = false,
  }) {
    _requireHiddenAnswers(data);
    if (_integer(data, 'quiz_id', 1) != quizId ||
        _integer(data, 'course_id', 1) != courseId)
      throw const FormatException();
    final bound = production ? _nativeAttemptLimit : quizAttemptCount;
    final used = _integer(data, 'attempts_used', 0, bound);
    final remaining = _integer(data, 'attempts_remaining', 0, bound);
    final interactive = production
        ? switch (_field<String>(data, 'mode')) {
            'attempt_api' => true,
            'read_only' => false,
            _ => throw const FormatException(),
          }
        : true;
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
              }.contains(status) &&
              !(production && status == 'review_required'))
            throw const FormatException();
          final outcome = row['result'];
          if (outcome != null &&
              outcome != 'pass' &&
              outcome != 'fail' &&
              !(production && outcome == 'pending')) {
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
    var limit = quizAttemptCount;
    ({int questionCount, int timeLimitSeconds, bool timerVisible})? native;
    if (production) {
      final settings = _object(data['settings']);
      _requireHiddenAnswers(settings);
      final count = _integer(
        settings,
        'question_count',
        1,
        _nativeQuestionLimit,
      );
      limit = _integer(settings, 'attempt_limit', 1, _nativeAttemptLimit);
      if (_number(settings, 'total_marks', 9999999.99) <= 0 ||
          !const {
            'sorting',
            'asc',
            'desc',
            'rand',
          }.contains(settings['question_order']) ||
          _field<bool>(data, 'can_submit') ||
          _field<bool>(data, 'active_attempt_exists') != (active != null) ||
          entries.length != used ||
          entries
              .where((entry) => !entry.terminal)
              .map((entry) => entry.id)
              .toSet()
              .difference({if (active != null) active})
              .isNotEmpty ||
          (active != null &&
              !entries.any((entry) => entry.id == active && !entry.terminal))) {
        throw const FormatException();
      }
      _integer(settings, 'passing_grade', 1, 100);
      _integer(settings, 'max_questions', 0, 10000);
      _field<bool>(settings, 'pass_required');
      final types = _object(data['question_types']);
      var represented = 0;
      for (final type in types.keys) {
        if (!const {
          'single_choice',
          'multiple_choice',
          'matching',
          'ordering',
        }.contains(type)) {
          throw const FormatException();
        }
        represented += _integer(types, type, 1, count);
      }
      if (represented != count) throw const FormatException();
      native = (
        questionCount: count,
        timeLimitSeconds: _integer(settings, 'time_limit_seconds', 1, 604800),
        timerVisible: _field<bool>(settings, 'timer_visible'),
      );
    }
    if (remaining != (used >= limit ? 0 : limit - used) ||
        (!production && used > limit) ||
        (active != null && (active < 1 || used == 0)) ||
        entries.map((row) => row.id).toSet().length != entries.length ||
        entries.length > used)
      throw const FormatException();
    return QuizHistory._(
      used,
      remaining,
      active,
      interactive &&
          canStart &&
          active == null &&
          remaining > 0 &&
          !reconciliation,
      reconciliation,
      entries,
      native,
      interactive,
    );
  }
}

final class QuizHistoryEntry {
  const QuizHistoryEntry(this.id, this.status, this.outcome, this.percent);
  final int id;
  final String status;
  final String? outcome;
  final num? percent;
  bool get terminal =>
      status == 'attempt_ended' ||
      status == 'attempt_timeout' ||
      status == 'review_required';
}

QuizQuestion _parseQuestion(Object? raw, {required bool production}) {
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
        (production && values.length > _nativeOptionLimit) ||
        values.map((item) => item.id).toSet().length != values.length) {
      throw const FormatException();
    }
    return values;
  }

  final required = _field<bool>(data, 'required');
  if (!production && required) throw const FormatException();
  if (production &&
      const {
        'correct_answer',
        'earned_marks',
        'awarded_marks',
        'explanation',
        'is_correct',
      }.any(data.containsKey)) {
    throw const FormatException();
  }
  final matching = kind == QuizQuestionKind.matching;
  final left = matching ? options('left') : const <QuizOption>[];
  final choices = options(matching ? 'right' : 'options');
  if (matching &&
          ((!production && !_quizMatchingSizes.contains(left.length)) ||
              choices.length != left.length ||
              left.any(
                (item) => choices.any((right) => right.id == item.id),
              )) ||
      !production && kind == QuizQuestionKind.ordering && choices.length != 4) {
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
    required: required,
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
        QuizAnswerState.unanswered when !question.required => null,
        QuizAnswerState.complete
            when question.kind == QuizQuestionKind.matching =>
          [
            for (final entry
                in (draft[question.id]! as Map<String, String>).entries)
              {'left_id': entry.key, 'right_id': entry.value},
          ],
        QuizAnswerState.complete => List<String>.of(
          draft[question.id]! as List<String>,
        ),
        _ => throw const FormatException('Incomplete quiz response'),
      },
    },
];

Map<String, Object?> quizSubmitPayload(
  ActiveQuizAttempt attempt,
  String requestId,
  Map<int, Object> answers,
) {
  if (!quizRequestIdPattern.hasMatch(requestId)) throw const FormatException();
  return {'request_id': requestId, 'answers': quizSubmission(attempt, answers)};
}

List<Object> quizSnapshot(ActiveQuizAttempt attempt) => [
  for (final question in attempt.questions)
    [
      question.id,
      question.kind.name,
      question.required,
      question.left.map((option) => option.id).toList(),
      question.options.map((option) => option.id).toList(),
    ],
];

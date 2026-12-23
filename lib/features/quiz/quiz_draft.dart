import 'dart:convert';

import 'package:flutter/services.dart';

import '../courses_contract/quiz_attempt.dart';
import '../courses_repository/local_quiz_repository.dart';

abstract interface class QuizDraftStore {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> clear();
}

final class AndroidQuizDraftStore implements QuizDraftStore {
  const AndroidQuizDraftStore({
    this.readinessFixture = false,
    this.student = 8988,
    this.quiz = localQuizId,
    this.production = false,
  });
  final int student, quiz;
  final bool readinessFixture;
  final bool production;
  static const _channel = MethodChannel('jmc/secure_session');
  Map<String, Object> get _scope => {
    'student': student,
    'quiz': quiz,
    if (readinessFixture) 'readinessFixture': true,
    if (production) 'environment': 'productionQuiz',
  };

  @override
  Future<String?> read() => _channel.invokeMethod('quizRead', _scope);
  @override
  Future<void> write(String value) =>
      _channel.invokeMethod('quizWrite', {..._scope, 'payload': value});
  @override
  Future<void> clear() => _channel.invokeMethod('quizRemove', _scope);
}

enum QuizOperationKind { start, submit, expire }

typedef QuizOperation = ({QuizOperationKind kind, String key, int? attemptId});

final class QuizJournal {
  QuizJournal();
  int? attemptId;
  DateTime? deadline;
  int? usedBeforeStart;
  final priorAttemptIds = <int>{};
  QuizOperation? pending;
  String? submissionPayload;
  String? snapshot;
  int? questionId;
  double scrollOffset = 0;
  bool requiresSupport = false;
  final answers = <int, Object>{};
  final review = <int>{};

  String encode({int quiz = localQuizId}) => jsonEncode({
    'version': 2,
    'quiz': quiz,
    'attempt': attemptId,
    'deadline': deadline?.toIso8601String(),
    'used_before_start': usedBeforeStart,
    'prior_attempts': priorAttemptIds.toList(),
    'requires_support': requiresSupport,
    'snapshot': snapshot,
    'question': questionId,
    'scroll': scrollOffset,
    'submission_payload': submissionPayload,
    'answers': {
      for (final entry in answers.entries) '${entry.key}': entry.value,
    },
    'review': review.toList(),
    'operation': switch (pending) {
      final operation? => {
        'kind': operation.kind.name,
        'key': operation.key,
        'attempt': operation.attemptId,
      },
      null => null,
    },
  });

  static QuizJournal decode(String? raw, {int quiz = localQuizId}) {
    final result = QuizJournal();
    if (raw == null) return result;
    final data = jsonDecode(raw);
    if (data is! Map<String, Object?> ||
        (data['version'] != 1 && data['version'] != 2) ||
        data['quiz'] != quiz ||
        data['answers'] is! Map<String, Object?> ||
        data['review'] is! List<Object?>) {
      throw const FormatException();
    }
    final id = data['attempt'];
    if (id != null && (id is! int || id < 1)) throw const FormatException();
    result.attemptId = id as int?;
    if (data['question'] case final int question when question > 0) {
      result.questionId = question;
    }
    if (data['scroll'] case final num offset
        when offset.isFinite && offset >= 0) {
      result.scrollOffset = offset.toDouble();
    }
    result.requiresSupport = data['requires_support'] == true;
    if (data['used_before_start'] case final int used
        when used >= 0 && used < 100) {
      result.usedBeforeStart = used;
    }
    if (data['prior_attempts'] case final List<Object?> prior) {
      result.priorAttemptIds.addAll(prior.whereType<int>());
    }
    final deadline = data['deadline'];
    if (deadline is String) {
      result.deadline = DateTime.tryParse(deadline);
      if (result.deadline?.isUtc != true) throw const FormatException();
    }
    for (final entry in (data['answers']! as Map<String, Object?>).entries) {
      final questionId = int.tryParse(entry.key);
      final value = entry.value;
      if (questionId == null || questionId < 1) throw const FormatException();
      if (value is List<Object?> && value.every((item) => item is String)) {
        result.answers[questionId] = value.cast<String>().toList();
      } else if (value is Map<String, Object?> &&
          value.values.every((item) => item is String)) {
        result.answers[questionId] = Map<String, String>.from(value);
      } else {
        throw const FormatException();
      }
    }
    result.review.addAll((data['review']! as List<Object?>).whereType<int>());
    if (data['operation'] case {
      'kind': final String kind,
      'key': final String key,
      'attempt': final int? attempt,
    } when quizRequestIdPattern.hasMatch(key)) {
      final operation = QuizOperationKind.values
          .where((value) => value.name == kind)
          .firstOrNull;
      if (operation == null ||
          (operation == QuizOperationKind.start
              ? attempt != null
              : attempt == null || attempt != id)) {
        throw const FormatException();
      }
      result.pending = (kind: operation, key: key, attemptId: attempt);
    } else if (data['operation'] != null) {
      throw const FormatException();
    }
    final snapshot = data['snapshot'];
    final payload = data['submission_payload'];
    if (snapshot != null && snapshot is! String ||
        payload != null && payload is! String) {
      throw const FormatException();
    }
    result.snapshot = snapshot as String?;
    result.submissionPayload = payload as String?;
    if (result.submissionPayload case final payload?) {
      final decoded = jsonDecode(payload);
      if (result.pending?.kind != QuizOperationKind.submit ||
          decoded is! Map<String, Object?> ||
          decoded.length != 2 ||
          decoded['request_id'] != result.pending?.key ||
          decoded['answers'] is! List<Object?>) {
        throw const FormatException();
      }
    }
    return result;
  }

  void validate(ActiveQuizAttempt attempt, {bool production = false}) {
    final candidate = production ? jsonEncode(quizSnapshot(attempt)) : null;
    if (attemptId != attempt.id ||
        deadline != attempt.deadline ||
        (production && snapshot != candidate)) {
      answers.clear();
      review.clear();
      questionId = null;
      scrollOffset = 0;
    }
    attemptId = attempt.id;
    deadline = attempt.deadline;
    snapshot = candidate;
    final questions = {
      for (final question in attempt.questions) question.id: question,
    };
    answers.removeWhere((id, answer) {
      final question = questions[id];
      return question == null ||
          quizAnswerState(question, answer) == QuizAnswerState.invalid;
    });
    review.removeWhere((id) => !questions.containsKey(id));
  }
}

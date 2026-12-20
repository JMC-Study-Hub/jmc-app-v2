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
  });
  final int student, quiz;
  final bool readinessFixture;
  static const _channel = MethodChannel('jmc/secure_session');
  Map<String, Object> get _scope => {
    'student': student,
    'quiz': quiz,
    if (readinessFixture) 'readinessFixture': true,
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
  bool requiresSupport = false;
  final answers = <int, Object>{};
  final review = <int>{};

  String encode({int quiz = localQuizId}) => jsonEncode({
    'version': 1,
    'quiz': quiz,
    'attempt': attemptId,
    'deadline': deadline?.toIso8601String(),
    'used_before_start': usedBeforeStart,
    'prior_attempts': priorAttemptIds.toList(),
    'requires_support': requiresSupport,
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
        data['version'] != 1 ||
        data['quiz'] != quiz ||
        data['answers'] is! Map<String, Object?> ||
        data['review'] is! List<Object?>) {
      throw const FormatException();
    }
    final id = data['attempt'];
    if (id != null && (id is! int || id < 1)) throw const FormatException();
    result.attemptId = id as int?;
    result.requiresSupport = data['requires_support'] == true;
    if (data['used_before_start'] case final int used
        when used >= 0 && used < quizAttemptCount) {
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
    return result;
  }

  void validate(ActiveQuizAttempt attempt) {
    if (attemptId != attempt.id || deadline != attempt.deadline) {
      answers.clear();
      review.clear();
    }
    attemptId = attempt.id;
    deadline = attempt.deadline;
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

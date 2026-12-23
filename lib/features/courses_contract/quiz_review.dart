part of 'quiz_attempt.dart';

typedef QuizReviewHistoryEntry = ({
  QuizResult result,
  DateTime startedAt,
  bool? reviewAvailable,
});

final class QuizReviewHistory {
  const QuizReviewHistory._(
    this.used,
    this.remaining,
    this.activeId,
    this.entries,
  );

  final int used, remaining;
  final int? activeId;
  final List<QuizReviewHistoryEntry> entries;

  static QuizReviewHistory parse(
    Map<String, Object?> data, {
    int quizId = 26553,
    int courseId = 26551,
    num totalMarks = 5,
    bool production = false,
  }) {
    _requireReviewScope(data, quizId, courseId);
    final limit = production ? _nativeAttemptLimit : quizAttemptCount;
    final used = _integer(data, 'attempts_used', 0, limit);
    final remaining = _integer(data, 'attempts_remaining', 0, limit);
    final active = _field<int?>(data, 'active_attempt_id');
    final entries = <QuizReviewHistoryEntry>[];
    for (final raw in _field<List<Object?>>(data, 'attempt_history')) {
      final row = _object(raw);
      final result = QuizResult.parse(
        row,
        totalMarks: totalMarks,
        production: production,
      );
      final reviewAvailable = !row.containsKey('review_available') && production
          ? null
          : _field<bool>(row, 'review_available');
      if (reviewAvailable == true &&
              (active != null || result.status != 'attempt_ended') ||
          result.id == active ||
          entries.any((entry) => entry.result.id == result.id)) {
        throw const FormatException();
      }
      entries.add((
        result: result,
        startedAt: _utc(row, 'started_at'),
        reviewAvailable: reviewAvailable,
      ));
    }
    entries.sort((a, b) => b.result.id.compareTo(a.result.id));
    if ((production ? used + remaining > limit : used + remaining != limit) ||
        (active != null && active < 1) ||
        entries.length + (active == null ? 0 : 1) != used) {
      throw const FormatException();
    }
    return QuizReviewHistory._(
      used,
      remaining,
      active,
      List.unmodifiable(entries),
    );
  }
}

enum QuizReviewStatus { correct, incorrect, skipped }

typedef QuizReviewAnswerItem = ({String? left, String text});
typedef QuizReviewQuestion = ({
  int id,
  QuizQuestionKind kind,
  String title,
  String description,
  QuizReviewStatus status,
  num awarded,
  num possible,
  List<QuizReviewAnswerItem>? submitted,
  List<QuizReviewAnswerItem>? correct,
  String? explanation,
  String? feedback,
});

final class QuizReview {
  const QuizReview._(
    this.result,
    this.canReveal,
    this.questions,
    this.feedback,
  );

  final QuizResult result;
  final bool canReveal;
  final List<QuizReviewQuestion> questions;
  final String? feedback;

  static QuizReview parse(
    Map<String, Object?> data, {
    int quizId = 26553,
    int courseId = 26551,
    num totalMarks = 5,
    bool production = false,
  }) {
    _requireReviewScope(data, quizId, courseId);
    final aggregate = _object(data['result']);
    final canReveal = _field<bool>(aggregate, 'answer_reveal');
    final result = QuizResult._parse(
      aggregate,
      totalMarks: totalMarks,
      production: production,
    );
    final feedback = _field<String?>(data, 'instructor_feedback');
    if (result.outcome == null || (!canReveal && feedback != null)) {
      throw const FormatException();
    }
    final questions = _field<List<Object?>>(data, 'questions')
        .map(
          (raw) =>
              _reviewQuestion(_object(raw), canReveal, production: production),
        )
        .toList(growable: false);
    if (questions.length != result.questionCount ||
        questions.map((item) => item.id).toSet().length != questions.length ||
        questions.where((item) => item.submitted != null).length !=
            result.answered) {
      throw const FormatException();
    }
    return QuizReview._(
      result,
      canReveal,
      List.unmodifiable(questions),
      feedback,
    );
  }
}

void _requireReviewScope(Map<String, Object?> data, int quizId, int courseId) {
  if (_integer(data, 'quiz_id', 1) != quizId ||
      _integer(data, 'course_id', 1) != courseId) {
    throw const FormatException();
  }
}

QuizReviewQuestion _reviewQuestion(
  Map<String, Object?> row,
  bool canReveal, {
  required bool production,
}) {
  final kind = switch (_field<String>(row, 'type')) {
    'single_choice' => QuizQuestionKind.singleChoice,
    'multiple_choice' => QuizQuestionKind.multipleChoice,
    'matching' => QuizQuestionKind.matching,
    'ordering' => QuizQuestionKind.ordering,
    _ => throw const FormatException(),
  };
  final status = switch (_field<String>(row, 'status')) {
    'correct' => QuizReviewStatus.correct,
    'incorrect' => QuizReviewStatus.incorrect,
    'skipped' => QuizReviewStatus.skipped,
    _ => throw const FormatException(),
  };
  final submitted = _field<List<Object?>?>(row, 'submitted_answer');
  final possible = _number(row, 'possible_marks', production ? 99999.99 : 5);
  final awarded = _number(row, 'awarded_marks', possible);
  if ((status == QuizReviewStatus.skipped) != (submitted == null) ||
      (submitted == null && awarded != 0) ||
      (!canReveal &&
          const [
            'correct_answer',
            'explanation',
            'instructor_feedback',
          ].any(row.containsKey))) {
    throw const FormatException();
  }
  final title = _field<String>(row, 'title');
  if (title.trim().isEmpty || possible == 0) throw const FormatException();
  return (
    id: _integer(row, 'question_id', 1),
    kind: kind,
    title: title,
    description: _field<String>(row, 'description'),
    status: status,
    awarded: awarded,
    possible: possible,
    submitted: submitted == null
        ? null
        : _reviewAnswer(submitted, kind, production: production),
    correct: canReveal
        ? _reviewAnswer(
            _field<List<Object?>>(row, 'correct_answer'),
            kind,
            production: production,
          )
        : null,
    explanation: canReveal ? _field<String?>(row, 'explanation') : null,
    feedback: canReveal ? _field<String?>(row, 'instructor_feedback') : null,
  );
}

List<QuizReviewAnswerItem> _reviewAnswer(
  List<Object?> items,
  QuizQuestionKind kind, {
  required bool production,
}) {
  final validLength = switch (kind) {
    QuizQuestionKind.singleChoice => items.length == 1,
    QuizQuestionKind.multipleChoice =>
      items.isNotEmpty && items.length <= (production ? _nativeOptionLimit : 4),
    QuizQuestionKind.matching =>
      production
          ? items.length >= 2 && items.length <= _nativeOptionLimit
          : _quizMatchingSizes.contains(items.length),
    QuizQuestionKind.ordering =>
      production
          ? items.length >= 2 && items.length <= _nativeOptionLimit
          : items.length == 4,
  };
  if (!validLength) throw const FormatException();
  return List.unmodifiable(
    items.map((item) {
      final pair = kind == QuizQuestionKind.matching ? _object(item) : null;
      final left = pair == null ? null : _field<String>(pair, 'left');
      final text = pair == null ? item : _field<String>(pair, 'right');
      if (left?.trim().isEmpty == true ||
          text is! String ||
          text.trim().isEmpty) {
        throw const FormatException();
      }
      return (left: left, text: text);
    }),
  );
}

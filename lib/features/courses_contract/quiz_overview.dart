enum QuizQuestionKind { singleChoice, multipleChoice, matching, ordering }

/// A student-owned discovery summary. This does not grant access to answers.
typedef QuizAttemptSummary = ({
  int id,
  String status,
  String? result,
  num? totalMarks,
  num? earnedMarks,
  bool active,
});

typedef QuizOverview = ({
  int id,
  int courseId,
  String title,
  int questionCount,
  num totalMarks,
  int timeLimitSeconds,
  num passingGrade,
  int attemptLimit,
  int attemptsRemaining,
  Map<QuizQuestionKind, int> questionTypes,
  bool activeAttemptExists,
  List<QuizAttemptSummary> attemptHistory,
  bool canStart,
  bool canSubmit,
});

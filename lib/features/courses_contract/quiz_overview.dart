enum QuizQuestionKind { singleChoice, multipleChoice, matching, ordering }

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
  bool canStart,
  bool canSubmit,
});

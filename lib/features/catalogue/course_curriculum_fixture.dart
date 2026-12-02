import 'course_curriculum.dart';

/// Local outline for the Algebra & Functions fixture course.
const syntheticCurriculumByCourseId = <int, List<FixtureTopic>>{
  1: [
    FixtureTopic(
      title: 'Equations',
      lessons: [
        FixtureLesson(
          title: 'Solving one-step equations',
          sequence: 2,
          state: FixtureLessonState.restricted,
        ),
        FixtureLesson(
          title: 'Reading an equation',
          sequence: 1,
          state: FixtureLessonState.previewCandidate,
        ),
      ],
    ),
    FixtureTopic(
      title: 'Functions',
      lessons: [
        FixtureLesson(
          title: 'Recognizing function patterns',
          sequence: 3,
          state: FixtureLessonState.unavailable,
        ),
      ],
    ),
  ],
};

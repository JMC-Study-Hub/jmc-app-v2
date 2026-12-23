import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/courses_contract/course_fixture_adapter.dart';
import 'package:jmc_app_v2/features/courses_contract/course_requests.dart';
import 'package:jmc_app_v2/features/courses_contract/course_responses.dart';

void main() {
  const progress = {'completed_items': 1, 'total_items': 1, 'percent': 100};
  const lessons = [
    {'lesson_id': 8, 'completed': true, 'can_complete': false},
  ];
  const legacy = {
    'course_id': 5,
    'completed': false,
    'can_complete': true,
    'progress': progress,
  };
  final route = CoursesRequests.localCompletion(5);

  test(
    'legacy progress displays without authorizing either completion action',
    () {
      final response =
          route.parse(CoursesFixtureResponse.success(legacy))
              as CoursesSuccess<LocalCourseCompletion>;
      expect(response.data.progress.percent, 100);
      expect(response.data.completed, false);
      expect(response.data.canComplete, false);
      expect(response.data.lessons, isEmpty);
    },
  );

  test(
    'enhanced eligibility is explicit and a verified recovery hold denies writes',
    () {
      Map<String, Object?> status(bool recovery) => {
        ...legacy,
        'can_complete': !recovery,
        'lessons': lessons,
        'next_item_id': null,
        'reconciliation_required': recovery,
      };
      final eligible =
          route.parse(CoursesFixtureResponse.success(status(false)))
              as CoursesSuccess<LocalCourseCompletion>;
      final held =
          route.parse(CoursesFixtureResponse.success(status(true)))
              as CoursesSuccess<LocalCourseCompletion>;
      expect(eligible.data.canComplete, true);
      expect(eligible.data.completed, false);
      expect(held.data.reconciliationRequired, true);
      expect(held.data.canComplete, false);
      expect(held.data.lessons[8]?.completed, true);
      expect(
        () => route.parse(
          CoursesFixtureResponse.success({
            ...status(false),
            'lessons': [...lessons, ...lessons],
          }),
        ),
        throwsFormatException,
      );
      expect(
        () => route.parse(
          CoursesFixtureResponse.success({...legacy, 'lessons': lessons}),
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'nested acknowledgements verify native lesson and formal state and keep requests empty',
    () {
      final lesson = CoursesRequests.completeLesson(5, 8);
      final course = CoursesRequests.localCompletion(5, submit: true);
      Map<String, Object?> acknowledgement(int formal, int item) => {
        'already_completed': false,
        'state': {
          'course_id': 5,
          'formal_id': formal,
          'progress': progress,
          'can_complete': formal == 0,
          'next_item_id': null,
          'items': [
            {'id': item, 'type': 'lesson', 'completed': true},
          ],
        },
      };
      expect(lesson.body, isNull);
      expect(course.body, isNull);
      expect(lesson.query, isEmpty);
      expect(course.query, isEmpty);
      expect(
        lesson.parse(CoursesFixtureResponse.success(acknowledgement(0, 8))),
        isA<CoursesSuccess<LessonCompletionResponse>>(),
      );
      expect(
        () =>
            lesson.parse(CoursesFixtureResponse.success(acknowledgement(0, 9))),
        throwsFormatException,
      );
      final formal =
          course.parse(CoursesFixtureResponse.success(acknowledgement(99, 8)))
              as CoursesSuccess<LocalCourseCompletion>;
      expect(formal.data.completed, true);
      expect(formal.data.canComplete, false);
      expect(
        () =>
            course.parse(CoursesFixtureResponse.success(acknowledgement(0, 8))),
        throwsFormatException,
      );
    },
  );
}

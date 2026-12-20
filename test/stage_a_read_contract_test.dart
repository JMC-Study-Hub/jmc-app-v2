import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/courses_contract/course_fixture_adapter.dart';
import 'package:jmc_app_v2/features/courses_contract/course_requests.dart';
import 'package:jmc_app_v2/features/courses_contract/course_responses.dart';
import 'package:jmc_app_v2/features/courses_contract/quiz_overview.dart';

import 'fixtures/stage_a_rc1.dart';

Map<String, dynamic> _copy(Map<String, Object?> source) =>
    jsonDecode(jsonEncode(source)) as Map<String, dynamic>;

Map<String, dynamic> _item(Map<String, dynamic> document, int index) =>
    (((document['topics'] as List).single as Map)['items'] as List)[index]
        as Map<String, dynamic>;

Map<String, dynamic> _quizSettings(Map<String, dynamic> document) =>
    document['settings'] as Map<String, dynamic>;

CoursesResult<LocalCurriculumResponse> _curriculumResult(
  Map<String, Object?> document,
) => CoursesRequests.stageAFullCurriculum(
  26580,
).parse(CoursesFixtureResponse.success(document));

CoursesResult<QuizOverview> _quizResult(Map<String, Object?> document) =>
    CoursesRequests.stageAQuizOverview(
      26580,
      26583,
    ).parse(CoursesFixtureResponse.success(document));

void main() {
  test(
    'Stage A curriculum preserves drip, native lock, quiz and next item',
    () {
      final request = CoursesRequests.stageAFullCurriculum(26580);
      expect(request.method, 'GET');
      expect(
        request.route,
        '/wp-json/jmc-mobile/v1/courses/26580/curriculum/full',
      );
      final parsed =
          _curriculumResult(stageACurriculum)
              as CoursesSuccess<LocalCurriculumResponse>;
      expect(parsed.data.dripMode, 'off');
      expect(parsed.data.nextItemId, 26582);
      expect(parsed.data.curriculum.nextLessonId, 26582);
      expect(parsed.data.progress.percent, 0);
      expect(parsed.data.curriculum.items.first.mobileAvailable, isTrue);
      final quiz = parsed.data.curriculum.items[1];
      expect(quiz.accessible, isTrue);
      expect(quiz.mobileAvailable, isFalse);
      expect(parsed.data.curriculum.items[2].reason, 'CONTENT_LOCKED');
      expect(parsed.data.quizProgress[26583]!.passRequired, isTrue);
      expect(parsed.data.quizProgress[26583]!.attempted, isTrue);
      expect(parsed.data.quizProgress[26583]!.nativeAttemptCompleted, isTrue);
      expect(parsed.data.quizProgress[26583]!.completed, isFalse);
    },
  );

  test('Stage A accepts nullable next item without manufacturing a resume', () {
    final copy = _copy(stageACurriculum)
      ..['next_item_id'] = null
      ..['drip_mode'] = 'unlock_by_date';
    _item(copy, 0).addAll({
      'access': 'locked',
      'mobile_available': false,
      'lesson_type': null,
      'lock_reason': 'DEPENDENCY_UNAVAILABLE',
      'unlock_message': 'Content availability could not be verified.',
    });
    final result =
        _curriculumResult(copy) as CoursesSuccess<LocalCurriculumResponse>;
    expect(result.data.dripMode, 'unlock_by_date');
    expect(result.data.curriculum.items.first.reason, 'DEPENDENCY_UNAVAILABLE');
    expect(result.data.curriculum.items.first.accessible, isFalse);
    expect(result.data.nextItemId, isNull);
    expect(result.data.curriculum.nextLessonId, isNull);
  });

  test('Stage A full curriculum rejects malformed security metadata', () {
    final mutations = <void Function(Map<String, dynamic>)>[
      (d) => d['drip_mode'] = 'unapproved',
      (d) => d.remove('drip_mode'),
      (d) => _item(d, 1)['access'] = 'unknown',
      (d) => _item(d, 2)['lock_reason'] = null,
      (d) => _item(d, 0)['lock_reason'] = 'CONTENT_LOCKED',
      (d) => _item(d, 1)['mobile_available'] = true,
      (d) => _item(d, 0).remove('mobile_available'),
      (d) => _item(d, 1)['quiz_progress'] = null,
      (d) => (_item(d, 1)['quiz_progress'] as Map).remove(
        'native_attempt_completed',
      ),
      (d) =>
          (_item(d, 1)['quiz_progress'] as Map)['native_attempt_completed'] = 1,
      (d) => d.remove('next_item_id'),
      (d) => d['next_item_id'] = '26582',
      (d) => d['next_item_id'] = 26583,
      (d) => d['next_item_id'] = 999998,
      (d) => d['extra_server_field'] = 'unexpected',
    ];
    for (final mutate in mutations) {
      final copy = _copy(stageACurriculum);
      mutate(copy);
      expect(() => _curriculumResult(copy), throwsFormatException);
    }
  });

  test(
    'Stage A quiz validates read-only metadata and retains owned history',
    () {
      final request = CoursesRequests.stageAQuizOverview(26580, 26583);
      expect(request.method, 'GET');
      expect(request.route, '/wp-json/jmc-mobile/v1/quizzes/26583');
      final parsed = _quizResult(stageAQuiz) as CoursesSuccess<QuizOverview>;
      expect(parsed.data.canStart, isFalse);
      expect(parsed.data.canSubmit, isFalse);
      expect(parsed.data.attemptLimit, 3);
      expect(parsed.data.attemptsRemaining, 1);
      expect(parsed.data.attemptHistory.map((e) => e.id).toList(), [77, 76]);
      expect(parsed.data.attemptHistory.map((e) => e.status).toList(), [
        'attempt_ended',
        'attempt_ended',
      ]);
      expect(parsed.data.attemptHistory.map((e) => e.result).toList(), [
        'pass',
        'fail',
      ]);
      expect(parsed.data.attemptHistory.first.earnedMarks, 10);
      expect(parsed.data.attemptHistory.last.earnedMarks, 0);
      expect(parsed.data.attemptHistory.first.totalMarks, 10);
      expect(parsed.data.questionTypes, {
        QuizQuestionKind.singleChoice: 3,
        QuizQuestionKind.matching: 2,
      });
    },
  );

  test(
    'Stage A quiz rejects start, submit, interactive mode and answer leak',
    () {
      final mutations = <void Function(Map<String, dynamic>)>[
        (d) => d['mode'] = 'attempt_api',
        (d) => d['can_start'] = true,
        (d) => d['can_submit'] = true,
        (d) => d.remove('can_submit'),
        (d) => d['correct_answers'] = ['private'],
        (d) => (d['question_types'] as Map).remove('matching'),
        (d) => (d['question_types'] as Map)['unknown'] = 1,
        (d) => _quizSettings(d)['answer_reveal'] = true,
        (d) =>
            ((d['attempt_history'] as List).first as Map)['earned_marks'] = 11,
        (d) => _quizSettings(d)['answer_reveal'] = 'true',
        (d) => d['attempts_used'] = 1,
        (d) => (d['attempt_history'] as List).removeLast(),
        (d) => ((d['attempt_history'] as List).first as Map).remove(
          'earned_marks',
        ),
        (d) =>
            ((d['attempt_history'] as List).first as Map)['result'] = 'unknown',
      ];
      for (final mutate in mutations) {
        final copy = _copy(stageAQuiz);
        mutate(copy);
        expect(() => _quizResult(copy), throwsFormatException);
      }
    },
  );

  test('Earlier interactive Academic parser remains a separate contract', () {
    final interactive = _copy(stageAQuiz)
      ..['mode'] = 'attempt_api'
      ..['can_start'] = true;
    _quizSettings(interactive)['answer_reveal'] = true;
    final original =
        CoursesRequests.quizOverview(
              26580,
              26583,
              academic: true,
            ).parse(CoursesFixtureResponse.success(interactive))
            as CoursesSuccess<QuizOverview>;
    expect(original.data.canStart, isTrue);
    expect(() => _quizResult(interactive), throwsFormatException);
  });
}

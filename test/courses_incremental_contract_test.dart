import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/courses_contract/course_fixture_adapter.dart';
import 'package:jmc_app_v2/features/courses_contract/course_requests.dart';
import 'package:jmc_app_v2/features/courses_contract/course_responses.dart';

T _parse<T>(CoursesRequest<T> request, Map<String, Object?> data) =>
    (request.parse(CoursesFixtureResponse.success(data)) as CoursesSuccess<T>)
        .data;

const _item = {
  'id': 202,
  'topic_id': 11,
  'title': 'Core reading',
  'type': 'lesson',
  'accessible': true,
  'reason': null,
  'mobile_available': true,
  'completed': false,
};

Map<String, Object?> _curriculum({
  Object? next = 202,
  Object progress = 25,
  List<Map<String, Object?>> items = const [_item],
}) => {
  'course_id': 101,
  'items': items,
  'next_lesson_id': next,
  'resume_strategy': 'first_incomplete_accessible',
  'progress_percent': progress,
};

Map<String, Object?> _listing({
  int page = 1,
  int perPage = 20,
  int total = 2,
  int pages = 1,
  bool candidateCounts = true,
  List<Object?> items = const [],
}) => {
  'items': items,
  'pagination': {
    'page': page,
    'per_page': perPage,
    'total_items': total,
    'total_pages': pages,
    'counts_are_candidates': candidateCounts,
  },
};

void main() {
  test('Incremental requests use the exact methods, paths and query rules', () {
    for (final (request, method, path)
        in <(CoursesRequest<Object?>, String, String)>[
          (CoursesRequests.enroll(101), 'POST', '/courses/101/enroll'),
          (
            CoursesRequests.completeLesson(101, 202),
            'POST',
            '/lessons/202/complete',
          ),
          (CoursesRequests.completion(101), 'GET', '/courses/101/completion'),
          (
            CoursesRequests.completeCourse(101),
            'POST',
            '/courses/101/complete',
          ),
        ]) {
      expect(request.route, '/wp-json/jmc-mobile/v1$path');
      expect(request.method, method);
      expect(request.query, isEmpty);
      expect(request.body, isNull);
      expect(request.operation.requiresActor, isTrue);
    }
    final learning = CoursesRequests.learning(page: 500, perPage: 50);
    expect(learning.path, '/learning');
    expect(learning.method, 'GET');
    expect(learning.query, {'page': '500', 'per_page': '50'});
    expect(learning.body, isNull);
    expect(CoursesRequests.learning().query, {'page': '1', 'per_page': '20'});
    expect(() => CoursesRequests.learning(page: 0), throwsArgumentError);
    expect(() => CoursesRequests.learning(page: 501), throwsArgumentError);
    expect(() => CoursesRequests.learning(perPage: 0), throwsArgumentError);
    expect(() => CoursesRequests.learning(perPage: 51), throwsArgumentError);
    expect(() => CoursesRequests.enroll(0), throwsArgumentError);
    expect(
      () => CoursesRequests.completeLesson(101, 10000000000),
      throwsArgumentError,
    );
  });

  test('Enrollment and completion acknowledgments are strict and bind IDs', () {
    final enrollment = CoursesRequests.enroll(101);
    expect(
      _parse(enrollment, {'course_id': 101, 'enrollment_status': 'enrolled'}),
      (courseId: 101, enrollmentStatus: EnrollmentStatus.enrolled),
    );
    expect(
      () => _parse(enrollment, {
        'course_id': 101,
        'enrollment_status': 'pending',
      }),
      throwsFormatException,
    );
    expect(
      () => _parse(enrollment, {
        'course_id': 102,
        'enrollment_status': 'enrolled',
      }),
      throwsFormatException,
    );
    expect(
      () => _parse(enrollment, {
        'course_id': 101,
        'enrollment_status': 'enrolled',
        'eligible': true,
      }),
      throwsFormatException,
    );
    final lesson = CoursesRequests.completeLesson(101, 202);
    expect(
      _parse(lesson, {'lesson_id': 202, 'course_id': 101, 'completed': true}),
      (lessonId: 202, courseId: 101, completed: true),
    );
    expect(
      () => _parse(lesson, {
        'lesson_id': 201,
        'course_id': 101,
        'completed': true,
      }),
      throwsFormatException,
    );
    expect(
      () => _parse(lesson, {
        'lesson_id': 202,
        'course_id': 102,
        'completed': true,
      }),
      throwsFormatException,
    );
    final course = CoursesRequests.completeCourse(101);
    expect(_parse(course, {'course_id': 101, 'completed': true}), (
      courseId: 101,
      completed: true,
    ));
    expect(
      () => _parse(course, {'course_id': 101, 'completed': false}),
      throwsFormatException,
    );
    expect(
      () => _parse(course, {
        'course_id': 101,
        'completed': true,
        'progress_percent': 100,
      }),
      throwsFormatException,
    );
  });

  test('Learning separates returned cards from candidate totals', () {
    const card = {
      'id': 101,
      'title': 'Fixture Communication',
      'slug': 'fixture-communication',
      'thumbnail_url': null,
      'categories': <Object?>[],
      'tags': <Object?>[],
      'pricing': null,
    };
    final request = CoursesRequests.learning();
    final result = _parse(request, _listing(items: [card]));
    expect(result.items.single.title, 'Fixture Communication');
    expect(result.pagination.totalItems, 2);
    expect(result.pagination.countsAreCandidates, isTrue);
    expect(_parse(request, _listing()).items, isEmpty);
    expect(
      _parse(request, _listing(total: 0, pages: 0)).pagination.totalItems,
      0,
    );
    expect(
      _parse(
        CoursesRequests.learning(page: 2, perPage: 1),
        _listing(page: 2, perPage: 1, total: 3, pages: 3),
      ).pagination.totalPages,
      3,
    );
    for (final bad in [
      _listing(candidateCounts: false),
      _listing(page: 2),
      _listing(
        items: [
          {...card, 'progress_percent': 20},
        ],
      ),
      _listing(items: [card], total: 0, pages: 0),
      _listing(pages: 2),
    ]) {
      expect(() => _parse(request, bad), throwsFormatException);
    }
  });

  test(
    'Entitlement distinguishes inner denials from outer dependency failures',
    () {
      final request = CoursesRequests.entitlement(101);
      for (final reason in [
        'ENROLLMENT_REQUIRED',
        'CONTENT_LOCKED',
        'ENTITLEMENT_UNCONFIRMED',
      ]) {
        expect(
          _parse(request, {
            'course_id': 101,
            'entitled': false,
            'reason': reason,
          }).reason,
          reason,
        );
      }
      final unavailable =
          request.parse(
                CoursesFixtureResponse.failure(503, 'DEPENDENCY_UNAVAILABLE'),
              )
              as CoursesFailure<EntitlementResponse>;
      expect(unavailable.status, 503);
      for (final (entitled, reason) in <(Object?, String?)>[
        (false, null),
        (true, 'CONTENT_LOCKED'),
        (false, 'DEPENDENCY_UNAVAILABLE'),
        ('true', null),
      ]) {
        expect(
          () => _parse(request, {
            'course_id': 101,
            'entitled': entitled,
            'reason': reason,
          }),
          throwsFormatException,
        );
      }
      expect(
        () => _parse(request, {
          'course_id': 103,
          'entitled': true,
          'reason': null,
        }),
        throwsFormatException,
      );
    },
  );

  test(
    'Curriculum rejects invalid progress and a supplied ineligible or out-of-order next lesson',
    () {
      final request = CoursesRequests.curriculum(101);
      expect(
        _parse(request, _curriculum(next: null, progress: 100)).nextLessonId,
        isNull,
      );
      expect(_parse(request, _curriculum()).nextLessonId, 202);
      for (final bad in [
        _curriculum(progress: -1),
        _curriculum(progress: 101),
        _curriculum(progress: '25'),
        _curriculum(next: 203),
        _curriculum(
          items: [
            {..._item, 'id': 0},
          ],
          next: null,
        ),
        _curriculum(
          items: [
            {..._item, 'completed': null},
          ],
          next: null,
        ),
        _curriculum(
          items: [
            {..._item, 'completed': true},
          ],
        ),
        _curriculum(
          items: [
            {..._item, 'accessible': false, 'reason': 'CONTENT_LOCKED'},
          ],
        ),
        _curriculum(
          items: [
            {..._item, 'mobile_available': false},
          ],
        ),
        _curriculum(
          items: [
            {
              ..._item,
              'type': 'quiz',
              'mobile_available': false,
              'completed': null,
            },
          ],
        ),
        _curriculum(
          items: [
            {..._item, 'id': 201},
            _item,
          ],
        ),
      ]) {
        expect(() => _parse(request, bad), throwsFormatException);
      }
      final nonfinite = CoursesFixtureResponse.success(
        _curriculum(progress: 25),
      );
      expect(
        () => request.parse(
          CoursesFixtureResponse(
            200,
            nonfinite.json.replaceFirst(
              '"progress_percent":25',
              '"progress_percent":1e999',
            ),
          ),
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'Course completion status rejects contradictions and does not accept proxy or mismatched envelopes',
    () {
      final request = CoursesRequests.completion(101);
      for (final (completed, eligible, reason) in [
        (false, true, null),
        (true, false, null),
        (false, false, 'COMPLETION_REQUIREMENTS_UNMET'),
        (false, false, 'DEPENDENCY_UNAVAILABLE'),
      ]) {
        expect(
          _parse(request, {
            'course_id': 101,
            'completed': completed,
            'can_complete': eligible,
            'reason': reason,
          }),
          (
            courseId: 101,
            completed: completed,
            canComplete: eligible,
            reason: reason,
          ),
        );
      }
      for (final (completed, eligible, reason) in [
        (true, true, null),
        (false, false, null),
        (true, false, 'DEPENDENCY_UNAVAILABLE'),
      ]) {
        expect(
          () => _parse(request, {
            'course_id': 101,
            'completed': completed,
            'can_complete': eligible,
            'reason': reason,
          }),
          throwsFormatException,
        );
      }
      for (final malformed in [
        const CoursesFixtureResponse(503, '<html>Unavailable</html>'),
        const CoursesFixtureResponse(200, '{"success":true,"data":{}}'),
        CoursesFixtureResponse(
          200,
          CoursesFixtureResponse.failure(503, 'DEPENDENCY_UNAVAILABLE').json,
        ),
      ]) {
        expect(() => request.parse(malformed), throwsFormatException);
      }
    },
  );
}

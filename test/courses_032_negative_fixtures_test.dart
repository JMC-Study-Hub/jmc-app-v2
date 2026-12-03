import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/catalogue/course_contract_presentation.dart';
import 'package:jmc_app_v2/features/courses_contract/course_fixture_adapter.dart';
import 'package:jmc_app_v2/features/courses_contract/course_responses.dart';

CoursesFixtureResponse _error(int status, String code) =>
    CoursesFixtureResponse(
      status,
      jsonEncode({
        'success': false,
        'error': {'code': code, 'message': 'Synthetic Courses error.'},
        'meta': {'request_id': 'fixture-courses-032'},
      }),
    );

void _expectFailure(CoursesResult<Object?> result, int status, String code) {
  expect(result, isA<CoursesFailure<Object?>>());
  final failure = result as CoursesFailure<Object?>;
  expect(failure.status, status);
  expect(failure.requestId, 'fixture-courses-032');
  expect(failure.code, code);
}

void main() {
  // Section 9 describes server-side rejection. These fixtures exercise only
  // the receiving client, so no invalid request is sent.
  final pathOnlyRoutes =
      <String, CoursesResult<Object?> Function(CoursesFixtureAdapter)>{
        'GET /courses/{id}': (adapter) => adapter.details(courseId: 101),
        'GET /courses/{id}/curriculum': (adapter) =>
            adapter.curriculum(courseId: 101),
        'GET /lessons/{id}': (adapter) =>
            adapter.protectedLesson(lessonId: 202, courseId: 101),
        'GET /courses/{id}/completion': (adapter) => adapter.failure(),
      };
  for (final entry in pathOnlyRoutes.entries) {
    for (final input in ['unexpected query', 'unexpected body']) {
      test('${entry.key} preserves INVALID_REQUEST for $input', () {
        final adapter = CoursesFixtureAdapter(_error(400, 'INVALID_REQUEST'));
        _expectFailure(entry.value(adapter), 400, 'INVALID_REQUEST');
      });
    }
  }

  test('Rejected course details do not present partial course data', () {
    final presentation = CourseContractPresentation((
      catalogueSlug: 'sample-course',
      courseId: 101,
      details: _error(400, 'INVALID_REQUEST'),
      outline: null,
    ));
    expect(presentation.details.state, CourseFixtureState.unavailable);
    expect(presentation.details.data, isNull);
  });

  for (final condition in [
    'missing native dependency',
    'uninitialized evaluator',
  ]) {
    test('A $condition remains a Content Drip dependency failure', () {
      final adapter = CoursesFixtureAdapter(
        _error(503, 'DEPENDENCY_UNAVAILABLE'),
      );
      _expectFailure(
        adapter.curriculum(courseId: 101),
        503,
        'DEPENDENCY_UNAVAILABLE',
      );
      _expectFailure(
        adapter.protectedLesson(lessonId: 202, courseId: 101),
        503,
        'DEPENDENCY_UNAVAILABLE',
      );
    });
  }

  test('An authoritative Content Drip lock stays a locked failure', () {
    final adapter = CoursesFixtureAdapter(_error(403, 'CONTENT_LOCKED'));
    _expectFailure(
      adapter.protectedLesson(lessonId: 202, courseId: 101),
      403,
      'CONTENT_LOCKED',
    );
  });

  for (final condition in [
    'partial refund',
    'inconsistent paid total and net',
  ]) {
    test(
      '$condition yields unconfirmed protected access and a negative lookup',
      () {
        final adapter = CoursesFixtureAdapter(
          _error(403, 'ENTITLEMENT_UNCONFIRMED'),
        );
        _expectFailure(
          adapter.protectedLesson(lessonId: 202, courseId: 101),
          403,
          'ENTITLEMENT_UNCONFIRMED',
        );

        final lookup =
            CoursesFixtureAdapter(
                  CoursesFixtureResponse(
                    200,
                    jsonEncode({
                      'success': true,
                      'data': {
                        'course_id': 101,
                        'entitled': false,
                        'reason': 'ENTITLEMENT_UNCONFIRMED',
                      },
                      'meta': {'request_id': 'fixture-negative-entitlement'},
                    }),
                  ),
                ).entitlement(courseId: 101)
                as CoursesSuccess<EntitlementResponse>;
        expect(lookup.data, (
          courseId: 101,
          entitled: false,
          reason: 'ENTITLEMENT_UNCONFIRMED',
        ));
      },
    );
  }

  for (final condition in ['missing', 'malformed']) {
    test('$condition refund information stays a dependency failure', () {
      final adapter = CoursesFixtureAdapter(
        _error(503, 'DEPENDENCY_UNAVAILABLE'),
      );
      _expectFailure(
        adapter.entitlement(courseId: 101),
        503,
        'DEPENDENCY_UNAVAILABLE',
      );
      _expectFailure(
        adapter.protectedLesson(lessonId: 202, courseId: 101),
        503,
        'DEPENDENCY_UNAVAILABLE',
      );
    });
  }
}

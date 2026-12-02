import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/courses_contract/course_fixture_adapter.dart';
import 'package:jmc_app_v2/features/courses_contract/course_responses.dart';

// Exact synthetic success examples from the FL-CP-003 handoff.
const _details =
    '{"id":101,"title":"Sample course","slug":"sample-course","thumbnail_url":null,"categories":[{"id":5,"name":"Sample category","slug":"sample"}],"tags":[],"pricing":null,"description_html":"<p>Sample course overview.</p>","previews":[{"id":201,"title":"Introduction","access_mode":"preview"}]}';
const _outline =
    '{"success":true,"data":{"course_id":101,"access_mode":"outline_only","topics":[{"id":151,"title":"Topic one","items":[{"id":201,"title":"Introduction","type":"lesson"},{"id":202,"title":"Core lesson","type":"lesson"},{"id":203,"title":"Practice quiz","type":"quiz"}]}]},"meta":{"request_id":"fixture-001"}}';
const _preview =
    '{"id":201,"course_id":101,"title":"Introduction","content_html":"<p>Synthetic preview text.</p>","access_mode":"preview","can_complete":false}';
const _curriculum =
    '{"course_id":101,"items":[{"id":201,"topic_id":151,"title":"Introduction","type":"lesson","accessible":true,"reason":null,"mobile_available":true,"completed":true},{"id":202,"topic_id":151,"title":"Core lesson","type":"lesson","accessible":false,"reason":"CONTENT_LOCKED","mobile_available":true,"completed":false},{"id":203,"topic_id":151,"title":"Practice quiz","type":"quiz","accessible":false,"reason":"DEPENDENCY_UNAVAILABLE","mobile_available":false,"completed":null}],"next_lesson_id":null,"resume_strategy":"first_incomplete_accessible","progress_percent":33.3}';
const _denied =
    '{"course_id":101,"entitled":false,"reason":"ENROLLMENT_REQUIRED"}';
const _entitled = '{"course_id":101,"entitled":true,"reason":null}';
const _lesson =
    '{"id":202,"course_id":101,"title":"Core lesson","content_html":"<p>Synthetic authorized lesson text.</p>","completed":false}';
const _locked =
    '{"success":false,"error":{"code":"CONTENT_LOCKED","message":"Complete the applicable course requirements first."},"meta":{"request_id":"fixture-002"}}';

CoursesFixtureAdapter _adapter(int status, String json) =>
    CoursesFixtureAdapter(CoursesFixtureResponse(status, json));

CoursesFixtureAdapter _success(String data) => _adapter(
  200,
  '{"success":true,"data":$data,"meta":{"request_id":"fixture-001"}}',
);

T _data<T>(CoursesResult<T> result) => (result as CoursesSuccess<T>).data;

void main() {
  test('details decodes the handoff projection and advertised preview', () {
    final response = _success(_details).details(courseId: 101);
    final details = _data(response);
    expect(response.status, 200);
    expect(response.requestId, 'fixture-001');
    expect(details.title, 'Sample course');
    expect(details.slug, 'sample-course');
    expect(details.descriptionHtml, '<p>Sample course overview.</p>');
    expect(details.categories.single, (
      id: 5,
      name: 'Sample category',
      slug: 'sample',
    ));
    expect(details.tags, isEmpty);
    expect(details.thumbnailUrl, isNull);
    expect(details.pricing, isNull);
    expect(details.previews.single.accessMode, PreviewAccessMode.preview);
    expect(details.previews.single.id, 201);
  });

  test('details decodes both price types and preserves wire decimal strings', () {
    for (final type in PricingType.values) {
      final sale = type == PricingType.paid ? '"8.00"' : 'null';
      final details = _data(
        _success(
          _details.replaceFirst(
            '"pricing":null',
            '"pricing":{"type":"${type.name}","currency":"INR","regular_price":"10.00",'
                '"effective_price":"8.00","sale_price":$sale,"basis":"native_catalogue_not_checkout"}',
          ),
        ).details(courseId: 101),
      );
      expect(details.pricing?.type, type);
      expect(details.pricing?.currency, 'INR');
      expect(details.pricing?.regularPrice, '10.00');
      expect(details.pricing?.effectivePrice, '8.00');
      expect(details.pricing?.salePrice, jsonDecode(sale));
      expect(details.pricing?.basis, PricingBasis.nativeCatalogueNotCheckout);
    }
  });

  test(
    'outline preserves topic and item order and accepts both empty shapes',
    () {
      final outline = _data(_adapter(200, _outline).outline(courseId: 101));
      expect(outline.accessMode, OutlineAccessMode.outlineOnly);
      expect(outline.topics.single.items.map((item) => item.id), [
        201,
        202,
        203,
      ]);
      expect(outline.topics.single.items.last.type, CourseItemType.quiz);
      const empty =
          '{"course_id":101,"access_mode":"outline_only","topics":[]}';
      expect(_data(_success(empty).outline(courseId: 101)).topics, isEmpty);
      final topics = _data(
        _success(
          empty.replaceFirst(
            '[]',
            '[{"id":152,"title":"Second","items":[]},{"id":151,"title":"First","items":[]}]',
          ),
        ).outline(courseId: 101),
      ).topics;
      expect(topics.map((topic) => topic.id), [152, 151]);
      expect(topics.every((topic) => topic.items.isEmpty), isTrue);
    },
  );

  test('public outline rejects sensitive fields at all object levels', () {
    for (final (at, field) in [
      ('"course_id":101', '"content_html":"synthetic protected body"'),
      ('"title":"Topic one"', '"attachments":["synthetic attachment"]'),
      ('"type":"lesson"', '"video_url":"https://example.invalid/video"'),
      ('"type":"quiz"', '"answer_key":"synthetic answer"'),
    ]) {
      final contaminated = _outline.replaceFirst(at, '$at,$field');
      expect(
        () => _adapter(200, contaminated).outline(courseId: 101),
        throwsFormatException,
      );
    }
  });

  test('preview validates context, access mode and absence of completion', () {
    final preview = _data(
      _success(_preview).preview(courseId: 101, lessonId: 201),
    );
    expect(preview.accessMode, PreviewAccessMode.preview);
    expect(preview.canComplete, isFalse);
    expect(preview.contentHtml, '<p>Synthetic preview text.</p>');
    for (final (field, invalid) in [
      ('"preview"', '"protected"'),
      ('false', 'true'),
      ('false', '0'),
      ('201', '202'),
      ('101', '102'),
    ]) {
      expect(
        () => _success(
          _preview.replaceFirst(field, invalid),
        ).preview(courseId: 101, lessonId: 201),
        throwsFormatException,
      );
    }
  });

  test(
    'curriculum preserves independent signals, order and nullable values',
    () {
      final curriculum = _data(_success(_curriculum).curriculum(courseId: 101));
      expect(curriculum.items.map((item) => item.id), [201, 202, 203]);
      expect(curriculum.items.map((item) => item.accessible), [
        true,
        false,
        false,
      ]);
      expect(curriculum.items.map((item) => item.mobileAvailable), [
        true,
        true,
        false,
      ]);
      expect(curriculum.items.map((item) => item.completed), [
        true,
        false,
        null,
      ]);
      expect(curriculum.items.map((item) => item.reason), [
        null,
        'CONTENT_LOCKED',
        'DEPENDENCY_UNAVAILABLE',
      ]);
      expect(curriculum.nextLessonId, isNull);
      expect(
        curriculum.resumeStrategy,
        ResumeStrategy.firstIncompleteAccessible,
      );
      expect(curriculum.progressPercent, 33.3);
      expect(
        _data(
          _success(
            _curriculum
                .replaceFirst('"completed":true', '"completed":false')
                .replaceFirst('"next_lesson_id":null', '"next_lesson_id":201'),
          ).curriculum(courseId: 101),
        ).nextLessonId,
        201,
      );
      for (final invalid in [
        _curriculum.replaceFirst(
          '"mobile_available":false',
          '"mobile_available":true',
        ),
        _curriculum.replaceFirst('"completed":null', '"completed":false'),
        _curriculum.replaceFirst(
          'first_incomplete_accessible',
          'last_accessed',
        ),
      ]) {
        expect(
          () => _success(invalid).curriculum(courseId: 101),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'entitlement stays distinct from dependency failure and lesson access',
    () {
      final negative = _success(_denied).entitlement(courseId: 101);
      expect(negative.status, 200);
      expect(_data(negative).entitled, isFalse);
      expect(_data(negative).reason, 'ENROLLMENT_REQUIRED');
      final positive = _data(_success(_entitled).entitlement(courseId: 101));
      expect(positive.entitled, isTrue);
      expect(positive.reason, isNull);
      final unavailable = _adapter(
        503,
        _locked.replaceFirst('CONTENT_LOCKED', 'DEPENDENCY_UNAVAILABLE'),
      ).entitlement(courseId: 101);
      expect(unavailable, isA<CoursesFailure<EntitlementResponse>>());
      expect(unavailable.status, 503);
      final locked = _adapter(
        403,
        _locked,
      ).protectedLesson(courseId: 101, lessonId: 202);
      expect(locked, isA<CoursesFailure<ProtectedLessonResponse>>());
      expect(
        (locked as CoursesFailure<ProtectedLessonResponse>).code,
        'CONTENT_LOCKED',
      );
    },
  );

  test(
    'protected reading stays separate from preview and validates identifiers',
    () {
      final fixture = _success(_lesson);
      final lesson = _data(
        fixture.protectedLesson(courseId: 101, lessonId: 202),
      );
      expect(lesson.completed, isFalse);
      expect(lesson.contentHtml, '<p>Synthetic authorized lesson text.</p>');
      expect(
        () => fixture.preview(courseId: 101, lessonId: 202),
        throwsFormatException,
      );
      expect(
        () => fixture.protectedLesson(courseId: 999, lessonId: 202),
        throwsFormatException,
      );
      expect(
        () => fixture.protectedLesson(courseId: 101, lessonId: 201),
        throwsFormatException,
      );
    },
  );

  test(
    'documented failure envelope keeps HTTP status, request ID and error',
    () {
      final required = _locked.replaceFirst('CONTENT_LOCKED', 'AUTH_REQUIRED');
      final result =
          _adapter(401, required).curriculum(courseId: 101)
              as CoursesFailure<CurriculumResponse>;
      expect(result.status, 401);
      expect(result.requestId, 'fixture-002');
      expect(result.code, 'AUTH_REQUIRED');
      expect(result.message, isNotEmpty);
      // Deliberately unknown test input, with no client-side meaning.
      final unknown = _adapter(
        403,
        _locked.replaceFirst('CONTENT_LOCKED', '?'),
      ).protectedLesson(courseId: 101, lessonId: 202);
      expect(unknown, isA<CoursesFailure<ProtectedLessonResponse>>());
    },
  );

  test('400, 404 and 500 without a Courses error envelope fail closed', () {
    // The handoff gives statuses, but no Courses error codes for these cases.
    expect(
      () => _adapter(400, '{}').outline(courseId: 101),
      throwsFormatException,
    );
    expect(
      () => _adapter(404, '{}').details(courseId: 101),
      throwsFormatException,
    );
    expect(
      () => _adapter(500, 'upstream failure').details(courseId: 101),
      throwsFormatException,
    );
  });

  test('rejects malformed JSON, conflicting envelopes and incorrect types', () {
    for (final (status, payload) in [
      (200, '{'),
      (200, '[]'),
      (200, _locked),
      (503, _outline),
      (200, _outline.replaceFirst('true', '"true"')),
      (
        200,
        _outline.replaceFirst('"request_id":"fixture-001"', '"request_id":1'),
      ),
      (200, _outline.replaceFirst('"data":', '"error":{},"data":')),
      (403, _locked.replaceFirst('"error":', '"data":{},"error":')),
      (200, _outline.replaceFirst('"outline_only"', '"preview"')),
      (200, _outline.replaceFirst('"type":"quiz"', '"type":"assignment"')),
    ]) {
      expect(
        () => _adapter(status, payload).outline(courseId: 101),
        throwsFormatException,
      );
    }
    for (final invalid in [
      _details.replaceFirst('"thumbnail_url":null,', ''),
      _details.replaceFirst('"pricing":null', '"pricing":[]'),
      _details.replaceFirst('"thumbnail_url":null', '"thumbnail_url":false'),
    ]) {
      expect(
        () => _success(invalid).details(courseId: 101),
        throwsFormatException,
      );
    }
    expect(
      () => _adapter(200, _outline).outline(courseId: 999),
      throwsFormatException,
    );
  });
}

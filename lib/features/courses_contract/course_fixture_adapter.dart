import 'dart:convert';

import 'course_responses.dart';

/// Simulated transport metadata and payload. This type performs no I/O.
class CoursesFixtureResponse {
  const CoursesFixtureResponse(this.status, this.json);

  final int status;
  final String json;
}

sealed class CoursesResult<T> {
  const CoursesResult(this.status, this.requestId);

  final int status;
  final String requestId;
}

final class CoursesSuccess<T> extends CoursesResult<T> {
  const CoursesSuccess(super.status, super.requestId, this.data);

  final T data;
}

/// Unknown backend codes stay failures and are retained as opaque strings.
final class CoursesFailure<T> extends CoursesResult<T> {
  const CoursesFailure(super.status, super.requestId, this.code, this.message);

  final String code;
  final String message;
}

/// Parses the FL-CP-003 candidate fixtures only. FormatException indicates an
/// invalid contract response. Parsed values carry no runtime permissions.
class CoursesFixtureAdapter {
  const CoursesFixtureAdapter(this.response);

  final CoursesFixtureResponse response;

  /// Reads a documented error for an operation without a local success DTO.
  CoursesFailure<Never> failure() =>
      _parse<Never>(
            (_) => throw const FormatException(
              'Expected a Courses error response',
            ),
          )
          as CoursesFailure<Never>;

  CoursesResult<CourseDetailsResponse> details({required int courseId}) =>
      _parse(
        (data) => (
          id: data.matchId('id', courseId),
          title: data.read<String>('title'),
          slug: data.read<String>('slug'),
          thumbnailUrl: data.read<String?>('thumbnail_url'),
          categories: data.list('categories', _term),
          tags: data.list('tags', _term),
          pricing: data.nullableObject('pricing', _pricing),
          descriptionHtml: data.read<String>('description_html'),
          previews: data.list(
            'previews',
            (preview) => (
              id: preview.read<int>('id'),
              title: preview.read<String>('title'),
              accessMode: preview.fixed(
                'access_mode',
                'preview',
                PreviewAccessMode.preview,
              ),
            ),
          ),
        ),
      );

  CoursesResult<PublicOutlineResponse> outline({required int courseId}) =>
      _parse(
        (data) => (
          courseId: data.matchId('course_id', courseId),
          accessMode: data.fixed(
            'access_mode',
            'outline_only',
            OutlineAccessMode.outlineOnly,
          ),
          topics: data.list(
            'topics',
            (topic) => (
              id: topic.read<int>('id'),
              title: topic.read<String>('title'),
              items: topic.list(
                'items',
                (item) => (
                  id: item.read<int>('id'),
                  title: item.read<String>('title'),
                  type: _itemType(item),
                ),
              ),
            ),
          ),
        ),
      );

  CoursesResult<ReadingPreviewResponse> preview({
    required int lessonId,
    required int courseId,
  }) => _parse(
    (data) => (
      id: data.matchId('id', lessonId),
      courseId: data.matchId('course_id', courseId),
      title: data.read<String>('title'),
      contentHtml: data.read<String>('content_html'),
      accessMode: data.fixed(
        'access_mode',
        'preview',
        PreviewAccessMode.preview,
      ),
      canComplete: data.fixed('can_complete', false, false),
    ),
  );

  CoursesResult<CurriculumResponse> curriculum({required int courseId}) =>
      _parse(
        (data) => (
          courseId: data.matchId('course_id', courseId),
          items: data.list('items', _curriculumItem),
          nextLessonId: data.read<int?>('next_lesson_id'),
          resumeStrategy: data.fixed(
            'resume_strategy',
            'first_incomplete_accessible',
            ResumeStrategy.firstIncompleteAccessible,
          ),
          progressPercent: data.finiteNumber('progress_percent'),
        ),
      );

  CoursesResult<EntitlementResponse> entitlement({required int courseId}) =>
      _parse(
        (data) => (
          courseId: data.matchId('course_id', courseId),
          entitled: data.read<bool>('entitled'),
          reason: data.read<String?>('reason'),
        ),
      );

  CoursesResult<ProtectedLessonResponse> protectedLesson({
    required int lessonId,
    required int courseId,
  }) => _parse(
    (data) => (
      id: data.matchId('id', lessonId),
      courseId: data.matchId('course_id', courseId),
      title: data.read<String>('title'),
      contentHtml: data.read<String>('content_html'),
      completed: data.read<bool>('completed'),
    ),
  );

  CoursesResult<T> _parse<T>(T Function(_Fields) parseData) {
    final Object? decoded;
    try {
      decoded = jsonDecode(response.json);
    } on FormatException {
      throw const FormatException('Malformed Courses JSON');
    }
    final envelope = _Fields(decoded);
    final meta = envelope.object('meta');
    final requestId = meta.read<String>('request_id');
    meta.check();
    final success = envelope.read<bool>('success');
    final status = response.status;
    if (success && status == 200) {
      final data = envelope.object('data');
      envelope.check();
      final parsed = parseData(data);
      data.check();
      return CoursesSuccess(status, requestId, parsed);
    }
    if (!success && status >= 400 && status < 600) {
      final error = envelope.object('error');
      envelope.check();
      final code = error.read<String>('code');
      final message = error.read<String>('message');
      error.check();
      return CoursesFailure(status, requestId, code, message);
    }
    throw const FormatException('Status and Courses envelope disagree');
  }
}

CourseTerm _term(_Fields fields) => (
  id: fields.read<int>('id'),
  name: fields.read<String>('name'),
  slug: fields.read<String>('slug'),
);

CoursePricing _pricing(_Fields fields) {
  final pricing = (
    type: switch (fields.read<String>('type')) {
      'free' => PricingType.free,
      'paid' => PricingType.paid,
      _ => throw const FormatException('Unexpected pricing type'),
    },
    currency: fields.read<String>('currency'),
    regularPrice: fields.read<String>('regular_price'),
    effectivePrice: fields.read<String>('effective_price'),
    salePrice: fields.read<String?>('sale_price'),
    basis: fields.fixed(
      'basis',
      'native_catalogue_not_checkout',
      PricingBasis.nativeCatalogueNotCheckout,
    ),
  );
  return pricing;
}

CourseItemType _itemType(_Fields fields) =>
    switch (fields.read<String>('type')) {
      'lesson' => CourseItemType.lesson,
      'quiz' => CourseItemType.quiz,
      _ => throw const FormatException('Unexpected course item type'),
    };

CurriculumItem _curriculumItem(_Fields fields) {
  final item = (
    id: fields.read<int>('id'),
    topicId: fields.read<int>('topic_id'),
    title: fields.read<String>('title'),
    type: _itemType(fields),
    accessible: fields.read<bool>('accessible'),
    reason: fields.read<String?>('reason'),
    mobileAvailable: fields.read<bool>('mobile_available'),
    completed: fields.read<bool?>('completed'),
  );
  if (item.type == CourseItemType.quiz &&
      (item.mobileAvailable || item.completed != null)) {
    throw const FormatException('Unexpected quiz availability or completion');
  }
  return item;
}

/// Reads required fields, including explicitly nullable keys, and rejects
/// additional fields at every object boundary.
class _Fields {
  _Fields(Object? value)
    : _remaining = value is Map<String, Object?>
          ? Map.of(value)
          : throw const FormatException('Expected a Courses object');

  final Map<String, Object?> _remaining;

  T read<T>(String key) {
    if (!_remaining.containsKey(key)) {
      throw FormatException('Missing Courses field: $key');
    }
    final value = _remaining.remove(key);
    if (value is! T) throw FormatException('Invalid Courses field: $key');
    return value;
  }

  // Nullable objects are inspected without consuming their key twice.
  T? nullableObject<T>(String key, T Function(_Fields) parse) {
    final value = read<Object?>(key);
    if (value == null) return null;
    final fields = _Fields(value);
    final parsed = parse(fields);
    fields.check();
    return parsed;
  }

  _Fields object(String key) => _Fields(read<Object>(key));

  num finiteNumber(String key) {
    final value = read<num>(key);
    if (!value.isFinite) throw FormatException('Invalid Courses field: $key');
    return value;
  }

  List<T> list<T>(String key, T Function(_Fields) parse) => List.unmodifiable(
    read<List<Object?>>(key).map((value) {
      final fields = _Fields(value);
      final parsed = parse(fields);
      fields.check();
      return parsed;
    }),
  );

  T fixed<T>(String key, Object expected, T result) {
    if (read<Object>(key) != expected) {
      throw FormatException('Unexpected Courses field value: $key');
    }
    return result;
  }

  int matchId(String key, int expected) {
    final id = read<int>(key);
    if (id != expected || id < 1 || id > 9999999999) {
      throw FormatException('Mismatched Courses identifier: $key');
    }
    return id;
  }

  void check() {
    if (_remaining.isNotEmpty) {
      throw const FormatException('Unexpected Courses fields');
    }
  }
}

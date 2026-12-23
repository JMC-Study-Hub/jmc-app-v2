import 'dart:convert';

import '../../shared/protected_reading_format.dart';
import '../../shared/rich_content.dart' show richContentPlainText;
import 'protected_rich_reading.dart';

import 'course_responses.dart';
import 'quiz_overview.dart';
import 'quiz_attempt.dart';
import 'video_grant.dart';

final class CoursesIdentityMismatch extends FormatException {
  const CoursesIdentityMismatch(this.field)
    : super('Mismatched Courses identifier: $field');

  final String field;
}

/// Simulated transport metadata and payload. This type performs no I/O.
class CoursesFixtureResponse {
  const CoursesFixtureResponse(this.status, this.json);

  factory CoursesFixtureResponse.success(Map<String, Object?> data) =>
      CoursesFixtureResponse(
        200,
        jsonEncode({
          'success': true,
          'data': data,
          'meta': {'request_id': 'fixture-courses'},
        }),
      );

  factory CoursesFixtureResponse.failure(int status, String code) =>
      CoursesFixtureResponse(
        status,
        jsonEncode({
          'success': false,
          'error': {'code': code, 'message': 'Request unavailable.'},
          'meta': {'request_id': 'fixture-courses'},
        }),
      );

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

/// Parses the FL-CP-003 and FL-CP-008 candidate fixtures. FormatException indicates an
/// invalid contract response. Parsed values carry no runtime permissions.
class CoursesFixtureAdapter {
  const CoursesFixtureAdapter(CoursesFixtureResponse response)
    : _fixture = response,
      _decoded = null,
      _status = null;

  const CoursesFixtureAdapter.decoded(int status, Object? payload)
    : _fixture = null,
      _decoded = payload,
      _status = status;

  final CoursesFixtureResponse? _fixture;
  final Object? _decoded;
  final int? _status;

  CoursesResult<VideoGrant> videoGrant(Uri playerPage, DateTime requestedAt) =>
      _parse((fields) {
        final grant = VideoGrant.parse(
          token: fields.read<String>('grant'),
          expiresIn: fields.read<int>('expires_in'),
          playerUrl: fields.read<String>('player_url'),
          method: fields.read<String>('method'),
          contentType: fields.read<String>('content_type'),
          playerPage: playerPage,
          requestedAt: requestedAt,
        );
        fields.check();
        return grant;
      });

  /// Reads a documented error without decoding a success DTO.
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
          categories: _terms(data, 'categories'),
          tags: _terms(data, 'tags'),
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
      _parse((data) {
        final result = (
          courseId: data.matchId('course_id', courseId),
          items: data.list('items', _curriculumItem),
          nextLessonId: data.read<int?>('next_lesson_id'),
          resumeStrategy: data.fixed(
            'resume_strategy',
            'first_incomplete_accessible',
            ResumeStrategy.firstIncompleteAccessible,
          ),
          progressPercent: data.finiteNumber('progress_percent'),
        );
        final items = result.items;
        final progress = result.progressPercent;
        if (progress < 0 ||
            progress > 100 ||
            items.map((item) => item.id).toSet().length != items.length) {
          throw const FormatException(
            'Invalid curriculum progress or duplicate item',
          );
        }
        if (result.nextLessonId case final nextId?) {
          final firstReading = items
              .where(
                (item) =>
                    item.type == CourseItemType.lesson &&
                    item.accessible &&
                    item.mobileAvailable &&
                    item.completed == false,
              )
              .firstOrNull;
          if (firstReading?.id != nextId) {
            throw const FormatException('Invalid next reading lesson');
          }
        }
        return result;
      });

  CoursesResult<EntitlementResponse> entitlement({required int courseId}) =>
      _parse((data) {
        final result = (
          courseId: data.matchId('course_id', courseId),
          entitled: data.read<bool>('entitled'),
          reason: data.read<String?>('reason'),
        );
        if (result.entitled
            ? result.reason != null
            : !const {
                'ENROLLMENT_REQUIRED',
                'CONTENT_LOCKED',
                'ENTITLEMENT_UNCONFIRMED',
              }.contains(result.reason)) {
          throw const FormatException('Contradictory course entitlement');
        }
        return result;
      });

  CoursesResult<LocalCurriculumResponse> localCurriculum({
    required int courseId,
    bool full = false,
    bool stageA = false,
    bool nativeQuizNavigation = false,
  }) => _parse((data) {
    if (stageA && !full) {
      throw const FormatException('Stage A requires a full curriculum');
    }
    data.matchId('course_id', courseId);
    data.fixed('access_mode', 'enrolled', true);
    final dripMode = full ? data.read<String>('drip_mode') : null;
    if (stageA &&
        !const {
          'off',
          'unlock_by_date',
          'specific_days',
          'unlock_sequentially',
          'after_finishing_prerequisites',
        }.contains(dripMode)) {
      throw const FormatException('Unsupported Stage A drip mode');
    }
    final quizProgress = <int, CurriculumQuizProgress>{};
    final topics = data.list('topics', (topic) {
      final id = topic.id('id');
      return (
        id: id,
        title: topic.read<String>('title'),
        items: topic.list('items', (item) {
          final value = _localCurriculumItem(
            item,
            id,
            full: full,
            stageA: stageA,
            nativeQuizNavigation: nativeQuizNavigation,
          );
          if (full) {
            final progress = item.nullableObject(
              'quiz_progress',
              (fields) => (
                attempted: fields.read<bool>('attempted'),
                passed: fields.read<bool>('passed'),
                completed: fields.read<bool>('completed'),
                passRequired: fields.read<bool>('pass_required'),
                nativeAttemptCompleted: stageA
                    ? fields.read<bool>('native_attempt_completed')
                    : null,
              ),
            );
            if ((value.type == CourseItemType.quiz) != (progress != null)) {
              throw const FormatException('Unexpected quiz progress');
            }
            if (progress != null) quizProgress[value.id] = progress;
          }
          return value;
        }),
      );
    });
    final progress = _localProgress(data.object('progress'));
    final next = data.read<int?>('next_item_id');
    final items = List<CurriculumItem>.unmodifiable(
      topics.expand((topic) => topic.items),
    );
    if (topics.map((topic) => topic.id).toSet().length != topics.length ||
        items.map((item) => item.id).toSet().length != items.length) {
      throw const FormatException('Duplicate curriculum identifiers');
    }
    final nextItem = items
        .where(
          (item) =>
              item.id == next &&
              item.accessible &&
              item.completed == false &&
              (!full || item.mobileAvailable),
        )
        .firstOrNull;
    if (stageA && next != null && nextItem == null) {
      throw const FormatException('Invalid Stage A next item');
    }
    return (
      curriculum: (
        courseId: courseId,
        items: items,
        nextLessonId: nextItem != null && isAccessibleReading(nextItem)
            ? nextItem.id
            : null,
        resumeStrategy: ResumeStrategy.firstIncompleteAccessible,
        progressPercent: progress.percent,
      ),
      topics: topics,
      progress: progress,
      dripMode: dripMode,
      nextItemId: nextItem?.id,
      quizProgress: Map.unmodifiable(quizProgress),
    );
  });

  CoursesResult<ProtectedLessonResponse> localReadingLesson({
    required int courseId,
    required int lessonId,
    bool rich = false,
  }) => _parse((data) {
    data.fixed('type', 'lesson', true);
    data.fixed('access', 'available', true);
    data.fixed('lesson_type', 'reading', true);
    final format = rich && data.has('content_format')
        ? data.read<Object?>('content_format')
        : null;
    final images = rich && data.has('images')
        ? data.read<Object?>('images')
        : null;
    return (
      id: data.matchId('id', lessonId),
      courseId: data.matchId('course_id', courseId),
      title: data.read<String>('title'),
      contentHtml: data.read<String>('content_html'),
      completed: data.read<bool>('completed'),
      richContent: format == protectedReadingFormat
          ? ProtectedRichContent(images)
          : null,
      videoPlayback: _videoPlayback(data),
    );
  });

  CoursesResult<ProtectedReadingImage> protectedReadingImage({
    required int courseId,
    required int lessonId,
    required ProtectedImageMetadata metadata,
  }) => _parse((data) {
    if (data.has('id')) data.matchId('id', lessonId);
    if (data.has('lesson_id')) data.matchId('lesson_id', lessonId);
    if (data.has('course_id')) data.matchId('course_id', courseId);
    if (data.has('content_format')) {
      data.fixed('content_format', protectedReadingFormat, true);
    }
    return ProtectedReadingImage.parse(data.read<Object?>('image'), metadata);
  });

  CoursesResult<NativeCompletionMutation> nativeCompletion({
    required int courseId,
    int? lessonId,
  }) => _parse((data) {
    final already = data.read<bool>('already_completed');
    final state = data.object('state');
    final id = state.matchId('course_id', courseId);
    final formal = state.read<int>('formal_id');
    final allowed = state.read<bool>('can_complete');
    final progress = _localProgress(state.object('progress'));
    final next = _completionNext(state);
    final quizzes = <int, CurriculumQuizProgress>{};
    final items = state.list('items', (row) {
      final item = _localCurriculumItem(row, 0, full: true, stageA: true);
      final quiz = row.nullableObject(
        'quiz_progress',
        (fields) => (
          attempted: fields.read<bool>('attempted'),
          passed: fields.read<bool>('passed'),
          completed: fields.read<bool>('completed'),
          passRequired: fields.read<bool>('pass_required'),
          nativeAttemptCompleted: fields.read<bool>('native_attempt_completed'),
        ),
      );
      if ((item.type == CourseItemType.quiz) != (quiz != null) ||
          (quiz != null && quiz.completed != item.completed) ||
          (item.type == CourseItemType.lesson && item.completed == null)) {
        throw const FormatException('Invalid native completion item');
      }
      if (quiz != null) quizzes[item.id] = quiz;
      return item;
    });
    state.check();
    if (formal < 0 ||
        (formal > 0 && allowed) ||
        items.map((item) => item.id).toSet().length != items.length ||
        next !=
            items
                .where(
                  (item) =>
                      item.accessible &&
                      item.mobileAvailable &&
                      item.completed == false,
                )
                .firstOrNull
                ?.id ||
        (lessonId == null
            ? formal == 0
            : !items.any(
                (item) =>
                    item.id == lessonId &&
                    item.type == CourseItemType.lesson &&
                    item.completed == true,
              ))) {
      throw const FormatException('Unverified native completion state');
    }
    return (
      alreadyCompleted: already,
      courseId: id,
      formalId: formal,
      canComplete: allowed,
      progress: progress,
      nextItemId: next,
      items: List<CurriculumItem>.unmodifiable(items),
      quizProgress: Map<int, CurriculumQuizProgress>.unmodifiable(quizzes),
    );
  });

  CoursesResult<LocalCourseCompletion> localCourseCompletion({
    required int courseId,
    bool confirmedWrite = false,
  }) => _parse((data) {
    if (confirmedWrite && data.has('state')) {
      data.read<bool>('already_completed');
      final state = data.object('state');
      final id = state.matchId('course_id', courseId);
      final formal = state.id('formal_id');
      state.fixed('can_complete', false, false);
      final progress = _localProgress(state.object('progress'));
      final next = _completionNext(state);
      state.read<List<Object?>>('items');
      state.check();
      return (
        courseId: id,
        completed: formal > 0,
        canComplete: false,
        progress: progress,
        nextItemId: next,
        reconciliationRequired: null,
        lessons: const <int, ({bool completed, bool canComplete})>{},
      );
    }
    final id = data.matchId('course_id', courseId);
    final done = data.read<bool>('completed');
    final allowed = data.read<bool>('can_complete');
    final enhanced =
        data.has('reconciliation_required') ||
        data.has('lessons') ||
        data.has('next_item_id');
    final recovery = enhanced
        ? data.read<bool>('reconciliation_required')
        : null;
    final next = enhanced ? _completionNext(data) : null;
    final lessons = <int, ({bool completed, bool canComplete})>{};
    if (enhanced) {
      for (final (lesson, completed, eligible) in data.list(
        'lessons',
        (row) => (
          row.id('lesson_id'),
          row.read<bool>('completed'),
          row.read<bool>('can_complete'),
        ),
      )) {
        if (lessons.containsKey(lesson) ||
            eligible && (completed || done || recovery == true))
          throw const FormatException('Contradictory lesson completion');
        lessons[lesson] = (completed: completed, canComplete: eligible);
      }
    }
    final result = (
      courseId: id,
      completed: done,
      canComplete: allowed && recovery == false && !confirmedWrite,
      progress: _localProgress(data.object('progress')),
      nextItemId: next,
      reconciliationRequired: recovery,
      lessons: Map<int, ({bool completed, bool canComplete})>.unmodifiable(
        lessons,
      ),
    );
    if (confirmedWrite && data.has('already_completed')) {
      data.read<bool>('already_completed');
    }
    if ((allowed && (done || recovery == true)) ||
        (confirmedWrite && !result.completed)) {
      throw const FormatException('Contradictory native completion');
    }
    return result;
  });

  CoursesResult<EnrollmentResponse> enroll({required int courseId}) => _parse(
    (data) => (
      courseId: data.matchId('course_id', courseId),
      enrollmentStatus: data.fixed(
        'enrollment_status',
        'enrolled',
        EnrollmentStatus.enrolled,
      ),
    ),
  );

  CoursesResult<LearningResponse> learning({
    required int page,
    required int perPage,
    bool countsAreCandidates = true,
  }) => _parse(
    (data) => _coursePage(
      data,
      page,
      perPage,
      expectedCandidateCounts: countsAreCandidates,
    ),
  );

  CoursesResult<QuizOverview> quizOverview({
    required int courseId,
    required int quizId,
    bool academic = false,
    bool stageAReadOnly = false,
    bool stageCOverview = false,
  }) => _parse((data) {
    if (stageAReadOnly && !academic) {
      throw const FormatException('Stage A requires academic metadata');
    }
    final qualified = stageCOverview && data.has('reconciliation_required');
    if (qualified) {
      QuizHistory.parse(
        Map.of(data._remaining),
        quizId: quizId,
        courseId: courseId,
        production: true,
      );
      data.read<String>('mode');
      data.read<int?>('active_attempt_id');
      data.read<bool>('reconciliation_required');
      data.fixed('answer_reveal', false, true);
      data.read<bool>('can_start');
    } else if (stageAReadOnly) {
      data.fixed('mode', 'read_only', true);
    } else if (academic) {
      final mode = data.read<String>('mode');
      if (mode != 'read_only' && mode != 'attempt_api') {
        throw const FormatException('Unsupported quiz overview mode');
      }
    } else {
      data.fixed('mode', 'read_only', true);
    }
    final settings = data.object('settings');
    // Discovery describes the quiz settings. Only owned review can reveal answers.
    if (academic && !stageAReadOnly) {
      settings.read<bool>('answer_reveal');
    } else {
      settings.fixed('answer_reveal', false, true);
    }
    final questionCount = settings.read<int>('question_count');
    final totalMarks = settings.finiteNumber('total_marks');
    final duration = settings.read<int>('time_limit_seconds');
    final passingGrade = settings.finiteNumber('passing_grade');
    final limit = settings.read<int>('attempt_limit');
    if (qualified) {
      settings.read<String>('question_order');
      settings.read<int>('max_questions');
      settings.read<bool>('pass_required');
      settings.read<bool>('timer_visible');
    }
    settings.check();
    final types = data.object('question_types');
    final counts = <QuizQuestionKind, int>{};
    for (final (wire, kind) in const [
      ('single_choice', QuizQuestionKind.singleChoice),
      ('multiple_choice', QuizQuestionKind.multipleChoice),
      ('matching', QuizQuestionKind.matching),
      ('ordering', QuizQuestionKind.ordering),
    ]) {
      if (types.has(wire)) counts[kind] = types.read<int>(wire);
    }
    types.check();
    final used = data.read<int>('attempts_used');
    final remaining = data.read<int>('attempts_remaining');
    final active = data.read<bool>('active_attempt_exists');
    final history = data.list(
      'attempt_history',
      (attempt) =>
          _quizAttempt(attempt, stageA: stageAReadOnly, qualified: qualified),
    );
    final activeCount = history.where((attempt) => attempt.active).length;
    final title = data.read<String>('title').trim();
    if (title.isEmpty ||
        questionCount <= 0 ||
        totalMarks <= 0 ||
        duration <= 0 ||
        passingGrade < 0 ||
        passingGrade > 100 ||
        limit <= 0 ||
        counts.values.any((count) => count <= 0) ||
        counts.values.fold<int>(0, (sum, count) => sum + count) !=
            questionCount ||
        used < 0 ||
        remaining < 0 ||
        (qualified
            ? remaining != (used >= limit ? 0 : limit - used)
            : used + remaining != limit) ||
        used != history.length ||
        history.map((attempt) => attempt.id).toSet().length != history.length ||
        activeCount != (active ? 1 : 0)) {
      throw const FormatException('Invalid read-only quiz overview');
    }
    return (
      id: data.matchId('quiz_id', quizId),
      courseId: data.matchId('course_id', courseId),
      title: title,
      questionCount: questionCount,
      totalMarks: totalMarks,
      timeLimitSeconds: duration,
      passingGrade: passingGrade,
      attemptLimit: limit,
      attemptsRemaining: remaining,
      questionTypes: Map.unmodifiable(counts),
      activeAttemptExists: active,
      attemptHistory: List.unmodifiable(history),
      canStart: qualified
          ? false
          : stageAReadOnly
          ? data.fixed('can_start', false, false)
          : academic
          ? (data.has('can_start') && data.read<bool>('can_start'))
          : data.fixed('can_start', false, false),
      canSubmit: stageAReadOnly
          ? data.fixed('can_submit', false, false)
          : academic
          ? (data.has('can_submit') && data.read<bool>('can_submit'))
          : data.fixed('can_submit', false, false),
    );
  });

  CoursesResult<PublicCatalogueResponse> publicCatalogue({
    required int page,
    required int perPage,
  }) => _parse((data) => _coursePage(data, page, perPage));

  LearningResponse _coursePage(
    _Fields data,
    int page,
    int perPage, {
    bool? expectedCandidateCounts,
  }) {
    final items = data.list('items', _learningCard);
    final fields = data.object('pagination');
    final pagination = (
      page: fields.read<int>('page'),
      perPage: fields.read<int>('per_page'),
      totalItems: fields.read<int>('total_items'),
      totalPages: fields.read<int>('total_pages'),
      countsAreCandidates: fields.read<bool>('counts_are_candidates'),
    );
    fields.check();
    final total = pagination.totalItems;
    final offset = (page - 1) * perPage;
    if ((expectedCandidateCounts != null &&
            expectedCandidateCounts != pagination.countsAreCandidates) ||
        page < 1 ||
        page > 500 ||
        perPage < 1 ||
        perPage > 50 ||
        pagination.page != page ||
        pagination.perPage != perPage ||
        total < 0 ||
        pagination.totalPages !=
            (total == 0 ? 0 : 1 + (total - 1) ~/ perPage) ||
        items.length > perPage ||
        (items.isNotEmpty && offset + items.length > total) ||
        items.map((item) => item.id).toSet().length != items.length) {
      throw const FormatException('Invalid course pagination');
    }
    return (items: items, pagination: pagination);
  }

  CoursesResult<LessonCompletionResponse> completeLesson({
    required int courseId,
    required int lessonId,
  }) => _parse((data) {
    if (data.has('state')) {
      data.read<bool>('already_completed');
      final state = data.object('state');
      state.matchId('course_id', courseId);
      _localProgress(state.object('progress'));
      _completionNext(state);
      final formal = state.read<int>('formal_id');
      state.read<bool>('can_complete');
      final matches = state
          .read<List<Object?>>('items')
          .where((item) => item is Map && item['id'] == lessonId);
      state.check();
      if (formal < 0 ||
          matches.length != 1 ||
          (matches.single as Map)['type'] != 'lesson' ||
          (matches.single as Map)['completed'] != true) {
        throw const FormatException('Lesson completion was not verified');
      }
      return (lessonId: lessonId, courseId: courseId, completed: true);
    }
    final native = data.has('id');
    final result = (
      lessonId: data.matchId(native ? 'id' : 'lesson_id', lessonId),
      courseId: data.matchId('course_id', courseId),
      completed: data.fixed('completed', true, true),
    );
    if (native) {
      data.read<bool>('already_completed');
      _localProgress(data.object('progress'));
    }
    return result;
  });

  CoursesResult<CourseCompletionStatus> completion({required int courseId}) =>
      _parse((data) {
        final result = (
          courseId: data.matchId('course_id', courseId),
          completed: data.read<bool>('completed'),
          canComplete: data.read<bool>('can_complete'),
          reason: data.read<String?>('reason'),
        );
        if (result.completed && result.canComplete ||
            (result.completed || result.canComplete
                ? result.reason != null
                : !const {
                    'COMPLETION_REQUIREMENTS_UNMET',
                    'DEPENDENCY_UNAVAILABLE',
                  }.contains(result.reason))) {
          throw const FormatException('Contradictory course completion');
        }
        return result;
      });

  CoursesResult<CourseCompletionResponse> completeCourse({
    required int courseId,
  }) => _parse(
    (data) => (
      courseId: data.matchId('course_id', courseId),
      completed: data.fixed('completed', true, true),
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
      richContent: null,
      videoPlayback: _videoPlayback(data),
    ),
  );

  CoursesResult<T> _parse<T>(T Function(_Fields) parseData) {
    final Object? decoded;
    try {
      decoded = switch (_fixture) {
        final fixture? => jsonDecode(fixture.json),
        null => _decoded,
      };
    } on FormatException {
      throw const FormatException('Malformed Courses JSON');
    }
    final envelope = _Fields(decoded);
    final meta = envelope.object('meta');
    final requestId = meta.read<String>('request_id');
    if (requestId.isEmpty)
      throw const FormatException('Missing Courses request ID');
    meta.check();
    final success = envelope.read<bool>('success');
    final status = _fixture?.status ?? _status!;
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

List<CourseTerm> _terms(_Fields fields, String key) {
  final seen = <int>{};
  return List.unmodifiable(
    fields.list(key, _term).where((term) => seen.add(term.id)),
  );
}

CourseTerm _term(_Fields fields) => (
  id: fields.read<int>('id'),
  name: fields.read<String>('name'),
  slug: fields.read<String>('slug'),
);

QuizAttemptSummary _quizAttempt(
  _Fields fields, {
  required bool stageA,
  required bool qualified,
}) {
  final id = fields.id('attempt_id');
  final status = fields.read<String>('status');
  if (status == 'attempt_started' || qualified && status == 'expired_pending') {
    return (
      id: id,
      status: status,
      result: null,
      totalMarks: null,
      earnedMarks: null,
      active: true,
    );
  }
  final result = fields.read<String?>('result');
  final totalMarks = fields.finiteNumber('total_marks');
  final earnedMarks = fields.finiteNumber('earned_marks');
  if (qualified) {
    fields.finiteNumber('percent');
    fields.read<int>('answered');
    fields.read<int>('total_questions');
    fields.read<String>('started_at');
    fields.read<String>('ended_at');
    fields.read<int>('duration_seconds');
    fields.read<String?>('deadline');
    fields.fixed('answer_reveal', false, true);
  }
  if (stageA &&
      (totalMarks < 0 || earnedMarks < 0 || earnedMarks > totalMarks)) {
    throw const FormatException('Invalid Stage A attempt marks');
  }
  if (!(switch (status) {
    'attempt_ended' => const {'pass', 'fail', 'pending'}.contains(result),
    'attempt_timeout' || 'review_required' => result == null,
    _ => false,
  })) {
    throw const FormatException('Invalid read-only quiz attempt');
  }
  return (
    id: id,
    status: status,
    result: result,
    totalMarks: totalMarks,
    earnedMarks: earnedMarks,
    active: false,
  );
}

LearningCourseCard _learningCard(_Fields fields) {
  // LocalWP 0.3.2-local.10 supplies a classification alongside the
  // separate optional pricing DTO. Classification does not grant access.
  if (fields.has('price_type') &&
      !const {
        'free',
        'paid',
        'unknown',
      }.contains(fields.read<String>('price_type'))) {
    throw const FormatException('Unexpected course price classification');
  }
  return (
    id: fields.id('id'),
    title: fields.read<String>('title'),
    slug: fields.read<String>('slug'),
    thumbnailUrl: fields.read<String?>('thumbnail_url'),
    categories: _terms(fields, 'categories'),
    tags: _terms(fields, 'tags'),
    pricing: fields.nullableObject('pricing', _pricing),
  );
}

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
    id: fields.id('id'),
    topicId: fields.id('topic_id'),
    title: fields.read<String>('title'),
    type: _itemType(fields),
    accessible: fields.read<bool>('accessible'),
    reason: fields.read<String?>('reason'),
    unlockMessage: null,
    mobileAvailable: fields.read<bool>('mobile_available'),
    completed: fields.read<bool?>('completed'),
  );
  if (item.type == CourseItemType.quiz &&
      (item.mobileAvailable || item.completed != null)) {
    throw const FormatException('Unexpected quiz availability or completion');
  }
  if (item.type == CourseItemType.lesson && item.completed == null) {
    throw const FormatException('Missing reading completion state');
  }
  return item;
}

String? _unlockText(String? message) {
  if (message == null) return null;
  var text = richContentPlainText(message);
  // Some Tutor messages contain entity-escaped markup inside the HTML.
  if (text.contains('<')) text = richContentPlainText(text);
  return text.isEmpty ? null : text;
}

CurriculumItem _localCurriculumItem(
  _Fields fields,
  int topicId, {
  bool full = false,
  bool stageA = false,
  bool nativeQuizNavigation = false,
}) {
  final type = switch (fields.read<String>('type')) {
    'lesson' => CourseItemType.lesson,
    'quiz' => CourseItemType.quiz,
    'assignment' when full => CourseItemType.assignment,
    'meeting' when full => CourseItemType.meeting,
    'other' when full => CourseItemType.other,
    _ => throw const FormatException('Unexpected course item type'),
  };
  if (full) fields.read<String>('native_type');
  final access = fields.read<String>('access');
  final lockReason = full ? fields.read<String?>('lock_reason') : null;
  if (stageA &&
      (!const {'available', 'locked'}.contains(access) ||
          (access == 'locked' &&
              !const {
                'CONTENT_LOCKED',
                'DEPENDENCY_UNAVAILABLE',
              }.contains(lockReason)) ||
          (access == 'available' && lockReason != null))) {
    throw const FormatException('Contradictory Stage A item access');
  }
  final completed = fields.read<bool?>('completed');
  final lessonType =
      !stageA && type == CourseItemType.quiz && !fields.has('lesson_type')
      ? null
      : fields.read<String?>('lesson_type');
  final unlockMessage = stageA || fields.has('unlock_message')
      ? fields.read<String?>('unlock_message')
      : null;
  final mobileAvailable = full
      ? fields.read<bool>('mobile_available')
      : type == CourseItemType.lesson && lessonType == 'reading';
  final supportedMobileType =
      type == CourseItemType.lesson && lessonType == 'reading' ||
      nativeQuizNavigation &&
          type == CourseItemType.quiz &&
          lessonType == null &&
          completed != null;
  if (stageA &&
      (mobileAvailable
          ? access != 'available' || !supportedMobileType
          : lessonType != null)) {
    throw const FormatException('Contradictory Stage A mobile availability');
  }
  return (
    id: fields.id('id'),
    topicId: topicId,
    title: fields.read<String>('title'),
    type: type,
    accessible: access == 'available',
    reason: access == 'locked' ? (lockReason ?? 'CONTENT_LOCKED') : null,
    unlockMessage: access == 'locked' ? _unlockText(unlockMessage) : null,
    mobileAvailable: mobileAvailable,
    completed: completed,
  );
}

VideoPlaybackEligibility? _videoPlayback(_Fields data) {
  if (!data.has('video_playback')) return null;
  try {
    return data.nullableObject('video_playback', (video) {
      final hasVideo = video.read<bool?>('has_video');
      final hasSupportedVideo = video.read<bool?>('has_supported_video');
      final eligible = video.read<bool>('eligible');
      final available = video.read<bool>('service_available');
      final service = video.read<String>('service_status');
      video.fixed('lesson_access', 'available', true);
      video.fixed('content_drip_locked', false, true);
      final canPlay = video.read<bool>('can_play');
      final reason = video.read<String?>('reason_code');
      final knownReason = switch (reason) {
        null => canPlay,
        'NO_VIDEO' =>
          hasVideo == false && hasSupportedVideo == false && !eligible,
        'VIDEO_UNSUPPORTED' =>
          hasVideo == true && hasSupportedVideo == false && !eligible,
        'VIDEO_ACCESS_DENIED' =>
          hasVideo == true && hasSupportedVideo == true && !eligible,
        'VIDEO_SERVICE_DISABLED' => eligible && service == 'disabled',
        'VIDEO_SERVICE_UNAVAILABLE' => eligible && service == 'unavailable',
        'VIDEO_ELIGIBILITY_UNAVAILABLE' => !eligible,
        _ => false,
      };
      if (!knownReason ||
          !const {'available', 'disabled', 'unavailable'}.contains(service) ||
          available != (service == 'available') ||
          (eligible && (hasVideo != true || hasSupportedVideo != true)) ||
          canPlay != (eligible && available) ||
          canPlay != (reason == null)) {
        throw const FormatException('Invalid video eligibility');
      }
      return (
        canPlay: canPlay,
        hasVideo: hasVideo,
        hasSupportedVideo: hasSupportedVideo,
      );
    });
  } on FormatException {
    return null;
  }
}

LearningProgress _localProgress(_Fields fields) {
  final completed = fields.read<int>('completed_items');
  final total = fields.read<int>('total_items');
  final percent = fields.finiteNumber('percent');
  fields.check();
  if (completed < 0 || total < completed || percent < 0 || percent > 100) {
    throw const FormatException('Invalid native progress');
  }
  return (completedItems: completed, totalItems: total, percent: percent);
}

int? _completionNext(_Fields fields) {
  final next = fields.read<int?>('next_item_id');
  if (next != null && (next < 1 || next > 9999999999))
    throw const FormatException('Invalid next item');
  return next;
}

/// Reads required fields, including explicitly nullable keys, and rejects
/// additional fields at every object boundary.
class _Fields {
  _Fields(Object? value)
    : _remaining = value is Map<String, Object?>
          ? Map.of(value)
          : throw const FormatException('Expected a Courses object');

  final Map<String, Object?> _remaining;

  bool has(String key) => _remaining.containsKey(key);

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
    final value = id(key);
    if (value != expected) {
      throw CoursesIdentityMismatch(key);
    }
    return value;
  }

  int id(String key) {
    final value = read<int>(key);
    if (value < 1 || value > 9999999999) {
      throw FormatException('Invalid Courses identifier: $key');
    }
    return value;
  }

  void check() {
    if (_remaining.isNotEmpty) {
      throw const FormatException('Unexpected Courses fields');
    }
  }
}

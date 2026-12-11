import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../shared/plain_fixture_text.dart';
import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_session/fixture_session_controller.dart';
import '../courses_contract/course_responses.dart';
import '../courses_repository/protected_learning_repository.dart';

final class LocalLearningController extends ChangeNotifier {
  LocalLearningController(this.repository)
    : session = repository.courses.session,
      _scope = repository.courses.session.accountScope {
    session.addListener(_sessionChanged);
    _scheduleExpiry();
  }

  final ProtectedLearningRepository repository;
  final FixtureSessionController session;
  final int? _scope;
  Timer? _expiry;
  bool _disposed = false;
  bool _busy = false;
  bool _entitled = false;
  LocalCurriculumResponse? _curriculum;
  LocalCourseCompletion? _completion;
  ProtectedLessonResponse? _lesson;
  bool _lessonCompletionNeedsCheck = false;
  String? _notice;
  String? _completionIssue;

  bool get sameAccount =>
      !_disposed && _scope != null && _scope == session.accountScope;
  bool get active =>
      sameAccount &&
      repository.canRead &&
      !session.accessTokenExpired &&
      session.presentation.status != FixtureSessionStatus.refreshing;
  bool get busy => _busy && sameAccount;
  LocalCurriculumResponse? get curriculum =>
      active && _entitled ? _curriculum : null;
  LocalCourseCompletion? get completion =>
      active && _entitled && repository.canReadCompletion ? _completion : null;
  LearningProgress? get progress => repository.canReadProgress
      ? curriculum?.progress ?? completion?.progress
      : null;
  ProtectedLessonResponse? get lesson => active && _entitled ? _lesson : null;
  String? get notice => sameAccount ? _notice : null;
  String? get completionIssue => active && _entitled ? _completionIssue : null;
  int? get nextLessonId {
    final next = curriculum?.curriculum.nextLessonId;
    return next != null && canOpenLesson(next) ? next : null;
  }

  bool canOpenLesson(int id) => !busy && _availableReading(id);

  bool _availableReading(int id, {bool incomplete = false}) =>
      repository.supportsLesson(id) &&
      (curriculum?.curriculum.items.any(
            (item) =>
                item.id == id &&
                isAccessibleReading(item) &&
                (!incomplete || item.completed == false),
          ) ??
          false);

  bool get canCompleteCourse =>
      !busy &&
      repository.canSubmitCourse &&
      curriculum != null &&
      completion?.canComplete == true;

  bool get canCompleteLesson =>
      !busy &&
      !_lessonCompletionNeedsCheck &&
      repository.canSubmitLesson &&
      lesson?.completed == false &&
      plainFixtureText(lesson!.contentHtml, localReading: true) != null &&
      _availableReading(lesson!.id, incomplete: true);

  bool get canCheckLessonCompletion =>
      !busy && lesson != null && _lessonCompletionNeedsCheck;

  Future<void> refresh() => _run(() async {
    _lesson = null;
    _lessonCompletionNeedsCheck = false;
    if (await _confirmEntitlement()) await _readCourse();
  });

  Future<void> openLesson(int id, {bool resume = false}) => _run(() async {
    _lesson = null;
    _lessonCompletionNeedsCheck = false;
    if (!await _confirmEntitlement()) return;
    final result = await repository.curriculum();
    if (!sameAccount) return;
    _curriculum = _data(result);
    if (!_availableReading(id, incomplete: resume) ||
        (resume && _curriculum?.curriculum.nextLessonId != id)) {
      _notice = _curriculum == null
          ? _failure(
              result,
              'Curriculum could not be verified.',
              repository.controlledLocal,
            )
          : 'This reading lesson is unavailable.';
      return;
    }
    final response = await repository.lesson(id);
    if (!sameAccount) return;
    _lesson = _data(response);
    if (_lesson == null)
      _notice = _failure(
        response,
        'Reading lesson could not be loaded.',
        repository.controlledLocal,
      );
  });

  Future<void> completeLesson() {
    if (!canCompleteLesson) return Future.value();
    final reading = _lesson!;
    return _run(() async {
      if (!await _confirmEntitlement(keepReadingOnFailure: true)) return;
      final result = await repository.curriculum();
      if (!sameAccount) return;
      _curriculum = _data(result);
      if (_curriculum?.curriculum.items.any(
            (item) => item.id == reading.id && item.completed == true,
          ) ==
          true) {
        _markReadingComplete(reading);
        _notice = 'This lesson is already complete.';
        return;
      }
      if (!_availableReading(reading.id, incomplete: true) || !active) {
        _lessonCompletionNeedsCheck = true;
        _notice =
            'Lesson completion could not be checked. Check completion status before trying again.';
        return;
      }
      final response = await repository.completeLesson(reading.id);
      if (!sameAccount) return;
      _completion = null;
      _curriculum = null;
      if (_data(response) == null) {
        _lessonCompletionNeedsCheck = true;
        _notice = _lessonCompletionFailure(
          response,
          repository.controlledLocal,
        );
        return;
      }
      _markReadingComplete(reading);
      await _readCourse();
      if (!sameAccount) return;
      _notice = _curriculum == null || _completionIssue != null
          ? 'Lesson completion confirmed. Course progress could not be fully refreshed.'
          : 'Lesson completion confirmed.';
    });
  }

  Future<void> checkLessonCompletion() {
    if (!canCheckLessonCompletion) return Future.value();
    final reading = _lesson!;
    return _run(() async {
      if (!await _confirmEntitlement(keepReadingOnFailure: true)) return;
      final response = await repository.lesson(reading.id);
      if (!sameAccount) return;
      final verified = _data(response);
      if (verified == null) {
        if (response?.status == 403 || response?.status == 404) _lesson = null;
        _notice = 'Lesson completion status could not be verified.';
        return;
      }
      _lesson = verified;
      await _readCourse();
      if (!sameAccount) return;
      _lessonCompletionNeedsCheck =
          !verified.completed &&
          !_availableReading(reading.id, incomplete: true);
      _notice = verified.completed
          ? 'Lesson completion confirmed.'
          : _lessonCompletionNeedsCheck
          ? 'This lesson is incomplete. Completion availability could not be verified.'
          : 'This lesson is incomplete.';
    });
  }

  void _markReadingComplete(ProtectedLessonResponse reading) {
    _lesson = (
      id: reading.id,
      courseId: reading.courseId,
      title: reading.title,
      contentHtml: reading.contentHtml,
      completed: true,
    );
    _lessonCompletionNeedsCheck = false;
  }

  Future<void> completeCourse() {
    if (!canCompleteCourse) return Future.value();
    return _run(() async {
      if (!await _confirmEntitlement()) return;
      final eligibility = await repository.completion();
      if (!sameAccount) return;
      _completion = _data(eligibility);
      if (!active || _completion?.canComplete != true) {
        _notice = _failure(
          eligibility,
          'Course completion is unavailable.',
          repository.controlledLocal,
        );
        return;
      }
      final response = await repository.completeCourse();
      if (!sameAccount) return;
      _curriculum = null;
      _completion = _data(response);
      if (_completion == null) {
        _notice = _failure(
          response,
          'Course completion could not be confirmed. Refresh to check its status.',
          repository.controlledLocal,
        );
        return;
      }
      await _readCourse(confirmed: _completion);
      if (sameAccount) _notice = 'Course completion confirmed.';
    });
  }

  Future<void> _run(Future<void> Function() operation) async {
    if (!sameAccount || _busy || !repository.canRead) return;
    _busy = true;
    _notice = null;
    notifyListeners();
    try {
      await operation();
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<bool> _confirmEntitlement({bool keepReadingOnFailure = false}) async {
    final result = await repository.entitlement();
    if (!sameAccount) return false;
    final entitlement = _data(result);
    if (keepReadingOnFailure &&
        entitlement == null &&
        !const {401, 403, 404}.contains(result?.status)) {
      _lessonCompletionNeedsCheck = true;
      _notice =
          'Lesson completion could not be checked. Course access could not be reverified.';
      return false;
    }
    _entitled = entitlement?.entitled == true;
    if (!_entitled) {
      _curriculum = null;
      _completion = null;
      _completionIssue = null;
      _lesson = null;
      _notice = _failure(
        result,
        'Course entitlement was not confirmed.',
        repository.controlledLocal,
      );
    }
    return _entitled;
  }

  Future<void> _readCourse({LocalCourseCompletion? confirmed}) async {
    final (curriculum, completion) = await (
      repository.curriculum(),
      repository.canReadCompletion
          ? repository.completion()
          : Future<AccountsResult<LocalCourseCompletion>?>.value(),
    ).wait;
    if (!sameAccount) return;
    _curriculum = _data(curriculum);
    // A confirmed mutation can supply completion when the refresh is unavailable.
    final status = _data(completion);
    _completion = completion?.status == 403
        ? null
        : confirmed != null && status?.completed != true
        ? confirmed
        : status;
    _completionIssue = repository.canReadCompletion && _data(completion) == null
        ? _failure(
            completion,
            'Course completion status could not be verified.',
            repository.controlledLocal,
          )
        : null;
    if (_curriculum == null)
      _notice = _failure(
        curriculum,
        'Curriculum could not be verified.',
        repository.controlledLocal,
      );
  }

  void _sessionChanged() {
    if (!sameAccount || !repository.canRead) {
      _entitled = false;
      _curriculum = null;
      _completion = null;
      _lesson = null;
    }
    _scheduleExpiry();
    if (!_disposed) notifyListeners();
  }

  void _scheduleExpiry() {
    _expiry?.cancel();
    final remaining = session.remainingAccessTime;
    if (sameAccount && remaining != null && remaining > Duration.zero) {
      _expiry = Timer(remaining, () {
        if (!_disposed) notifyListeners();
      });
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _expiry?.cancel();
    session.removeListener(_sessionChanged);
    super.dispose();
  }
}

T? _data<T>(AccountsResult<T>? result) =>
    result is AccountsSuccess<T> ? result.data : null;

String _lessonCompletionFailure(AccountsResult<Object?>? result, bool local) {
  final code = result is AccountsApiFailure<Object?> ? result.wireCode : null;
  return switch ((result?.status, code)) {
    (503, 'DEPENDENCY_UNAVAILABLE') when local =>
      'Lesson completion is unavailable on LocalWP (HTTP 503, DEPENDENCY_UNAVAILABLE). Check completion status before trying again.',
    (503, _) when local =>
      'Lesson completion is unavailable on LocalWP. Check completion status before trying again.',
    (503, _) =>
      'Lesson completion is temporarily unavailable. Check completion status before trying again.',
    (403, 'CONTENT_LOCKED') =>
      'Lesson completion is blocked because this lesson is locked.',
    (403, _) => 'The server denied lesson completion.',
    (401, _) =>
      'Lesson completion was interrupted by session expiry. Check completion status before trying again.',
    _ =>
      'Lesson completion could not be confirmed. Check completion status before trying again.',
  };
}

String _failure(AccountsResult<Object?>? result, String fallback, bool local) =>
    switch (result) {
      AccountsApiFailure(:final status, :final wireCode) => switch ((
        status,
        wireCode,
      )) {
        (403, 'CONTENT_LOCKED') => 'Content locked.',
        (403, _) => 'Course access was denied.',
        (401, _) =>
          'The session needs to be refreshed. No completion was retried.',
        (409, _) =>
          'Completion could not be confirmed. Refresh to check its status.',
        (503, _) =>
          local
              ? 'The LocalWP learning service is unavailable.'
              : 'The learning service is temporarily unavailable.',
        _ => fallback,
      },
      _ => fallback,
    };

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../shared/plain_fixture_text.dart';
import '../../shared/pilot_diagnostics.dart';
import '../../shared/rich_content.dart' show richContentPlainText;
import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_session/fixture_session_controller.dart';
import '../courses_contract/course_responses.dart';
import '../courses_repository/protected_learning_repository.dart';
import '../courses_repository/session_courses_repository.dart';

final class LocalLearningController extends ChangeNotifier {
  LocalLearningController(
    this.repository, {
    DateTime Function()? clock,
    this.requiresListedEnrollment = false,
    this.recoverNavigation = false,
    this.useNativeSummary = false,
  }) : session = repository.courses.session,
       _scope = repository.courses.session.accountScope,
       _clock = clock ?? DateTime.now {
    session.addListener(_sessionChanged);
    repository.courses.addListener(_sessionChanged);
    _observedAuthorization = session.authorizationContext;
    _enrollmentPage = repository.courses.retainedEnrollmentPage(
      repository.courseId,
    );
    _scheduleExpiry();
  }

  final ProtectedLearningRepository repository;
  final FixtureSessionController session;
  final int? _scope;
  final DateTime Function() _clock;
  final bool requiresListedEnrollment;
  final bool recoverNavigation;
  final bool useNativeSummary;
  ({int scope, int revision})? _observedAuthorization;
  ({int scope, int revision})? _pendingRecovery;
  ({int id, bool resume})? _readingRoute;
  bool _recovering = false;
  int? _enrollmentPage;
  NativeCompletionLearning? get _native =>
      repository.courses.generalAcademicCompletion &&
          repository is NativeCompletionLearning
      ? repository as NativeCompletionLearning
      : null;
  bool get _listed =>
      !requiresListedEnrollment ||
      repository.courses.hasRetainedEnrollment(repository.courseId);
  static const _summaryFreshness = Duration(seconds: 45);
  DateTime? _summaryVerifiedAt;
  ({int scope, int revision})? _entitlementContext;
  Timer? _expiry;
  bool _disposed = false;
  bool _busy = false;
  bool _entitled = false;
  LocalCurriculumResponse? _curriculum;
  LocalCourseCompletion? _completion;
  ProtectedLessonResponse? _lesson;
  int? _deniedLessonId;
  bool _lessonCompletionNeedsCheck = false;
  bool _courseCompletionNeedsCheck = false;
  bool _submittingLesson = false;
  bool _resumePending = false;
  String? _notice;
  String? _completionIssue;

  bool get sameAccount =>
      !_disposed && _scope != null && _scope == session.accountScope;
  bool get active =>
      sameAccount &&
      repository.canRead &&
      _listed &&
      session.authorizationContext != null;
  bool get _authorizedCourse =>
      active &&
      _entitled &&
      _entitlementContext == session.authorizationContext;
  bool get busy => (_busy || _recovering) && sameAccount;
  LocalCurriculumResponse? get curriculum => !_authorizedCourse
      ? null
      : useNativeSummary || _native != null
      ? repository.courses.cachedNativeCurriculum(repository.courseId)
      : _curriculum;
  LocalCourseCompletion? get completion =>
      _authorizedCourse && repository.canReadCompletion
      ? (_native == null ? _completion : _native!.nativeCompletionStatus)
      : null;
  LearningProgress? get progress => repository.canReadProgress
      ? curriculum?.progress ?? completion?.progress
      : null;
  LearningProgress? get detailedProgress => completion?.progress ?? progress;
  ProtectedLessonResponse? get lesson {
    final reading = _lesson;
    return _authorizedCourse &&
            reading != null &&
            (_curriculum == null || _availableReading(reading.id))
        ? reading
        : null;
  }

  String? get notice => sameAccount ? _notice : null;
  String? get completionIssue => _authorizedCourse ? _completionIssue : null;
  int? get nextItemId {
    if (_native != null) return curriculum?.nextItemId;
    final status = completion;
    return status?.reconciliationRequired != null
        ? status?.nextItemId
        : curriculum?.nextItemId;
  }

  int? get nextLessonId {
    final next = nextItemId;
    return next != null && canOpenLesson(next) ? next : null;
  }

  bool canOpenLesson(int id) => !busy && _availableReading(id);

  ({int? previous, int? next}) get adjacentLessons {
    final current = lesson;
    final items = curriculum?.curriculum.items;
    if (busy || current == null || items == null) {
      return (previous: null, next: null);
    }
    final position = items.indexWhere((item) => item.id == current.id);
    if (position < 0) return (previous: null, next: null);
    return (
      previous: items.take(position).where(_canNavigateTo).lastOrNull?.id,
      next: items.skip(position + 1).where(_canNavigateTo).firstOrNull?.id,
    );
  }

  bool isLessonLocked(CurriculumItem item) =>
      item.reason == 'CONTENT_LOCKED' ||
      item.reason == 'DEPENDENCY_UNAVAILABLE' ||
      item.id == _deniedLessonId;

  bool _canNavigateTo(CurriculumItem item) =>
      !isLessonLocked(item) &&
      isAccessibleReading(item) &&
      repository.supportsLesson(item.id);

  bool _availableReading(int id, {bool incomplete = false}) =>
      repository.supportsLesson(id) &&
      (curriculum?.curriculum.items.any(
            (item) =>
                item.id == id &&
                _canNavigateTo(item) &&
                (!incomplete || item.completed == false),
          ) ??
          false);

  bool get canCompleteCourse =>
      !busy &&
      !_courseCompletionNeedsCheck &&
      !_pendingCompletion() &&
      repository.canSubmitCourse &&
      curriculum != null &&
      (!repository.controlledLocal || _summaryVerifiedAt != null) &&
      completion?.canComplete == true &&
      completion?.completed == false;

  bool get canCompleteLesson =>
      !busy &&
      !_lessonCompletionNeedsCheck &&
      repository.canSubmitLesson &&
      lesson?.completed == false &&
      !_pendingCompletion(lesson!.id) &&
      completion?.lessons[lesson!.id]?.canComplete == true &&
      (_native != null || _hasLessonReading(lesson!)) &&
      _availableReading(lesson!.id, incomplete: true);

  bool _pendingCompletion([int? lessonId]) => switch (repository) {
    final CompletionRecovery recovery => recovery.completionNeedsReconciliation(
      lessonId,
    ),
    _ => false,
  };

  bool _hasLessonReading(ProtectedLessonResponse reading) {
    if (reading.richContent case final rich?) {
      return rich.images.isNotEmpty ||
          richContentPlainText(reading.contentHtml).isNotEmpty;
    }
    return plainFixtureText(reading.contentHtml, localReading: true) != null;
  }

  Future<Uint8List?> loadReadingImage(String key) async {
    final reading = lesson;
    final provider = repository;
    if (reading == null || provider is! RichLearningRepository) return null;
    final image = await provider.image(reading, key);
    if (!identical(lesson, reading)) return null;
    if (!provider.hasReadingAccess(reading)) {
      _hideLesson('Lesson access could not be verified.');
      if (repository.controlledLocal) {
        await _run(() => _refreshAfterLessonDenial(reading.id));
      }
      return null;
    }
    return image;
  }

  double get readingOffset {
    final reading = lesson;
    final provider = repository;
    return reading != null && provider is RichLearningRepository
        ? provider.readingOffset(reading)
        : 0;
  }

  void saveReadingOffset(double offset) {
    final reading = lesson;
    final provider = repository;
    if (reading != null && provider is RichLearningRepository) {
      provider.saveReadingOffset(reading, offset);
    }
  }

  bool get canCheckLessonCompletion =>
      !busy &&
      lesson?.completed == false &&
      (_lessonCompletionNeedsCheck ||
          _pendingCompletion(lesson!.id) ||
          completion?.reconciliationRequired == true);
  bool get submittingLesson => sameAccount && _submittingLesson;
  bool _submittingCourse = false;
  bool get submittingCourse => sameAccount && _submittingCourse;
  bool get canCheckCourseCompletion =>
      _native != null &&
      _authorizedCourse &&
      !busy &&
      (_courseCompletionNeedsCheck ||
          _pendingCompletion() ||
          completion?.reconciliationRequired != false);
  bool get checkingLessonSubmission =>
      submittingLesson && _lessonCompletionNeedsCheck;

  Future<void> refresh({bool force = true, bool summary = false}) {
    _readingRoute = null;
    if (useNativeSummary &&
        !force &&
        repository.courses.cachedNativeCurriculum(
              repository.courseId,
              fresh: true,
            ) !=
            null) {
      if (_authorizedCourse) return Future.value();
      return _run(() async {
        await _confirmEntitlement();
      });
    }
    final verified = _summaryVerifiedAt;
    if (!force && curriculum != null && verified != null) {
      final age = _clock().difference(verified);
      if (!age.isNegative && age < _summaryFreshness) return Future.value();
    }
    return _run(() async {
      _lesson = null;
      _lessonCompletionNeedsCheck = false;
      if (await _confirmEntitlement(reuseCurriculum: !force)) {
        await _readCourse(summary: summary);
      }
    });
  }

  Future<void> refreshProgress() {
    if (!repository.courses.productionRichReading ||
        !repository.canReadCompletion) {
      return refresh();
    }
    return _run(() async {
      if (!_authorizedCourse) {
        if (!await _confirmEntitlement(reuseCurriculum: true)) return;
        await _readCourse(summary: true);
      }
      final authorization = session.authorizationContext;
      final result = await repository.completion();
      if (!_authorizedCourse || authorization != session.authorizationContext)
        return;
      if (_courseAccessDenied(result)) {
        _invalidateCourse();
      }
      _completion = _data(result);
      _completionIssue = _native != null
          ? _nativeCompletionIssue(result)
          : _completion == null
          ? _failure(result, 'Course progress could not be verified.', false)
          : null;
    });
  }

  Future<void> syncNativeProgress() {
    if (!repository.controlledLocal || !sameAccount) return Future.value();
    if (_busy) {
      _resumePending = true;
      return Future.value();
    }
    return _run(() async {
      if (!await _confirmEntitlement()) return;
      await _readCourse(
        summary: useNativeSummary,
        retainCurriculumOnFailure: true,
      );
    });
  }

  Future<void> retry({int? lessonId, bool resume = false}) async {
    if (!sameAccount) return;
    if (repository.courses.productionRichReading &&
        (session.authorizationSuspended ||
            session.accessTokenExpired ||
            !repository.canRead)) {
      await session.currentUser();
      if (session.authorizationContext == null || busy) return;
    }
    if (!_listed) await repository.courses.learning();
    if (lessonId == null) {
      await refresh();
    } else {
      await openLesson(lessonId, resume: resume, forceCurriculum: true);
    }
  }

  Future<void> afterReading() {
    _readingRoute = null;
    if (_native != null && _authorizedCourse) {
      _lesson = null;
      return refreshProgress();
    }
    final canWrite = repository.canSubmitLesson || repository.canSubmitCourse;
    // Retain the current authorized outline on a read-only return.
    // The next lesson opening still verifies entitlement and item access.
    if (!canWrite &&
        _authorizedCourse &&
        curriculum != null &&
        (recoverNavigation || repository.controlledLocal)) {
      _lesson = null;
      return Future.value();
    }
    if (repository.controlledLocal) return refresh();
    return refresh(force: lesson?.richContent == null || canWrite);
  }

  Future<void> openLesson(
    int id, {
    bool resume = false,
    bool forceCurriculum = false,
  }) {
    if (recoverNavigation) _readingRoute = (id: id, resume: resume);
    return _openLesson(id, resume: resume, forceCurriculum: forceCurriculum);
  }

  Future<void> _openLesson(
    int id, {
    required bool resume,
    bool forceCurriculum = false,
  }) => _run(() async {
    if (repository case final VideoLearningRepository video) {
      video.clearVideoEligibility();
    }
    _lesson = null;
    _lessonCompletionNeedsCheck = false;
    // The lesson read still verifies current access. Resume also needs a fresh
    // server-selected next_item_id, which the progress endpoint does not carry.
    if (!await _confirmEntitlement(
      reuseCurriculum: !resume && !forceCurriculum,
    ))
      return;
    final result = await repository.curriculum();
    if (!sameAccount) return;
    _curriculum = _data(result);
    _recordCurriculumAuthorization(result);
    if (!_availableReading(id, incomplete: resume) ||
        (resume && _curriculum?.curriculum.nextLessonId != id)) {
      _notice = _curriculum == null
          ? _failure(
              result,
              'Curriculum could not be verified.',
              repository.controlledLocal,
            )
          : _lockedMessage(id) ?? 'This reading lesson is unavailable.';
      return;
    }
    final authorization = session.authorizationContext;
    final response = await repository.lesson(id);
    if (!sameAccount) return;
    if ((repository.controlledLocal ||
            repository.courses.productionRichReading) &&
        isContentLocked(response)) {
      await _recordLessonLock(id);
      return;
    }
    final reading = _data(response);
    if ((repository.controlledLocal ||
            repository.courses.productionRichReading) &&
        reading != null) {
      final recorded = _curriculum?.curriculum.items
          .where((item) => item.id == id)
          .firstOrNull;
      if (recorded != null && recorded.completed != reading.completed) {
        if (!await _confirmEntitlement()) return;
        final refreshed = await repository.curriculum();
        if (!sameAccount || session.authorizationContext != authorization)
          return;
        _curriculum = _data(refreshed);
        _recordCurriculumAuthorization(refreshed);
        if (!_availableReading(id)) {
          _notice =
              _lockedMessage(id) ?? 'Lesson access could not be verified.';
          return;
        }
      }
    }
    _lesson = _authorizedCourse ? reading : null;
    if (_lesson?.completed == false && repository.canSubmitLesson) {
      final status = await repository.completion();
      if (!_authorizedCourse || session.authorizationContext != authorization)
        return;
      _completion = _data(status);
      if (_completion?.lessons[id]?.completed == true)
        _markReadingComplete(_lesson!);
    }
    if (_courseAccessDenied(response)) _invalidateCourse();
    if (_lesson == null)
      _notice = _failure(
        response,
        'Reading lesson could not be loaded.',
        repository.controlledLocal,
      );
  });

  static bool isContentLocked(AccountsResult<Object?>? result) =>
      result is AccountsApiFailure<Object?> &&
      result.status == 403 &&
      result.wireCode == 'CONTENT_LOCKED';

  Future<void> lockOpenLesson(int id) async {
    if ((repository.controlledLocal ||
            repository.courses.productionRichReading) &&
        lesson?.id == id) {
      await _run(() => _recordLessonLock(id));
    }
  }

  Future<void> _recordLessonLock(int id) async {
    _deniedLessonId = id;
    if (repository.controlledLocal) {
      _summaryVerifiedAt = null;
      _completion = null;
    }
    _hideLesson(_lockedMessage(id) ?? 'Content locked.');
    await _refreshAfterLessonDenial(id);
  }

  void _hideLesson(String message) {
    _lesson = null;
    if (repository case final VideoLearningRepository video) {
      video.clearVideoEligibility();
    }
    if (repository case final RichLearningRepository rich) {
      rich.invalidateReadingAccess();
    }
    _notice = message;
    if (!_disposed) notifyListeners();
  }

  Future<bool> refreshVideoEligibility(int id, {bool forGrant = false}) async {
    final video = repository;
    final authorization = session.authorizationContext;
    if (video is! VideoLearningRepository ||
        authorization == null ||
        lesson?.id != id)
      return false;
    final result = await video.refreshVideoEligibility(id, forGrant: forGrant);
    final reading = lesson;
    if (reading == null ||
        reading.id != id ||
        authorization != session.authorizationContext)
      return false;
    if (isContentLocked(result)) {
      await lockOpenLesson(id);
      return false;
    }
    if (const {401, 403, 404}.contains(result?.status)) {
      _hideLesson('Lesson access could not be verified.');
      return false;
    }
    if (forGrant && isTemporaryCoursesFailure(result)) return false;
    final eligibility = _data(result)?.videoPlayback;
    _lesson = (
      id: reading.id,
      courseId: reading.courseId,
      title: reading.title,
      contentHtml: reading.contentHtml,
      completed: reading.completed,
      richContent: reading.richContent,
      videoPlayback: eligibility,
    );
    notifyListeners();
    return eligibility?.canPlay == true && video.canPlayVideo(id);
  }

  String? _lockedMessage(int id) {
    final item = curriculum?.curriculum.items
        .where((item) => item.id == id)
        .firstOrNull;
    return item != null && isLessonLocked(item)
        ? item.unlockMessage ?? 'Content locked.'
        : null;
  }

  Future<void> _refreshAfterLessonDenial(int id) async {
    final authorization = session.authorizationContext;
    if (repository.courses.productionRichReading &&
        !await _confirmEntitlement()) {
      return;
    }
    final result = await repository.curriculum();
    if (!sameAccount || session.authorizationContext != authorization) return;
    if (_data(result) case final outline?) {
      _curriculum = outline;
    } else if (_courseAccessDenied(result)) {
      _invalidateCourse();
    }
    _notice = _lockedMessage(id) ?? 'Lesson access could not be verified.';
  }

  Future<void> completeLesson() {
    if (!canCompleteLesson) return Future.value();
    final reading = _lesson!;
    if (_native != null) return _submitGeneralCompletion(reading.id);
    return _run(() async {
      if (!await _confirmEntitlement(keepReadingOnFailure: true)) return;
      final result = await repository.curriculum();
      if (!sameAccount) return;
      _curriculum = _data(result);
      _recordCurriculumAuthorization(result);
      if (repository.controlledLocal && _lockedMessage(reading.id) != null) {
        _hideLesson(_lockedMessage(reading.id)!);
        return;
      }
      if (_availableReading(reading.id) &&
          _curriculum?.curriculum.items.any(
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
      final authorization = session.authorizationContext;
      final response = await repository.completeLesson(reading.id);
      if (!_authorizedCourse || authorization != session.authorizationContext) {
        return;
      }
      if (repository.controlledLocal && isContentLocked(response)) {
        await _recordLessonLock(reading.id);
        return;
      }
      if (repository.controlledLocal &&
          _wireCode(response) == 'ACCESS_DENIED') {
        _invalidateCourse();
        _notice = 'The server denied lesson access.';
        return;
      }
      _completion = null;
      if (_data(response) == null) {
        _summaryVerifiedAt = null;
        _lessonCompletionNeedsCheck = true;
        if (const {400, 401, 403, 404, 405, 422}.contains(response?.status)) {
          _notice = _lessonCompletionFailure(response);
          return;
        }
        notifyListeners();
        // A failed acknowledgement can arrive after Tutor has written the
        // record. Read course state once and never replay the POST.
        await _readCourse(retainCurriculumOnFailure: true);
        final currentLesson = lesson;
        if (currentLesson?.id != reading.id ||
            authorization != session.authorizationContext) {
          return;
        }
        if (_completion?.lessons[reading.id]?.completed == true) {
          _markReadingComplete(currentLesson!);
          _notice = 'Lesson completion confirmed.';
        } else {
          _notice =
              'Lesson completion could not yet be confirmed. Check completion status before trying again.';
        }
        return;
      }
      _markReadingComplete(reading);
      _submittingLesson = false;
      notifyListeners();
      final outline = await _readCourse(confirmedLessonId: reading.id);
      if (lesson?.id != reading.id ||
          authorization != session.authorizationContext)
        return;
      final refreshed =
          outline?.curriculum.items.any(
            (item) => item.id == reading.id && item.completed == true,
          ) ==
          true;
      _notice = !refreshed || _completionIssue != null
          ? 'Lesson completion confirmed. Course progress could not be fully refreshed.'
          : 'Lesson completion confirmed.';
    }, submittingLesson: true);
  }

  Future<void> checkLessonCompletion() {
    if (!canCheckLessonCompletion) return Future.value();
    final reading = _lesson!;
    if (_native != null)
      return _run(() => _reconcileGeneralCompletion(reading.id));
    return _run(() async {
      if (!await _confirmEntitlement(keepReadingOnFailure: true)) return;
      final response = await repository.lesson(reading.id);
      if (!sameAccount) return;
      if (repository.controlledLocal && isContentLocked(response)) {
        await _recordLessonLock(reading.id);
        return;
      }
      final verified = _data(response);
      if (verified == null) {
        if (_courseAccessDenied(response)) {
          _hideLesson('Lesson access could not be verified.');
        }
        _notice = 'Lesson completion status could not be verified.';
        return;
      }
      _lesson = verified;
      await _readCourse();
      if (!sameAccount) return;
      _lessonCompletionNeedsCheck =
          lesson?.completed != true &&
          _completion?.lessons[reading.id]?.completed != true;
      if (lesson == null) return;
      _notice = lesson?.completed == true
          ? 'Lesson completion confirmed.'
          : _lessonCompletionNeedsCheck
          ? 'This lesson is incomplete. Completion availability could not be verified.'
          : 'This lesson is incomplete.';
    });
  }

  void _markReadingComplete(ProtectedLessonResponse reading) {
    _setReadingCompletion(reading, true);
    _lessonCompletionNeedsCheck = false;
  }

  void _setReadingCompletion(ProtectedLessonResponse reading, bool completed) {
    _lesson = (
      id: reading.id,
      courseId: reading.courseId,
      title: reading.title,
      contentHtml: reading.contentHtml,
      completed: completed,
      richContent: reading.richContent,
      videoPlayback: reading.videoPlayback,
    );
  }

  Future<void> completeCourse() {
    if (!canCompleteCourse) return Future.value();
    if (_native != null) return _submitGeneralCompletion();
    return _run(() async {
      if (!await _confirmEntitlement()) return;
      if (!sameAccount || !active) return;
      final response = await repository.completeCourse();
      if (!sameAccount) return;
      _completion = _data(response);
      if (_completion == null) {
        _summaryVerifiedAt = null;
        if (repository.controlledLocal && isContentLocked(response)) {
          await _readCourse();
          _notice = 'Course completion is blocked by locked content.';
          return;
        }
        if (repository.controlledLocal &&
            _wireCode(response) == 'ACCESS_DENIED') {
          _invalidateCourse();
        }
        if (response is! AccountsMutationNotDispatched &&
            (response == null ||
                response.status == 0 ||
                response.status == 409 ||
                response.status >= 500 ||
                response.status < 300 ||
                response is InvalidAccountsResponse)) {
          _courseCompletionNeedsCheck = true;
          final read = await repository.completion();
          if (!sameAccount) return;
          _completion = _data(read);
          if (_completion?.completed == true) {
            _courseCompletionNeedsCheck = false;
            await _readCourse(
              confirmed: _completion,
              retainCurriculumOnFailure: true,
            );
            if (sameAccount) _notice = 'Course completion confirmed.';
            return;
          }
        }
        _completionIssue =
            'Course completion could not be confirmed. Refresh to check its status.';
        _notice = _failure(
          response,
          _completionIssue!,
          repository.controlledLocal,
        );
        return;
      }
      await _readCourse(confirmed: _completion);
      if (sameAccount) _notice = 'Course completion confirmed.';
    });
  }

  Future<void> _submitGeneralCompletion([int? lessonId]) => _run(
    () async {
      final scope = session.authorizationContext;
      final result = await _native!.submitNativeCompletion(lessonId: lessonId);
      if (!sameAccount || scope != session.authorizationContext) return;
      if (result is AccountsSuccess<NativeCompletionMutation>) {
        if (_lesson case final reading? when reading.id == lessonId) {
          _markReadingComplete(reading);
        }
        _completionIssue = null;
        _courseCompletionNeedsCheck = false;
        if (!result.data.alreadyCompleted) {
          _notice = lessonId == null
              ? 'Course completion confirmed.'
              : 'Lesson completion confirmed.';
        }
        return;
      }
      final code = _wireCode(result);
      if (const {
            'ACCESS_DENIED',
            'NATIVE_ENROLLMENT_CONTEXT_UNVERIFIED',
          }.contains(code) ||
          result?.status == 404) {
        _invalidateCourse();
        _notice = 'Course access could not be verified.';
        return;
      }
      if (_pendingCompletion(lessonId)) {
        _lessonCompletionNeedsCheck = lessonId != null;
        _courseCompletionNeedsCheck = lessonId == null;
        notifyListeners();
        await _reconcileGeneralCompletion(lessonId);
      } else {
        _notice = switch (code) {
          'CONTENT_LOCKED_OR_UNSUPPORTED' =>
            'This lesson is locked or unavailable for completion.',
          'VIDEO_OR_NATIVE_VALIDATION_DENIED' =>
            'Complete the required lesson activity before marking it complete.',
          'COMPLETION_NOT_ALLOWED' =>
            'Course completion is currently unavailable.',
          _ =>
            'Completion is unavailable. Check completion status to update eligibility.',
        };
        if (_lesson case final reading?
            when lessonId != null &&
                completion?.lessons[lessonId]?.completed == true) {
          _markReadingComplete(reading);
          _notice = null;
        } else if (lessonId != null) {
          _lessonCompletionNeedsCheck = true;
        }
        _completionIssue = _nativeCompletionIssue(result);
      }
    },
    submittingLesson: lessonId != null,
    submittingCourse: lessonId == null,
  );

  Future<void> _reconcileGeneralCompletion(int? lessonId) async {
    final scope = session.authorizationContext;
    final result = await repository.completion();
    if (!sameAccount || scope != session.authorizationContext) return;
    if (_courseAccessDenied(result)) {
      _invalidateCourse();
      _notice = 'Course access could not be verified.';
      return;
    }
    final state = completion;
    if (lessonId != null) {
      if (_lesson case final reading?
          when state?.lessons[lessonId]?.completed == true) {
        _markReadingComplete(reading);
      } else {
        _lessonCompletionNeedsCheck =
            _pendingCompletion(lessonId) ||
            state?.reconciliationRequired != false;
      }
    }
    _courseCompletionNeedsCheck = _pendingCompletion();
    _completionIssue = _nativeCompletionIssue(result);
    _notice =
        _completionIssue ??
        (lessonId == null
            ? null
            : state?.lessons[lessonId]?.completed == true
            ? 'Lesson completion confirmed.'
            : null);
  }

  String? _nativeCompletionIssue(AccountsResult<Object?>? result) =>
      completion?.reconciliationRequired == true || _pendingCompletion()
      ? 'Completion is awaiting confirmation. Check completion status.'
      : completion?.reconciliationRequired != false
      ? _failure(result, 'Completion eligibility could not be verified.', false)
      : null;

  Future<void> _run(
    Future<void> Function() operation, {
    bool submittingLesson = false,
    bool submittingCourse = false,
  }) async {
    if (!sameAccount || _busy || !repository.canRead || !_listed) {
      if (session.coordinateProductionSession && !_disposed && !_busy) {
        debugPrint(
          'JMC_SESSION lesson work skipped reason=${!sameAccount
              ? 'account_changed'
              : !_listed
              ? 'enrolment_not_verified'
              : 'reading_not_ready'}',
        );
      }
      return;
    }
    _busy = true;
    _submittingLesson = submittingLesson;
    _submittingCourse = submittingCourse;
    _notice = null;
    notifyListeners();
    try {
      await operation();
    } finally {
      _busy = false;
      _submittingLesson = false;
      _submittingCourse = false;
      if (!_disposed) notifyListeners();
      _scheduleRecovery();
      if (_resumePending) {
        _resumePending = false;
        unawaited(syncNativeProgress());
      }
    }
  }

  Future<bool> _confirmEntitlement({
    bool keepReadingOnFailure = false,
    bool reuseCurriculum = false,
  }) async {
    _enrollmentPage =
        repository.courses.retainedEnrollmentPage(repository.courseId) ??
        _enrollmentPage;
    final provider = repository;
    final started = session.authorizationContext;
    final result =
        await (reuseCurriculum &&
                repository.courses.productionRichReading &&
                provider is PilotCurriculumNavigation
            ? provider.navigationEntitlement()
            : provider.entitlement());
    if (!sameAccount ||
        (repository.courses.productionRichReading &&
            started != session.authorizationContext))
      return false;
    final entitlement = _data(result);
    if (repository.courses.productionRichReading &&
        _authorizedCourse &&
        isTemporaryCoursesFailure(result)) {
      _notice = _failure(
        result,
        'Course access could not be refreshed.',
        false,
      );
      return false;
    }
    if (keepReadingOnFailure &&
        entitlement == null &&
        !const {401, 403, 404}.contains(result?.status)) {
      _lessonCompletionNeedsCheck = true;
      _notice =
          'Lesson completion could not be checked. Course access could not be reverified.';
      return false;
    }
    _entitlementContext = session.authorizationContext;
    _entitled = entitlement?.entitled == true && _entitlementContext != null;
    if (!_entitled) {
      _invalidateCourse();
      _notice = _failure(
        result,
        entitlement?.entitled == false
            ? 'This account does not have access to this course.'
            : 'Course access could not be verified. Try again.',
        repository.controlledLocal,
      );
    }
    return _entitled;
  }

  Future<LocalCurriculumResponse?> _readCourse({
    LocalCourseCompletion? confirmed,
    int? confirmedLessonId,
    bool summary = false,
    bool retainCurriculumOnFailure = false,
  }) async {
    final readCompletion = !summary && repository.canReadCompletion;
    final (curriculum, completion) = await (
      repository.curriculum().then((result) {
        if (_authorizedCourse) {
          _applyCurriculum(
            result,
            retainOnTemporaryFailure: retainCurriculumOnFailure,
            confirmedLessonId: confirmedLessonId,
          );
        }
        return result;
      }),
      readCompletion
          ? repository.completion()
          : Future<AccountsResult<LocalCourseCompletion>?>.value(),
    ).wait;
    if (!sameAccount) return null;
    // A confirmed mutation can supply completion when the refresh is unavailable.
    final status = _data(completion);
    _completion =
        !_authorizedCourse || const {401, 403, 404}.contains(completion?.status)
        ? null
        : status ?? confirmed;
    if (_completion?.completed == true) _courseCompletionNeedsCheck = false;
    _completionIssue = _completion?.reconciliationRequired == true
        ? 'Academic recovery is required. Completion is unavailable while the server reconciles records.'
        : (_courseCompletionNeedsCheck ||
              (_completion?.completed != true && _pendingCompletion()))
        ? 'Course completion is still unconfirmed. Refresh to check its status.'
        : readCompletion && _data(completion) == null
        ? _failure(
            completion,
            'Course completion status could not be verified.',
            repository.controlledLocal,
          )
        : null;
    if (_data(curriculum) == null)
      _notice = _failure(
        curriculum,
        'Curriculum could not be verified.',
        repository.controlledLocal,
      );
    return _authorizedCourse ? _data(curriculum) : null;
  }

  void _applyCurriculum(
    AccountsResult<LocalCurriculumResponse>? result, {
    required bool retainOnTemporaryFailure,
    int? confirmedLessonId,
  }) {
    final outline = _data(result);
    if (!retainOnTemporaryFailure || !isTemporaryCoursesFailure(result)) {
      _curriculum = outline;
    }
    _recordCurriculumAuthorization(result);
    if (_courseAccessDenied(result)) {
      notifyListeners();
      return;
    }
    final reading = _lesson;
    if (!repository.controlledLocal || outline == null || reading == null) {
      return;
    }
    if (!_availableReading(reading.id)) {
      _hideLesson(
        _lockedMessage(reading.id) ?? 'Lesson access could not be verified.',
      );
    } else if (outline.curriculum.items
            .where((item) => item.id == reading.id)
            .firstOrNull
            ?.completed
        case final completed?
        when completed != reading.completed &&
            (completed || reading.id != confirmedLessonId)) {
      _setReadingCompletion(reading, completed);
      if (completed) _lessonCompletionNeedsCheck = false;
    }
  }

  static bool _courseAccessDenied(AccountsResult<Object?>? result) =>
      result?.status == 403 || result?.status == 404;

  void _recordCurriculumAuthorization(
    AccountsResult<LocalCurriculumResponse>? result,
  ) {
    if (_authorizedCourse && _data(result) != null) {
      _deniedLessonId = null;
      _summaryVerifiedAt = _clock();
    } else {
      _summaryVerifiedAt = null;
      if (_courseAccessDenied(result)) _invalidateCourse();
    }
  }

  void _invalidateCourse() {
    if (repository case final VideoLearningRepository video) {
      video.clearVideoEligibility();
    }
    _entitlementContext = null;
    _summaryVerifiedAt = null;
    _entitled = false;
    _curriculum = null;
    _completion = null;
    _completionIssue = null;
    _lesson = null;
    _deniedLessonId = null;
    if (repository case final RichLearningRepository rich) {
      rich.invalidateReadingAccess();
    }
  }

  void _sessionChanged() {
    final authorization = session.authorizationContext;
    if (recoverNavigation && authorization != _observedAuthorization) {
      final wasAuthorized = _observedAuthorization != null;
      _observedAuthorization = authorization;
      _pendingRecovery = sameAccount ? authorization : null;
      if (sameAccount && repository.courses.productionRichReading) {
        pilotResult(
          pilotTimer(),
          wasAuthorized
              ? 'video.learning.scope_changed.${session.presentation.status.name}'
              : 'video.learning.scope_restored',
        );
      }
      _scheduleRecovery();
    }
    if (!sameAccount ||
        !_listed ||
        !repository.canRead ||
        (_entitlementContext != null &&
            _entitlementContext != session.authorizationContext)) {
      _invalidateCourse();
    }
    _scheduleExpiry();
    if (!_disposed) notifyListeners();
  }

  void _scheduleRecovery() {
    final authorization = _pendingRecovery;
    if (_disposed || _busy || _recovering || authorization == null) return;
    _pendingRecovery = null;
    _recovering = true;
    final timing = session.coordinateProductionSession
        ? (Stopwatch()..start())
        : null;
    unawaited(
      Future<void>.microtask(() async {
        try {
          if (!sameAccount || session.authorizationContext != authorization)
            return;
          if (!_listed)
            await repository.courses.learning(
              page: _enrollmentPage ?? 1,
              force: false,
            );
          if (!sameAccount || session.authorizationContext != authorization)
            return;
          if (!_listed || !repository.canRead) {
            if (session.coordinateProductionSession)
              debugPrint(
                'JMC_SESSION recovery skipped reason=enrolment_not_verified '
                'revision=${session.authorizationRevision}',
              );
            _notice = 'Course access could not be verified. Try again.';
            return;
          }
          if (_readingRoute case final reading?) {
            await _openLesson(reading.id, resume: false);
          } else {
            await refresh();
          }
        } finally {
          if (timing != null) {
            debugPrint(
              'JMC_SESSION course_recovery revision=${authorization.revision} '
              'elapsed_ms=${timing.elapsedMilliseconds} verified=${_authorizedCourse}',
            );
          }
          _recovering = false;
          if (!_disposed) notifyListeners();
          _scheduleRecovery();
        }
      }),
    );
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
    _lesson = null;
    _expiry?.cancel();
    session.removeListener(_sessionChanged);
    repository.courses.removeListener(_sessionChanged);
    super.dispose();
  }
}

T? _data<T>(AccountsResult<T>? result) =>
    result is AccountsSuccess<T> ? result.data : null;

String _lessonCompletionFailure(AccountsResult<Object?>? result) {
  final code = _wireCode(result);
  return switch ((result?.status, code)) {
    (403, 'CONTENT_LOCKED') =>
      'Lesson completion is blocked because this lesson is locked.',
    (403, _) => 'The server denied lesson completion.',
    (401, _) =>
      'Lesson completion was interrupted by session expiry. Check completion status before trying again.',
    _ =>
      'Lesson completion could not be confirmed. Check completion status before trying again.',
  };
}

String? _wireCode(AccountsResult<Object?>? result) =>
    result is AccountsApiFailure<Object?> ? result.wireCode : null;

String _failure(AccountsResult<Object?>? result, String fallback, bool local) =>
    switch (result) {
      AccountsApiFailure(:final status, :final wireCode) => switch ((
        status,
        wireCode,
      )) {
        (403, 'CONTENT_LOCKED') => 'Content locked.',
        (403, 'COMPLETION_NOT_ALLOWED') =>
          'The server has not authorized course completion.',
        (403, _) => 'Course access was denied.',
        (401, _) =>
          'The session needs to be refreshed. No completion was retried.',
        (409, _) =>
          'Completion could not be confirmed. Refresh to check its status.',
        (500 || 503, _) =>
          local
              ? 'The LocalWP learning service is unavailable.'
              : 'The learning service is temporarily unavailable.',
        _ => fallback,
      },
      _ => fallback,
    };

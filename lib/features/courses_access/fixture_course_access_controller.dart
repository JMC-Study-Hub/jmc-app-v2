import 'package:flutter/foundation.dart';

import '../accounts_session/fixture_session_controller.dart';
import '../courses_contract/course_fixture_adapter.dart';
import '../courses_contract/course_requests.dart';
import '../courses_contract/course_responses.dart';
import '../courses_repository/fixture_courses_repository.dart';

enum FixtureCourseAccess {
  unchecked,
  checking,
  entitled,
  denied,
  unavailable,
  offline,
}

enum FixtureCoursesReadIssue { offline, malformed, wrongCourse, wrongLesson }

typedef _Operation = ({
  int revision,
  int selectionRevision,
  int? scope,
  int? courseId,
  FixtureCoursesActor? actor,
});

/// Coordinates a single selection. Cached data is for display only; every
/// protected action checks current authority again before dispatching.
final class FixtureCourseAccessController {
  FixtureCourseAccessController({
    required CoursesRepository repository,
    required FixtureSessionController accounts,
  }) : _repository = repository,
       _accounts = accounts,
       _scope = accounts.accountScope {
    accounts.addListener(_syncAccount);
  }

  final CoursesRepository _repository;
  final FixtureSessionController _accounts;
  int? _scope;
  int? _courseId;
  int _revision = 0;
  final ValueNotifier<int> _selection = ValueNotifier(0);
  bool _disposed = false;
  bool _actorRevoked = false;
  FixtureCourseAccess _access = FixtureCourseAccess.unchecked;
  CoursesResult<EntitlementResponse>? _entitlement;
  CurriculumResponse? _curriculum;
  CourseCompletionStatus? _completion;
  LearningResponse? _learning;
  FixtureCoursesReadIssue? _readIssue;

  int? get courseId => _courseId;
  ValueListenable<int> get selection => _selection;
  bool get actorRevoked {
    _syncAccount();
    return _actorRevoked;
  }

  FixtureCoursesReadIssue? get readIssue {
    _syncAccount();
    return _readIssue;
  }

  FixtureCourseAccess get access {
    _syncAccount();
    final actor = _actor;
    if (_actorRevoked || actor?.expired == true) {
      return FixtureCourseAccess.unavailable;
    }
    return _access;
  }

  CoursesResult<EntitlementResponse>? get entitlement {
    _syncAccount();
    return _actor?.expired == true ? null : _entitlement;
  }

  CurriculumResponse? get curriculum {
    _syncAccount();
    return _curriculum;
  }

  CourseCompletionStatus? get completion {
    _syncAccount();
    return _completion;
  }

  LearningResponse? get learning {
    _syncAccount();
    return _learning;
  }

  FixtureCoursePresentation? get coursePresentation {
    final id = _courseId;
    return id == null ? null : _repository.presentation(id);
  }

  bool isVideoPresentation(int lessonId) =>
      coursePresentation?.videoLessonIds.contains(lessonId) == true &&
      (curriculum?.items.any(
            (item) =>
                item.id == lessonId &&
                item.type == CourseItemType.lesson &&
                !item.mobileAvailable,
          ) ??
          false);

  void selectCourse(int? courseId) {
    if (courseId != null) CoursesRequests.entitlement(courseId);
    if (courseId == _courseId) return;
    _courseId = courseId;
    _clearCourse();
    _selection.value++;
  }

  Future<CoursesResult<PublicOutlineResponse>?> outline() =>
      _publicRead(CoursesRequests.outline);

  Future<CoursesResult<ReadingPreviewResponse>?> preview(int lessonId) =>
      _publicRead((courseId) => CoursesRequests.preview(courseId, lessonId));

  Future<CoursesResult<EntitlementResponse>?> checkEntitlement() {
    final operation = _begin();
    if (operation.courseId == null) return Future.value(null);
    return _check(operation);
  }

  Future<CoursesResult<LearningResponse>?> loadLearning({
    int page = 1,
    int perPage = 20,
  }) => _readLearning(
    _begin(),
    CoursesRequests.learning(page: page, perPage: perPage),
  );

  Future<CoursesResult<CurriculumResponse>?> loadCurriculum() => _protected(
    CoursesRequests.curriculum,
    save: (data) => _curriculum = data,
  );

  Future<CoursesResult<CourseCompletionStatus>?> loadCompletion() => _protected(
    CoursesRequests.completion,
    save: (data) => _completion = data,
  );

  Future<CoursesResult<ProtectedLessonResponse>?> readLesson(int lessonId) =>
      _protected(
        (courseId) => CoursesRequests.protectedLesson(courseId, lessonId),
      );

  Future<CoursesResult<EnrollmentResponse>?> enroll({
    int page = 1,
    int perPage = 20,
  }) async {
    final learningRequest = CoursesRequests.learning(
      page: page,
      perPage: perPage,
    );
    final operation = _begin();
    final id = operation.courseId;
    if (id == null) return null;
    _access = FixtureCourseAccess.unchecked;
    _entitlement = null;
    final result = await _read(operation, CoursesRequests.enroll(id));
    if (result is CoursesSuccess<EnrollmentResponse>) {
      await _check(operation);
      await _readLearning(operation, learningRequest);
      await _readCurriculum(operation, id);
    }
    return _isCurrent(operation) ? result : null;
  }

  Future<CoursesResult<LessonCompletionResponse>?> completeLesson(
    int lessonId,
  ) => _complete(
    (courseId) => CoursesRequests.completeLesson(courseId, lessonId),
  );

  Future<CoursesResult<CourseCompletionResponse>?> completeCourse() =>
      _complete(CoursesRequests.completeCourse);

  Future<CoursesResult<T>?> _complete<T>(
    CoursesRequest<T> Function(int courseId) request,
  ) async {
    final operation = _begin();
    final id = operation.courseId;
    if (id == null) return null;
    final write = request(id);
    if (!await _confirmed(operation)) return null;
    final result = await _readProtected(operation, write);
    if (result is CoursesSuccess<T>) {
      _curriculum = null;
      _completion = null;
      await _check(operation);
      await _readCurriculum(operation, id);
      await _read(
        operation,
        CoursesRequests.completion(id),
        save: (data) => _completion = data,
        saveAllowed: () => _access == FixtureCourseAccess.entitled,
      );
    }
    return _isCurrent(operation) ? result : null;
  }

  Future<CoursesResult<T>?> _protected<T>(
    CoursesRequest<T> Function(int courseId) request, {
    void Function(T)? save,
  }) async {
    final operation = _begin();
    final id = operation.courseId;
    if (id == null) return null;
    final selected = request(id);
    if (!await _confirmed(operation)) return null;
    return _readProtected(operation, selected, save: save);
  }

  Future<CoursesResult<T>?> _publicRead<T>(
    CoursesRequest<T> Function(int courseId) request,
  ) async {
    _syncAccount();
    final operation = _snapshot();
    final id = operation.courseId;
    if (id == null) return null;
    return _read(operation, request(id), checkRevision: false);
  }

  Future<bool> _confirmed(_Operation operation) async {
    final result = await _check(operation);
    return _isCurrent(operation) &&
        result is CoursesSuccess<EntitlementResponse> &&
        result.data.entitled;
  }

  Future<CoursesResult<EntitlementResponse>?> _check(
    _Operation operation,
  ) async {
    if (!_isCurrent(operation) || _actorRevoked) return null;
    _access = FixtureCourseAccess.checking;
    _entitlement = null;
    try {
      final result = await _repository.send(
        CoursesRequests.entitlement(operation.courseId!),
        actor: operation.actor,
      );
      if (!_isCurrent(operation)) return null;
      _entitlement = result;
      _access = switch (result) {
        CoursesSuccess<EntitlementResponse>(:final data) =>
          data.entitled
              ? FixtureCourseAccess.entitled
              : FixtureCourseAccess.denied,
        CoursesFailure<EntitlementResponse>() =>
          FixtureCourseAccess.unavailable,
      };
      _observeRevocation(result);
      return result;
    } on FixtureCoursesOffline {
      if (_isCurrent(operation)) {
        _access = FixtureCourseAccess.offline;
        _readIssue = FixtureCoursesReadIssue.offline;
      }
    } on FormatException catch (error) {
      if (_isCurrent(operation)) {
        _access = FixtureCourseAccess.unavailable;
        _readIssue = _formatIssue(error);
      }
    }
    return null;
  }

  Future<CoursesResult<LearningResponse>?> _readLearning(
    _Operation operation,
    CoursesRequest<LearningResponse> request,
  ) => _read(operation, request, save: (data) => _learning = data);

  Future<CoursesResult<CurriculumResponse>?> _readCurriculum(
    _Operation operation,
    int id,
  ) => _read(
    operation,
    CoursesRequests.curriculum(id),
    save: (data) => _curriculum = data,
    saveAllowed: () => _access == FixtureCourseAccess.entitled,
  );

  Future<CoursesResult<T>?> _readProtected<T>(
    _Operation operation,
    CoursesRequest<T> request, {
    void Function(T)? save,
  }) async {
    final result = await _read(operation, request, save: save);
    if (_isCurrent(operation) &&
        (result == null ||
            (result is CoursesFailure<T> &&
                const {
                  'AUTH_REQUIRED',
                  'SESSION_REVOKED',
                  'TOKEN_EXPIRED',
                  'RESOURCE_NOT_FOUND',
                  'ENROLLMENT_REQUIRED',
                  'ENTITLEMENT_UNCONFIRMED',
                  'DEPENDENCY_UNAVAILABLE',
                }.contains(result.code)))) {
      _access = FixtureCourseAccess.unavailable;
      _entitlement = null;
    }
    return result;
  }

  Future<CoursesResult<T>?> _read<T>(
    _Operation operation,
    CoursesRequest<T> request, {
    bool checkRevision = true,
    void Function(T)? save,
    bool Function()? saveAllowed,
  }) async {
    if (!_isCurrent(operation, checkRevision: checkRevision) || _actorRevoked) {
      return null;
    }
    try {
      final result = await _repository.send(request, actor: operation.actor);
      if (!_isCurrent(operation, checkRevision: checkRevision) ||
          _actorRevoked) {
        return null;
      }
      _observeRevocation(result);
      if (result is CoursesSuccess<T> && (saveAllowed?.call() ?? true))
        save?.call(result.data);
      return result;
    } on FormatException catch (error) {
      if (_isCurrent(operation, checkRevision: checkRevision)) {
        _readIssue = _formatIssue(error);
      }
      return null;
    } on FixtureCoursesOffline {
      if (_isCurrent(operation, checkRevision: checkRevision)) {
        _readIssue = FixtureCoursesReadIssue.offline;
      }
      return null;
    }
  }

  FixtureCoursesActor? get _actor {
    final presentation = _accounts.presentation;
    final id = presentation.identity?.id;
    return id == null
        ? null
        : (
            accountId: id,
            expired:
                _accounts.accessTokenExpired ||
                presentation.status == FixtureSessionStatus.refreshing,
          );
  }

  _Operation _begin() {
    _syncAccount();
    _revision++;
    _readIssue = null;
    if (_access == FixtureCourseAccess.checking)
      _access = FixtureCourseAccess.unchecked;
    return _snapshot();
  }

  _Operation _snapshot() => (
    revision: _revision,
    selectionRevision: _selection.value,
    scope: _scope,
    courseId: _courseId,
    actor: _actor,
  );

  bool _isCurrent(_Operation operation, {bool checkRevision = true}) {
    _syncAccount();
    return !_disposed &&
        (!checkRevision || operation.revision == _revision) &&
        operation.selectionRevision == _selection.value &&
        operation.scope == _scope &&
        operation.actor == _actor;
  }

  void _syncAccount() {
    final scope = _accounts.accountScope;
    if (scope == _scope) return;
    _scope = scope;
    _actorRevoked = false;
    _learning = null;
    _clearCourse();
  }

  void _observeRevocation(CoursesResult<Object?> result) {
    if (result is CoursesFailure<Object?> && result.code == 'SESSION_REVOKED') {
      _actorRevoked = true;
      _access = FixtureCourseAccess.unavailable;
      _entitlement = null;
      _curriculum = null;
      _completion = null;
      _learning = null;
    }
  }

  void _clearCourse() {
    _revision++;
    _access = FixtureCourseAccess.unchecked;
    _entitlement = null;
    _curriculum = null;
    _completion = null;
    _readIssue = null;
  }

  void dispose() {
    _disposed = true;
    _accounts.removeListener(_syncAccount);
    _selection.dispose();
    _learning = null;
    _clearCourse();
  }
}

FixtureCoursesReadIssue _formatIssue(FormatException error) => switch (error) {
  CoursesIdentityMismatch(field: 'course_id') =>
    FixtureCoursesReadIssue.wrongCourse,
  CoursesIdentityMismatch(field: 'id') => FixtureCoursesReadIssue.wrongLesson,
  _ => FixtureCoursesReadIssue.malformed,
};

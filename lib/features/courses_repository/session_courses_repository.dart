import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../shared/json_client.dart';
import '../../shared/protected_reading_format.dart';
import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_contract/accounts_responses.dart';
import '../accounts_session/fixture_session_controller.dart';
import '../courses_contract/course_fixture_adapter.dart';
import '../courses_contract/course_requests.dart';
import '../courses_contract/course_responses.dart';
import '../courses_contract/video_grant.dart';
import 'academic_write_gate.dart';

/// Sends typed requests through the caller's scoped transport and session.
final class SessionCoursesRepository extends ChangeNotifier {
  SessionCoursesRepository({
    required this.session,
    required this.origin,
    required JsonRequest request,
    this.allowsStudent,
    this.onLearningPage,
    this.onLearningInvalidated,
    this.allowsLearning,
    this.allowsProtectedRead,
    this.productionRichReading = false,
    this.generalAcademicCompletion = false,
    this.allowsNativeCompletion,
    this.learningCountsAreCandidates = true,
    DateTime Function()? clock,
  }) : _request = request,
       _clock = clock ?? DateTime.now {
    _authorization = session.authorizationContext;
    session.addListener(_sessionChanged);
  }

  final FixtureSessionController session;
  final Uri origin;
  final JsonRequest _request;
  final bool Function(int studentId)? allowsStudent;
  final bool Function()? allowsLearning;
  final bool Function(CoursesRequest<Object?> request)? allowsProtectedRead;
  final bool productionRichReading;
  final bool generalAcademicCompletion;
  final bool Function(CoursesRequest<Object?> request)? allowsNativeCompletion;
  final void Function(int scope, int page, LearningResponse? data)?
  onLearningPage;
  final VoidCallback? onLearningInvalidated;
  final bool learningCountsAreCandidates;
  final DateTime Function() _clock;
  static const learningFreshness = Duration(seconds: 45);
  static const _retention = Duration(minutes: 2);
  ({int scope, int revision})? _authorization;
  final _pages =
      <int, ({AccountsSuccess<LearningResponse> result, DateTime at})>{};
  ({int scope, int revision})? _foregroundContext;
  final _foregroundPages =
      <int, ({AccountsSuccess<LearningResponse> result, DateTime at})>{};
  final _learningFlights =
      <
        ({int scope, int? revision, int page}),
        Future<AccountsResult<LearningResponse>?>
      >{};
  final _reads = <Object, Future<AccountsResult<Object?>?>>{};
  final _nativeCurricula =
      <int, ({AccountsSuccess<LocalCurriculumResponse> result, DateTime at})>{};
  bool _disposed = false;
  bool get isDisposed => _disposed;

  bool get accountOutsideLearningScope {
    final id = session.presentation.identity?.id;
    return id != null && allowsStudent?.call(id) == false;
  }

  bool get _learningAllowed =>
      !_disposed &&
      !accountOutsideLearningScope &&
      (allowsLearning?.call() ?? true);

  LearningResponse? cachedLearning(int page) =>
      _cached(page, productionRichReading ? null : _retention)?.data;

  bool hasFreshLearning(int page) => _cached(page, learningFreshness) != null;

  LocalCurriculumResponse? cachedNativeCurriculum(
    int courseId, {
    bool fresh = false,
  }) {
    if (_disposed ||
        _authorization == null ||
        _authorization != session.authorizationContext)
      return null;
    final entry = _nativeCurricula[courseId];
    if (entry == null) return null;
    final age = _clock().difference(entry.at);
    return age.isNegative || (fresh && age >= learningFreshness)
        ? null
        : entry.result.data;
  }

  void recordNativeCurriculum(
    int courseId,
    AccountsSuccess<LocalCurriculumResponse>? result,
  ) {
    if (_disposed ||
        _authorization == null ||
        _authorization != session.authorizationContext)
      return;
    if (identical(_nativeCurricula[courseId]?.result, result)) return;
    if (result == null) {
      _nativeCurricula.remove(courseId);
    } else {
      _nativeCurricula[courseId] = (result: result, at: _clock());
    }
    notifyListeners();
  }

  bool hasRetainedEnrollment(int id) => retainedEnrollmentPage(id) != null;

  int? retainedEnrollmentPage(int id) => _pages.keys
      .where(
        (page) =>
            cachedLearning(page)?.items.any((course) => course.id == id) ==
            true,
      )
      .firstOrNull;

  AccountsSuccess<LearningResponse>? _cached(int page, Duration? limit) {
    if (!_learningAllowed ||
        _authorization == null ||
        _authorization != session.authorizationContext)
      return null;
    final entry = _pages[page];
    if (entry == null) return null;
    final age = _clock().difference(entry.at);
    return age.isNegative || (limit != null && age >= limit)
        ? null
        : entry.result;
  }

  Future<AccountsResult<LearningResponse>?> learning({
    int page = 1,
    bool force = true,
  }) {
    final scope = session.accountScope;
    if (!_learningAllowed || scope == null || session.authorizationSuspended) {
      return Future.value(null);
    }
    final key = (
      scope: scope,
      revision: session.authorizationContext?.revision,
      page: page,
    );
    if (_learningFlights[key] case final pending?) return pending;
    if (_cached(page, learningFreshness) case final saved? when !force) {
      return Future.value(saved);
    }
    late final Future<AccountsResult<LearningResponse>?> flight;
    flight = _loadLearning(scope, page).whenComplete(() {
      if (identical(_learningFlights[key], flight))
        _learningFlights.remove(key);
    });
    return _learningFlights[key] = flight;
  }

  Future<AccountsResult<LearningResponse>?> _loadLearning(
    int scope,
    int page,
  ) async {
    final started = session.authorizationContext;
    final result = await readProtected(
      CoursesRequests.learning(
        page: page,
        countsAreCandidates: learningCountsAreCandidates,
      ),
    );
    if (!_learningAllowed ||
        scope != session.accountScope ||
        session.authorizationContext == null)
      return null;
    if (result == null && started != session.authorizationContext) return null;
    if (result is AccountsSuccess<LearningResponse>) {
      _pages.remove(page);
      _pages[page] = (result: result, at: _clock());
      if (_pages.length > 12) {
        final evicted = _pages.keys.first;
        _pages.remove(evicted);
        onLearningPage?.call(scope, evicted, null);
      }
    } else if (productionRichReading &&
        started == session.authorizationContext &&
        isTemporaryCoursesFailure(result) &&
        cachedLearning(page) != null) {
      return result;
    } else {
      _pages.remove(page);
    }
    onLearningPage?.call(
      scope,
      page,
      result is AccountsSuccess<LearningResponse> ? result.data : null,
    );
    notifyListeners();
    return result;
  }

  Future<AccountsResult<EntitlementResponse>?> entitlement(int courseId) =>
      readProtected(CoursesRequests.entitlement(courseId));

  Future<AccountsResult<T>?> readProtected<T>(
    CoursesRequest<T> request, {
    bool reportDependencyFailure = true,
    int requestRevision = 0,
  }) {
    if (!request.operation.requiresActor || request.operation.isWrite) {
      throw ArgumentError('Expected an authenticated read.');
    }
    return _singleFlight(
      request,
      reportDependencyFailure: reportDependencyFailure,
      requestRevision: requestRevision,
    );
  }

  Future<AccountsResult<ProtectedLessonResponse>?> readVideoEligibility(
    int courseId,
    int lessonId,
  ) => _singleFlight(
    CoursesRequests.localReadingLesson(courseId, lessonId),
    reportDependencyFailure: false,
  );

  Future<AccountsResult<T>?> readProtectedReading<T>(
    CoursesRequest<T> request,
    ProtectedReadingRequest transport, {
    String? imageKey,
  }) {
    final allowedOrigin = productionRichReading
        ? 'https://$protectedReadingProductionHost'
        : 'https://$protectedReadingLocalHost';
    if (origin.origin != allowedOrigin ||
        request.operation != CoursesOperation.protectedLesson ||
        request.path != '/lessons/${request.lessonId}') {
      throw ArgumentError(
        'Rich reading is outside its configured origin or lesson route.',
      );
    }
    return _singleFlight(request, reading: transport, imageKey: imageKey);
  }

  Future<AccountsResult<T>?> _singleFlight<T>(
    CoursesRequest<T> request, {
    ProtectedReadingRequest? reading,
    String? imageKey,
    bool reportDependencyFailure = true,
    int requestRevision = 0,
  }) {
    final scope = session.accountScope;
    if (_disposed ||
        accountOutsideLearningScope ||
        scope == null ||
        session.authorizationSuspended)
      return Future.value(null);
    final key = (
      scope,
      session.authorizationContext?.revision,
      request.fixtureKey,
      T,
      reading != null,
      imageKey,
      reportDependencyFailure,
      requestRevision,
    );
    if (_reads[key] case final pending?) {
      return pending as Future<AccountsResult<T>?>;
    }
    late final Future<AccountsResult<T>?> flight;
    ({int scope, int revision})? verified;
    flight = session
        .readWithSession(
          (token) =>
              _read(request, token, reading: reading, imageKey: imageKey),
          onVerified: () => verified = session.authorizationContext,
          reportDependencyFailure: reportDependencyFailure,
        )
        .then(
          (result) =>
              result is AccountsSuccess<T> &&
                  (verified == null || verified != session.authorizationContext)
              ? null
              : result,
        )
        .whenComplete(() {
          if (identical(_reads[key], flight)) _reads.remove(key);
        });
    _reads[key] = flight;
    return flight;
  }

  String? _recoveryMessage;

  void _sessionChanged() {
    final authorization = session.authorizationContext;
    final prior = _authorization;
    final recoveryMessage = session.accessRecoveryMessage;
    final recoveryChanged = _recoveryMessage != recoveryMessage;
    _recoveryMessage = recoveryMessage;
    if (prior == authorization) {
      if (_foregroundContext case final pending?
          when session.accountScope != pending.scope ||
              session.authorizationRevision != pending.revision) {
        _foregroundContext = null;
        _foregroundPages.clear();
      }
      if (recoveryChanged && !_disposed) notifyListeners();
      return;
    }
    _authorization = authorization;
    _nativeCurricula.clear();
    final held = Map.of(_foregroundPages);
    final resume = _foregroundContext;
    final suspend =
        productionRichReading &&
        session.coordinateProductionSession &&
        authorization == null &&
        prior != null &&
        session.foregroundChecking &&
        !session.accessTokenExpired &&
        session.accountScope == prior.scope;
    // Keep only the listing for possible reuse. Access and curriculum are
    // invalidated immediately and every protected read still rechecks access.
    final toHold = suspend ? Map.of(_pages) : null;
    invalidateLearning(notify: false);
    if (suspend) {
      _foregroundContext = (
        scope: prior.scope,
        revision: session.authorizationRevision,
      );
      _foregroundPages.addAll(toHold!);
    } else if (authorization != null &&
        authorization == resume &&
        _learningAllowed) {
      final now = _clock();
      for (final entry in held.entries) {
        final age = now.difference(entry.value.at);
        if (age.isNegative || age >= learningFreshness) continue;
        _pages[entry.key] = entry.value;
        onLearningPage?.call(
          authorization.scope,
          entry.key,
          entry.value.result.data,
        );
      }
      if (_pages.isNotEmpty)
        debugPrint(
          'JMC_SESSION foreground enrolment_cache=reused revision=${authorization.revision}',
        );
    }
    if (!_disposed) notifyListeners();
  }

  void invalidateLearning({bool notify = true}) {
    _foregroundContext = null;
    _foregroundPages.clear();
    _pages.clear();
    onLearningInvalidated?.call();
    if (notify && !_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    session.removeListener(_sessionChanged);
    _reads.clear();
    _nativeCurricula.clear();
    _learningFlights.clear();
    invalidateLearning();
    super.dispose();
  }

  final _completionUncertain = <(int, int, int?)>{};
  final _completionWrites = <(int, int)>{};

  bool completionNeedsReconciliation(int courseId, [int? lessonId]) {
    final actor = session.presentation.identity?.id;
    if (generalAcademicCompletion) {
      return _completionUncertain.any(
        (entry) => entry.$1 == actor && entry.$2 == courseId,
      );
    }
    return _completionUncertain.contains((actor, courseId, lessonId));
  }

  void confirmNativeCompletion(LocalCourseCompletion state) {
    if (!generalAcademicCompletion ||
        state.reconciliationRequired != false ||
        session.authorizationContext == null)
      return;
    final actor = session.presentation.identity?.id;
    _completionUncertain.removeWhere(
      (entry) =>
          entry.$1 == actor &&
          entry.$2 == state.courseId &&
          (entry.$3 == null
              ? state.completed
              : state.lessons[entry.$3]?.completed == true),
    );
  }

  Future<AccountsResult<T>?> submitCompletion<T>(
    CoursesRequest<T> request, {
    bool Function()? academicEligible,
  }) async {
    if (request.operation != CoursesOperation.completeLesson &&
        request.operation != CoursesOperation.completeCourse) {
      throw ArgumentError('Expected a completion operation.');
    }
    final actor = session.presentation.identity?.id;
    final course = request.courseId;
    final scope = session.authorizationContext;
    if (_disposed ||
        accountOutsideLearningScope ||
        scope == null ||
        actor == null ||
        course == null ||
        (generalAcademicCompletion &&
            allowsNativeCompletion?.call(request) != true) ||
        completionNeedsReconciliation(course, request.lessonId) ||
        !_completionWrites.add((actor, course)))
      return null;
    final key = (actor, course, request.lessonId);
    Future<AccountsResult<T>> dispatch(String token) async {
      if (_disposed || session.authorizationContext != scope) {
        return InvalidAccountsResponse<T>(
          0,
          null,
          InvalidAccountsResponseKind.malformed,
        );
      }
      if (generalAcademicCompletion &&
          allowsNativeCompletion?.call(request) != true) {
        return const AccountsMutationNotDispatched();
      }
      _completionUncertain.add(key);
      final response = await _read(request, token);
      if (response is AccountsSuccess<T> ||
          (response is AccountsApiFailure<T> &&
              (const {400, 401, 403, 404, 405, 422}.contains(response.status) ||
                  (generalAcademicCompletion &&
                      response.status == 409 &&
                      response.wireCode == 'COMPLETION_NOT_ALLOWED')))) {
        _completionUncertain.remove(key);
      }
      return response;
    }

    try {
      return await session.writeWithSession(
        (token) => academicEligible == null
            ? dispatch(token)
            : withAcademicWriteAuthorization(
                session: session,
                request: _request,
                bearer: token,
                resourceId: request.lessonId!,
                lesson: true,
                nativeEligible: academicEligible,
                stillCurrent: () => !_disposed,
                dispatch: () => dispatch(token),
              ),
        reportDependencyFailure:
            !generalAcademicCompletion &&
            request.operation != CoursesOperation.completeLesson,
      );
    } finally {
      _completionWrites.remove((actor, course));
    }
  }

  Uri videoPlayerPage(int lessonId) =>
      CoursesRequests.videoPlayerPage(Uri.parse(origin.origin), lessonId);

  Future<AccountsResult<VideoGrant>?> issueVideoGrant(int lessonId) async {
    if (_disposed ||
        accountOutsideLearningScope ||
        session.authorizationContext == null) {
      return null;
    }
    final authorization = session.authorizationContext;
    final result = await session.writeWithSession(
      (token) => authorization == session.authorizationContext
          ? _read(
              CoursesRequests.issueVideoGrant(
                Uri.parse(origin.origin),
                lessonId,
                _clock(),
              ),
              token,
            )
          : Future.value(null),
      reportDependencyFailure: false,
      evaluateAuthenticationFailure: !productionRichReading,
    );
    if (productionRichReading &&
        result?.status == 401 &&
        authorization == session.authorizationContext) {
      // Verify identity separately. A grant POST is never replayed.
      session.suspendAuthorization();
      await session.currentUser();
    }
    return result;
  }

  Future<AccountsResult<T>> _read<T>(
    CoursesRequest<T> request,
    String token, {
    ProtectedReadingRequest? reading,
    String? imageKey,
  }) async {
    var status = 0;
    try {
      if (!request.operation.isWrite &&
          allowsProtectedRead?.call(request) == false) {
        throw const HttpException(
          'The resource is outside the verified course.',
        );
      }
      final uri = origin.replace(
        path: request.route,
        queryParameters: request.query.isEmpty ? null : request.query,
      );
      void onResponse(int value, Duration _) => status = value;
      final response = await (reading == null
          ? _request(
              request.method,
              uri,
              body: request.body,
              bearer: token,
              onResponse: onResponse,
            )
          : reading(
              uri,
              bearer: token,
              imageKey: imageKey,
              onResponse: onResponse,
            ));
      status = response.status;
      if (!request.operation.isWrite &&
          allowsProtectedRead?.call(request) == false) {
        throw const HttpException('The verified course changed.');
      }
      if (productionRichReading &&
          imageKey == null &&
          (request.operation == CoursesOperation.protectedLesson ||
              request.operation == CoursesOperation.videoGrant)) {
        final envelope = AccountsEndpoints.me.parseDecoded(
          status: status,
          payload: response.payload,
        );
        String? code;
        if (envelope is AccountsApiFailure<CurrentUserResponse>) {
          code = envelope.wireCode == 'CONTENT_LOCKED'
              ? 'CONTENT_LOCKED'
              : envelope.code?.wireName;
        }
        debugPrint(
          'JMC_SESSION ${request.operation.name} generation=${session.sessionGeneration} '
          'revision=${session.authorizationRevision} '
          'status=$status code=$code request_id=${safeSessionRequestId(envelope.requestId)}',
        );
      }
      if (status == HttpStatus.ok) {
        return courseSessionResult(
          request.parseDecoded(status, response.payload),
        );
      }
      final error = AccountsEndpoints.me.parseDecoded(
        status: status,
        payload: response.payload,
      );
      if (error is AccountsApiFailure<CurrentUserResponse>) {
        return _failure(status, error.wireCode, error.requestId);
      }
    } on FormatException {
      // Retain the HTTP status even when a proxy or backend sends invalid JSON.
    } on IOException {
      // No valid response body is available.
    } on TimeoutException {
      // No valid response body is available.
    }
    if (status == 401 || status == 503) return _failure(status, null, null);
    return InvalidAccountsResponse(
      status,
      null,
      InvalidAccountsResponseKind.malformed,
    );
  }
}

bool isTemporaryCoursesFailure(AccountsResult<Object?>? result) =>
    switch (result?.status) {
      0 || 429 => true,
      final int status when status >= 500 && status <= 599 => true,
      _ => false,
    };

AccountsResult<T> courseSessionResult<T>(CoursesResult<T> result) =>
    switch (result) {
      CoursesSuccess<T>(:final status, :final requestId, :final data) =>
        AccountsSuccess(status, requestId, data),
      CoursesFailure<T>(:final status, :final requestId, :final code) =>
        _failure(status, code, requestId),
    };

AccountsApiFailure<T> _failure<T>(
  int status,
  String? wireCode,
  String? requestId,
) => AccountsApiFailure(
  status,
  requestId,
  envelope: AccountsErrorEnvelope.jmc,
  code: switch ((status, wireCode)) {
    (401, 'TOKEN_EXPIRED') => AccountsErrorCode.tokenExpired,
    (401, 'SESSION_REVOKED') => AccountsErrorCode.sessionRevoked,
    (401, 'AUTH_REQUIRED') => AccountsErrorCode.authRequired,
    (503, _) => AccountsErrorCode.dependencyUnavailable,
    _ => null,
  },
  wireCode: wireCode ?? '',
  message: 'Courses request unavailable.',
);

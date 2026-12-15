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
    this.productionRichReading = false,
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
  final bool productionRichReading;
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

  bool hasRetainedEnrollment(int id) => _pages.keys.any(
    (page) =>
        cachedLearning(page)?.items.any((course) => course.id == id) == true,
  );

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
  }) {
    if (!request.operation.requiresActor || request.operation.isWrite) {
      throw ArgumentError('Expected an authenticated read.');
    }
    return _singleFlight(
      request,
      reportDependencyFailure: reportDependencyFailure,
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

  void _sessionChanged() {
    final authorization = session.authorizationContext;
    if (_authorization == authorization) return;
    _authorization = authorization;
    _nativeCurricula.clear();
    invalidateLearning();
  }

  void invalidateLearning() {
    _pages.clear();
    onLearningInvalidated?.call();
    if (!_disposed) notifyListeners();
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

  Future<AccountsResult<T>?> submitCompletion<T>(CoursesRequest<T> request) {
    if (request.operation != CoursesOperation.completeLesson &&
        request.operation != CoursesOperation.completeCourse) {
      throw ArgumentError('Expected a completion operation.');
    }
    if (_disposed ||
        accountOutsideLearningScope ||
        session.authorizationContext == null)
      return Future.value(null);
    return session.writeWithSession(
      (token) => _read(request, token),
      reportDependencyFailure:
          request.operation != CoursesOperation.completeLesson,
    );
  }

  Uri videoPlayerPage(int lessonId) =>
      CoursesRequests.videoPlayerPage(Uri.parse(origin.origin), lessonId);

  Future<AccountsResult<VideoGrant>?> issueVideoGrant(int lessonId) {
    if (_disposed ||
        accountOutsideLearningScope ||
        session.authorizationContext == null) {
      return Future.value(null);
    }
    final request = CoursesRequests.issueVideoGrant(
      Uri.parse(origin.origin),
      lessonId,
      _clock(),
    );
    return session.writeWithSession(
      (token) => _read(request, token),
      reportDependencyFailure: false,
    );
  }

  Future<AccountsResult<T>> _read<T>(
    CoursesRequest<T> request,
    String token, {
    ProtectedReadingRequest? reading,
    String? imageKey,
  }) async {
    var status = 0;
    try {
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
    (401, _) => AccountsErrorCode.authRequired,
    (503, _) => AccountsErrorCode.dependencyUnavailable,
    _ => null,
  },
  wireCode: wireCode ?? '',
  message: 'Courses request unavailable.',
);

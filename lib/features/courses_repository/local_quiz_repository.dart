import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../shared/debug_local_https_transport.dart';
import '../../shared/json_client.dart';
import '../../shared/protected_reading_format.dart';
import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_local/controlled_accounts_repository.dart'
    show localQuizStudentId;
import '../accounts_session/fixture_session_controller.dart';
import '../courses_contract/course_requests.dart';
import '../courses_contract/course_responses.dart';
import '../courses_contract/quiz_attempt.dart';
import '../courses_contract/quiz_overview.dart';
import 'session_courses_repository.dart';
import '../courses_contract/academic_write_authorization.dart';
import 'academic_write_gate.dart';

const localQuizCourseId = 26551;
const localQuizTopicId = 26552;
const localQuizId = 26553;
// The installed discovery route verifies this native course title and the
// exact enrollment before it returns quiz data for this fixture.
const _localQuizCourseTitle = 'JMC V2 Quiz Test Course';

final class LocalQuizRepository {
  LocalQuizRepository({
    required this.session,
    required JsonRequest request,
    this.invalidateLearning,
    this.clearDraft,
    this.attemptRoutesEnabled = false,
    this.reviewRoutesEnabled = false,
    this.fullCurriculum = false,
    this.expiryDevelopmentEnabled = false,
    this.quizId = localQuizId,
    this.courseId = localQuizCourseId,
    this.academic = false,
  }) : _request = request,
       production = false,
       _productionAccess = null,
       _productionOverview = null,
       _ownerScope = null,
       _origin = Uri.https(localCoursesHost),
       _courses = SessionCoursesRepository(
         session: session,
         origin: Uri.https(localCoursesHost),
         request: request,
         allowsStudent: (id) =>
             id == (academic ? academicPhysicalActorId : localQuizStudentId),
         learningCountsAreCandidates: false,
       ) {
    session.addListener(_sessionChanged);
    _sessionChanged();
  }

  LocalQuizRepository.production({
    required this.session,
    required JsonRequest request,
    required this.quizId,
    required this.courseId,
    required Future<bool> Function() verifyAccess,
    required Future<AccountsResult<QuizOverview>?> Function() readOverview,
    required this.invalidateLearning,
  }) : production = true,
       academic = false,
       attemptRoutesEnabled = true,
       reviewRoutesEnabled = true,
       fullCurriculum = false,
       expiryDevelopmentEnabled = false,
       clearDraft = null,
       _request = request,
       _origin = Uri.https(protectedReadingProductionHost),
       _ownerScope = session.accountScope,
       _productionAccess = verifyAccess,
       _productionOverview = readOverview,
       _courses = null;

  final FixtureSessionController session;
  final JsonRequest _request;
  final SessionCoursesRepository? _courses;
  final Uri _origin;
  final int? _ownerScope;
  final Future<bool> Function()? _productionAccess;
  final Future<AccountsResult<QuizOverview>?> Function()? _productionOverview;
  final bool production;
  bool get preservesPending => academic || production;
  bool get expiryEnabled => expiryDevelopmentEnabled || production;
  bool _disposed = false;
  static final _mutations = Expando<Set<(int, int, int)>>();
  ({({int scope, int revision}) authorization, QuizHistory history})?
  _productionHistory;
  final void Function()? invalidateLearning;
  bool learningChanged = false;
  void markLearningChanged() {
    learningChanged = true;
    invalidateLearning?.call();
  }

  final Future<void> Function()? clearDraft;
  bool _ownedSession = false;
  final bool attemptRoutesEnabled;
  final bool reviewRoutesEnabled;
  final bool fullCurriculum;
  final bool expiryDevelopmentEnabled;
  final int quizId, courseId;
  final bool academic;
  QuizOverview? _overviewSettings;
  int? _settingsScope;

  QuizOverview? get _currentSettings =>
      _settingsScope == session.accountScope ? _overviewSettings : null;
  num get _totalMarks => _currentSettings?.totalMarks ?? 5;
  QuizAttempt _decodeAttempt(Map<String, Object?> data) {
    final listing = _productionHistory;
    final settings = listing?.authorization == session.authorizationContext
        ? listing?.history.nativeSettings
        : null;
    final attempt = QuizAttempt.parse(
      data,
      timeLimitSeconds: production
          ? settings?.timeLimitSeconds ?? 604800
          : _currentSettings?.timeLimitSeconds ?? quizDurationSeconds,
      totalMarks: _totalMarks,
      questionCount: settings?.questionCount,
      production: production,
    );
    if (production &&
        attempt is ActiveQuizAttempt &&
        attempt.canSubmit &&
        (settings == null || attempt.timerVisible != settings.timerVisible)) {
      throw const FormatException();
    }
    return attempt;
  }

  QuizResult _decodeResult(Map<String, Object?> data) =>
      QuizResult.parse(data, totalMarks: _totalMarks, production: production);
  CoursesRequest<QuizOverview> get _selectedOverview =>
      CoursesRequests.quizOverview(
        courseId,
        quizId,
        academic: academic || production,
      );
  String get _selectedAttempts => '${_selectedOverview.route}/attempts';
  static final _overview = CoursesRequests.quizOverview(
    localQuizCourseId,
    localQuizId,
  );
  static final _curriculum = CoursesRequests.localCurriculum(localQuizCourseId);
  static final _attempts = '${_overview.route}/attempts';
  static final _attemptPath = RegExp(
    '^$_attempts/[1-9][0-9]{0,15}(/result|/submit|/expire)?\$',
  );
  static final _reviewPath = RegExp('^$_attempts/[1-9][0-9]{0,9}/review\$');

  static DebugLocalRoute get overviewRoute => (
    path: _overview.route,
    method: 'GET',
    query: null,
    bearer: true,
    body: false,
  );
  static DebugLocalRoute get curriculumRoute => (
    path: _curriculum.route,
    method: 'GET',
    query: null,
    bearer: true,
    body: false,
  );
  static DebugLocalRoute get fullCurriculumRoute => (
    path: CoursesRequests.localCurriculum(localQuizCourseId, full: true).route,
    method: 'GET',
    query: null,
    bearer: true,
    body: false,
  );

  Future<AccountsResult<LearningResponse>?> learning() async {
    final scope = session.accountScope;
    if (production ||
        !(attemptRoutesEnabled || fullCurriculum) ||
        !_isCurrent(scope))
      return null;
    final result = await _courses!.learning(force: false);
    return _isCurrent(scope) ? result : null;
  }

  Future<String?> enrolledCourseTitle() async {
    final scope = session.accountScope;
    final listing = await learning();
    if (!_isCurrent(scope) || listing is! AccountsSuccess<LearningResponse>)
      return null;
    final listed = listing.data.items
        .where((course) => course.id == courseId)
        .firstOrNull;
    if (listed != null) return listed.title;
    if (academic) return null;
    // The LocalWP learning projection enumerates reading-course fixtures only.
    // The dedicated quiz overview independently verifies this exact enrollment.
    if (await overview() is! AccountsSuccess<QuizOverview> ||
        !_isCurrent(scope))
      return null;
    return _localQuizCourseTitle;
  }

  static bool allowsAttemptRoute(
    DebugLocalRoute route, {
    bool allowExpiry = false,
  }) {
    if (route.query != null ||
        !route.bearer ||
        route.body != (route.method == 'POST'))
      return false;
    if (route.path == _attempts)
      return route.method == 'GET' || route.method == 'POST';
    if (!_attemptPath.hasMatch(route.path)) return false;
    return switch (route.path.split('/').last) {
      'submit' => route.method == 'POST',
      'expire' => allowExpiry && route.method == 'POST',
      _ => route.method == 'GET',
    };
  }

  static bool allowsReviewRoute(DebugLocalRoute route) =>
      route.method == 'GET' &&
      route.query == null &&
      route.bearer &&
      !route.body &&
      (route.path == '$_attempts/history' || _reviewPath.hasMatch(route.path));

  bool get isApprovedStudent => production
      ? _ownerScope != null && session.accountScope == _ownerScope
      : session.presentation.identity?.id ==
            (academic ? academicPhysicalActorId : localQuizStudentId);

  void _sessionChanged() {
    if (!academic && _ownedSession && !isApprovedStudent)
      clearDraft?.call().ignore();
    _ownedSession = isApprovedStudent;
  }

  Future<AccountsResult<LocalCurriculumResponse>?> curriculum() async {
    final scope = session.accountScope;
    if (production ||
        !(attemptRoutesEnabled || fullCurriculum) ||
        !_isCurrent(scope))
      return null;
    final result = await _courses!.readProtected(
      fullCurriculum
          ? CoursesRequests.localCurriculum(courseId, full: true)
          : CoursesRequests.localCurriculum(courseId),
      reportDependencyFailure: false,
    );
    return _isCurrent(scope) ? result : null;
  }

  Future<AccountsResult<QuizOverview>?> overview() async {
    final scope = session.accountScope;
    if (!_isCurrent(scope)) return null;
    if (production) return _productionOverview!();
    final result = await _courses!.readProtected(
      _selectedOverview,
      reportDependencyFailure: false,
    );
    if (!_isCurrent(scope)) return null;
    if (academic && result is AccountsSuccess<QuizOverview>) {
      _overviewSettings = result.data;
      _settingsScope = scope;
    }
    return result;
  }

  Future<AccountsResult<QuizHistory>?> history() async {
    final result = await _send(
      _selectedAttempts,
      (data) => QuizHistory.parse(
        data,
        quizId: quizId,
        courseId: courseId,
        production: production,
      ),
    );
    if (production) {
      final authorization = session.authorizationContext;
      _productionHistory =
          authorization != null && result is AccountsSuccess<QuizHistory>
          ? (authorization: authorization, history: result.data)
          : null;
    }
    return result;
  }

  ({Object? authorization, Future<AccountsResult<QuizReviewHistory>?> request})?
  _reviewRead;

  Future<AccountsResult<QuizReviewHistory>?> reviewHistory() {
    final authorization = session.authorizationContext;
    final pending = _reviewRead;
    if (pending != null && pending.authorization == authorization)
      return pending.request;
    late final Future<AccountsResult<QuizReviewHistory>?> request;
    request = _readReviewHistory().whenComplete(() {
      if (identical(_reviewRead?.request, request)) _reviewRead = null;
    });
    _reviewRead = (authorization: authorization, request: request);
    return request;
  }

  Future<AccountsResult<QuizReviewHistory>?> _readReviewHistory() => _send(
    '$_selectedAttempts/history',
    (data) => QuizReviewHistory.parse(
      data,
      quizId: quizId,
      courseId: courseId,
      totalMarks: _totalMarks,
      production: production,
    ),
  );

  Future<AccountsResult<QuizReview>?> review(int id) =>
      _send('$_selectedAttempts/$id/review', (data) {
        final review = QuizReview.parse(
          data,
          quizId: quizId,
          courseId: courseId,
          totalMarks: _totalMarks,
          production: production,
        );
        _owned(review.result, id);
        return review;
      });

  Future<AccountsResult<QuizAttempt>?> start(String requestId) async {
    if (production) {
      return _productionMutation(() async {
        final operation = _operation(requestId);
        final state = await history();
        if (state is! AccountsSuccess<QuizHistory> || !state.data.canStart) {
          return const AccountsMutationNotDispatched();
        }
        return _send(
          _selectedAttempts,
          _decodeAttempt,
          body: operation,
          authorization: _productionHistory?.authorization,
        );
      });
    }
    final authorization = session.authorizationContext;
    if (academic) {
      final discovery = await overview();
      if (discovery is! AccountsSuccess<QuizOverview>)
        return const AccountsMutationNotDispatched();
      final state = await history();
      if (state is! AccountsSuccess<QuizHistory> ||
          !state.data.canStart ||
          state.data.reconciliationRequired ||
          authorization != session.authorizationContext)
        return const AccountsMutationNotDispatched();
    }
    return _send(
      _selectedAttempts,
      _decodeAttempt,
      body: _operation(requestId),
    );
  }

  Future<AccountsResult<QuizAttempt>?> attempt(int id) => _send(
    '$_selectedAttempts/$id',
    (data) => _owned(_decodeAttempt(data), id),
  );

  Future<AccountsResult<QuizResult>?> result(int id) => _send(
    '$_selectedAttempts/$id/result',
    (data) => _owned(_decodeResult(data), id),
  );

  Future<AccountsResult<QuizResult>?> submit(
    ActiveQuizAttempt attempt,
    String requestId,
    Map<int, Object> answers, {
    String? savedPayload,
  }) async {
    if (production) {
      return _productionMutation(() async {
        final state = await history();
        final authorization = _productionHistory?.authorization;
        if (state is! AccountsSuccess<QuizHistory> ||
            !state.data.interactive ||
            state.data.reconciliationRequired ||
            state.data.activeId != attempt.id) {
          return const AccountsMutationNotDispatched();
        }
        final clock = Stopwatch()..start();
        final response = await this.attempt(attempt.id);
        final active = response is AccountsSuccess<QuizAttempt>
            ? response.data
            : null;
        if (active is! ActiveQuizAttempt ||
            !active.canSubmit ||
            active.deadline != attempt.deadline ||
            jsonEncode(quizSnapshot(active)) !=
                jsonEncode(quizSnapshot(attempt)) ||
            authorization != session.authorizationContext) {
          return const AccountsMutationNotDispatched();
        }
        final payload = quizSubmitPayload(active, requestId, answers);
        if (savedPayload == null || savedPayload != jsonEncode(payload)) {
          return const AccountsMutationNotDispatched();
        }
        return _send(
          '$_selectedAttempts/${attempt.id}/submit',
          (data) => _owned(_decodeResult(data), attempt.id),
          body: payload,
          authorization: authorization,
          nativeEligible: () =>
              clock.elapsed < Duration(seconds: active.remainingSeconds) &&
              active.serverNow.add(clock.elapsed).isBefore(active.deadline),
        );
      });
    }
    bool Function() eligible = () => true;
    if (academic) {
      final authorization = session.authorizationContext;
      final state = await this.attempt(attempt.id);
      if (state is! AccountsSuccess<QuizAttempt> ||
          state.data is! ActiveQuizAttempt ||
          authorization != session.authorizationContext)
        return const AccountsMutationNotDispatched();
      final active = state.data as ActiveQuizAttempt;
      final elapsed = Stopwatch()..start();
      if (jsonEncode(quizSubmission(active, answers)) !=
          jsonEncode(quizSubmission(attempt, answers)))
        return const AccountsMutationNotDispatched();
      eligible = () =>
          active.remainingSeconds > 0 &&
          active.serverNow.add(elapsed.elapsed).isBefore(active.deadline);
    }
    return _send(
      '$_selectedAttempts/${attempt.id}/submit',
      (data) => _owned(_decodeResult(data), attempt.id),
      body: {
        ..._operation(requestId),
        'answers': quizSubmission(attempt, answers),
      },
      nativeEligible: eligible,
    );
  }

  // No launcher or UI enables this pending-certification mutation.
  Future<AccountsResult<QuizResult>?> expireDevelopment(
    ExpiredQuizAttempt attempt,
    String requestId,
  ) async {
    if (production) {
      return _productionMutation(() async {
        final operation = _operation(requestId);
        final listing = await history();
        final authorization = _productionHistory?.authorization;
        if (listing is! AccountsSuccess<QuizHistory> ||
            !listing.data.interactive ||
            listing.data.reconciliationRequired ||
            listing.data.activeId != attempt.id) {
          return const AccountsMutationNotDispatched();
        }
        final state = await this.attempt(attempt.id);
        final expired = state is AccountsSuccess<QuizAttempt>
            ? state.data
            : null;
        if (expired is! ExpiredQuizAttempt ||
            !expired.canExpire ||
            expired.deadline != attempt.deadline) {
          return const AccountsMutationNotDispatched();
        }
        return _send(
          '$_selectedAttempts/${attempt.id}/expire',
          (data) => _owned(_decodeResult(data), attempt.id),
          body: operation,
          authorization: authorization,
        );
      });
    }
    if (academic) {
      final authorization = session.authorizationContext;
      final state = await this.attempt(attempt.id);
      if (state is! AccountsSuccess<QuizAttempt> ||
          state.data is! ExpiredQuizAttempt ||
          authorization != session.authorizationContext)
        return const AccountsMutationNotDispatched();
    }
    return _send(
      '$_selectedAttempts/${attempt.id}/expire',
      (data) => _owned(_decodeResult(data), attempt.id),
      body: _operation(requestId),
    );
  }

  Map<String, Object?> _operation(String id) {
    if (!quizRequestIdPattern.hasMatch(id))
      throw ArgumentError('Invalid operation key');
    return {'request_id': id};
  }

  Future<AccountsResult<T>?> _productionMutation<T>(
    Future<AccountsResult<T>?> Function() mutation,
  ) async {
    final scope = session.accountScope;
    if (scope == null || !_isCurrent(scope))
      return const AccountsMutationNotDispatched();
    final pending = _mutations[session] ??= {};
    final key = (scope, courseId, quizId);
    if (!pending.add(key)) return const AccountsMutationNotDispatched();
    try {
      return await mutation();
    } finally {
      pending.remove(key);
    }
  }

  T _owned<T extends QuizAttempt>(T attempt, int expected) {
    if (attempt.id != expected) throw const FormatException();
    return attempt;
  }

  bool _isCurrent(int? scope) =>
      scope != null &&
      !_disposed &&
      session.accountScope == scope &&
      isApprovedStudent &&
      session.authorizationContext != null;

  Future<AccountsResult<T>?> _send<T>(
    String path,
    T Function(Map<String, Object?>) decode, {
    Map<String, Object?>? body,
    bool Function()? nativeEligible,
    ({int scope, int revision})? authorization,
  }) async {
    final scope = session.accountScope;
    final method = body == null ? 'GET' : 'POST';
    final DebugLocalRoute route = (
      path: path,
      method: method,
      query: null,
      bearer: true,
      body: body != null,
    );
    final selectedPath = academic || production
        ? route.path.replaceFirst(_selectedAttempts, _attempts)
        : route.path;
    final policyRoute = (
      path: selectedPath,
      method: route.method,
      query: route.query,
      bearer: route.bearer,
      body: route.body,
    );
    if (!_isCurrent(scope) ||
        !(reviewRoutesEnabled && allowsReviewRoute(policyRoute) ||
            attemptRoutesEnabled &&
                allowsAttemptRoute(policyRoute, allowExpiry: expiryEnabled))) {
      return null;
    }
    if (production &&
        (!_validProductionId(quizId) ||
            !_validProductionId(courseId) ||
            path
                .split('/')
                .map(int.tryParse)
                .whereType<int>()
                .any((id) => !_validProductionId(id)))) {
      return null;
    }
    if (body != null &&
        utf8.encode(jsonEncode(body)).length > (production ? 131072 : 16384)) {
      throw ArgumentError('Quiz request is too large');
    }

    Future<AccountsResult<T>> send(String bearer) async {
      var status = 0;
      try {
        final response = await _request(
          method,
          _origin.replace(path: path),
          bearer: bearer,
          body: body,
          onResponse: (value, _) => status = value,
        );
        return parseAccountsEnvelope(response.status, response.payload, decode);
      } on IOException {
        return InvalidAccountsResponse(
          status,
          null,
          InvalidAccountsResponseKind.nonJson,
        );
      } on TimeoutException {
        return InvalidAccountsResponse(
          status,
          null,
          InvalidAccountsResponseKind.nonJson,
        );
      } on FormatException {
        return InvalidAccountsResponse(
          status,
          null,
          InvalidAccountsResponseKind.nonJson,
        );
      }
    }

    final result = await (body == null
        ? session.readWithSession<T>((bearer) async {
            if (production && !await _productionAccess!()) {
              return const AccountsMutationNotDispatched();
            }
            return send(bearer);
          }, reportDependencyFailure: false)
        : session.writeWithSession<T>(
            (bearer) => academic
                ? withAcademicWriteAuthorization(
                    session: session,
                    request: _request,
                    bearer: bearer,
                    resourceId: quizId,
                    lesson: false,
                    nativeEligible: nativeEligible ?? () => true,
                    stillCurrent: () => _isCurrent(scope),
                    dispatch: () => send(bearer),
                  )
                : production &&
                      (authorization == null ||
                          authorization != session.authorizationContext ||
                          (nativeEligible != null && !nativeEligible()))
                ? Future.value(const AccountsMutationNotDispatched())
                : send(bearer),
            reportDependencyFailure: false,
          ));
    return _isCurrent(scope) ? result : null;
  }

  void dispose() {
    _disposed = true;
    if (!production) session.removeListener(_sessionChanged);
    _courses?.dispose();
  }

  static bool _validProductionId(int id) => id > 0 && id <= 9999999999;
}

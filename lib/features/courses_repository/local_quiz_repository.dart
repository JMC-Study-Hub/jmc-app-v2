import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../shared/debug_local_https_transport.dart';
import '../../shared/json_client.dart';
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

  final FixtureSessionController session;
  final JsonRequest _request;
  final SessionCoursesRepository _courses;
  final void Function()? invalidateLearning;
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
  QuizAttempt _decodeAttempt(Map<String, Object?> data) => QuizAttempt.parse(
    data,
    timeLimitSeconds: _currentSettings?.timeLimitSeconds ?? quizDurationSeconds,
    totalMarks: _totalMarks,
  );
  QuizResult _decodeResult(Map<String, Object?> data) =>
      QuizResult.parse(data, totalMarks: _totalMarks);
  CoursesRequest<QuizOverview> get _selectedOverview =>
      CoursesRequests.quizOverview(courseId, quizId, academic: academic);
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
    if (!(attemptRoutesEnabled || fullCurriculum) || !_isCurrent(scope))
      return null;
    final result = await _courses.learning(force: false);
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

  bool get isApprovedStudent =>
      session.presentation.identity?.id ==
      (academic ? academicPhysicalActorId : localQuizStudentId);

  void _sessionChanged() {
    if (!academic && _ownedSession && !isApprovedStudent)
      clearDraft?.call().ignore();
    _ownedSession = isApprovedStudent;
  }

  Future<AccountsResult<LocalCurriculumResponse>?> curriculum() async {
    final scope = session.accountScope;
    if (!(attemptRoutesEnabled || fullCurriculum) || !_isCurrent(scope))
      return null;
    final result = await _courses.readProtected(
      fullCurriculum
          ? CoursesRequests.localCurriculum(courseId, full: true)
          : CoursesRequests.localCurriculum(courseId),
      reportDependencyFailure: false,
    );
    return _isCurrent(scope) ? result : null;
  }

  Future<AccountsResult<QuizOverview>?> overview() async {
    final scope = session.accountScope;
    if (!isApprovedStudent || session.authorizationContext == null) return null;
    final result = await _courses.readProtected(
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

  Future<AccountsResult<QuizHistory>?> history() => _send(
    _selectedAttempts,
    (data) => QuizHistory.parse(data, quizId: quizId, courseId: courseId),
  );

  Future<AccountsResult<QuizReviewHistory>?> reviewHistory() => _send(
    '$_selectedAttempts/history',
    (data) => QuizReviewHistory.parse(
      data,
      quizId: quizId,
      courseId: courseId,
      totalMarks: _totalMarks,
    ),
  );

  Future<AccountsResult<QuizReview>?> review(int id) =>
      _send('$_selectedAttempts/$id/review', (data) {
        final review = QuizReview.parse(
          data,
          quizId: quizId,
          courseId: courseId,
          totalMarks: _totalMarks,
        );
        _owned(review.result, id);
        return review;
      });

  Future<AccountsResult<QuizAttempt>?> start(String requestId) async {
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
    Map<int, Object> answers,
  ) async {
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

  T _owned<T extends QuizAttempt>(T attempt, int expected) {
    if (attempt.id != expected) throw const FormatException();
    return attempt;
  }

  bool _isCurrent(int? scope) =>
      scope != null &&
      session.accountScope == scope &&
      isApprovedStudent &&
      session.authorizationContext != null;

  Future<AccountsResult<T>?> _send<T>(
    String path,
    T Function(Map<String, Object?>) decode, {
    Map<String, Object?>? body,
    bool Function()? nativeEligible,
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
    final selectedPath = academic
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
                allowsAttemptRoute(
                  policyRoute,
                  allowExpiry: expiryDevelopmentEnabled,
                ))) {
      return null;
    }
    if (body != null && utf8.encode(jsonEncode(body)).length > 16384) {
      throw ArgumentError('Quiz request is too large');
    }

    Future<AccountsResult<T>> send(String bearer) async {
      var status = 0;
      try {
        final response = await _request(
          method,
          Uri.https(localCoursesHost, path),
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
        ? session.readWithSession(send, reportDependencyFailure: false)
        : session.writeWithSession(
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
                : send(bearer),
            reportDependencyFailure: false,
          ));
    return _isCurrent(scope) ? result : null;
  }

  void dispose() {
    session.removeListener(_sessionChanged);
    _courses.dispose();
  }
}

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../shared/json_client.dart';
import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_contract/accounts_requests.dart';
import '../accounts_contract/accounts_responses.dart';
import '../accounts_contract/preview_login_consent.dart';
import '../accounts_repository/accounts_repository.dart';
import '../accounts_session/fixture_session_controller.dart';
import '../accounts_session/secure_session_storage.dart';
import '../courses_contract/course_requests.dart';
import '../courses_contract/course_responses.dart';
import '../courses_repository/protected_learning_repository.dart';
import '../courses_repository/session_courses_repository.dart';

enum RemoteDemoStatus {
  unconfigured,
  unauthorized,
  checking,
  unavailable,
  ready,
  signInDisabled,
}

/// Build-time values are supplied separately so changing the destination alone
/// cannot authorize credentials for another endpoint.
Uri? authorizedStagingBase(
  String supplied,
  String approved, {
  bool designatedPreview = false,
}) {
  final pattern = RegExp(
    r'^https://([a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+)(?::([0-9]{1,5}))?'
    r'/wp-json/jmc-mobile/v1/?$',
  );
  Uri? parse(String value) {
    final match = pattern.firstMatch(value);
    if (match == null || match.end != value.length) return null;
    final host = match[1]!.toLowerCase();
    final tld = host.split('.').last;
    final port = int.tryParse(match[2] ?? '443')!;
    if (port < 1 ||
        port > 65535 ||
        host.length > 253 ||
        host
            .split('.')
            .any(
              (label) =>
                  label.length > 63 ||
                  label.startsWith('-') ||
                  label.endsWith('-'),
            ) ||
        !RegExp(r'^[a-z][a-z0-9-]+$').hasMatch(tld) ||
        const {
          'local',
          'localhost',
          'internal',
          'test',
          'invalid',
          'example',
          'onion',
        }.contains(tld) ||
        (designatedPreview
            ? host != 'jmcstudyhub.com' || port != 443
            : const {
                'jmcstudyhub.com',
                'www.jmcstudyhub.com',
              }.contains(host))) {
      return null;
    }
    return Uri(
      scheme: 'https',
      host: host,
      port: port,
      path: CoursesRequest.namespace,
    );
  }

  final base = parse(supplied);
  return base != null && base == parse(approved) ? base : null;
}

/// Exact bootstrap feature names supplied by the approved backend handoff.
final class RemoteLearningFlags {
  const RemoteLearningFlags({
    this.listing = '',
    this.reading = '',
    this.progress = '',
    this.lessonCompletion = '',
    this.courseCompletion = '',
  });

  final String listing;
  final String reading;
  final String progress;
  final String lessonCompletion;
  final String courseCompletion;
}

final class RemoteDemoBackend extends ChangeNotifier
    implements AccountsRepository {
  RemoteDemoBackend({
    required String suppliedBase,
    required String approvedBase,
    JsonRequest? request,
    SecureSessionStorage? sessionStorage,
    this.learningFlags,
    this.designatedPreview = false,
  }) : _base = authorizedStagingBase(
         suppliedBase,
         approvedBase,
         designatedPreview: designatedPreview,
       ),
       _request = request ?? const JsonClient().requestResponse,
       _sessionStorage = sessionStorage,
       _status = suppliedBase.isEmpty && approvedBase.isEmpty
           ? RemoteDemoStatus.unconfigured
           : RemoteDemoStatus.unauthorized {
    if (_base != null) _status = RemoteDemoStatus.unavailable;
  }

  final Uri? _base;
  final JsonRequest _request;
  final SecureSessionStorage? _sessionStorage;
  final RemoteLearningFlags? learningFlags;
  final bool designatedPreview;
  static const _pilots = {'jmc_pilot_01': 8993, 'jmc_pilot_02': 8994};
  LoginOptions? _previewLoginOptions;
  int? _listedScope;
  final _listedCourses = <int>{};
  RemoteDemoStatus _status;
  BootstrapResponse? _verifiedBootstrap;
  BootstrapResponse? get verifiedBootstrap => _verifiedBootstrap;

  late final session = FixtureSessionController(
    repository: this,
    clock: DateTime.now,
    persistence: _base != null && _sessionStorage != null
        ? (storage: _sessionStorage, origin: Uri.parse(_base.origin))
        : null,
  );
  late final courses = _base == null
      ? null
      : SessionCoursesRepository(
          session: session,
          origin: _base,
          request: _courseRequest,
          onLearningPage: designatedPreview ? _recordLearningPage : null,
          learningCountsAreCandidates: !designatedPreview,
        );

  RemoteDemoStatus get status => _status;
  bool get canSignIn => status == RemoteDemoStatus.ready;
  bool get canCheck => _base != null;
  bool _advertised(String? flag) =>
      flag != null &&
      flag.isNotEmpty &&
      _verifiedBootstrap?.additionalFeatures[flag] == true;
  bool get myLearningAvailable =>
      canSignIn &&
      (designatedPreview ||
          learningFlags == null ||
          _advertised(learningFlags?.listing));
  bool get _readingAvailable =>
      myLearningAvailable &&
      (designatedPreview || _advertised(learningFlags?.reading));
  bool get _progressAvailable =>
      _readingAvailable &&
      (designatedPreview || _advertised(learningFlags?.progress));
  // The same accepted GET supplies numeric progress and formal eligibility.
  bool get _completionStatusAvailable =>
      _progressAvailable || _courseCompletionAvailable;
  bool get _lessonCompletionAvailable =>
      !designatedPreview &&
      _readingAvailable &&
      _advertised(learningFlags?.lessonCompletion);
  bool get _courseCompletionAvailable =>
      !designatedPreview &&
      _readingAvailable &&
      _advertised(learningFlags?.courseCompletion);
  bool _completionInFlight = false;
  int _capabilityRevision = 0;

  String? validatePreviewIdentifier(String identifier) =>
      _pilots.containsKey(identifier)
      ? null
      : 'Use an approved pilot username.';

  void _recordLearningPage(int scope, int page, LearningResponse data) {
    if (_listedScope != scope || page == 1) _listedCourses.clear();
    _listedScope = scope;
    _listedCourses.addAll(data.items.map((item) => item.id));
  }

  bool _listed(int courseId) =>
      _listedScope != null &&
      _listedScope == session.accountScope &&
      _listedCourses.contains(courseId);

  ProtectedLearningRepository? learningFor(int courseId) =>
      !_readingAvailable ||
          courseId < 1 ||
          courseId > 9999999999 ||
          (designatedPreview && !_listed(courseId))
      ? null
      : _RemoteLearningRepository(this, courses!, courseId);

  Future<void> check() async {
    final base = _base;
    if (base == null || _status == RemoteDemoStatus.checking) return;
    _capabilityRevision++;
    _status = RemoteDemoStatus.checking;
    _verifiedBootstrap = null;
    try {
      final endpoint = AccountsEndpoints.bootstrapForOrigin(base);
      final response = await _request(
        'GET',
        base.replace(path: endpoint.route),
      );
      final result = endpoint.parseDecoded(
        status: response.status,
        payload: response.payload,
      );
      if (result case AccountsSuccess<BootstrapResponse>(:final data)) {
        _verifiedBootstrap = data;
      }
      _status = switch (result) {
        AccountsSuccess<BootstrapResponse>(:final data) =>
          data.features[AccountsFeature.emailLogin] == true
              ? RemoteDemoStatus.ready
              : RemoteDemoStatus.signInDisabled,
        _ => RemoteDemoStatus.unavailable,
      };
    } on FormatException {
      _status = RemoteDemoStatus.unavailable;
    } on IOException {
      _status = RemoteDemoStatus.unavailable;
    } on TimeoutException {
      _status = RemoteDemoStatus.unavailable;
    } finally {
      notifyListeners();
    }
  }

  static const _sessionEndpoints = <AccountsEndpoint<AccountsRequest, Object?>>{
    AccountsEndpoints.loginOptions,
    AccountsEndpoints.login,
    AccountsEndpoints.me,
    AccountsEndpoints.profile,
    AccountsEndpoints.refresh,
    AccountsEndpoints.logout,
    AccountsEndpoints.logoutAll,
  };

  @override
  Future<AccountsResult<Response>>
  send<Request extends AccountsRequest, Response>(
    AccountsEndpoint<Request, Response> endpoint,
    Request request, {
    String? accessToken,
  }) async {
    final base = _base;
    if (base == null ||
        !canSignIn ||
        !_sessionEndpoints.contains(endpoint) ||
        (endpoint == AccountsEndpoints.profile &&
            (designatedPreview ||
                learningFlags != null ||
                verifiedBootstrap?.features[AccountsFeature.profile] !=
                    true)) ||
        endpoint.requiresBearer != (accessToken != null) ||
        (accessToken != null && !isAccountsHex64(accessToken))) {
      throw const AccountsFixtureOffline();
    }
    int? expectedPilot;
    if (designatedPreview) {
      if (request is LoginRequest) {
        expectedPilot = _pilots[request.identifier];
        final consent = request.consent;
        final options = _previewLoginOptions;
        if (expectedPilot == null ||
            options == null ||
            consent?.version != options.consentVersion ||
            consent?.consents['terms_conditions'] != true) {
          throw const AccountsFixtureOffline();
        }
      }
      if (endpoint == AccountsEndpoints.loginOptions)
        _previewLoginOptions = null;
    }
    try {
      final response = await _request(
        endpoint.method.name.toUpperCase(),
        base.replace(path: endpoint.route),
        body: endpoint.encode(request),
        bearer: accessToken,
      );
      final result = endpoint.parseDecoded(
        status: response.status,
        payload: response.payload,
      );
      if (designatedPreview) {
        if (result is AccountsApiFailure<Response> &&
            result.code == AccountsErrorCode.consentRequired) {
          _previewLoginOptions = null;
        }
        if (result case AccountsSuccess<Response>(:final data)) {
          if (data is LoginOptions && isPreviewLoginSchema(data))
            _previewLoginOptions = data;
          if (data is SessionPair &&
              (!_pilots.containsValue(data.user.id) ||
                  (expectedPilot != null && data.user.id != expectedPilot))) {
            return InvalidAccountsResponse(
              result.status,
              result.requestId,
              InvalidAccountsResponseKind.malformed,
            );
          }
        }
      }
      return result;
    } on FormatException {
      throw const AccountsFixtureOffline();
    } on IOException {
      throw const AccountsFixtureOffline();
    } on TimeoutException {
      throw const AccountsFixtureOffline();
    } on ArgumentError {
      throw const AccountsFixtureOffline();
    }
  }

  Future<JsonResponse> _courseRequest(
    String method,
    Uri uri, {
    Map<String, Object?>? body,
    String? bearer,
    void Function(int status, Duration elapsed)? onResponse,
  }) async {
    final base = _base!;
    if (!canSignIn ||
        uri.origin != base.origin ||
        uri.authority.contains('@') ||
        uri.hasFragment ||
        bearer == null ||
        !isAccountsHex64(bearer) ||
        body != null ||
        !_allowedCourseRequest(method, uri)) {
      throw const HttpException('Unauthorized demonstration Courses request.');
    }
    final revision = _capabilityRevision;
    int? status;
    Duration? elapsed;
    try {
      final response = await _request(
        method,
        uri,
        bearer: bearer,
        onResponse: (value, time) {
          status = value;
          elapsed = time;
        },
      );
      if (revision != _capabilityRevision ||
          !_allowedCourseRequest(method, uri)) {
        throw const HttpException(
          'The approved learning capabilities changed.',
        );
      }
      return response;
    } finally {
      if (revision == _capabilityRevision &&
          status != null &&
          elapsed != null) {
        onResponse?.call(status!, elapsed!);
      }
    }
  }

  bool _allowedCourseRequest(String method, Uri uri) {
    if (uri.path == '${CoursesRequest.namespace}/learning') {
      final page = int.tryParse(uri.queryParameters['page'] ?? '');
      return myLearningAvailable &&
          method == 'GET' &&
          page != null &&
          page >= 1 &&
          page <= 500 &&
          uri.query == 'page=$page&per_page=20';
    }
    if (uri.hasQuery) return false;
    final match = _courseRoute.firstMatch(uri.path);
    if (match == null) return false;
    return switch ((method, match[1], match[2])) {
      ('GET', 'courses', 'entitlement') =>
        !designatedPreview && myLearningAvailable,
      ('GET', 'courses', 'curriculum') ||
      ('GET', 'lessons', null) => _readingAvailable,
      ('GET', 'courses', 'completion') => _completionStatusAvailable,
      ('POST', 'lessons', 'complete') => _lessonCompletionAvailable,
      ('POST', 'courses', 'complete') => _courseCompletionAvailable,
      _ => false,
    };
  }

  static final _courseRoute = RegExp(
    r'^/wp-json/jmc-mobile/v1/(courses|lessons)/[1-9][0-9]{0,9}(?:/(entitlement|curriculum|completion|complete))?$',
  );
}

final class _RemoteLearningRepository implements ProtectedLearningRepository {
  _RemoteLearningRepository(this.backend, this.courses, this.courseId);

  final RemoteDemoBackend backend;
  @override
  final SessionCoursesRepository courses;
  @override
  final int courseId;
  int? _entitledScope;
  Set<int> _readingLessons = {};
  Set<int> _incompleteReadingLessons = {};
  int? _verifiedIncompleteLesson;
  bool _courseEligible = false;
  AccountsSuccess<LocalCurriculumResponse>? _previewCurriculum;

  bool get _entitled =>
      _entitledScope != null && _entitledScope == courses.session.accountScope;

  @override
  bool get controlledLocal => false;
  @override
  bool get canRead => backend._readingAvailable;
  @override
  bool get canReadProgress => backend._progressAvailable;
  @override
  bool get canReadCompletion => backend._completionStatusAvailable;
  @override
  bool get canSubmitLesson => _entitled && backend._lessonCompletionAvailable;
  @override
  bool get canSubmitCourse => _entitled && backend._courseCompletionAvailable;
  @override
  bool supportsLesson(int id) =>
      canRead && _entitled && _readingLessons.contains(id);

  @override
  Future<AccountsResult<EntitlementResponse>?> entitlement() async {
    if (!canRead) return null;
    final scope = courses.session.accountScope;
    if (backend.designatedPreview) {
      _previewCurriculum = null;
      _entitledScope = null;
      if (scope == null || !backend._listed(courseId)) return null;
      final result = await courses.readProtected(
        CoursesRequests.localCurriculum(courseId),
      );
      if (scope != courses.session.accountScope || !backend._listed(courseId))
        return null;
      if (result is AccountsSuccess<LocalCurriculumResponse>) {
        _previewCurriculum = result;
        _entitledScope = scope;
        return AccountsSuccess(result.status, result.requestId!, (
          courseId: courseId,
          entitled: true,
          reason: null,
        ));
      }
      _readingLessons = {};
      if (result is AccountsApiFailure<LocalCurriculumResponse>) {
        return AccountsApiFailure(
          result.status,
          result.requestId,
          envelope: result.envelope,
          code: result.code,
          wireCode: result.wireCode,
          message: result.message,
        );
      }
      return null;
    }
    final reply = await courses.entitlement(courseId);
    if (scope != courses.session.accountScope) return null;
    final entitledScope =
        reply is AccountsSuccess<EntitlementResponse> && reply.data.entitled
        ? scope
        : null;
    if (entitledScope == null || entitledScope != _entitledScope) {
      _readingLessons = {};
      _incompleteReadingLessons = {};
      _verifiedIncompleteLesson = null;
      _courseEligible = false;
    }
    _entitledScope = entitledScope;
    return reply;
  }

  @override
  Future<AccountsResult<LocalCurriculumResponse>?> curriculum() async {
    if (!canRead || !_entitled) return null;
    final scope = _entitledScope;
    final result =
        _previewCurriculum ??
        await courses.readProtected(CoursesRequests.localCurriculum(courseId));
    _previewCurriculum = null;
    if (scope != courses.session.accountScope || !canRead) return null;
    final items = result is AccountsSuccess<LocalCurriculumResponse>
        ? result.data.curriculum.items.where(isAccessibleReading)
        : const <CurriculumItem>[];
    _readingLessons = {for (final item in items) item.id};
    _incompleteReadingLessons = {
      for (final item in items)
        if (item.completed == false) item.id,
    };
    return result;
  }

  @override
  Future<AccountsResult<LocalCourseCompletion>?> completion() async {
    _courseEligible = false;
    if (!canReadCompletion || !_entitled) return null;
    final result = await courses.readProtected(
      CoursesRequests.localCompletion(courseId),
    );
    _courseEligible =
        _entitled &&
        result is AccountsSuccess<LocalCourseCompletion> &&
        result.data.canComplete &&
        !result.data.completed;
    return result;
  }

  @override
  Future<AccountsResult<ProtectedLessonResponse>?> lesson(int id) async {
    _verifiedIncompleteLesson = null;
    if (!supportsLesson(id)) return null;
    final result = await courses.readProtected(
      CoursesRequests.localReadingLesson(courseId, id),
    );
    if (supportsLesson(id) &&
        result is AccountsSuccess<ProtectedLessonResponse> &&
        !result.data.completed) {
      _verifiedIncompleteLesson = id;
    }
    return result;
  }

  @override
  Future<AccountsResult<LessonCompletionResponse>?> completeLesson(int id) {
    if (!canSubmitLesson ||
        !supportsLesson(id) ||
        _verifiedIncompleteLesson != id ||
        !_incompleteReadingLessons.contains(id)) {
      return Future.value(null);
    }
    _verifiedIncompleteLesson = null;
    return _submit(CoursesRequests.completeLesson(courseId, id));
  }

  @override
  Future<AccountsResult<LocalCourseCompletion>?> completeCourse() {
    if (!canSubmitCourse || !_courseEligible) return Future.value(null);
    _courseEligible = false;
    return _submit(CoursesRequests.localCompletion(courseId, submit: true));
  }

  Future<AccountsResult<T>?> _submit<T>(CoursesRequest<T> request) async {
    if (backend._completionInFlight || courses.session.accessTokenExpired)
      return null;
    backend._completionInFlight = true;
    try {
      return await courses.submitCompletion(request);
    } finally {
      backend._completionInFlight = false;
    }
  }
}

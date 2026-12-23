import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../shared/json_client.dart';
import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_contract/account_lifecycle.dart';
import '../accounts_contract/accounts_requests.dart';
import '../accounts_contract/accounts_responses.dart';
import '../accounts_contract/preview_login_consent.dart';
import '../accounts_repository/accounts_repository.dart';
import '../accounts_session/fixture_session_controller.dart';
import '../accounts_session/secure_session_storage.dart';
import '../courses_contract/course_requests.dart';
import '../courses_contract/course_responses.dart';
import '../courses_contract/quiz_overview.dart';
import '../courses_repository/local_quiz_repository.dart';
import '../courses_repository/protected_learning_repository.dart';
import '../courses_repository/protected_reading_repository.dart';
import '../courses_repository/session_courses_repository.dart';
import '../../shared/pilot_diagnostics.dart';
import '../../shared/protected_reading_format.dart';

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
    ProtectedReadingRequest? richRequest,
    SecureSessionStorage? sessionStorage,
    DateTime Function()? clock,
    this.learningFlags,
    this.designatedPreview = false,
    this.enableStakeholderProfileRead = false,
    this.productionAccounts = false,
    this.enableProductionGoogle = false,
    this.enableStageARead = false,
    this.enableGeneralAcademic = false,
    bool enableProductionRichReading = false,
    bool enableProductionVideoPilot = false,
  }) : _base = authorizedStagingBase(
         suppliedBase,
         approvedBase,
         designatedPreview: designatedPreview,
       ),
       _request = request ?? const JsonClient().requestResponse,
       _richRequest = richRequest ?? _productionReadingRequest,
       _enableProductionRichReading = enableProductionRichReading,
       _enableProductionVideoPilot = enableProductionVideoPilot,
       _sessionStorage = sessionStorage,
       _clock = clock ?? DateTime.now,
       _status = suppliedBase.isEmpty && approvedBase.isEmpty
           ? RemoteDemoStatus.unconfigured
           : RemoteDemoStatus.unauthorized {
    if (_base != null) _status = RemoteDemoStatus.unavailable;
  }

  final Uri? _base;
  final bool enableStakeholderProfileRead;
  final bool productionAccounts;
  final bool enableProductionGoogle;
  final bool enableStageARead;
  final bool enableGeneralAcademic;

  bool get _generalAcademic => enableGeneralAcademic && _stageARead;

  bool get _stageARead =>
      enableStageARead &&
      designatedPreview &&
      productionAccounts &&
      _base?.origin == 'https://jmcstudyhub.com';

  bool get _googleReady =>
      designatedPreview &&
      productionAccounts &&
      enableProductionGoogle &&
      verifiedBootstrap?.supportsProductionGoogle == true;

  static const productionLifecycle = {
    AccountLifecycle.profile,
    AccountLifecycle.passwordChange,
    AccountLifecycle.passwordRecovery,
  };
  final JsonRequest _request;
  final ProtectedReadingRequest _richRequest;
  final bool _enableProductionRichReading;
  final bool _enableProductionVideoPilot;
  final SecureSessionStorage? _sessionStorage;
  final DateTime Function() _clock;
  final RemoteLearningFlags? learningFlags;
  final bool designatedPreview;
  static const _pilots = {'jmc_pilot_01': 8993, 'jmc_pilot_02': 8994};

  bool get productionRichReading =>
      (_enableProductionRichReading || _generalAcademic) &&
      designatedPreview &&
      _base?.origin == 'https://jmcstudyhub.com';

  bool get _videoAvailable =>
      _enableProductionVideoPilot && productionRichReading && _readingAvailable;

  LoginOptions? _previewLoginOptions;
  int? _listedScope;
  final _listedPages = <int, Set<int>>{};
  final _learningRepositories = <int, _RemoteLearningRepository>{};
  RemoteDemoStatus _status;
  BootstrapResponse? _verifiedBootstrap;
  BootstrapResponse? get verifiedBootstrap => _verifiedBootstrap;

  late final session = FixtureSessionController(
    repository: this,
    clock: _clock,
    coordinateProductionSession: designatedPreview && productionAccounts,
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
          onLearningInvalidated: _invalidateLearning,
          allowsLearning: () => myLearningAvailable,
          allowsProtectedRead: designatedPreview ? _allowsScopedRead : null,
          productionRichReading: productionRichReading,
          generalAcademicCompletion: _generalAcademic,
          allowsNativeCompletion: (request) =>
              _learningRepositories[request.courseId]?._hasCompletionDispatch(
                request.lessonId,
              ) ==
              true,
          learningCountsAreCandidates: !designatedPreview,
          clock: _clock,
        );

  RemoteDemoStatus get status => _status;
  bool get canSignIn => status == RemoteDemoStatus.ready;
  bool get canCheck => _base != null;
  bool _advertised(String? flag) =>
      flag != null &&
      flag.isNotEmpty &&
      _verifiedBootstrap?.additionalFeatures[flag] == true;
  // RC2.3.1 supports Stage A through its authenticated resource responses.
  // When a learning capability name is configured, honor its advertised value.
  bool _previewCapability(String? flag) =>
      !_stageARead || flag == null || flag.isEmpty || _advertised(flag);
  bool get myLearningAvailable =>
      canSignIn &&
      (designatedPreview
          ? _previewCapability(learningFlags?.listing)
          : learningFlags == null || _advertised(learningFlags?.listing));
  bool get _readingAvailable =>
      myLearningAvailable &&
      (designatedPreview
          ? _previewCapability(learningFlags?.reading)
          : _advertised(learningFlags?.reading));
  bool get _progressAvailable =>
      _readingAvailable &&
      (designatedPreview
          ? _previewCapability(learningFlags?.progress)
          : _advertised(learningFlags?.progress));
  // The same accepted GET supplies numeric progress and formal eligibility.
  bool get _completionStatusAvailable =>
      _progressAvailable ||
      _courseCompletionAvailable ||
      _lessonCompletionAvailable;
  bool get _lessonCompletionAvailable =>
      _readingAvailable &&
      (_generalAcademic ||
          (!designatedPreview && _advertised(learningFlags?.lessonCompletion)));
  bool get _courseCompletionAvailable =>
      _readingAvailable &&
      (_generalAcademic ||
          (!designatedPreview && _advertised(learningFlags?.courseCompletion)));
  bool _completionInFlight = false;
  final _generalCompletionActors = <int>{};
  int _capabilityRevision = 0;

  String? validatePreviewIdentifier(String identifier) =>
      _pilots.containsKey(identifier)
      ? null
      : 'Use an approved pilot username.';

  void _invalidateLearning() {
    _listedScope = null;
    _listedPages.clear();
    _learningRepositories.removeWhere((_, repository) {
      final retain =
          productionRichReading &&
          !repository.courses.isDisposed &&
          repository.accountScope == session.accountScope;
      repository.invalidateAccess(retainReader: retain);
      return !retain;
    });
  }

  void _recordLearningPage(int scope, int page, LearningResponse? data) {
    if (_listedScope != scope) _listedPages.clear();
    _listedScope = scope;
    if (data == null) {
      _listedPages.remove(page);
    } else {
      _listedPages[page] = data.items.map((item) => item.id).toSet();
    }
    _learningRepositories.removeWhere((id, repository) {
      if (_listed(id)) return false;
      final retain =
          productionRichReading &&
          !repository.courses.isDisposed &&
          repository.accountScope == scope;
      repository.invalidateAccess(retainReader: retain);
      return !retain;
    });
  }

  bool _listed(int courseId) =>
      _listedScope != null &&
      _listedScope == session.accountScope &&
      _listedPages.values.any((page) => page.contains(courseId));

  ProtectedLearningRepository? learningFor(int courseId) =>
      !_readingAvailable ||
          session.authorizationContext == null ||
          courseId < 1 ||
          courseId > 9999999999 ||
          (designatedPreview && !_listed(courseId))
      ? null
      : _learningRepositories.putIfAbsent(
          courseId,
          () => _RemoteLearningRepository(this, courses!, courseId),
        );

  bool _allowsScopedRead(CoursesRequest<Object?> request) {
    if (request.operation == CoursesOperation.learning)
      return myLearningAvailable;
    final course = request.courseId;
    if (course == null || !_listed(course)) return false;
    final repository = _learningRepositories[course];
    return switch (request.operation) {
      CoursesOperation.protectedLesson =>
        repository?.supportsLesson(request.lessonId!) == true,
      CoursesOperation.quizOverview =>
        repository?.canDiscoverQuiz(request.lessonId!) == true,
      _ => true,
    };
  }

  Future<void>? _checkFlight;

  Future<void> check() {
    final pending = _checkFlight;
    if (pending != null) return pending;
    late final Future<void> flight;
    flight = _check().whenComplete(() {
      if (identical(_checkFlight, flight)) _checkFlight = null;
    });
    return _checkFlight = flight;
  }

  Future<void> _check() async {
    final base = _base;
    if (base == null || _status == RemoteDemoStatus.checking) return;
    final previous = _verifiedBootstrap;
    if (previous == null || !productionAccounts)
      _status = RemoteDemoStatus.checking;
    if (!productionAccounts) {
      _verifiedBootstrap = null;
      _capabilityRevision++;
      courses?.invalidateLearning();
    }
    BootstrapResponse? verified;
    int? status;
    String? requestId;
    try {
      final endpoint = AccountsEndpoints.bootstrapForOrigin(base);
      final response = await _request(
        'GET',
        base.replace(path: endpoint.route),
      );
      status = response.status;
      final result = endpoint.parseDecoded(
        status: response.status,
        payload: response.payload,
      );
      requestId = result.requestId;
      if (result case AccountsSuccess<BootstrapResponse>(:final data)) {
        verified = data;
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
      _verifiedBootstrap = verified;
      if (productionAccounts &&
          (!mapEquals(previous?.features, verified?.features) ||
              !mapEquals(
                previous?.additionalFeatures,
                verified?.additionalFeatures,
              ))) {
        _capabilityRevision++;
        courses?.invalidateLearning();
      }
      if (productionAccounts && verified == null)
        debugPrint(
          'JMC_SESSION bootstrap unavailable status=$status request_id=${safeSessionRequestId(requestId)}',
        );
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

  static const _googleEndpoints = <AccountsEndpoint<AccountsRequest, Object?>>{
    AccountsEndpoints.googleSignedChallenge,
    AccountsEndpoints.googleExchange,
    AccountsEndpoints.googlePasswordLink,
    AccountsEndpoints.googleContinue,
    AccountsEndpoints.googleCancel,
  };

  @override
  Future<AccountsResult<Response>>
  send<Request extends AccountsRequest, Response>(
    AccountsEndpoint<Request, Response> endpoint,
    Request request, {
    String? accessToken,
  }) async {
    final base = _base;
    if (productionAccounts && endpoint == AccountsEndpoints.loginOptions) {
      await _checkFlight;
    }
    final loginOptions =
        productionAccounts && endpoint == AccountsEndpoints.loginOptions;
    if (base != null &&
        designatedPreview &&
        productionAccounts &&
        endpoint == AccountsEndpoints.me &&
        accessToken != null &&
        isAccountsHex64(accessToken) &&
        verifiedBootstrap == null) {
      await check();
    }
    final operation = switch (endpoint) {
      AccountsEndpoints.profile ||
      AccountsEndpoints.updateProfile => AccountLifecycle.profile,
      AccountsEndpoints.changePassword => AccountLifecycle.passwordChange,
      AccountsEndpoints.passwordForgot => AccountLifecycle.passwordRecovery,
      _ => null,
    };
    final productionOperation =
        designatedPreview &&
        productionAccounts &&
        operation?.available(productionLifecycle, verifiedBootstrap) == true;
    final googleOperation = _googleEndpoints.contains(endpoint);
    final sessionOperation = _sessionEndpoints.contains(endpoint);
    final conventionalLogin =
        endpoint == AccountsEndpoints.login ||
        endpoint == AccountsEndpoints.loginOptions;
    final available = googleOperation
        ? _googleReady &&
              !(request is GoogleContinueRequest && request.afterRegistration)
        : (productionOperation || sessionOperation) &&
              (canSignIn || (_googleReady && !conventionalLogin));
    if (base == null ||
        !available ||
        (endpoint == AccountsEndpoints.profile &&
            !productionOperation &&
            (verifiedBootstrap?.features[AccountsFeature.profile] != true ||
                ((designatedPreview || learningFlags != null) &&
                    !(designatedPreview && enableStakeholderProfileRead)))) ||
        endpoint.requiresBearer != (accessToken != null) ||
        (accessToken != null && !isAccountsHex64(accessToken))) {
      if (loginOptions)
        debugPrint(
          'JMC_SESSION login_options skipped reason=bootstrap_not_ready',
        );
      throw const AccountsFixtureOffline();
    }
    int? expectedPilot;
    if (designatedPreview) {
      if (request is LoginRequest) {
        expectedPilot = productionAccounts ? null : _pilots[request.identifier];
        final consent = request.consent;
        final options = _previewLoginOptions;
        if ((!productionAccounts && expectedPilot == null) || options == null) {
          throw const AccountsFixtureOffline();
        }
        if (options.fields.isEmpty) {
          if (consent != null) throw const AccountsFixtureOffline();
        } else {
          if (consent?.version != options.consentVersion) {
            throw const AccountsFixtureOffline();
          }
          try {
            ConsentSubmission(options: options, choices: consent!.consents);
          } on ArgumentError {
            throw const AccountsFixtureOffline();
          }
        }
      }
      if (endpoint == AccountsEndpoints.loginOptions)
        _previewLoginOptions = null;
    }
    int? loginOptionsHttpStatus;
    try {
      final profileUpdate =
          productionOperation && endpoint == AccountsEndpoints.updateProfile;
      final response = await _request(
        profileUpdate ? 'POST' : endpoint.method.name.toUpperCase(),
        base.replace(
          path: profileUpdate ? '${endpoint.route}/update' : endpoint.route,
        ),
        body: endpoint.encode(request),
        bearer: accessToken,
        onResponse: loginOptions
            ? (status, _) {
                loginOptionsHttpStatus = status;
              }
            : null,
      );
      final result = endpoint.parseDecoded(
        status: response.status,
        payload: response.payload,
        productionGoogle: googleOperation,
      );
      if (loginOptions && result is! AccountsSuccess<LoginOptions>) {
        final shape = switch (result) {
          AccountsApiFailure(:final envelope) => envelope.name,
          InvalidAccountsResponse(:final kind) => kind.name,
          _ => 'unknown',
        };
        debugPrint(
          'JMC_SESSION login_options status=${result.status} response_shape=$shape '
          'request_id=${safeSessionRequestId(result.requestId)}',
        );
      }
      if (googleOperation && !_googleReady) {
        throw const AccountsFixtureOffline();
      }
      if (designatedPreview && !googleOperation) {
        if (result is AccountsApiFailure<Response> &&
            result.code == AccountsErrorCode.consentRequired) {
          _previewLoginOptions = null;
        }
        if (result case AccountsSuccess<Response>(:final data)) {
          if (data is LoginOptions && isPreviewLoginSchema(data))
            _previewLoginOptions = data;
          if (!productionAccounts &&
              data is SessionPair &&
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
      if (loginOptions)
        debugPrint(
          'JMC_SESSION login_options unavailable reason=invalid_response status=$loginOptionsHttpStatus',
        );
      throw const AccountsFixtureOffline();
    } on IOException {
      if (loginOptions)
        debugPrint(
          'JMC_SESSION login_options unavailable reason=transport_failure',
        );
      throw const AccountsFixtureOffline();
    } on TimeoutException {
      if (loginOptions)
        debugPrint('JMC_SESSION login_options unavailable reason=timeout');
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
    bool rich = false,
    String? imageKey,
  }) async {
    final base = _base!;
    if (!canSignIn ||
        uri.origin != base.origin ||
        uri.authority.contains('@') ||
        uri.hasFragment ||
        bearer == null ||
        !isAccountsHex64(bearer) ||
        body != null ||
        !_allowedCourseRequest(method, uri, dispatch: true) ||
        (rich &&
            (!productionRichReading ||
                method != 'GET' ||
                !isProtectedReadingLessonPath(uri.path)))) {
      throw const HttpException('Unauthorized demonstration Courses request.');
    }
    final revision = _capabilityRevision;
    final authorization = session.authorizationContext;
    final timer = pilotTimer();
    int? status;
    Duration? elapsed;
    try {
      void capture(int value, Duration time) {
        status = value;
        elapsed = time;
      }

      final response = await (rich
          ? _richRequest(
              uri,
              bearer: bearer,
              imageKey: imageKey,
              onResponse: capture,
            )
          : _request(method, uri, bearer: bearer, onResponse: capture));
      if (revision != _capabilityRevision ||
          !_allowedCourseRequest(method, uri) ||
          (rich && session.authorizationContext != authorization)) {
        if (productionAccounts && imageKey == null) {
          final envelope = AccountsEndpoints.me.parseDecoded(
            status: response.status,
            payload: response.payload,
          );
          debugPrint(
            'JMC_SESSION courses discard status=${response.status} '
            'request_id=${safeSessionRequestId(envelope.requestId)} '
            'reason=${revision != _capabilityRevision
                ? 'capabilities_changed'
                : session.authorizationContext != authorization
                ? 'authorization_changed'
                : 'access_changed'}',
          );
        }
        throw const HttpException(
          'The approved learning capabilities changed.',
        );
      }
      pilotResult(
        timer,
        rich
            ? (imageKey == null ? 'wire.rich_lesson' : 'wire.rich_image')
            : 'wire.${uri.pathSegments[3]}',
        status: response.status,
      );
      return response;
    } finally {
      if (revision == _capabilityRevision &&
          status != null &&
          elapsed != null) {
        onResponse?.call(status!, elapsed!);
      }
    }
  }

  Future<JsonResponse> richReading(
    Uri uri, {
    required String bearer,
    String? imageKey,
    void Function(int status, Duration elapsed)? onResponse,
  }) => _courseRequest(
    'GET',
    uri,
    bearer: bearer,
    rich: true,
    imageKey: imageKey,
    onResponse: onResponse,
  );

  bool _allowedCourseRequest(String method, Uri uri, {bool dispatch = false}) {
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
    if (_stageARead &&
        method == 'GET' &&
        session.authorizationContext != null) {
      if (_stageACurriculumRoute.firstMatch(uri.path) case final match?) {
        return _readingAvailable && _listed(int.parse(match[1]!));
      }
      if (_stageAQuizRoute.firstMatch(uri.path) case final match?) {
        final id = int.parse(match[1]!);
        return _learningRepositories.values.any(
          (repository) => repository.canDiscoverQuiz(id),
        );
      }
    }
    if (_videoGrantRoute.firstMatch(uri.path) case final match?) {
      final id = int.parse(match[1]!);
      return method == 'POST' &&
          _learningRepositories.values.any(
            (repository) => dispatch
                ? repository.takeVideoGrantAuthorization(id)
                : repository.canPlayVideo(id),
          );
    }
    final match = _courseRoute.firstMatch(uri.path);
    if (match == null) return false;
    if (designatedPreview) {
      final id = int.tryParse(uri.pathSegments[4]);
      if (id == null ||
          (match[1] == 'lessons'
              ? !_learningRepositories.values.any(
                  (repository) => repository.supportsLesson(id),
                )
              : !_listed(id)))
        return false;
    }
    return switch ((method, match[1], match[2])) {
      ('GET', 'courses', 'entitlement') =>
        !designatedPreview && myLearningAvailable,
      ('GET', 'courses', 'curriculum') ||
      ('GET', 'lessons', null) => _readingAvailable,
      ('GET', 'courses', 'completion') => _completionStatusAvailable,
      ('POST', 'lessons', 'complete') =>
        _lessonCompletionAvailable &&
            (!_generalAcademic ||
                !dispatch ||
                _learningRepositories.values.any(
                  (repository) => repository._takeCompletionDispatch(
                    int.parse(uri.pathSegments[4]),
                  ),
                )),
      ('POST', 'courses', 'complete') =>
        _courseCompletionAvailable &&
            (!_generalAcademic ||
                !dispatch ||
                _learningRepositories[int.parse(uri.pathSegments[4])]
                        ?._takeCompletionDispatch(null) ==
                    true),
      _ => false,
    };
  }

  static final _stageACurriculumRoute = RegExp(
    r'^/wp-json/jmc-mobile/v1/courses/([1-9][0-9]{0,9})/curriculum/full$',
  );
  static final _stageAQuizRoute = RegExp(
    r'^/wp-json/jmc-mobile/v1/quizzes/([1-9][0-9]{0,9})$',
  );
  static final _courseRoute = RegExp(
    r'^/wp-json/jmc-mobile/v1/(courses|lessons)/[1-9][0-9]{0,9}(?:/(entitlement|curriculum|completion|complete))?$',
  );
  static final _videoGrantRoute = RegExp(
    r'^/wp-json/jmc-mobile/v1/lessons/([1-9][0-9]{0,9})/video/grant$',
  );
}

Future<JsonResponse> _productionReadingRequest(
  Uri uri, {
  required String bearer,
  String? imageKey,
  void Function(int status, Duration elapsed)? onResponse,
}) => const JsonClient().getProtectedReading(
  uri,
  bearer: bearer,
  imageKey: imageKey,
  productionPilot: true,
  onResponse: onResponse,
);

final class _RemoteLearningRepository
    with RichLearningAccess, VerifiedVideoLearning
    implements
        VideoLearningRepository,
        PilotCurriculumNavigation,
        ReadOnlyQuizDiscovery,
        NativeQuizDiscovery,
        NativeCompletionLearning {
  _RemoteLearningRepository(this.backend, this.courses, this.courseId)
    : accountScope = courses.session.accountScope!;

  final RemoteDemoBackend backend;
  @override
  final SessionCoursesRepository courses;
  @override
  final int courseId;
  final int accountScope;
  @override
  late final ProtectedReadingRepository? richReader =
      backend.productionRichReading
      ? ProtectedReadingRepository(
          courses: courses,
          courseId: courseId,
          transport: backend.richReading,
          supportsLesson: supportsLesson,
        )
      : null;
  ({int scope, int revision})? _entitledScope;
  Set<int> _readingLessons = {};
  Set<int> _incompleteReadingLessons = {};
  int? _verifiedIncompleteLesson;
  AccountsSuccess<LocalCurriculumResponse>? _previewCurriculum;
  DateTime? _previewVerifiedAt;
  int _curriculumRequest = 0;
  int _curriculumReadRevision = 0;
  int _completionRevision = 0;
  LocalCourseCompletion? _nativeCompletion;
  ({int? lesson, ({int scope, int revision}) authorization})?
  _completionDispatch;

  void invalidateAccess({bool retainReader = false}) {
    _curriculumRequest++;
    _completionRevision++;
    _nativeCompletion = null;
    _completionDispatch = null;
    clearVideoEligibility();
    if (retainReader) {
      invalidateReadingAccess();
    } else {
      disposeRichReading();
    }
    _entitledScope = null;
    _readingLessons = {};
    _incompleteReadingLessons = {};
    _verifiedIncompleteLesson = null;
    _previewCurriculum = null;
    _previewVerifiedAt = null;
  }

  bool get _entitled =>
      _entitledScope != null &&
      _entitledScope == courses.session.authorizationContext;

  @override
  bool get controlledLocal => false;
  @override
  bool get canRead =>
      backend._readingAvailable &&
      accountScope == courses.session.accountScope &&
      (!backend.designatedPreview || backend._listed(courseId));
  @override
  bool get canReadProgress => backend._progressAvailable;
  @override
  bool get canReadCompletion =>
      (!backend._stageARead || backend._generalAcademic) &&
      backend._completionStatusAvailable;
  @override
  bool get canSubmitLesson => _entitled && backend._lessonCompletionAvailable;
  @override
  bool get canSubmitCourse => _entitled && backend._courseCompletionAvailable;
  @override
  bool supportsLesson(int id) =>
      canRead && _entitled && _readingLessons.contains(id);

  @override
  bool canDiscoverQuiz(int id) =>
      backend._stageARead &&
      canRead &&
      _entitled &&
      (_previewCurriculum?.data.curriculum.items.any(
            (item) =>
                item.id == id &&
                item.type == CourseItemType.quiz &&
                item.accessible,
          ) ??
          false);

  @override
  Future<AccountsResult<QuizOverview>?> quizOverview(int id) =>
      _quizOverview(id);

  Future<AccountsResult<QuizOverview>?> _quizOverview(
    int id, {
    bool native = false,
  }) async {
    if (!canDiscoverQuiz(id)) return null;
    final authorization = courses.session.authorizationContext;
    final result = await courses.readProtected(
      native
          ? CoursesRequests.quizOverview(
              courseId,
              id,
              academic: true,
              stageAReadOnly: true,
              stageCOverview: true,
            )
          : CoursesRequests.stageAQuizOverview(courseId, id),
      reportDependencyFailure: false,
    );
    return authorization == courses.session.authorizationContext &&
            canDiscoverQuiz(id)
        ? result
        : null;
  }

  @override
  LocalQuizRepository? nativeQuiz(int id) {
    if (!canDiscoverQuiz(id) || !backend.canSignIn) return null;
    final listingPage = backend._listedPages.entries
        .where((page) => page.value.contains(courseId))
        .map((page) => page.key)
        .firstOrNull;
    if (listingPage == null) return null;
    final quizPath = '${CoursesRequest.namespace}/quizzes/$id/attempts';
    Future<bool> verifyAccess() async {
      final authorization = courses.session.authorizationContext;
      if (authorization?.scope != accountScope || !backend._stageARead) {
        return false;
      }
      if (!backend._listed(courseId)) {
        await courses.learning(page: listingPage);
      }
      if (canRead && !_entitled) await _verifyEntitlement();
      return authorization == courses.session.authorizationContext &&
          canDiscoverQuiz(id);
    }

    return LocalQuizRepository.production(
      session: courses.session,
      quizId: id,
      courseId: courseId,
      verifyAccess: verifyAccess,
      readOverview: () async {
        if (!await verifyAccess()) return null;
        return _quizOverview(id, native: true);
      },
      request: (method, uri, {body, bearer, onResponse}) {
        if (!backend.canSignIn ||
            !canDiscoverQuiz(id) ||
            uri.origin != backend._base?.origin ||
            uri.hasQuery ||
            uri.hasFragment ||
            uri.userInfo.isNotEmpty ||
            bearer == null ||
            !isAccountsHex64(bearer) ||
            !(uri.path == quizPath || uri.path.startsWith('$quizPath/'))) {
          throw const HttpException('Unauthorized native quiz request.');
        }
        return backend._request(
          method,
          uri,
          body: body,
          bearer: bearer,
          onResponse: onResponse,
        );
      },
      invalidateLearning: () {
        if (accountScope != courses.session.accountScope) return;
        // Supersede an older curriculum request and force the next entry to
        // fetch the canonical state while retaining the current course view.
        _curriculumRequest++;
        _curriculumReadRevision++;
        _previewVerifiedAt = null;
        courses.recordNativeCurriculum(courseId, null);
      },
    );
  }

  @override
  bool supportsVideoPlayback(int id) =>
      backend._videoAvailable && supportsLesson(id);

  @override
  Uri videoPlayerPage(int id) => courses.videoPlayerPage(id);

  @override
  Future<AccountsResult<EntitlementResponse>?> navigationEntitlement() =>
      _verifyEntitlement(reuseCurriculum: true);

  @override
  Future<AccountsResult<EntitlementResponse>?> entitlement() =>
      _verifyEntitlement();

  Future<AccountsResult<EntitlementResponse>?> _verifyEntitlement({
    bool reuseCurriculum = false,
  }) async {
    if (!canRead) {
      if (backend.productionAccounts)
        debugPrint('JMC_SESSION entitlement skipped reason=reading_not_ready');
      return null;
    }
    if (backend.designatedPreview) {
      if (accountScope != courses.session.accountScope ||
          !backend._listed(courseId))
        return null;
      final age = _previewVerifiedAt == null
          ? null
          : backend._clock().difference(_previewVerifiedAt!);
      final cached =
          reuseCurriculum &&
              _entitled &&
              age != null &&
              !age.isNegative &&
              age < SessionCoursesRepository.learningFreshness
          ? _previewCurriculum
          : null;
      final started = courses.session.authorizationContext;
      if (started == null) return null;
      final generation = courses.session.sessionGeneration;
      final request = cached == null
          ? ++_curriculumRequest
          : _curriculumRequest;
      if (backend.productionAccounts && cached == null)
        debugPrint(
          'JMC_SESSION entitlement dispatch generation=${courses.session.sessionGeneration} '
          'revision=${courses.session.authorizationRevision}',
        );
      final result =
          cached ??
          await courses.readProtected(
            backend._stageARead
                ? CoursesRequests.stageAFullCurriculum(
                    courseId,
                    nativeQuizNavigation: true,
                  )
                : CoursesRequests.localCurriculum(courseId),
            reportDependencyFailure: !backend._stageARead,
            requestRevision: _curriculumReadRevision,
          );
      final scope = courses.session.authorizationContext;
      if (backend.productionAccounts && cached == null)
        debugPrint(
          'JMC_SESSION entitlement outcome status=${result?.status} '
          'request_id=${safeSessionRequestId(result?.requestId)} '
          'ready=${scope != null && scope.scope == accountScope && canRead}',
        );
      // A session refresh or a newer curriculum request may have completed
      // while this read was pending. Both success and failure belong to the
      // initiating authorization; a retry in the new scope must revalidate
      // the listing and acquire its own curriculum snapshot.
      if (scope != started ||
          generation != courses.session.sessionGeneration ||
          request != _curriculumRequest ||
          !canRead)
        return null;
      if (result is AccountsSuccess<LocalCurriculumResponse>) {
        _previewCurriculum = result;
        if (cached == null) _previewVerifiedAt = backend._clock();
        _entitledScope = scope;
        _recordReadingLessons(result);
        if (backend._generalAcademic)
          courses.recordNativeCurriculum(courseId, result);
        return AccountsSuccess(result.status, result.requestId!, (
          courseId: courseId,
          entitled: true,
          reason: null,
        ));
      }
      if (!backend.productionRichReading ||
          !_entitled ||
          !isTemporaryCoursesFailure(result)) {
        _previewCurriculum = null;
        _previewVerifiedAt = null;
        _entitledScope = null;
        _readingLessons = {};
        _incompleteReadingLessons = {};
        clearVideoEligibility();
        invalidateReadingAccess();
        if (backend.productionRichReading &&
            const {401, 403, 404}.contains(result?.status)) {
          courses.invalidateLearning();
        }
      }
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
      return result is InvalidAccountsResponse<LocalCurriculumResponse>
          ? InvalidAccountsResponse(
              result.status,
              result.requestId,
              result.kind,
            )
          : null;
    }
    final reply = await courses.entitlement(courseId);
    final scope = courses.session.authorizationContext;
    if (scope == null) return null;
    final entitledScope =
        reply is AccountsSuccess<EntitlementResponse> && reply.data.entitled
        ? scope
        : null;
    if (entitledScope == null || entitledScope != _entitledScope) {
      _readingLessons = {};
      _incompleteReadingLessons = {};
      _verifiedIncompleteLesson = null;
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
        (backend._stageARead
            ? null
            : await courses.readProtected(
                CoursesRequests.localCurriculum(courseId),
              ));
    if (scope != courses.session.authorizationContext || !canRead) return null;
    _recordReadingLessons(result);
    return result;
  }

  void _recordReadingLessons(AccountsResult<LocalCurriculumResponse>? result) {
    final items = result is AccountsSuccess<LocalCurriculumResponse>
        ? result.data.curriculum.items.where(isAccessibleReading)
        : const <CurriculumItem>[];
    _readingLessons = {for (final item in items) item.id};
    _incompleteReadingLessons = {
      for (final item in items)
        if (item.completed == false) item.id,
    };
  }

  @override
  Future<AccountsResult<LocalCourseCompletion>?> completion() async {
    if (!canReadCompletion || !_entitled) return null;
    if (!backend._generalAcademic) {
      return courses.readProtected(CoursesRequests.localCompletion(courseId));
    }
    final authorization = _entitledScope;
    final revision = _completionRevision;
    final result = await courses.readProtected(
      CoursesRequests.localCompletion(courseId),
      reportDependencyFailure: false,
      requestRevision: revision,
    );
    if (!_entitled ||
        _entitledScope != authorization ||
        revision != _completionRevision)
      return null;
    if (result is AccountsSuccess<LocalCourseCompletion>) {
      final state = result.data;
      final wasPending = completionNeedsReconciliation();
      courses.confirmNativeCompletion(state);
      if (wasPending && !completionNeedsReconciliation()) {
        _curriculumRequest++;
        _curriculumReadRevision++;
      }
      _publishCompletion(state);
    } else if (result?.status == 403 || result?.status == 404) {
      _revokeNativeAccess();
    } else {
      _nativeCompletion = null;
    }
    return result;
  }

  @override
  LocalCourseCompletion? get nativeCompletionStatus =>
      _entitled && canRead ? _nativeCompletion : null;

  @override
  bool completionNeedsReconciliation([int? lessonId]) =>
      backend._generalAcademic &&
      courses.completionNeedsReconciliation(courseId, lessonId);

  bool _hasCompletionDispatch(int? lessonId) {
    final permission = _completionDispatch;
    return permission != null &&
        permission.lesson == lessonId &&
        _entitled &&
        permission.authorization == _entitledScope &&
        canRead;
  }

  bool _takeCompletionDispatch(int? lessonId) {
    if (!_hasCompletionDispatch(lessonId)) return false;
    _completionDispatch = null;
    return true;
  }

  void _revokeNativeAccess() {
    invalidateAccess(retainReader: true);
    courses.recordNativeCurriculum(courseId, null);
  }

  void _publishCompletion(
    LocalCourseCompletion state, {
    NativeCompletionMutation? mutation,
  }) {
    _nativeCompletion = state;
    final current = _previewCurriculum;
    if (current == null) return;
    final nextId = mutation == null && state.reconciliationRequired == null
        ? current.data.nextItemId
        : state.nextItemId;
    final nativeItems = {
      for (final item in mutation?.items ?? const <CurriculumItem>[])
        item.id: item,
    };
    final topics = [
      for (final topic in current.data.topics)
        (
          id: topic.id,
          title: topic.title,
          items: List<CurriculumItem>.unmodifiable([
            for (final old in topic.items)
              if (mutation == null || nativeItems[old.id]?.type == old.type)
                _mergeCompletionItem(
                  old,
                  nativeItems[old.id],
                  state.lessons[old.id]?.completed,
                ),
          ]),
        ),
    ];
    final items = List<CurriculumItem>.unmodifiable(
      topics.expand((topic) => topic.items),
    );
    final next = items
        .where(
          (item) =>
              item.id == nextId &&
              item.accessible &&
              item.mobileAvailable &&
              item.completed == false,
        )
        .firstOrNull;
    final outline = current.data;
    final updated = AccountsSuccess<LocalCurriculumResponse>(
      current.status,
      current.requestId!,
      (
        curriculum: (
          courseId: courseId,
          items: items,
          nextLessonId: next != null && isAccessibleReading(next)
              ? next.id
              : null,
          resumeStrategy: outline.curriculum.resumeStrategy,
          progressPercent: state.progress.percent,
        ),
        topics: List.unmodifiable(topics),
        progress: state.progress,
        dripMode: outline.dripMode,
        nextItemId: next?.id,
        quizProgress: mutation?.quizProgress ?? outline.quizProgress,
      ),
    );
    _previewCurriculum = updated;
    _recordReadingLessons(updated);
    courses.recordNativeCurriculum(courseId, updated);
  }

  CurriculumItem _mergeCompletionItem(
    CurriculumItem old,
    CurriculumItem? native,
    bool? completed,
  ) => (
    id: old.id,
    topicId: old.topicId,
    type: old.type,
    title: native?.title ?? old.title,
    accessible: native?.accessible ?? old.accessible,
    reason: native == null ? old.reason : native.reason,
    unlockMessage: native == null ? old.unlockMessage : native.unlockMessage,
    mobileAvailable: native == null || old.type == CourseItemType.quiz
        ? old.mobileAvailable
        : native.mobileAvailable,
    completed: native == null ? completed ?? old.completed : native.completed,
  );

  @override
  Future<AccountsResult<NativeCompletionMutation>?> submitNativeCompletion({
    int? lessonId,
  }) async {
    final actor = courses.session.presentation.identity?.id;
    if (!backend._generalAcademic ||
        actor == null ||
        !_entitled ||
        completionNeedsReconciliation() ||
        (lessonId == null
            ? !canSubmitCourse
            : !canSubmitLesson || !supportsLesson(lessonId)) ||
        !backend._generalCompletionActors.add(actor)) {
      return const AccountsMutationNotDispatched();
    }
    final authorization = _entitledScope;
    try {
      final check = await completion();
      final snapshot = nativeCompletionStatus;
      if (check is! AccountsSuccess<LocalCourseCompletion> ||
          !_entitled ||
          _entitledScope != authorization ||
          snapshot?.reconciliationRequired != false ||
          completionNeedsReconciliation() ||
          !(lessonId == null
              ? snapshot!.canComplete
              : supportsLesson(lessonId) &&
                    snapshot!.lessons[lessonId]?.canComplete == true)) {
        return const AccountsMutationNotDispatched();
      }
      // A snapshot from before dispatch cannot authorize another operation.
      _completionRevision++;
      _curriculumRequest++;
      _curriculumReadRevision++;
      _completionDispatch = (lesson: lessonId, authorization: authorization!);
      final result = await courses.submitCompletion(
        CoursesRequests.nativeCompletion(courseId, lessonId: lessonId),
      );
      if (!_entitled || _entitledScope != authorization) return null;
      _completionRevision++;
      _curriculumRequest++;
      _curriculumReadRevision++;
      if (result is AccountsSuccess<NativeCompletionMutation>) {
        final state = result.data;
        _publishCompletion((
          courseId: courseId,
          completed: state.formalId > 0,
          canComplete: false,
          progress: state.progress,
          nextItemId: state.nextItemId,
          reconciliationRequired: null,
          lessons: Map.unmodifiable({
            for (final item in state.items.where(
              (item) => item.type == CourseItemType.lesson,
            ))
              item.id: (completed: item.completed == true, canComplete: false),
          }),
        ), mutation: state);
      } else if (result is AccountsApiFailure<NativeCompletionMutation> &&
          (result.wireCode == 'ACCESS_DENIED' ||
              result.wireCode == 'NATIVE_ENROLLMENT_CONTEXT_UNVERIFIED' ||
              result.status == 404)) {
        _revokeNativeAccess();
      } else {
        _nativeCompletion = null;
      }
      return result;
    } finally {
      _completionDispatch = null;
      backend._generalCompletionActors.remove(actor);
    }
  }

  @override
  Future<AccountsResult<ProtectedLessonResponse>?> lesson(int id) async {
    _verifiedIncompleteLesson = null;
    if (!supportsLesson(id)) return null;
    final reading =
        richReader?.lesson(id) ??
        courses.readProtected(CoursesRequests.localReadingLesson(courseId, id));
    final result = await (supportsVideoPlayback(id)
        ? verifyVideoFromReading(id, reading)
        : reading);
    if (supportsLesson(id) &&
        result is AccountsSuccess<ProtectedLessonResponse> &&
        !result.data.completed) {
      _verifiedIncompleteLesson = id;
    }
    return result;
  }

  @override
  Future<AccountsResult<LessonCompletionResponse>?> completeLesson(
    int id,
  ) async {
    if (backend._generalAcademic ||
        !canSubmitLesson ||
        !supportsLesson(id) ||
        _verifiedIncompleteLesson != id ||
        !_incompleteReadingLessons.contains(id)) {
      return null;
    }
    final scope = _entitledScope;
    final status = await completion();
    if (scope != courses.session.authorizationContext ||
        !canSubmitLesson ||
        status is! AccountsSuccess<LocalCourseCompletion> ||
        status.data.lessons[id]?.canComplete != true)
      return null;
    return _submit(CoursesRequests.completeLesson(courseId, id));
  }

  @override
  Future<AccountsResult<LocalCourseCompletion>?> completeCourse() async {
    if (backend._generalAcademic || !canSubmitCourse) return null;
    final scope = _entitledScope;
    final status = await completion();
    if (scope != courses.session.authorizationContext ||
        !canSubmitCourse ||
        status is! AccountsSuccess<LocalCourseCompletion> ||
        !status.data.canComplete)
      return null;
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

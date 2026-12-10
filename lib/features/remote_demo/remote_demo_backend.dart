import 'dart:async';
import 'dart:io';

import '../../shared/json_client.dart';
import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_contract/accounts_requests.dart';
import '../accounts_contract/accounts_responses.dart';
import '../accounts_repository/accounts_repository.dart';
import '../accounts_session/fixture_session_controller.dart';
import '../courses_contract/course_requests.dart';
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
Uri? authorizedStagingBase(String supplied, String approved) {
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
        const {'jmcstudyhub.com', 'www.jmcstudyhub.com'}.contains(host)) {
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

final class RemoteDemoBackend implements AccountsRepository {
  RemoteDemoBackend({
    required String suppliedBase,
    required String approvedBase,
    JsonRequest? request,
  }) : _base = authorizedStagingBase(suppliedBase, approvedBase),
       _request = request ?? const JsonClient().requestResponse,
       _status = suppliedBase.isEmpty && approvedBase.isEmpty
           ? RemoteDemoStatus.unconfigured
           : RemoteDemoStatus.unauthorized {
    if (_base != null) _status = RemoteDemoStatus.unavailable;
  }

  final Uri? _base;
  final JsonRequest _request;
  RemoteDemoStatus _status;
  BootstrapResponse? _verifiedBootstrap;
  BootstrapResponse? get verifiedBootstrap => _verifiedBootstrap;

  late final session = FixtureSessionController(
    repository: this,
    clock: DateTime.now,
  );
  late final courses = _base == null
      ? null
      : SessionCoursesRepository(
          session: session,
          origin: _base,
          request: _courseRead,
        );

  RemoteDemoStatus get status => _status;
  bool get canSignIn => status == RemoteDemoStatus.ready;
  bool get canCheck => _base != null;

  Future<void> check() async {
    final base = _base;
    if (base == null || _status == RemoteDemoStatus.checking) return;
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
            verifiedBootstrap?.features[AccountsFeature.profile] != true) ||
        endpoint.requiresBearer != (accessToken != null) ||
        (accessToken != null && !isAccountsHex64(accessToken))) {
      throw const AccountsFixtureOffline();
    }
    try {
      final response = await _request(
        endpoint.method.name.toUpperCase(),
        base.replace(path: endpoint.route),
        body: endpoint.encode(request),
        bearer: accessToken,
      );
      return endpoint.parseDecoded(
        status: response.status,
        payload: response.payload,
      );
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

  Future<JsonResponse> _courseRead(
    String method,
    Uri uri, {
    Map<String, Object?>? body,
    String? bearer,
    void Function(int status, Duration elapsed)? onResponse,
  }) async {
    final base = _base!;
    if (!canSignIn ||
        method != 'GET' ||
        uri.origin != base.origin ||
        uri.authority.contains('@') ||
        uri.hasFragment ||
        bearer == null ||
        !isAccountsHex64(bearer) ||
        body != null ||
        !_allowedCourseRead(uri)) {
      throw const HttpException('Unauthorized demonstration Courses request.');
    }
    return _request(method, uri, bearer: bearer, onResponse: onResponse);
  }

  bool _allowedCourseRead(Uri uri) {
    if (uri.path == '${CoursesRequest.namespace}/learning') {
      final page = int.tryParse(uri.queryParameters['page'] ?? '');
      return page != null &&
          page >= 1 &&
          page <= 500 &&
          uri.query == 'page=$page&per_page=20';
    }
    return !uri.hasQuery &&
        RegExp(
          r'^/wp-json/jmc-mobile/v1/courses/[1-9][0-9]{0,9}/entitlement$',
        ).hasMatch(uri.path);
  }
}

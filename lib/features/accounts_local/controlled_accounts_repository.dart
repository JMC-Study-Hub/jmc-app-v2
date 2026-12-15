import 'dart:async';
import 'dart:io';

import '../../shared/debug_local_https_transport.dart';
import '../../shared/json_client.dart';
import '../accounts_contract/account_lifecycle.dart';
import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_contract/accounts_requests.dart';
import '../accounts_contract/accounts_responses.dart';
import '../accounts_repository/accounts_repository.dart';

const localProgressAcceptanceStudentId = 8989;
const localQuizStudentId = 8988;

const approvedLocalStudents = {
  'jmc_test_student_01': 8983,
  'jmc_test_student_02': 8984,
  'jmc_test_drip_01': 8987,
  'jmc_test_quiz_01': localQuizStudentId,
  'jmc_test_progress_02': localProgressAcceptanceStudentId,
};
const approvedLocalAccountMutationStudent = 8985;

typedef _Endpoint = AccountsEndpoint<AccountsRequest, Object?>;
typedef LocalAccountsRequest =
    Future<JsonResponse> Function(
      String method,
      Uri uri, {
      Map<String, Object?>? body,
      String? bearer,
      void Function(int status, Duration elapsed)? onResponse,
    });

final class ControlledAccountsRepository implements AccountsRepository {
  ControlledAccountsRepository(
    this._request, {
    this.onStatus,
    Set<AccountLifecycle> acceptedLifecycle = const {},
  }) : _acceptedLifecycle = Set.unmodifiable(acceptedLifecycle);

  static const _endpoints = <_Endpoint>{
    AccountsEndpoints.bootstrap,
    AccountsEndpoints.loginOptions,
    AccountsEndpoints.login,
    AccountsEndpoints.me,
    AccountsEndpoints.refresh,
    AccountsEndpoints.logout,
    AccountsEndpoints.logoutAll,
  };

  static const _lifecycleEndpoints = <_Endpoint, AccountLifecycle>{
    AccountsEndpoints.registrationOptions: AccountLifecycle.registration,
    AccountsEndpoints.register: AccountLifecycle.registration,
    AccountsEndpoints.passwordForgot: AccountLifecycle.passwordRecovery,
    AccountsEndpoints.profile: AccountLifecycle.profile,
    AccountsEndpoints.updateProfile: AccountLifecycle.profile,
    AccountsEndpoints.changePassword: AccountLifecycle.passwordChange,
  };

  static Set<DebugLocalRoute> get authorizedRoutes => routesFor(const {});

  static Set<DebugLocalRoute> routesFor(Set<AccountLifecycle> accepted) => {
    for (final endpoint in {
      ..._endpoints,
      for (final entry in _lifecycleEndpoints.entries)
        if (accepted.contains(entry.value)) entry.key,
    })
      (
        path: endpoint.route,
        method: endpoint.method.name.toUpperCase(),
        query: null,
        bearer: endpoint.requiresBearer,
        body: endpoint.hasBody,
      ),
  };

  final LocalAccountsRequest _request;
  final void Function(String path, int status)? onStatus;
  final Set<AccountLifecycle> _acceptedLifecycle;
  BootstrapResponse? _bootstrap;
  RegistrationOptions? _registrationOptions;

  static const _registrationLogin = 'jmc_test_registration_01';
  static const _verificationLogin = 'jmc_test_registration_02';

  bool get _allowRegisteredStudent =>
      _acceptedLifecycle.contains(AccountLifecycle.registration) ||
      _acceptedLifecycle.contains(AccountLifecycle.passwordRecovery) ||
      _acceptedLifecycle.contains(AccountLifecycle.profile) ||
      _acceptedLifecycle.contains(AccountLifecycle.passwordChange);

  bool get _allowVerificationStudent =>
      _acceptedLifecycle.contains(AccountLifecycle.registration);

  int? _approvedLogin(String identifier) {
    if (approvedLocalStudents[identifier] case final id?) return id;
    if (_allowRegisteredStudent &&
        _isFixtureAlias(identifier, _registrationLogin))
      return 8985;
    if (_allowVerificationStudent &&
        _isFixtureAlias(identifier, _verificationLogin))
      return 8986;
    return null;
  }

  String? validateIdentifier(String identifier) =>
      _approvedLogin(identifier) == null
      ? 'Enter an approved LocalWP synthetic username or email.'
      : null;

  static bool _isFixtureAlias(String value, String username) =>
      value == username || value == '$username@example.invalid';

  bool _approvedRequest(AccountsRequest request) => switch (request) {
    RegistrationRequest() => _approvedRegistration(request),
    PasswordRecoveryRequest(:final identifier) => _isFixtureAlias(
      identifier,
      _registrationLogin,
    ),
    _ => true,
  };

  bool _approvedRegistration(RegistrationRequest request) {
    final options = _registrationOptions;
    if (options == null || !options.nativeRegistration) return false;
    final usernames = switch (options.verificationRequired) {
      true => const {_verificationLogin},
      false => const {_registrationLogin},
      null => const {_registrationLogin, _verificationLogin},
    };
    if (request.firstName != 'Test' ||
        request.lastName != 'Registration' ||
        !usernames.contains(request.username) ||
        request.email != '${request.username}@example.invalid') {
      return false;
    }
    final consent = request.consent;
    if (consent == null) return options.fields.isEmpty;
    if (consent.version != options.consentVersion) return false;
    ConsentSubmission.registration(options: options, choices: consent.consents);
    return true;
  }

  @override
  Future<AccountsResult<Response>>
  send<Request extends AccountsRequest, Response>(
    AccountsEndpoint<Request, Response> endpoint,
    Request request, {
    String? accessToken,
  }) async {
    final lifecycle = _lifecycleEndpoints[endpoint];
    if ((!_endpoints.contains(endpoint) &&
            lifecycle?.available(_acceptedLifecycle, _bootstrap) != true) ||
        endpoint.requiresBearer != (accessToken != null) ||
        (accessToken != null && !isAccountsHex64(accessToken)) ||
        !_approvedRequest(request)) {
      throw ArgumentError('Unauthorized controlled Accounts operation.');
    }
    final expectedId = request is LoginRequest
        ? _approvedLogin(request.identifier)
        : null;
    if (request is LoginRequest && expectedId == null) {
      throw ArgumentError('Only approved synthetic usernames are permitted.');
    }
    if (endpoint == AccountsEndpoints.updateProfile ||
        endpoint == AccountsEndpoints.changePassword) {
      // Verify the bearer owner even when no login occurred in this process.
      final actor = await send(
        AccountsEndpoints.me,
        const NoAccountsBody(),
        accessToken: accessToken,
      );
      if (actor case final AccountsApiFailure<CurrentUserResponse> failure) {
        return AccountsApiFailure(
          failure.status,
          failure.requestId,
          envelope: failure.envelope,
          code: failure.code,
          wireCode: failure.wireCode,
          message: failure.message,
        );
      }
      if (actor is! AccountsSuccess<CurrentUserResponse> ||
          actor.data.user.id != approvedLocalAccountMutationStudent ||
          lifecycle?.available(_acceptedLifecycle, _bootstrap) != true) {
        return const AccountsApiFailure(
          403,
          null,
          envelope: AccountsErrorEnvelope.jmc,
          code: null,
          wireCode: 'LOCAL_ACCOUNT_OPERATION_UNAVAILABLE',
          message: 'The controlled account operation is unavailable.',
        );
      }
    }
    if (endpoint == AccountsEndpoints.bootstrap) {
      _bootstrap = null;
      _registrationOptions = null;
    }
    if (endpoint == AccountsEndpoints.registrationOptions) {
      _registrationOptions = null;
    }
    try {
      final response = await _request(
        endpoint.method.name.toUpperCase(),
        Uri.https(localCoursesHost, endpoint.route),
        body: endpoint.encode(request),
        bearer: accessToken,
        onResponse: (status, _) => onStatus?.call(endpoint.route, status),
      );
      final result = endpoint.parseDecoded(
        status: response.status,
        payload: response.payload,
      );
      if (result case AccountsSuccess(
        :final data,
      ) when data is BootstrapResponse) {
        _bootstrap = data;
      }
      if (result case AccountsSuccess(
        :final data,
      ) when data is RegistrationOptions) {
        _registrationOptions = data;
      }
      if (result case AccountsSuccess(:final data) when data is SessionPair) {
        if (!(approvedLocalStudents.containsValue(data.user.id) ||
                (_allowRegisteredStudent && data.user.id == 8985) ||
                (_allowVerificationStudent && data.user.id == 8986)) ||
            (expectedId != null && data.user.id != expectedId)) {
          return InvalidAccountsResponse(
            result.status,
            result.requestId,
            InvalidAccountsResponseKind.malformed,
          );
        }
      }
      return result;
    } on FormatException {
      throw const AccountsFixtureOffline();
    } on IOException {
      throw const AccountsFixtureOffline();
    } on TimeoutException {
      throw const AccountsFixtureOffline();
    }
  }
}

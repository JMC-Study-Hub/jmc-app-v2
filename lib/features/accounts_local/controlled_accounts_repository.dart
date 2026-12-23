import 'dart:async';
import 'dart:io';

import '../../shared/debug_local_https_transport.dart';
import '../../shared/json_client.dart';
import '../accounts_contract/account_lifecycle.dart';
import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_contract/accounts_requests.dart';
import '../accounts_contract/accounts_responses.dart';
import '../accounts_repository/accounts_repository.dart';
import '../courses_contract/academic_write_authorization.dart'
    show academicPhysicalActorId;

const stageALocalStudents = {
  'jmc_v2_academic_lab': 8996,
  'jmc_stage_a_negative_20261220': 9011,
  'jmc_test_quiz_01': 8988,
};
const localProgressAcceptanceStudentId = 8989;
const localQuizStudentId = 8988;

const approvedLocalStudents = {
  'jmc_test_student_01': 8983,
  'jmc_test_student_02': 8984,
  'jmc_test_drip_01': 8987,
  'jmc_test_quiz_01': localQuizStudentId,
  'jmc_v2_physical_lab': academicPhysicalActorId,
  'jmc_test_progress_02': localProgressAcceptanceStudentId,
  'jmc_mtp_lab_enrolled_20261215': 8990,
  'jmc_mtp_lab_denied_20261215': 8991,
};
const approvedLocalAccountMutationStudent = 8985;
const approvedLocalGoogleProfileStudent = 9010;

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
    this.unifiedGoogle = false,
    this.account1 = false,
    this.account3 = false,
    this.stageARead = false,
    this.localMtp = false,
    this.googleVerificationEmail = '',
    Set<AccountLifecycle> acceptedLifecycle = const {},
  }) : _acceptedLifecycle = stageARead || localMtp
           ? const {}
           : Set.unmodifiable(acceptedLifecycle);

  final bool stageARead;
  final bool localMtp;

  static const _endpoints = <_Endpoint>{
    AccountsEndpoints.bootstrap,
    AccountsEndpoints.loginOptions,
    AccountsEndpoints.login,
    AccountsEndpoints.me,
    AccountsEndpoints.refresh,
    AccountsEndpoints.logout,
    AccountsEndpoints.logoutAll,
  };

  static const _googleEndpoints = <_Endpoint>{
    AccountsEndpoints.googleSignedChallenge,
    AccountsEndpoints.googleExchange,
    AccountsEndpoints.googlePasswordLink,
    AccountsEndpoints.googleRegistrationOptions,
    AccountsEndpoints.googleRegister,
    AccountsEndpoints.googleContinue,
    AccountsEndpoints.googleCancel,
  };

  static const _lifecycleEndpoints = <_Endpoint, AccountLifecycle>{
    AccountsEndpoints.registrationOptions: AccountLifecycle.registration,
    AccountsEndpoints.account1RegistrationOptions:
        AccountLifecycle.registration,
    AccountsEndpoints.register: AccountLifecycle.registration,
    AccountsEndpoints.passwordForgot: AccountLifecycle.passwordRecovery,
    AccountsEndpoints.profile: AccountLifecycle.profile,
    AccountsEndpoints.updateProfile: AccountLifecycle.profile,
    AccountsEndpoints.changePassword: AccountLifecycle.passwordChange,
    AccountsEndpoints.accountVerificationResend:
        AccountLifecycle.verificationResend,
    AccountsEndpoints.requestAccountDeletion: AccountLifecycle.accountDeletion,
  };

  static Set<DebugLocalRoute> get authorizedRoutes => routesFor(const {});

  static Set<DebugLocalRoute> routesFor(
    Set<AccountLifecycle> accepted, {
    bool unifiedGoogle = false,
  }) => {
    for (final endpoint in {
      ..._endpoints,
      if (unifiedGoogle) ..._googleEndpoints,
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
  final bool unifiedGoogle;
  final bool account1;
  final bool account3;
  final String googleVerificationEmail;
  final _disposableIds = <int>{};
  bool isDisposableAccount(int id) => account1 && _disposableIds.contains(id);
  static final _disposable = RegExp(r'^jmc_account_lab_[a-f0-9]{12}$');
  static bool isDisposableRegistrationEmail(String email) =>
      email.endsWith('@example.invalid') && _disposableAlias(email) != null;

  bool isAllowedVerificationEmail(String email) =>
      account1 &&
      (isDisposableRegistrationEmail(email) ||
          (account3 &&
              _googleAvailable &&
              googleVerificationEmail.isNotEmpty &&
              email == googleVerificationEmail));

  static String? _disposableAlias(String value) {
    final username = value.endsWith('@example.invalid')
        ? value.split('@').first
        : value;
    return _disposable.hasMatch(username) &&
            (value == username || value == '$username@example.invalid')
        ? username
        : null;
  }

  Future<bool> _verifyDisposable(
    int id,
    String token, {
    String? expected,
  }) async {
    if (!account1 ||
        _bootstrap?.features[AccountsFeature.profile] != true ||
        approvedLocalStudents.containsValue(id) ||
        const {8985, 8986, 8993, 8995}.contains(id)) {
      return false;
    }
    final JsonResponse response;
    try {
      response = await _request(
        'GET',
        Uri.https(localCoursesHost, AccountsEndpoints.profile.route),
        bearer: token,
      );
    } on IOException {
      throw const AccountsFixtureOffline();
    } on TimeoutException {
      throw const AccountsFixtureOffline();
    } on FormatException {
      throw const AccountsFixtureOffline();
    }
    final result = AccountsEndpoints.profile.parseDecoded(
      status: response.status,
      payload: response.payload,
    );
    if (result is! AccountsSuccess<ProfileResponse>) return false;
    final profile = result.data.profile;
    if (profile.id != id ||
        !isDisposableRegistrationEmail(profile.email) ||
        (!account3 && profile.email != '${profile.username}@example.invalid') ||
        (expected != null &&
            expected.toLowerCase() != profile.username.toLowerCase() &&
            expected.toLowerCase() != profile.email.toLowerCase()))
      return false;
    _disposableIds.add(id);
    return true;
  }

  bool get _googleAvailable =>
      !stageARead &&
      unifiedGoogle &&
      _bootstrap?.supportsGoogleContinuations == true;

  bool isGoogleProfileStudent(int id) =>
      id == approvedLocalGoogleProfileStudent &&
      _googleAvailable &&
      AccountLifecycle.profile.available(_acceptedLifecycle, _bootstrap);

  Future<bool> _canMutateAccount(
    _Endpoint endpoint,
    int id,
    String token,
  ) async {
    if (id == approvedLocalGoogleProfileStudent) {
      return endpoint == AccountsEndpoints.updateProfile &&
          isGoogleProfileStudent(id);
    }
    return (id == approvedLocalAccountMutationStudent &&
            endpoint != AccountsEndpoints.requestAccountDeletion) ||
        await _verifyDisposable(id, token);
  }

  // The server owns student identity. Google never authorizes a pilot role.
  bool _googleSessionAllowed(
    _Endpoint endpoint,
    AccountsRequest request,
    int id,
  ) {
    if (!_googleAvailable ||
        id <= 0 ||
        approvedLocalStudents.containsValue(id) ||
        id == approvedLocalAccountMutationStudent ||
        id == 8986 ||
        id == 8993)
      return false;
    if (endpoint == AccountsEndpoints.googlePasswordLink) return id == 8995;
    if (endpoint == AccountsEndpoints.googleRegister ||
        (request is GoogleContinueRequest && request.afterRegistration)) {
      return id != 8995;
    }
    if (endpoint == AccountsEndpoints.googleExchange ||
        endpoint == AccountsEndpoints.googleContinue)
      return true;
    return endpoint == AccountsEndpoints.refresh &&
        request is RefreshRequest &&
        request.expectedUserId == id;
  }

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
    if (stageARead) return stageALocalStudents[identifier];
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
      !localMtp &&
          _approvedLogin(identifier) == null &&
          !_canTryDisposableLogin(identifier)
      ? 'Enter an approved LocalWP synthetic username or email.'
      : null;

  bool _canTryDisposableLogin(String identifier) =>
      !stageARead &&
      account1 &&
      (_disposableAlias(identifier) != null ||
          (account3 &&
              !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(identifier) &&
              RegExp(r'^[a-zA-Z0-9_.@ -]{1,60}$').hasMatch(identifier)));

  static bool _isFixtureAlias(String value, String username) =>
      value == username || value == '$username@example.invalid';

  bool _approvedRequest(AccountsRequest request) => switch (request) {
    RegistrationRequest() => _approvedRegistration(request),
    PasswordRecoveryRequest(:final identifier, :final emailOnly) =>
      account1
          ? emailOnly &&
                RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(identifier)
          : !emailOnly && _isFixtureAlias(identifier, _registrationLogin),
    AccountVerificationRequest(:final email) => isAllowedVerificationEmail(
      email,
    ),
    AccountDeletionRequest() => account1,
    _ => true,
  };

  bool _approvedRegistration(RegistrationRequest request) {
    final options = _registrationOptions;
    if (options == null || !options.nativeRegistration) return false;
    if (account1) {
      if (!isDisposableRegistrationEmail(request.email)) return false;
      if (account3 && options.selectableUsername) {
        if (request.deriveUsername) return false;
      } else if (!request.deriveUsername ||
          request.email != '${request.username}@example.invalid') {
        return false;
      }
    } else if (request.deriveUsername) {
      return false;
    }
    final usernames = switch (options.verificationRequired) {
      true => const {_verificationLogin},
      false => const {_registrationLogin},
      null => const {_registrationLogin, _verificationLogin},
    };
    if (!account1 &&
        (request.firstName != 'Test' ||
            request.lastName != 'Registration' ||
            !usernames.contains(request.username) ||
            request.email != '${request.username}@example.invalid')) {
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
    if (localMtp &&
        (!_endpoints.contains(endpoint) ||
            endpoint == AccountsEndpoints.logoutAll)) {
      throw ArgumentError('Operation is outside the LocalWP MTP realm.');
    }
    if ((!_endpoints.contains(endpoint) &&
            !(_googleAvailable && _googleEndpoints.contains(endpoint)) &&
            lifecycle?.available(_acceptedLifecycle, _bootstrap) != true) ||
        endpoint.requiresBearer != (accessToken != null) ||
        (accessToken != null && !isAccountsHex64(accessToken)) ||
        !_approvedRequest(request)) {
      throw ArgumentError('Unauthorized controlled Accounts operation.');
    }
    final expectedId = !localMtp && request is LoginRequest
        ? _approvedLogin(request.identifier)
        : null;
    final disposableLogin =
        !localMtp &&
            request is LoginRequest &&
            expectedId == null &&
            _canTryDisposableLogin(request.identifier)
        ? request.identifier
        : null;
    if (!localMtp &&
        request is LoginRequest &&
        expectedId == null &&
        disposableLogin == null) {
      throw ArgumentError('Only approved synthetic usernames are permitted.');
    }
    if (endpoint == AccountsEndpoints.updateProfile ||
        endpoint == AccountsEndpoints.changePassword ||
        endpoint == AccountsEndpoints.requestAccountDeletion) {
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
          !await _canMutateAccount(
            endpoint,
            actor.data.user.id,
            accessToken!,
          ) ||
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
    if (endpoint == AccountsEndpoints.registrationOptions ||
        endpoint == AccountsEndpoints.account1RegistrationOptions) {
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
      final result =
          (account1 || stageARead || localMtp) &&
              endpoint == AccountsEndpoints.bootstrap
          ? AccountsEndpoints.bootstrapForOrigin(
                  Uri.https(localCoursesHost),
                ).parseDecoded(
                  status: response.status,
                  payload: response.payload,
                )
                as AccountsResult<Response>
          : endpoint.parseDecoded(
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
      if (result case AccountsSuccess(:final data)
          when data is CurrentUserResponse &&
              (data.user.id == 8993 ||
                  (stageARead &&
                      !stageALocalStudents.containsValue(data.user.id)))) {
        return InvalidAccountsResponse(
          result.status,
          result.requestId,
          InvalidAccountsResponseKind.malformed,
        );
      }
      final pair = switch (result) {
        AccountsSuccess(data: SessionPair pair) => pair,
        AccountsSuccess(data: GoogleRegistered(:final session)) => session,
        _ => null,
      };
      if (pair != null) {
        final id = pair.user.id;
        final approved = localMtp
            ? true
            : stageARead
            ? stageALocalStudents.containsValue(id)
            : _googleEndpoints.contains(endpoint)
            ? _googleSessionAllowed(endpoint, request, id)
            : approvedLocalStudents.containsValue(id) ||
                  (_allowRegisteredStudent && id == 8985) ||
                  (_allowVerificationStudent && id == 8986) ||
                  _googleSessionAllowed(endpoint, request, id);
        final disposable =
            !_googleEndpoints.contains(endpoint) &&
            (disposableLogin != null ||
                (request is RefreshRequest && !approved && !stageARead)) &&
            await _verifyDisposable(
              id,
              pair.accessToken,
              expected: disposableLogin,
            );
        if ((!approved && !disposable) ||
            (disposableLogin != null && !disposable) ||
            pair.accessToken == pair.refreshToken ||
            (expectedId != null && id != expectedId) ||
            (request is RefreshRequest &&
                request.expectedUserId != null &&
                id != request.expectedUserId)) {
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

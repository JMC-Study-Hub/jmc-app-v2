import 'dart:convert';

import 'accounts_requests.dart';
import 'google_legal_notice.dart';
import 'accounts_responses.dart';

enum AccountsMethod { get, post, patch }

/// Wire metadata and pure serialization/parsing for one method and path.
final class AccountsEndpoint<Request extends AccountsRequest, Response> {
  const AccountsEndpoint._(
    this.method,
    this.path,
    this._decode, {
    this.successStatus = 200,
    this.requiresBearer = false,
    this.hasBody = true,
  });

  static const namespace = '/wp-json/jmc-mobile/v1';

  final AccountsMethod method;
  final String path;
  final int successStatus;
  final bool requiresBearer;
  final bool hasBody;
  final Response Function(_Fields) _decode;

  String? get _googleRoute =>
      path.startsWith('/auth/google') &&
          this != AccountsEndpoints.googleChallenge &&
          this != AccountsEndpoints.googleLogin &&
          this != AccountsEndpoints.googleLink
      ? path
      : null;

  String get route => '$namespace$path';

  /// A null result means the operation omits both body and query.
  AccountsBody? encode(Request request) {
    if (!hasBody) return null;
    final body = request.toJson();
    final maxBytes = request is RefreshRequest ? 8192 : 16384;
    if (utf8.encode(jsonEncode(body)).length > maxBytes) {
      throw ArgumentError('Accounts request body exceeds its byte limit');
    }
    return body;
  }

  AccountsResult<Response> parse({required int status, required String json}) =>
      _parseJson(
        status,
        json,
        successStatus,
        _decode,
        _googleRoute,
        registration: this == AccountsEndpoints.register,
      );

  AccountsResult<Response> parseDecoded({
    required int status,
    required Object? payload,
    bool productionGoogle = false,
  }) => _parse(
    status,
    payload,
    successStatus,
    _decode,
    _googleRoute,
    productionGoogle: productionGoogle,
    registration: this == AccountsEndpoints.register,
  );
}

abstract final class AccountsEndpoints {
  static const bootstrap =
      AccountsEndpoint<NoAccountsBody, BootstrapResponse>._(
        AccountsMethod.get,
        '/app/bootstrap',
        _bootstrap,
        hasBody: false,
      );
  static AccountsEndpoint<NoAccountsBody, BootstrapResponse> bootstrapForOrigin(
    Uri origin,
  ) => AccountsEndpoint<NoAccountsBody, BootstrapResponse>._(
    bootstrap.method,
    bootstrap.path,
    (fields) => _bootstrap(fields, additionalWebsiteOrigin: origin.origin),
    hasBody: false,
  );

  static const loginOptions = AccountsEndpoint<NoAccountsBody, LoginOptions>._(
    AccountsMethod.get,
    '/auth/login/options',
    _loginOptions,
    hasBody: false,
  );
  static const login = AccountsEndpoint<LoginRequest, SessionPair>._(
    AccountsMethod.post,
    '/auth/login',
    _session,
  );
  static const registrationOptions =
      AccountsEndpoint<NoAccountsBody, RegistrationOptions>._(
        AccountsMethod.get,
        '/auth/registration/options',
        _registrationOptions,
        hasBody: false,
      );
  static const account1RegistrationOptions =
      AccountsEndpoint<NoAccountsBody, RegistrationOptions>._(
        AccountsMethod.get,
        '/auth/registration/options',
        _account1RegistrationOptions,
        hasBody: false,
      );
  static const register =
      AccountsEndpoint<RegistrationRequest, RegistrationResponse>._(
        AccountsMethod.post,
        '/auth/register',
        _registration,
        successStatus: 201,
      );
  static const verificationResend =
      AccountsEndpoint<VerificationResendRequest, RecoveryResponse>._(
        AccountsMethod.post,
        '/auth/verification/resend',
        _accepted,
      );
  static const accountVerificationResend =
      AccountsEndpoint<AccountVerificationRequest, RecoveryResponse>._(
        AccountsMethod.post,
        '/auth/verification/resend',
        _accepted,
      );
  static const requestAccountDeletion =
      AccountsEndpoint<AccountDeletionRequest, bool>._(
        AccountsMethod.post,
        '/account/deletion',
        _deletionRequested,
        requiresBearer: true,
      );
  static const passwordForgot =
      AccountsEndpoint<PasswordRecoveryRequest, RecoveryResponse>._(
        AccountsMethod.post,
        '/auth/password/forgot',
        _accepted,
      );
  static const refresh = AccountsEndpoint<RefreshRequest, SessionPair>._(
    AccountsMethod.post,
    '/auth/refresh',
    _session,
  );
  static const me = AccountsEndpoint<NoAccountsBody, CurrentUserResponse>._(
    AccountsMethod.get,
    '/auth/me',
    _me,
    requiresBearer: true,
    hasBody: false,
  );
  static const logout = AccountsEndpoint<NoAccountsBody, LogoutResponse>._(
    AccountsMethod.post,
    '/auth/logout',
    _logout,
    requiresBearer: true,
    hasBody: false,
  );
  static const logoutAll = AccountsEndpoint<NoAccountsBody, LogoutResponse>._(
    AccountsMethod.post,
    '/auth/logout-all',
    _logout,
    requiresBearer: true,
    hasBody: false,
  );
  // Accounts 0.5.0-google.3-local. Live binding awaits runtime clearance.
  static const googleRegistrationOptions =
      AccountsEndpoint<NoAccountsBody, GoogleRegistrationOptions>._(
        AccountsMethod.get,
        '/auth/google/registration/options',
        _googleRegistrationOptions,
        hasBody: false,
      );
  static const googleRegister =
      AccountsEndpoint<GoogleRegistrationRequest, GoogleRegistrationResult>._(
        AccountsMethod.post,
        '/auth/google/register',
        _googleRegistration,
        successStatus: 201,
      );
  static const googleSignedChallenge =
      AccountsEndpoint<NoAccountsBody, GoogleChallenge>._(
        AccountsMethod.post,
        '/auth/google/challenge',
        _signedChallenge,
      );
  static const googleExchange =
      AccountsEndpoint<GoogleExchangeRequest, SessionPair>._(
        AccountsMethod.post,
        '/auth/google',
        _googleSession,
      );

  static const googlePasswordLink =
      AccountsEndpoint<GooglePasswordLinkRequest, SessionPair>._(
        AccountsMethod.post,
        '/auth/google/link',
        _googleSession,
      );

  static const googleContinue =
      AccountsEndpoint<GoogleContinueRequest, SessionPair>._(
        AccountsMethod.post,
        '/auth/google/continue',
        _googleSession,
      );
  static const googleCancel = AccountsEndpoint<GoogleCancelRequest, bool>._(
    AccountsMethod.post,
    '/auth/google/cancel',
    _cancelled,
  );

  // FL-CP-007 uses a bodyless challenge and a separate nonce in the proof.
  static const googleChallenge =
      AccountsEndpoint<NoAccountsBody, GoogleChallenge>._(
        AccountsMethod.post,
        '/auth/google/challenge',
        _challenge,
        hasBody: false,
      );
  static const googleLogin =
      AccountsEndpoint<GoogleLoginRequest, SessionPair>._(
        AccountsMethod.post,
        '/auth/google',
        _session,
      );
  static const googleLink =
      AccountsEndpoint<GoogleLinkRequest, GoogleLinkResponse>._(
        AccountsMethod.post,
        '/auth/google/link',
        _linked,
        requiresBearer: true,
      );
  static const profile = AccountsEndpoint<NoAccountsBody, ProfileResponse>._(
    AccountsMethod.get,
    '/account/profile',
    _profile,
    requiresBearer: true,
    hasBody: false,
  );
  static const updateProfile =
      AccountsEndpoint<ProfileUpdateRequest, ProfileResponse>._(
        AccountsMethod.patch,
        '/account/profile',
        _profile,
        requiresBearer: true,
      );
  static const changePassword =
      AccountsEndpoint<PasswordChangeRequest, PasswordChangeResponse>._(
        AccountsMethod.post,
        '/account/password',
        _passwordChanged,
        requiresBearer: true,
      );
}

enum AccountsErrorCode {
  invalidRequest('INVALID_REQUEST', 400),
  authRequired('AUTH_REQUIRED', 401),
  sessionRevoked('SESSION_REVOKED', 401),
  tokenExpired('TOKEN_EXPIRED', 401),
  invalidCredentials('INVALID_CREDENTIALS', 401),
  googleProofInvalid('GOOGLE_PROOF_INVALID', 401),
  resourceNotFound('RESOURCE_NOT_FOUND', 404),
  useWebsiteRegistration('USE_WEBSITE_REGISTRATION', 409),
  accountExists('ACCOUNT_EXISTS', 409),
  recoveryWebsiteRequired('RECOVERY_WEBSITE_REQUIRED', 409),
  googleEmailMismatch('GOOGLE_EMAIL_MISMATCH', 409),
  googleLinkConflict('GOOGLE_LINK_CONFLICT', 409),
  googleLinkRequired('GOOGLE_LINK_REQUIRED', 409),
  accountLinkRequired('ACCOUNT_LINK_REQUIRED', 409),
  registrationRequired('REGISTRATION_REQUIRED', 409),
  continuationInvalid('CONTINUATION_INVALID', 401),
  legalDestinationUnavailable('LEGAL_DESTINATION_UNAVAILABLE', 503),
  registrationSessionUnavailable('REGISTRATION_SESSION_UNAVAILABLE', 503),
  invalidGoogleToken('INVALID_GOOGLE_TOKEN', 401),
  challengeInvalid('CHALLENGE_INVALID', 401),
  accessDenied('ACCESS_DENIED', 403),
  verificationRequired('VERIFICATION_REQUIRED', 403),
  accountAlreadyLinked('ACCOUNT_ALREADY_LINKED', 409),
  linkConflict('LINK_CONFLICT', 409),
  registrationInProgress('REGISTRATION_IN_PROGRESS', 409),
  googleKeysUnavailable('GOOGLE_KEYS_UNAVAILABLE', 503),
  verificationUnavailable('VERIFICATION_UNAVAILABLE', 503),
  registrationIncomplete('REGISTRATION_INCOMPLETE', 503),
  registrationUncertain('REGISTRATION_UNCERTAIN', 409),
  consentNotRecorded('CONSENT_NOT_RECORDED', 503),
  validationFailed('VALIDATION_FAILED', 422),
  consentRequired('CONSENT_REQUIRED', 422),
  rateLimited('RATE_LIMITED', 429),
  internalError('INTERNAL_ERROR', 500),
  dependencyUnavailable('DEPENDENCY_UNAVAILABLE', 503),
  verificationDeliveryFailed('VERIFICATION_DELIVERY_FAILED', 503);

  const AccountsErrorCode(this.wireName, this.httpStatus);
  final String wireName;
  final int httpStatus;
}

enum AccountsErrorEnvelope { jmc, wordpress }

enum InvalidAccountsResponseKind {
  nonJson,
  malformed,
  unexpectedStatus,
  legalUnavailable,
}

AccountsResult<T> parseAccountsEnvelope<T>(
  int status,
  Object? payload,
  T Function(Map<String, Object?>) decode,
) => _parse(status, payload, 200, (fields) => decode(fields._values), null);

sealed class AccountsResult<T> {
  const AccountsResult(this.status, this.requestId);
  final int status;
  final String? requestId;
}

final class AccountsSuccess<T> extends AccountsResult<T> {
  const AccountsSuccess(int status, String requestId, this.data)
    : super(status, requestId);
  final T data;
}

final class AccountsApiFailure<T> extends AccountsResult<T> {
  const AccountsApiFailure(
    super.status,
    super.requestId, {
    required this.envelope,
    required this.code,
    required this.wireCode,
    this.continuation,
    this.fieldErrors = const {},
    required this.message,
  });

  final AccountsErrorEnvelope envelope;
  final AccountsErrorCode? code;
  final GoogleContinuation? continuation;
  final Map<String, String> fieldErrors;
  final String wireCode;
  final String message;
}

/// The local preflight stopped before sending a mutation.
final class AccountsMutationNotDispatched<T>
    extends InvalidAccountsResponse<T> {
  const AccountsMutationNotDispatched()
    : super(0, null, InvalidAccountsResponseKind.malformed);
}

final class InvalidAccountsResponse<T> extends AccountsResult<T> {
  const InvalidAccountsResponse(super.status, super.requestId, this.kind);
  final InvalidAccountsResponseKind kind;
}

AccountsResult<T> _parseJson<T>(
  int status,
  String json,
  int successStatus,
  T Function(_Fields) decode,
  String? googleRoute, {
  bool registration = false,
}) {
  final Object? value;
  try {
    value = jsonDecode(json);
  } on FormatException {
    return InvalidAccountsResponse(
      status,
      null,
      InvalidAccountsResponseKind.nonJson,
    );
  }
  return _parse(
    status,
    value,
    successStatus,
    decode,
    googleRoute,
    registration: registration,
  );
}

AccountsResult<T> _parse<T>(
  int status,
  Object? value,
  int successStatus,
  T Function(_Fields) decode,
  String? googleRoute, {
  bool registration = false,
  bool productionGoogle = false,
}) {
  String? requestId;
  try {
    final fields = _Fields(value);
    if (googleRoute != null) {
      fields.requireOnly({'success', 'data', 'error', 'meta'});
      fields.object('meta').requireOnly({'request_id'});
      if (!_uuid.hasMatch(fields.object('meta').read<String>('request_id')))
        throw const FormatException();
    }
    if (!fields.contains('success')) {
      final wireCode = fields.read<String>('code');
      final message = fields.read<String>('message');
      final reportedStatus = fields.object('data').read<int>('status');
      if (status != reportedStatus) throw const _UnexpectedStatus();
      return _failure(
        status,
        null,
        AccountsErrorEnvelope.wordpress,
        wireCode,
        message,
      );
    }

    requestId = fields.object('meta').read<String>('request_id');
    if (requestId.isEmpty) throw const FormatException();
    final success = fields.read<bool>('success');
    if (success) {
      if (status != successStatus) throw const _UnexpectedStatus();
      if (fields.contains('error')) throw const FormatException();
      return AccountsSuccess(status, requestId, decode(fields.object('data')));
    }

    if (fields.contains('data')) throw const FormatException();
    final error = fields.object('error');
    final next = googleRoute == null
        ? null
        : _errorPrompt(googleRoute, error, production: productionGoogle);
    return _failure(
      status,
      requestId,
      AccountsErrorEnvelope.jmc,
      error.read<String>('code'),
      error.read<String>('message'),
      next,
      registration &&
              error.contains('fields') &&
              error.read<String>('code') == 'VALIDATION_FAILED'
          ? _registrationErrors(error.object('fields'))
          : const {},
    );
  } on InvalidLegalNotice {
    return InvalidAccountsResponse(
      status,
      requestId,
      InvalidAccountsResponseKind.legalUnavailable,
    );
  } on _UnexpectedStatus {
    return InvalidAccountsResponse(
      status,
      requestId,
      InvalidAccountsResponseKind.unexpectedStatus,
    );
  } on FormatException {
    return InvalidAccountsResponse(
      status,
      requestId,
      InvalidAccountsResponseKind.malformed,
    );
  }
}

AccountsApiFailure<T> _failure<T>(
  int status,
  String? requestId,
  AccountsErrorEnvelope envelope,
  String wireCode,
  String message, [
  GoogleContinuation? next,
  Map<String, String> fieldErrors = const {},
]) {
  if (wireCode.isEmpty) throw const FormatException();
  final code = _errorCodes[wireCode];
  if (status < 400 ||
      status >= 600 ||
      (code != null &&
          code.httpStatus != status &&
          !(code == AccountsErrorCode.registrationUncertain &&
              status == 503))) {
    throw const _UnexpectedStatus();
  }
  return AccountsApiFailure(
    status,
    requestId,
    envelope: envelope,
    code: code,
    wireCode: wireCode,
    continuation: next,
    fieldErrors: fieldErrors,
    message: message,
  );
}

final _errorCodes = {
  for (final code in AccountsErrorCode.values) code.wireName: code,
};

class _UnexpectedStatus implements Exception {
  const _UnexpectedStatus();
}

class _Fields {
  _Fields(Object? value)
    : _values = value is Map<String, Object?>
          ? value
          : throw const FormatException();

  final Map<String, Object?> _values;

  bool contains(String key) => _values.containsKey(key);

  T read<T>(String key) {
    final value = _values[key];
    if (!contains(key) || value is! T) throw const FormatException();
    return value;
  }

  _Fields object(String key) => _Fields(read<Object>(key));

  T fixed<T>(String key, Object expected, T result) {
    final value = read<Object>(key);
    if (value.runtimeType != expected.runtimeType || value != expected) {
      throw const FormatException();
    }
    return result;
  }

  void requireOnly(Set<String> keys) {
    if (!_values.keys.every(keys.contains)) throw const FormatException();
  }
}

BootstrapResponse _bootstrap(
  _Fields fields, {
  String? additionalWebsiteOrigin,
}) {
  final features = fields.object('features');
  return (
    apiVersion: fields.fixed('api_version', '1', '1'),
    features: Map.unmodifiable({
      for (final feature in AccountsFeature.values)
        feature: features.read<bool>(feature.wireName),
    }),
    additionalFeatures: Map.unmodifiable({
      for (final entry in features._values.entries)
        if (entry.value is bool &&
            !AccountsFeature.values.any((known) => known.wireName == entry.key))
          entry.key: entry.value as bool,
    }),
    registrationMode: switch (fields.read<String>('registration_mode')) {
      'website' => RegistrationMode.website,
      'native' || 'native_candidate' => RegistrationMode.nativeCandidate,
      _ => throw const FormatException(),
    },
    registrationUrl: _websiteUrl(
      fields,
      'registration_url',
      additionalOrigin: additionalWebsiteOrigin,
    ),
    recoveryUrl: _websiteUrl(
      fields,
      'recovery_url',
      additionalOrigin: additionalWebsiteOrigin,
    ),
  );
}

String? _websiteUrl(_Fields fields, String key, {String? additionalOrigin}) {
  final value = fields.read<String?>(key);
  if (value == null) return null;
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.scheme != 'https' ||
      (uri.host != 'staging.jmcstudyhub.com' &&
          (additionalOrigin == null ||
              !uri.hasAuthority ||
              uri.origin != additionalOrigin))) {
    throw const FormatException();
  }
  return value;
}

List<ConsentField> _consentFields(_Fields fields) {
  final names = <String>{};
  var choices = 0;
  final version = fields.read<String>('consent_version');
  if (version.trim().isEmpty || utf8.encode(version).length > 8192) {
    throw const FormatException();
  }
  return List.unmodifiable(
    fields.read<List<Object?>>('fields').map((value) {
      final field = _Fields(value);
      final name = field.read<String>('name');
      final textOnly = field.read<bool>('text_only');
      if (!names.add(name) ||
          name.trim().isEmpty ||
          utf8.encode(name).length > 200 ||
          (!textOnly && ++choices > 50)) {
        throw const FormatException();
      }
      return (
        name: name,
        title: field.read<String>('title'),
        required: field.read<bool>('required'),
        textOnly: textOnly,
        html: field.read<String>('html'),
        version: field.read<String>('version'),
      );
    }),
  );
}

LoginOptions _loginOptions(_Fields fields) => (
  fields: _consentFields(fields),
  consentVersion: fields.read<String>('consent_version'),
);

RegistrationOptions _registrationOptions(_Fields fields) => (
  fields: _consentFields(fields),
  consentVersion: fields.read<String>('consent_version'),
  nativeRegistration: fields.read<bool>('native_registration'),
  registrationUrl: _websiteUrl(fields, 'registration_url'),
  verificationRequired: fields.contains('verification_required')
      ? fields.read<bool>('verification_required')
      : null,
  selectableUsername: false,
);

RegistrationOptions _account1RegistrationOptions(_Fields fields) => (
  fields: _consentFields(fields),
  consentVersion: fields.read<String>('consent_version'),
  nativeRegistration: true,
  registrationUrl: null,
  verificationRequired: fields.read<bool>('verification_required'),
  selectableUsername: fields.contains('validation')
      ? _registrationValidation(fields.object('validation'))
      : false,
);

bool _registrationValidation(_Fields fields) {
  final username = fields.object('username');
  final email = fields.object('email');
  final password = fields.object('password');
  if (!username.read<bool>('required') ||
      username.read<int>('max_bytes') != 60 ||
      username.read<String>('rule') != 'wordpress_strict' ||
      email.read<int>('max_bytes') != 100 ||
      !email.read<bool>('local_fixture_only') ||
      password.read<int>('min_bytes') != 8 ||
      password.read<int>('max_bytes') != 4096 ||
      password.read<bool>('complexity_required') ||
      fields.read<int>('name_max_bytes') != 100 ||
      !fields.read<bool>('password_confirmation_required')) {
    throw const FormatException('Unsupported registration validation');
  }
  return true;
}

Map<String, String> _registrationErrors(_Fields fields) {
  const allowed = {
    'first_name': {'INVALID_NAME'},
    'last_name': {'INVALID_NAME'},
    'email': {'INVALID_EMAIL', 'LOCAL_TEST_EMAIL_REQUIRED'},
    'username': {'INVALID_USERNAME'},
    'password': {'INVALID_PASSWORD_LENGTH'},
    'password_confirmation': {'PASSWORD_MISMATCH'},
  };
  return Map.unmodifiable({
    for (final entry in allowed.entries)
      if (fields.contains(entry.key) &&
          entry.value.contains(fields.read<String>(entry.key)))
        entry.key: fields.read<String>(entry.key),
  });
}

AccountIdentity _identity(_Fields fields) => AccountIdentity(
  id: fields.read<int>('id'),
  displayName: fields.read<String>('display_name'),
);

CurrentUserResponse _me(_Fields fields) =>
    (user: _identity(fields.object('user')));

SessionPair _session(_Fields fields) {
  final access = fields.read<String>('access_token');
  final refresh = fields.read<String>('refresh_token');
  final expiresIn = fields.read<int>('expires_in');
  if (!isAccountsHex64(access) ||
      !isAccountsHex64(refresh) ||
      expiresIn < 1 ||
      expiresIn > 900) {
    throw const FormatException();
  }
  return SessionPair(
    accessToken: access,
    refreshToken: refresh,
    tokenType: fields.fixed('token_type', 'Bearer', SessionTokenType.bearer),
    expiresIn: expiresIn,
    sessionExpiresAt: _absoluteExpiry(
      fields.read<String>('session_expires_at'),
    ),
    user: _identity(fields.object('user')),
  );
}

final _utcExpiry = RegExp(
  r'^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\+00:00$',
);

DateTime _absoluteExpiry(String text) {
  if (text.length != 25 || !_utcExpiry.hasMatch(text)) {
    throw const FormatException();
  }
  final date = DateTime.parse(text);
  if (date.toIso8601String().substring(0, 19) != text.substring(0, 19)) {
    throw const FormatException();
  }
  return date;
}

RegistrationResponse _registration(_Fields fields) {
  if (fields.contains('account_created')) {
    fields.requireOnly({
      'status',
      'account_created',
      'session_established',
      'verification_required',
      'verification_delivery',
      'next_action',
    });
    if (!fields.read<bool>('account_created') ||
        fields.read<bool>('session_established'))
      throw const FormatException();
    final verify = fields.read<bool>('verification_required');
    final status = fields.read<String>('status');
    final delivery = fields.read<String>('verification_delivery');
    final next = fields.read<String>('next_action');
    if (verify && status == 'verification_required' && next == 'verify_email') {
      return (
        status: RegistrationStatus.verificationRequired,
        verificationDelivery: switch (delivery) {
          'sent' => VerificationDelivery.sent,
          'resend_required' => VerificationDelivery.resendRequired,
          _ => throw const FormatException(),
        },
      );
    }
    if (!verify &&
        status == 'registered' &&
        next == 'sign_in' &&
        delivery == 'not_required') {
      return (
        status: RegistrationStatus.created,
        verificationDelivery: VerificationDelivery.notRequired,
      );
    }
    throw const FormatException();
  }
  if (fields.contains('verification_required')) {
    fields.requireOnly({'verification_required'});
    return (
      status: fields.read<bool>('verification_required')
          ? RegistrationStatus.verificationRequired
          : RegistrationStatus.created,
      verificationDelivery: null,
    );
  }
  fields.requireOnly({'status'});
  return (
    status: switch (fields.read<String>('status')) {
      'verification_required' => RegistrationStatus.verificationRequired,
      'registered' => RegistrationStatus.created,
      _ => throw const FormatException(),
    },
    verificationDelivery: null,
  );
}

bool _deletionRequested(_Fields fields) {
  fields.requireOnly({'status', 'account_deleted', 'retention_pending'});
  if (fields.read<String>('status') != 'requested' ||
      fields.read<bool>('account_deleted') ||
      !fields.read<bool>('retention_pending')) {
    throw const FormatException('Unexpected deletion request result');
  }
  return true;
}

RecoveryResponse _accepted(_Fields fields) {
  if (fields.contains('accepted')) {
    fields.requireOnly({'accepted'});
    return (status: fields.fixed('accepted', true, RecoveryStatus.accepted));
  }
  return (status: fields.fixed('status', 'accepted', RecoveryStatus.accepted));
}

LogoutResponse _logout(_Fields fields) =>
    (revoked: fields.fixed('revoked', true, true));

final _uuid = RegExp(r'^[a-fA-F0-9]{8}-(?:[a-fA-F0-9]{4}-){3}[a-fA-F0-9]{12}$');

GoogleContinuation? _errorPrompt(
  String path,
  _Fields error, {
  required bool production,
}) {
  error.requireOnly({'code', 'message', 'continuation'});
  if (error.read<String>('message').isEmpty) throw const FormatException();
  final code = error.read<String>('code');
  if (code == 'REGISTRATION_SESSION_UNAVAILABLE' &&
      path != '/auth/google/register') {
    throw const FormatException();
  }
  final expected = switch ((path, code)) {
    ('/auth/google', 'REGISTRATION_REQUIRED') => GoogleOperation.register,
    ('/auth/google', 'ACCOUNT_LINK_REQUIRED') => GoogleOperation.link,
    ('/auth/google' || '/auth/google/continue', 'CONSENT_REQUIRED') =>
      GoogleOperation.login,
    ('/auth/google/register', 'VALIDATION_FAILED' || 'CONSENT_REQUIRED') =>
      GoogleOperation.register,
    ('/auth/google/link', 'INVALID_CREDENTIALS' || 'CONSENT_REQUIRED') =>
      GoogleOperation.link,
    _ => null,
  };
  if (expected == null) {
    if (error.contains('continuation') ||
        const {
          'REGISTRATION_REQUIRED',
          'ACCOUNT_LINK_REQUIRED',
          'CONSENT_REQUIRED',
          'VALIDATION_FAILED',
          'INVALID_CREDENTIALS',
        }.contains(code))
      throw const FormatException();
    return null;
  }
  if (production && expected == GoogleOperation.register) {
    throw const FormatException();
  }
  return _prompt(
    error.object('continuation'),
    expected,
    initial: code == 'REGISTRATION_REQUIRED',
    production: production,
  );
}

LoginOptions _googleOptions(
  _Fields fields, {
  required bool registration,
  bool production = false,
}) {
  fields.requireOnly({
    'fields',
    'consent_version',
    if (registration) 'verification_required',
  });
  final options = _loginOptions(fields);
  if (!isAccountsHex64(options.consentVersion)) throw const FormatException();
  for (final raw in fields.read<List<Object?>>('fields')) {
    _Fields(raw).requireOnly({
      'name',
      'title',
      'required',
      'text_only',
      'html',
      'version',
    });
  }
  for (final field in options.fields) {
    if (field.version.trim().isEmpty) throw const FormatException();
    googleLegalNotice(field.html, production: production);
  }
  return options;
}

GoogleRegistrationOptions _googleRegistrationOptions(_Fields fields) => (
  consent: _googleOptions(fields, registration: true),
  verificationRequired: fields.read<bool>('verification_required'),
);

GoogleContinuation _prompt(
  _Fields fields,
  GoogleOperation operation, {
  bool initial = false,
  bool production = false,
}) {
  fields.requireOnly({
    'operation',
    'token',
    'expires_in',
    'options',
    if (initial) 'suggestions',
  });
  final token = fields.read<String>('token');
  final ttl = fields.read<int>('expires_in');
  if (!isAccountsHex64(token) ||
      ttl < 1 ||
      ttl > 300 ||
      fields.read<String>('operation') != operation.name)
    throw const FormatException();
  final options = fields.object('options');
  final signup = operation == GoogleOperation.register;
  final suggestions = fields._values['suggestions'];
  String suggestion(String key) {
    final value = suggestions is Map<String, Object?> ? suggestions[key] : null;
    return value is String &&
            validGoogleName(value) &&
            utf8.encode(value).length <= 100
        ? value.trim()
        : '';
  }

  return GoogleContinuation(
    operation: operation,
    token: token,
    expiresIn: ttl,
    options: _googleOptions(
      options,
      registration: signup,
      production: production,
    ),
    verificationRequired: signup
        ? options.read<bool>('verification_required')
        : null,
    firstName: suggestion('first_name'),
    lastName: suggestion('last_name'),
  );
}

GoogleRegistrationResult _googleRegistration(_Fields fields) {
  switch (fields.read<String>('status')) {
    case 'registered':
      fields.requireOnly({'status', 'session'});
      return GoogleRegistered(_googleSession(fields.object('session')));
    case 'login_consent_required':
      fields.requireOnly({'status', 'continuation'});
      return GoogleLoginPending(
        _prompt(fields.object('continuation'), GoogleOperation.login),
      );
    case 'verification_required':
      fields.requireOnly({'status'});
      return const GoogleVerificationPending();
    default:
      throw const FormatException();
  }
}

bool _cancelled(_Fields fields) {
  fields.requireOnly({'cancelled'});
  return fields.fixed('cancelled', true, true);
}

GoogleChallenge _signedChallenge(_Fields fields) {
  fields.requireOnly({'nonce', 'expires_in'});
  final nonce = fields.read<String>('nonce');
  if (nonce.length != 43 || !RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(nonce)) {
    throw const FormatException();
  }
  return GoogleChallenge(
    nonce: nonce,
    expiresIn: fields.fixed('expires_in', 300, 300),
  );
}

SessionPair _googleSession(_Fields fields) {
  fields.requireOnly({
    'access_token',
    'refresh_token',
    'token_type',
    'expires_in',
    'session_expires_at',
    'user',
  });
  fields.object('user').requireOnly({'id', 'display_name'});
  final expiry = fields.read<String>('session_expires_at');
  final pair = _session(
    expiry.endsWith('Z')
        ? _Fields({
            ...fields._values,
            'session_expires_at':
                expiry.substring(0, expiry.length - 1) + '+00:00',
          })
        : fields,
  );
  if (pair.user.id <= 0 || pair.accessToken == pair.refreshToken) {
    throw const FormatException();
  }
  return pair;
}

GoogleChallenge _challenge(_Fields fields) {
  final nonce = fields.read<String>('nonce');
  if (!isAccountsHex64(nonce)) throw const FormatException();
  return GoogleChallenge(
    nonce: nonce,
    expiresIn: fields.fixed('expires_in', 300, 300),
  );
}

GoogleLinkResponse _linked(_Fields fields) {
  fields.requireOnly({'linked'});
  return (linked: fields.fixed('linked', true, true));
}

ProfileResponse _profile(_Fields fields) {
  final profile = fields.contains('profile')
      ? fields.object('profile')
      : fields;
  final id = profile.read<int>('id');
  if (id <= 0) throw const FormatException();
  return (
    profile: AccountProfile(
      id: id,
      username: profile.read<String>('username'),
      email: profile.read<String>('email'),
      firstName: profile.read<String>('first_name'),
      lastName: profile.read<String>('last_name'),
      displayName: profile.read<String>('display_name'),
    ),
  );
}

PasswordChangeResponse _passwordChanged(_Fields fields) {
  final confirmed = fields.contains('password_changed');
  if (confirmed) fields.fixed('password_changed', true, true);
  if (!confirmed || fields.contains('status')) {
    fields.fixed('status', 'password_changed', PasswordStatus.passwordChanged);
  }
  return (
    status: PasswordStatus.passwordChanged,
    reauthenticate: fields.fixed('reauthenticate', true, true),
  );
}

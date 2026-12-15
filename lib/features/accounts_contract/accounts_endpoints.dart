import 'dart:convert';

import 'accounts_requests.dart';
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
      _parseJson(status, json, successStatus, _decode);

  AccountsResult<Response> parseDecoded({
    required int status,
    required Object? payload,
  }) => _parse(status, payload, successStatus, _decode);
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

enum InvalidAccountsResponseKind { nonJson, malformed, unexpectedStatus }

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
    required this.message,
  });

  final AccountsErrorEnvelope envelope;
  final AccountsErrorCode? code;
  final String wireCode;
  final String message;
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
) {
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
  return _parse(status, value, successStatus, decode);
}

AccountsResult<T> _parse<T>(
  int status,
  Object? value,
  int successStatus,
  T Function(_Fields) decode,
) {
  String? requestId;
  try {
    final fields = _Fields(value);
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
    return _failure(
      status,
      requestId,
      AccountsErrorEnvelope.jmc,
      error.read<String>('code'),
      error.read<String>('message'),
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
  String message,
) {
  if (wireCode.isEmpty) throw const FormatException();
  final code = _errorCodes[wireCode];
  if (status < 400 ||
      status >= 600 ||
      (code != null && code.httpStatus != status)) {
    throw const _UnexpectedStatus();
  }
  return AccountsApiFailure(
    status,
    requestId,
    envelope: envelope,
    code: code,
    wireCode: wireCode,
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
      'native_candidate' => RegistrationMode.nativeCandidate,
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

List<ConsentField> _consentFields(_Fields fields) => List.unmodifiable(
  fields.read<List<Object?>>('fields').map((value) {
    final field = _Fields(value);
    return (
      name: field.read<String>('name'),
      title: field.read<String>('title'),
      required: field.read<bool>('required'),
      textOnly: field.read<bool>('text_only'),
      html: field.read<String>('html'),
      version: field.read<String>('version'),
    );
  }),
);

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
);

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
  if (fields.contains('verification_required')) {
    fields.requireOnly({'verification_required'});
    return (
      status: fields.read<bool>('verification_required')
          ? RegistrationStatus.verificationRequired
          : RegistrationStatus.created,
    );
  }
  fields.requireOnly({'status'});
  return (
    status: fields.fixed(
      'status',
      'verification_required',
      RegistrationStatus.verificationRequired,
    ),
  );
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

GoogleChallenge _challenge(_Fields fields) {
  final nonce = fields.read<String>('nonce');
  if (!isAccountsHex64(nonce)) throw const FormatException();
  return GoogleChallenge(
    nonce: nonce,
    expiresIn: fields.fixed('expires_in', 300, 300),
  );
}

GoogleLinkResponse _linked(_Fields fields) =>
    (linked: fields.fixed('linked', true, true));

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

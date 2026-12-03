import 'dart:convert';
import 'dart:math' as math;

import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_contract/accounts_requests.dart';
import 'accounts_repository.dart';

enum FixtureGoogleIdentity { linked, unlinked, emailMismatch, linkConflict }

enum _FaultKind { jmc, wordpressDependency, malformed, offline }

/// A fixed outcome for one endpoint, applied before any fixture mutation.
final class AccountsFixtureFault {
  const AccountsFixtureFault.jmc(AccountsErrorCode code)
    : this._(_FaultKind.jmc, code);
  const AccountsFixtureFault.wordpressDependency()
    : this._(_FaultKind.wordpressDependency);
  const AccountsFixtureFault.malformed() : this._(_FaultKind.malformed);
  const AccountsFixtureFault.offline() : this._(_FaultKind.offline);

  const AccountsFixtureFault._(this._kind, [this._code]);

  final _FaultKind _kind;
  final AccountsErrorCode? _code;
}

/// Accepts only in-memory fixture configuration. There is no client, host,
/// storage, or transport callback to configure.
final class FixtureAccountsRepository implements AccountsRepository {
  FixtureAccountsRepository({
    DateTime Function()? clock,
    bool nativeRegistration = false,
    bool verificationDeliveryFails = false,
    bool googleEnabled = false,
    FixtureGoogleIdentity googleIdentity = FixtureGoogleIdentity.linked,
    String? loginConsentVersion,
    String? registrationConsentVersion,
    Map<AccountsEndpoint<AccountsRequest, Object?>, AccountsFixtureFault>
        faults =
        const {},
  }) : _transport = _AccountsFixtureTransport(
         clock: clock ?? _fixtureClock,
         nativeRegistration: nativeRegistration,
         verificationDeliveryFails: verificationDeliveryFails,
         googleEnabled: googleEnabled,
         googleIdentity: googleIdentity,
         loginConsentVersion: loginConsentVersion,
         registrationConsentVersion: registrationConsentVersion,
         faults: Map.unmodifiable(faults),
       );

  static DateTime _fixtureClock() => DateTime.utc(2026, 12, 3, 9);

  final _AccountsFixtureTransport _transport;

  @override
  Future<AccountsResult<Response>>
  send<Request extends AccountsRequest, Response>(
    AccountsEndpoint<Request, Response> endpoint,
    Request request, {
    String? accessToken,
  }) async {
    final response = _transport.respond(
      endpoint,
      endpoint.encode(request),
      accessToken: endpoint.requiresBearer ? accessToken : null,
    );
    return endpoint.parse(status: response.status, json: response.json);
  }
}

typedef _FixtureResponse = ({int status, String json});
typedef _FixtureSession = ({
  String refreshToken,
  int accessExpiresAt,
  int sessionExpiresAt,
});

const _originalPassword = 'fixture-only-password';
const _replacementPassword = 'new-fixture-only-password';
const _googleProof = 'fixture-google-proof-not-a-jwt';
const _registrationUrl = 'https://staging.jmcstudyhub.com/fixture-registration';
const _recoveryUrl = 'https://staging.jmcstudyhub.com/fixture-recovery';
const _consentName = 'terms_conditions';
const _consentField = {
  'name': _consentName,
  'title': 'Terms and conditions',
  'required': true,
  'text_only': false,
  'html': 'Terms and conditions',
  'version': 'legacy',
};

final class _AccountsFixtureTransport {
  _AccountsFixtureTransport({
    required this.clock,
    required this.nativeRegistration,
    required this.verificationDeliveryFails,
    required this.googleEnabled,
    required FixtureGoogleIdentity googleIdentity,
    required this.loginConsentVersion,
    required this.registrationConsentVersion,
    required this.faults,
  }) : _googleIdentity = googleIdentity;

  static const _accessLifetime = 900;
  static const _sessionLifetime = 2592000;
  static const _nonceLifetime = 300;

  final DateTime Function() clock;
  final bool nativeRegistration;
  final bool verificationDeliveryFails;
  final bool googleEnabled;
  final String? loginConsentVersion;
  final String? registrationConsentVersion;
  final Map<AccountsEndpoint<AccountsRequest, Object?>, AccountsFixtureFault>
  faults;

  final _profile = <String, Object?>{
    'id': 101,
    'username': 'sample_student',
    'email': 'student@example.invalid',
    'first_name': 'Sample',
    'last_name': 'Student',
    'display_name': 'Sample Student',
  };
  final _sessions = <String, _FixtureSession>{};
  final _challenges = <String, int>{};
  FixtureGoogleIdentity _googleIdentity;
  bool _registrationPending = false;
  bool _passwordChanged = false;
  int _requestSequence = 0;
  int _secretSequence = 0;

  _FixtureResponse respond(
    AccountsEndpoint<AccountsRequest, Object?> endpoint,
    AccountsBody? body, {
    required String? accessToken,
  }) {
    final meta = {'request_id': 'fixture-accounts-${++_requestSequence}'};
    final fault = faults[endpoint];
    try {
      switch (fault?._kind) {
        case _FaultKind.offline:
          throw const AccountsFixtureOffline();
        case _FaultKind.malformed:
          return (status: endpoint.successStatus, json: '{"success":true');
        case _FaultKind.wordpressDependency:
          return (
            status: 503,
            json: jsonEncode({
              'code': AccountsErrorCode.dependencyUnavailable.wireName,
              'message': 'Service unavailable.',
              'data': {'status': 503},
            }),
          );
        case _FaultKind.jmc:
          throw _FixtureFailure(fault!._code!);
        case null:
          break;
      }

      final now = clock().millisecondsSinceEpoch ~/ 1000;
      if (endpoint.requiresBearer) {
        _authorize(
          accessToken,
          now,
          collapseFailure: endpoint == AccountsEndpoints.googleLink,
        );
      }
      final data = _dispatch(endpoint, body ?? const {}, accessToken, now);
      return (
        status: endpoint.successStatus,
        json: jsonEncode({'success': true, 'data': data, 'meta': meta}),
      );
    } on _FixtureFailure catch (failure) {
      return (
        status: failure.code.httpStatus,
        json: jsonEncode({
          'success': false,
          'error': {
            'code': failure.code.wireName,
            'message': 'Synthetic Accounts error.',
          },
          'meta': meta,
        }),
      );
    }
  }

  AccountsBody _dispatch(
    AccountsEndpoint<AccountsRequest, Object?> endpoint,
    AccountsBody body,
    String? accessToken,
    int now,
  ) {
    switch (endpoint) {
      case AccountsEndpoints.bootstrap:
        return _bootstrap();
      case AccountsEndpoints.loginOptions:
        return _consentOptions(loginConsentVersion);
      case AccountsEndpoints.registrationOptions:
        return {
          ..._consentOptions(registrationConsentVersion),
          'native_registration': nativeRegistration,
          'registration_url': _registrationUrl,
        };
      case AccountsEndpoints.login:
        _requireConsent(body, loginConsentVersion);
        final identifier = body['identifier'];
        if ((identifier != _profile['email'] &&
                identifier != _profile['username']) ||
            body['password'] != _currentPassword) {
          throw const _FixtureFailure(AccountsErrorCode.invalidCredentials);
        }
        return _issue(now, now + _sessionLifetime);
      case AccountsEndpoints.register:
        return _register(body);
      case AccountsEndpoints.verificationResend:
        _requireNativeRegistration();
        return const {'status': 'accepted'};
      case AccountsEndpoints.passwordForgot:
        return const {'status': 'accepted'};
      case AccountsEndpoints.refresh:
        return _refresh(body['refresh_token'], now);
      case AccountsEndpoints.me:
        return {'user': _identity()};
      case AccountsEndpoints.logout:
        _sessions.remove(accessToken);
        return const {'revoked': true};
      case AccountsEndpoints.logoutAll:
        _sessions.clear();
        return const {'revoked': true};
      case AccountsEndpoints.googleChallenge:
        _requireGoogle();
        _challenges.removeWhere((_, expiresAt) => expiresAt <= now);
        final nonce = _secret('e');
        _challenges[nonce] = now + _nonceLifetime;
        return {'nonce': nonce, 'expires_in': _nonceLifetime};
      case AccountsEndpoints.googleLogin:
        return _googleLogin(body, now);
      case AccountsEndpoints.googleLink:
        return _googleLink(body, now);
      case AccountsEndpoints.profile:
        return {'profile': _profile};
      case AccountsEndpoints.updateProfile:
        _updateNames(body);
        return {'profile': _profile};
      case AccountsEndpoints.changePassword:
        return _changePassword(body);
    }
    throw StateError('Unknown Accounts fixture endpoint');
  }

  AccountsBody _bootstrap() => {
    'api_version': '1',
    'features': {
      'email_login': true,
      'registration': true,
      'native_registration': nativeRegistration,
      'password_recovery': true,
      'google_sign_in': googleEnabled,
      'profile': true,
      'account_deletion': false,
      'native_quizzes': false,
      'free_enrollment': false,
      'push_notifications': false,
      'mobile_checkout': false,
    },
    'registration_mode': nativeRegistration ? 'native_candidate' : 'website',
    'registration_url': _registrationUrl,
    'recovery_url': _recoveryUrl,
  };

  AccountsBody _consentOptions(String? version) => {
    'fields': [if (version != null) _consentField],
    'consent_version': version ?? 'fixture-empty-consent-version',
  };

  void _requireConsent(AccountsBody body, String? version) {
    final choices = body['consents'];
    if (version == null) {
      if (choices == null ||
          (choices is Map<String, bool> &&
              choices.isEmpty &&
              body['consent_version'] == 'fixture-empty-consent-version')) {
        return;
      }
    } else if (body['consent_version'] == version &&
        choices is Map<String, bool> &&
        choices.length == 1 &&
        choices[_consentName] == true) {
      return;
    }
    throw const _FixtureFailure(AccountsErrorCode.consentRequired);
  }

  void _requireNativeRegistration() {
    if (!nativeRegistration) {
      throw const _FixtureFailure(AccountsErrorCode.useWebsiteRegistration);
    }
  }

  AccountsBody _register(AccountsBody body) {
    _requireNativeRegistration();
    _requireConsent(body, registrationConsentVersion);
    if (body['email'] == _profile['email'] ||
        body['username'] == _profile['username']) {
      throw const _FixtureFailure(AccountsErrorCode.accountExists);
    }
    if (body['email'] != 'pending@example.invalid' ||
        body['username'] != 'pending_student' ||
        body['password'] != _originalPassword ||
        (body['first_name'] as String).trim().isEmpty ||
        (body['last_name'] as String).trim().isEmpty) {
      throw const _FixtureFailure(AccountsErrorCode.validationFailed);
    }
    if (_registrationPending) {
      throw const _FixtureFailure(AccountsErrorCode.accountExists);
    }
    _registrationPending = true;
    if (verificationDeliveryFails) {
      throw const _FixtureFailure(AccountsErrorCode.verificationDeliveryFailed);
    }
    return const {'status': 'verification_required'};
  }

  AccountsBody _identity() => {
    'id': _profile['id'],
    'display_name': _profile['display_name'],
  };

  String _secret(String prefix) =>
      prefix + (++_secretSequence).toRadixString(16).padLeft(63, '0');

  AccountsBody _issue(int now, int sessionExpiresAt) {
    final access = _secret('a');
    final refresh = _secret('b');
    final expiresIn = math.min(_accessLifetime, sessionExpiresAt - now);
    _sessions[access] = (
      refreshToken: refresh,
      accessExpiresAt: now + expiresIn,
      sessionExpiresAt: sessionExpiresAt,
    );
    final expiry = DateTime.fromMillisecondsSinceEpoch(
      sessionExpiresAt * 1000,
      isUtc: true,
    );
    return {
      'access_token': access,
      'refresh_token': refresh,
      'token_type': 'Bearer',
      'expires_in': expiresIn,
      'session_expires_at':
          '${expiry.toIso8601String().substring(0, 19)}+00:00',
      'user': _identity(),
    };
  }

  AccountsBody _refresh(Object? token, int now) {
    final previous = _sessions.entries
        .where((entry) => entry.value.refreshToken == token)
        .firstOrNull;
    if (previous == null || previous.value.sessionExpiresAt <= now) {
      throw const _FixtureFailure(AccountsErrorCode.sessionRevoked);
    }
    _sessions.remove(previous.key);
    return _issue(now, previous.value.sessionExpiresAt);
  }

  void _authorize(String? token, int now, {required bool collapseFailure}) {
    if (token == null || !isAccountsHex64(token)) {
      throw const _FixtureFailure(AccountsErrorCode.authRequired);
    }
    final session = _sessions[token];
    if (session == null || session.sessionExpiresAt <= now) {
      throw _FixtureFailure(
        collapseFailure
            ? AccountsErrorCode.authRequired
            : AccountsErrorCode.sessionRevoked,
      );
    }
    if (session.accessExpiresAt <= now) {
      throw _FixtureFailure(
        collapseFailure
            ? AccountsErrorCode.authRequired
            : AccountsErrorCode.tokenExpired,
      );
    }
  }

  void _requireGoogle() {
    if (!googleEnabled) {
      throw const _FixtureFailure(AccountsErrorCode.dependencyUnavailable);
    }
  }

  void _consumeGoogleProof(AccountsBody body, int now) {
    _requireGoogle();
    final nonce = body['nonce'];
    final expiresAt = _challenges[nonce];
    if (body['id_token'] != _googleProof ||
        expiresAt == null ||
        expiresAt <= now) {
      throw const _FixtureFailure(AccountsErrorCode.googleProofInvalid);
    }
    _challenges.remove(nonce);
  }

  AccountsBody _googleLogin(AccountsBody body, int now) {
    _consumeGoogleProof(body, now);
    switch (_googleIdentity) {
      case FixtureGoogleIdentity.unlinked:
      case FixtureGoogleIdentity.linkConflict:
        throw const _FixtureFailure(AccountsErrorCode.googleLinkRequired);
      case FixtureGoogleIdentity.emailMismatch:
        throw const _FixtureFailure(AccountsErrorCode.googleEmailMismatch);
      case FixtureGoogleIdentity.linked:
        _requireConsent(body, loginConsentVersion);
        return _issue(now, now + _sessionLifetime);
    }
  }

  AccountsBody _googleLink(AccountsBody body, int now) {
    _consumeGoogleProof(body, now);
    if (body['password'] != _currentPassword) {
      throw const _FixtureFailure(AccountsErrorCode.invalidCredentials);
    }
    switch (_googleIdentity) {
      case FixtureGoogleIdentity.emailMismatch:
        throw const _FixtureFailure(AccountsErrorCode.googleEmailMismatch);
      case FixtureGoogleIdentity.linkConflict:
        throw const _FixtureFailure(AccountsErrorCode.googleLinkConflict);
      case FixtureGoogleIdentity.linked:
      case FixtureGoogleIdentity.unlinked:
        _googleIdentity = FixtureGoogleIdentity.linked;
        return const {'linked': true};
    }
  }

  void _updateNames(AccountsBody body) {
    final names = {
      for (final entry in body.entries)
        entry.key: (entry.value as String).trim(),
    };
    if (names.values.any((name) => name.isEmpty)) {
      throw const _FixtureFailure(AccountsErrorCode.validationFailed);
    }
    _profile.addAll(names);
  }

  String get _currentPassword =>
      _passwordChanged ? _replacementPassword : _originalPassword;

  AccountsBody _changePassword(AccountsBody body) {
    if (body['previous_password'] != _currentPassword) {
      throw const _FixtureFailure(AccountsErrorCode.invalidCredentials);
    }
    if (body['new_password'] != _replacementPassword) {
      throw const _FixtureFailure(AccountsErrorCode.validationFailed);
    }
    _passwordChanged = true;
    _sessions.clear();
    return const {'status': 'password_changed', 'reauthenticate': true};
  }
}

final class _FixtureFailure implements Exception {
  const _FixtureFailure(this.code);

  final AccountsErrorCode code;
}

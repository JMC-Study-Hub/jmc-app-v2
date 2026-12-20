import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_contract/accounts_requests.dart';
import '../accounts_contract/accounts_responses.dart';
import '../accounts_repository/accounts_repository.dart';
import '../accounts_session/fixture_session_controller.dart';

part 'google_accounts_adapter.dart';

abstract interface class GoogleAccountProvider {
  /// A null result means the user dismissed account selection.
  Future<String?> selectAccount({required String nonce});
}

final class GoogleCredentialChallenge {
  const GoogleCredentialChallenge(this.nonce, this.expiresInSeconds);
  final String nonce;
  final int expiresInSeconds;
}

typedef GoogleChallengeSource = Future<GoogleCredentialChallenge> Function();

typedef GoogleAccountsExchange =
    Future<GoogleAuthOutcome> Function(String identityToken);

final _noncePattern = RegExp(r'^[A-Za-z0-9_-]+$');
bool _validNonce(String value) =>
    _noncePattern.firstMatch(value)?.end == value.length;

final class GoogleOAuthConfiguration {
  const GoogleOAuthConfiguration(this.serverClientId);

  static const stakeholder = GoogleOAuthConfiguration(
    String.fromEnvironment(
      'JMC_AUTH_GOOGLE_SERVER_CLIENT_ID',
      defaultValue:
          '150905822943-n6erog6pcraphiklj281pq7m69hb2cit.apps.googleusercontent.com',
    ),
  );
  static const local = GoogleOAuthConfiguration(
    String.fromEnvironment('JMC_LOCAL_GOOGLE_SERVER_CLIENT_ID'),
  );

  final String serverClientId;
  static final _clientId = RegExp(
    r'^[0-9]+-[A-Za-z0-9_-]+\.apps\.googleusercontent\.com$',
  );

  bool get isConfigured =>
      serverClientId.trim() == serverClientId &&
      _clientId.hasMatch(serverClientId);

  GoogleAuthentication? bind({
    required GoogleChallengeSource? challenge,
    required GoogleAccountsExchange? exchange,
  }) {
    if (challenge == null ||
        exchange == null ||
        !isConfigured ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android) {
      return null;
    }
    return (
      provider: AndroidGoogleAccountProvider(serverClientId: serverClientId),
      challenge: challenge,
      exchange: exchange,
    );
  }
}

/// Android identity acquisition only. Accounts still owns sign-in and linking.
final class AndroidGoogleAccountProvider implements GoogleAccountProvider {
  AndroidGoogleAccountProvider({required this.serverClientId});

  final String serverClientId;
  static const _channel = MethodChannel('jmc/google_credentials');
  static bool _selecting = false;

  @override
  Future<String?> selectAccount({required String nonce}) async {
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        !GoogleOAuthConfiguration(serverClientId).isConfigured ||
        !_validNonce(nonce) ||
        _selecting) {
      throw const GoogleAccountUnavailable();
    }
    _selecting = true;
    try {
      // The native picker and both possible cleanup calls have shorter
      // deadlines. A lost channel reply must also release the Dart lock.
      final token = await _channel
          .invokeMethod<Object>('selectAccount', {
            'serverClientId': serverClientId,
            'nonce': nonce,
          })
          .timeout(const Duration(seconds: 235));
      if (token == null) return null;
      if (token is! String || token.trim().isEmpty) {
        throw const GoogleAccountUnavailable();
      }
      return token;
    } on PlatformException catch (error) {
      if (error.code == 'CREDENTIAL_TIMEOUT') {
        throw TimeoutException('Credential selection interrupted');
      }
      throw const GoogleAccountUnavailable();
    } on TimeoutException {
      rethrow;
    } on Exception {
      throw const GoogleAccountUnavailable();
    } finally {
      _selecting = false;
    }
  }
}

final class GoogleAccountUnavailable implements Exception {
  const GoogleAccountUnavailable();
}

typedef GoogleAuthentication = ({
  GoogleAccountProvider provider,
  GoogleChallengeSource challenge,
  GoogleAccountsExchange exchange,
});

Future<GoogleAuthOutcome?> requestGoogleOutcome(
  GoogleAuthentication authentication, {
  required bool Function() isCurrent,
  required GoogleAccountsExchange submit,
  Duration Function()? elapsed,
}) => _requestGoogleProof(
  authentication.provider,
  authentication.challenge,
  isCurrent: isCurrent,
  submit: (token, _) => submit(token),
  elapsed: elapsed,
);

// Serialize the entire transaction, including challenge and exchange.
bool _inFlight = false;

Future<GoogleAuthOutcome?> _requestGoogleProof(
  GoogleAccountProvider provider,
  GoogleChallengeSource source, {
  required bool Function() isCurrent,
  required Future<GoogleAuthOutcome> Function(String token, String nonce)
  submit,
  Duration Function()? elapsed,
}) async {
  if (!isCurrent() || _inFlight) return null;
  _inFlight = true;
  try {
    final stopwatch = Stopwatch()..start();
    final now = elapsed ?? () => stopwatch.elapsed;
    final started = now();
    final challenge = await source().timeout(const Duration(seconds: 20));
    if (!isCurrent()) return null;
    bool expired() => (now() - started).inSeconds >= challenge.expiresInSeconds;
    if (!_validNonce(challenge.nonce) ||
        challenge.expiresInSeconds <= 0 ||
        expired()) {
      return GoogleAuthStopped.challengeRejected;
    }
    final token = await provider
        .selectAccount(nonce: challenge.nonce)
        .timeout(const Duration(seconds: 240));
    if (!isCurrent()) return null;
    if (token == null) return GoogleAuthStopped.cancelled;
    if (expired()) return GoogleAuthStopped.challengeRejected;
    if (token.trim().isEmpty) return GoogleAuthStopped.unavailable;
    // Bound the exchange so late results cannot start a dialog or a session.
    try {
      final outcome = await submit(
        token,
        challenge.nonce,
      ).timeout(const Duration(seconds: 35));
      if (isCurrent()) return outcome;
      if (outcome is GooglePrompt) unawaited(outcome.cancel());
      return null;
    } on TimeoutException {
      return isCurrent() ? GoogleAuthStopped.unconfirmed : null;
    }
  } on TimeoutException {
    return isCurrent() ? GoogleAuthStopped.interrupted : null;
  } on _ChallengeFailure catch (failure) {
    return isCurrent() ? failure.reason : null;
  } on ArgumentError {
    return GoogleAuthStopped.unavailable;
  } on Exception {
    throw const GoogleAccountUnavailable();
  } finally {
    _inFlight = false;
  }
}

// These are in-process UI outcomes. The accepted Accounts adapter must map its
// verified replies to them. They do not define an HTTP contract.
sealed class GoogleAuthOutcome {
  const GoogleAuthOutcome();
}

final class GoogleSessionIssued extends GoogleAuthOutcome {
  const GoogleSessionIssued(this.session);
  final SessionPair session;
}

/// Kept off routes, logs, saved state and session storage.
final class GoogleFormInput {
  const GoogleFormInput({
    this.firstName = '',
    this.lastName = '',
    this.password = '',
    this.choices = const {},
  });
  final String firstName;
  final String lastName;
  final String password;
  final Map<String, bool> choices;
}

enum GoogleAuthStopped implements GoogleAuthOutcome {
  cancelled,
  interrupted,
  linked,
  rateLimited,
  unconfirmed,
  verificationRequired,
  registrationCompleted,
  legalUnavailable,
  continuationExpired,
  registrationPending,
  reviewRequired,
  alreadyLinked,
  conflict,
  denied,
  challengeRejected,
  unavailable,
}

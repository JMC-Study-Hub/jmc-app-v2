part of 'google_authentication.dart';

final class _ChallengeFailure implements Exception {
  const _ChallengeFailure(this.reason);
  final GoogleAuthStopped reason;
}

/// Google Accounts boundary shared by fixtures and opt-in Unified LocalWP.
final class GoogleAccountsAdapter {
  GoogleAccountsAdapter(
    this.accounts, {
    Duration Function()? clock,
    this.production = false,
  }) : _now = clock ?? _elapsedClock();

  final Duration Function() _now;

  final AccountsRepository accounts;
  final bool production;
  Duration? _retryAt;

  Future<GoogleCredentialChallenge> challenge() =>
      _challenge(AccountsEndpoints.googleSignedChallenge);

  Future<GoogleCredentialChallenge> _challenge(
    AccountsEndpoint<NoAccountsBody, GoogleChallenge> endpoint,
  ) async {
    if (endpoint == AccountsEndpoints.googleSignedChallenge &&
        _now() < (_retryAt ?? Duration.zero)) {
      throw const _ChallengeFailure(GoogleAuthStopped.rateLimited);
    }
    final result = await accounts.send(endpoint, const NoAccountsBody());
    if (result case AccountsSuccess<GoogleChallenge>(:final data)) {
      return GoogleCredentialChallenge(data.nonce, data.expiresIn);
    }
    throw _ChallengeFailure(
      result is InvalidAccountsResponse
          ? GoogleAuthStopped.challengeRejected
          : _failure(result),
    );
  }

  Future<GoogleAuthOutcome> exchange(String token) async {
    final started = _now();
    try {
      final result = await accounts
          .send(AccountsEndpoints.googleExchange, GoogleExchangeRequest(token))
          .timeout(const Duration(seconds: 35));
      return _result(result, started);
    } on Exception {
      return GoogleAuthStopped.unconfirmed;
    }
  }

  GoogleAuthOutcome _result(
    AccountsResult<Object?> result,
    Duration started, {
    GooglePrompt? previous,
    GoogleFormInput? input,
  }) {
    if (result case AccountsSuccess(:final data)) {
      switch (data) {
        case SessionPair():
          return GoogleSessionIssued(data);
        case GoogleRegistered(:final session):
          return GoogleSessionIssued(session);
        case GoogleVerificationPending():
          return GoogleAuthStopped.verificationRequired;
        case GoogleLoginPending(:final continuation):
          return _next(continuation, started, previous: previous);
      }
    }
    if (result case AccountsApiFailure(continuation: final next?)) {
      return _next(
        next,
        started,
        previous: previous,
        input: input,
        reason: result.code,
      );
    }
    return _failure(result);
  }

  GoogleAuthOutcome _next(
    GoogleContinuation next,
    Duration started, {
    GooglePrompt? previous,
    GoogleFormInput? input,
    AccountsErrorCode? reason,
  }) {
    if (production && next.operation == GoogleOperation.register) {
      return GoogleAuthStopped.unavailable;
    }
    // Start counting before the request so network transit never adds time.
    final reported = started + Duration(seconds: next.expiresIn);
    final deadline = previous != null && previous._deadline < reported
        ? previous._deadline
        : reported;
    if (deadline <= _now()) return GoogleAuthStopped.continuationExpired;
    final seen = previous?._seen ?? <int>{};
    if (!seen.add(next.token.hashCode)) return GoogleAuthStopped.unconfirmed;
    return GooglePrompt._(
      this,
      next,
      deadline,
      seen,
      reason,
      afterRegistration:
          previous?.afterRegistration == true ||
          (previous?.operation == GoogleOperation.register &&
              next.operation == GoogleOperation.login),
      firstName: input?.firstName ?? next.firstName,
      lastName: input?.lastName ?? next.lastName,
    );
  }

  /// Historical FL-CP-007 bearer link fixture only.
  /// Use its own challenge, never fall back to it from the signed exchange.
  Future<GoogleAuthOutcome?> linkExistingAccount({
    required FixtureSessionController session,
    required GoogleAccountProvider provider,
    required String currentPassword,
    required bool Function() isCurrent,
  }) async {
    final actor = session.authorizationContext;
    if (actor == null || currentPassword.isEmpty)
      return GoogleAuthStopped.denied;
    return _requestGoogleProof(
      provider,
      () => _challenge(AccountsEndpoints.googleChallenge),
      isCurrent: () => isCurrent() && actor == session.authorizationContext,
      submit: (token, nonce) async {
        final result = await session.linkGoogle(
          GoogleLinkRequest(
            idToken: token,
            nonce: nonce,
            password: currentPassword,
          ),
        );
        return result is AccountsSuccess<GoogleLinkResponse> &&
                result.data.linked
            ? GoogleAuthStopped.linked
            : _failure(result);
      },
    );
  }

  GoogleAuthStopped _failure(AccountsResult<Object?>? result) {
    if (result is InvalidAccountsResponse &&
        result.kind == InvalidAccountsResponseKind.legalUnavailable)
      return GoogleAuthStopped.legalUnavailable;
    if (result is! AccountsApiFailure<Object?>)
      return GoogleAuthStopped.unconfirmed;
    if (result.code == AccountsErrorCode.rateLimited) {
      _retryAt = _now() + const Duration(seconds: 300);
    }
    return switch (result.code) {
      AccountsErrorCode.continuationInvalid =>
        GoogleAuthStopped.continuationExpired,
      AccountsErrorCode.registrationSessionUnavailable =>
        GoogleAuthStopped.registrationCompleted,
      AccountsErrorCode.legalDestinationUnavailable =>
        GoogleAuthStopped.legalUnavailable,
      AccountsErrorCode.verificationRequired =>
        GoogleAuthStopped.verificationRequired,
      AccountsErrorCode.accountAlreadyLinked => GoogleAuthStopped.alreadyLinked,
      AccountsErrorCode.registrationInProgress =>
        GoogleAuthStopped.registrationPending,
      AccountsErrorCode.registrationIncomplete ||
      AccountsErrorCode.verificationDeliveryFailed ||
      AccountsErrorCode.consentNotRecorded => GoogleAuthStopped.reviewRequired,
      AccountsErrorCode.invalidGoogleToken ||
      AccountsErrorCode.challengeInvalid ||
      AccountsErrorCode.googleProofInvalid =>
        GoogleAuthStopped.challengeRejected,
      AccountsErrorCode.accountExists ||
      AccountsErrorCode.linkConflict ||
      AccountsErrorCode.googleLinkConflict ||
      AccountsErrorCode.googleEmailMismatch => GoogleAuthStopped.conflict,
      AccountsErrorCode.accessDenied ||
      AccountsErrorCode.invalidCredentials ||
      AccountsErrorCode.authRequired ||
      AccountsErrorCode.sessionRevoked ||
      AccountsErrorCode.tokenExpired => GoogleAuthStopped.denied,
      AccountsErrorCode.rateLimited => GoogleAuthStopped.rateLimited,
      AccountsErrorCode.googleKeysUnavailable ||
      AccountsErrorCode.verificationUnavailable =>
        GoogleAuthStopped.unavailable,
      AccountsErrorCode.dependencyUnavailable => GoogleAuthStopped.unconfirmed,
      AccountsErrorCode.resourceNotFound => GoogleAuthStopped.unavailable,
      _ => GoogleAuthStopped.unconfirmed,
    };
  }
}

Duration Function() _elapsedClock() {
  final started = DateTime.now();
  final watch = Stopwatch()..start();
  return () {
    final wall = DateTime.now().difference(started);
    final elapsed = watch.elapsed;
    return wall > elapsed ? wall : elapsed;
  };
}

/// One operation and one submission. Only a parsed successor can retry.
final class GooglePrompt extends GoogleAuthOutcome {
  GooglePrompt._(
    this._adapter,
    GoogleContinuation value,
    this._deadline,
    this._seen,
    this.reason, {
    required this.afterRegistration,
    required this.firstName,
    required this.lastName,
  }) : _pending = value,
       options = value.options,
       operation = value.operation,
       verificationRequired = value.verificationRequired == true;

  final GoogleAccountsAdapter _adapter;
  final Duration _deadline;
  final Set<int> _seen;
  GoogleContinuation? _pending;
  final GoogleOperation operation;
  final LoginOptions options;
  final bool verificationRequired;
  final bool afterRegistration;
  final String firstName;
  final String lastName;
  final AccountsErrorCode? reason;
  bool get production => _adapter.production;
  Duration get remaining => _deadline - _adapter._now();

  Future<void> cancel() async {
    final prompt = _pending;
    _pending = null;
    if (prompt == null || remaining <= Duration.zero) return;
    try {
      await _adapter.accounts
          .send(
            AccountsEndpoints.googleCancel,
            GoogleCancelRequest(prompt.token),
          )
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      // Best effort only. No retry or session changes.
    }
  }

  Future<GoogleAuthOutcome> submit(GoogleFormInput input) async {
    final prompt = _pending;
    _pending = null;
    if (prompt == null) return GoogleAuthStopped.unconfirmed;
    final started = _adapter._now();
    final available = _deadline - started;
    if (available <= Duration.zero)
      return GoogleAuthStopped.continuationExpired;
    final accounts = _adapter.accounts;
    try {
      final Future<AccountsResult<Object?>> pending = switch (operation) {
        GoogleOperation.register => accounts.send(
          AccountsEndpoints.googleRegister,
          GoogleRegistrationRequest(
            prompt,
            firstName: input.firstName,
            lastName: input.lastName,
            choices: input.choices,
          ),
        ),
        GoogleOperation.link => accounts.send(
          AccountsEndpoints.googlePasswordLink,
          GooglePasswordLinkRequest(
            prompt,
            password: input.password,
            choices: input.choices,
          ),
        ),
        GoogleOperation.login => accounts.send(
          AccountsEndpoints.googleContinue,
          GoogleContinueRequest(
            prompt,
            input.choices,
            afterRegistration: afterRegistration,
          ),
        ),
      };
      const limit = Duration(seconds: 35);
      final result = await pending.timeout(
        available < limit ? available : limit,
      );
      if (remaining <= Duration.zero) return GoogleAuthStopped.unconfirmed;
      return _adapter._result(result, started, previous: this, input: input);
    } on ArgumentError {
      return GoogleAuthStopped.denied;
    } on Exception {
      return GoogleAuthStopped.unconfirmed;
    }
  }
}

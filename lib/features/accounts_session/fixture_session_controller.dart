import 'dart:async';

import 'package:flutter/foundation.dart';

import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_contract/accounts_requests.dart';
import '../accounts_contract/accounts_responses.dart';
import '../accounts_repository/accounts_repository.dart';
import 'secure_session_storage.dart';

String? safeSessionRequestId(String? id) =>
    id != null && RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(id) ? id : null;

enum FixtureSessionStatus {
  guest,
  authenticating,
  authenticated,
  refreshing,
  expired,
  revoked,
  reauthenticationRequired,
  authenticationFailure,
  dependencyUnavailable,
  signingOut,
}

typedef FixtureSessionPresentation = ({
  FixtureSessionStatus status,
  AccountIdentity? identity,
  AccountProfile? profile,
  AccountsErrorCode? error,
});

/// Session orchestration shared by fixture, controlled-local and remote Accounts.
final class FixtureSessionController extends ChangeNotifier {
  FixtureSessionController({
    required AccountsRepository repository,
    required DateTime Function() clock,
    this.persistence,
    this.coordinateProductionSession = false,
  }) : _repository = repository,
       _clock = clock;

  final AccountsRepository _repository;
  final DateTime Function() _clock;
  final SessionPersistence? persistence;
  final bool coordinateProductionSession;
  bool _refreshUncertain = false;
  bool get canResumeSession =>
      _session != null || (_restoreCandidate != null && !_refreshUncertain);
  bool get coordinating => _refreshFlight != null || _restoreFlight != null;
  int get sessionGeneration => _generation;
  int get authorizationRevision => _authorizationRevision;
  bool get refreshUncertain => _refreshUncertain;
  FixtureSessionStatus _status = FixtureSessionStatus.guest;
  AccountIdentity? _identity;
  AccountProfile? _profile;
  AccountsErrorCode? _error;
  _HeldSession? _session;
  Future<bool>? _refreshFlight;
  Future<void>? _restoreFlight;
  Future<void> _storageTail = Future<void>.value();
  _HeldSession? _restoreCandidate;
  bool _restoring = false;
  bool _restorationPending = false;
  bool _persistenceUnavailable = false;
  int _generation = 0;
  int? _passwordChangeGeneration;
  bool _disposed = false;

  bool get restoring => _restoring || _restoreFlight != null;
  bool get restorationPending => _restorationPending;
  bool get persistenceUnavailable => _persistenceUnavailable;

  /// Saved credentials never enter the active session before Accounts verifies
  /// the same identity. Authorization comes from the environment's bootstrap.
  Future<void> restore({required Future<bool> Function() authorize}) {
    if (_restoreFlight case final flight?) return flight;
    if (_disposed ||
        persistence == null ||
        _session != null ||
        _status == FixtureSessionStatus.authenticating ||
        _status == FixtureSessionStatus.signingOut) {
      return Future.value();
    }
    final generation = _generation;
    late final Future<void> flight;
    flight = Future<void>.microtask(() async {
      if (!_isCurrent(generation)) return;
      _restoring = true;
      _restorationPending = false;
      notifyListeners();
      try {
        await _restore(generation, authorize);
      } finally {
        await _storageTail;
        if (identical(_restoreFlight, flight)) _restoreFlight = null;
        if (_isCurrent(generation)) {
          _restoring = false;
          notifyListeners();
        }
      }
    });
    _restoreFlight = flight;
    return flight;
  }

  Future<void> _restore(
    int generation,
    Future<bool> Function() authorize,
  ) async {
    var saved = _restoreCandidate;
    if (saved == null) {
      final stored = await _storage((target) async {
        final storage = target.storage;
        if (coordinateProductionSession &&
            storage is RefreshAwareSessionStorage) {
          final state = await storage.readRefreshState(target.origin);
          if (_isCurrent(generation)) _refreshUncertain = state.refreshPending;
          return state.stored;
        }
        return storage.read(target.origin);
      });
      if (!_isCurrent(generation) || stored == null) {
        if (_isCurrent(generation) && _persistenceUnavailable) {
          _restorationPending = true;
        }
        return;
      }
      saved = _HeldSession(stored.session, stored.accessExpiresAt);
    }
    if (_restorationExpired(saved)) return;
    try {
      if (!await authorize()) {
        if (_isCurrent(generation)) _deferRestoration(saved);
        return;
      }
    } on Exception {
      if (_isCurrent(generation)) _deferRestoration(saved);
      return;
    }
    if (!_isCurrent(generation) || _restorationExpired(saved)) return;
    final expired = !_clock().isBefore(saved.accessExpiresAt);
    var verification = expired ? null : await _verifyRestored(saved);
    if (!_isCurrent(generation) || _restorationExpired(saved)) return;

    if (expired || _errorCode(verification) == AccountsErrorCode.tokenExpired) {
      if (_refreshUncertain) {
        _deferRestoration(saved);
        return;
      }
      final startedAt = _clock();
      final rotation = await _requestRotation(saved, generation);
      if (!_isCurrent(generation) || _restorationExpired(saved)) return;
      if (rotation is! AccountsSuccess<SessionPair>) {
        if (coordinateProductionSession &&
            !_definitiveRefreshRejection(rotation)) {
          _deferRestoration(saved, error: _errorCode(rotation));
        } else {
          await _applyRestorationFailure(rotation, saved);
        }
        return;
      }
      final rotated = _rotatedSession(saved, rotation.data, startedAt);
      if (rotated == null) {
        if (coordinateProductionSession) {
          _deferRestoration(saved);
        } else {
          await _end(FixtureSessionStatus.reauthenticationRequired);
        }
        return;
      }
      await _persist(rotated);
      if (_isCurrent(generation)) _refreshUncertain = _persistenceUnavailable;
      if (!_isCurrent(generation) || _restorationExpired(saved)) return;
      if (coordinateProductionSession && _persistenceUnavailable) {
        _deferRestoration(saved);
        return;
      }
      saved = rotated;
      verification = await _verifyRestored(saved);
      if (!_isCurrent(generation) || _restorationExpired(saved)) return;
    }
    if (verification case AccountsSuccess<CurrentUserResponse>(:final data)) {
      if (data.user.id != saved.pair.user.id) {
        await _end(FixtureSessionStatus.reauthenticationRequired);
      } else if (!_clock().isBefore(saved.accessExpiresAt)) {
        _deferRestoration(saved);
      } else {
        _session = saved;
        _restoreCandidate = null;
        _identity = data.user;
        _publish(FixtureSessionStatus.authenticated);
      }
    } else {
      await _applyRestorationFailure(verification, saved);
    }
  }

  bool _restorationExpired(_HeldSession saved) {
    if (_clock().isBefore(saved.pair.sessionExpiresAt)) return false;
    unawaited(_end(FixtureSessionStatus.expired));
    return true;
  }

  Future<AccountsResult<CurrentUserResponse>?> _verifyRestored(
    _HeldSession saved,
  ) => _send(
    AccountsEndpoints.me,
    const NoAccountsBody(),
    accessToken: saved.pair.accessToken,
  );

  Future<void> _applyRestorationFailure(
    AccountsResult<Object?>? result,
    _HeldSession saved,
  ) async {
    final error = _errorCode(result);
    if (result?.status == 401) {
      await _end(
        error == AccountsErrorCode.sessionRevoked
            ? FixtureSessionStatus.revoked
            : FixtureSessionStatus.reauthenticationRequired,
        error: error,
      );
    } else {
      _deferRestoration(saved, error: error);
    }
  }

  void _deferRestoration(_HeldSession saved, {AccountsErrorCode? error}) {
    _restoreCandidate = saved;
    _restorationPending = true;
    _publish(FixtureSessionStatus.dependencyUnavailable, error: error);
  }

  /// Identifies the local account session for route isolation across sign-in.
  int? get accountScope => presentation.identity == null ? null : _generation;

  int _authorizationRevision = 0;
  bool _authorizationSuspended = false;

  bool get authorizationSuspended => _authorizationSuspended;
  bool _foregroundChecking = false;
  bool get foregroundChecking => _foregroundChecking;

  void finishForegroundVerification() {
    if (!_foregroundChecking) return;
    _foregroundChecking = false;
    if (!_disposed) notifyListeners();
  }

  String? get accessRecoveryMessage {
    if (accountScope == null || authorizationContext != null) return null;
    if (_status == FixtureSessionStatus.refreshing)
      return 'Refreshing your sign-in…';
    if (_foregroundChecking || coordinating) return 'Verifying your session…';
    if (_refreshUncertain)
      return 'Session refresh could not be confirmed. Check Account for recovery options.';
    return 'Your session could not be verified. Check your connection and try again.';
  }

  ({int scope, int revision})? get authorizationContext {
    final scope = accountScope;
    if (scope == null ||
        _session == null ||
        accessTokenExpired ||
        _authorizationSuspended ||
        _status == FixtureSessionStatus.refreshing) {
      return null;
    }
    return (scope: scope, revision: _authorizationRevision);
  }

  /// Hide previously authorized content while foreground identity checks run.
  void suspendAuthorization({String reason = 'verification'}) {
    if (accountScope == null) return;
    if (_authorizationSuspended) {
      if (reason == 'foreground' && !_foregroundChecking) {
        _foregroundChecking = true;
        notifyListeners();
      }
      return;
    }
    _foregroundChecking = reason == 'foreground';
    _authorizationSuspended = true;
    _profile = null;
    _authorizationRevision++;
    _trace('suspended_$reason');
    notifyListeners();
  }

  bool get accessTokenExpired {
    final session = _session;
    return session != null && !_clock().isBefore(session.accessExpiresAt);
  }

  Duration? get remainingAccessTime =>
      _session?.accessExpiresAt.difference(_clock());

  Duration? get remainingSessionTime => (_session ?? _restoreCandidate)
      ?.pair
      .sessionExpiresAt
      .difference(_clock());

  /// Connected views use a timer to hide expired presentation without I/O.
  void recheckClockExpiry() {
    if (!_disposed && !_expireAbsoluteSession()) notifyListeners();
  }

  /// Reading the presentation reflects clock expiry without timers or I/O.
  FixtureSessionPresentation get presentation {
    final session = _session;
    final now = _clock();
    if (session != null && !now.isBefore(session.pair.sessionExpiresAt)) {
      return (
        status: FixtureSessionStatus.expired,
        identity: null,
        profile: null,
        error: null,
      );
    }
    final accessExpired =
        session != null && !now.isBefore(session.accessExpiresAt);
    return (
      status:
          !coordinateProductionSession &&
              accessExpired &&
              _status == FixtureSessionStatus.authenticated
          ? FixtureSessionStatus.expired
          : _status,
      identity: _identity,
      profile: _profile,
      error: _error,
    );
  }

  Future<void> login(LoginRequest request) =>
      _authenticate(AccountsEndpoints.login, request);

  Future<void> googleLogin(GoogleLoginRequest request) =>
      _authenticate(AccountsEndpoints.googleLogin, request);

  /// Identity-provider UI may finish after sign-out or a separate login.
  int? get externalSignInRevision =>
      !_disposed &&
          _session == null &&
          !restoring &&
          !_restorationPending &&
          _status != FixtureSessionStatus.authenticating &&
          _status != FixtureSessionStatus.signingOut
      ? _generation
      : null;

  /// Accepts only a JMC bearer session already verified by the Accounts adapter.
  Future<int?> completeVerifiedSignIn(
    SessionPair pair, {
    required int revision,
  }) async {
    if (externalSignInRevision != revision || _persistenceUnavailable)
      return null;
    final startedAt = _clock();
    final generation = _clear();
    final removal = _forgetSaved();
    _publish(FixtureSessionStatus.authenticating);
    // Keep the pair unpublished until secure storage confirms the write.
    // A timeout invalidates this generation and queues cleanup behind any
    // outstanding write, preserving the ordering of subsequent sign-ins.
    const limit = Duration(seconds: 15);
    try {
      if (removal != null) await removal.timeout(limit);
      if (!_isCurrent(generation)) return null;
      if (_persistenceUnavailable) {
        _publish(FixtureSessionStatus.dependencyUnavailable);
        return null;
      }
      final expiry = _accessExpiry(pair, startedAt);
      if (_clock().isBefore(expiry) && persistence != null) {
        await _persist(_HeldSession(pair, expiry)).timeout(limit);
      }
      if (!_isCurrent(generation)) return null;
      if (_persistenceUnavailable || !_clock().isBefore(expiry)) {
        unawaited(
          _end(
            _persistenceUnavailable
                ? FixtureSessionStatus.dependencyUnavailable
                : FixtureSessionStatus.expired,
          ),
        );
        return null;
      }
      _establish(pair, startedAt);
      _publish(FixtureSessionStatus.authenticated);
      return _isCurrent(generation) ? accountScope : null;
    } on TimeoutException {
      if (_isCurrent(generation)) {
        unawaited(_end(FixtureSessionStatus.dependencyUnavailable));
      }
      return null;
    }
  }

  Future<void> _authenticate<Request extends AccountsRequest>(
    AccountsEndpoint<Request, SessionPair> endpoint,
    Request request,
  ) async {
    if (_disposed ||
        (coordinateProductionSession &&
            (_restoreFlight != null || restorationPending)))
      return;
    final generation = _clear();
    final removal = _forgetSaved();
    _publish(FixtureSessionStatus.authenticating);
    if (removal != null) await removal;
    if (!_isCurrent(generation)) return;
    if (_persistenceUnavailable) {
      _publish(FixtureSessionStatus.dependencyUnavailable);
      return;
    }
    final startedAt = _clock();
    final result = await _send(endpoint, request);
    if (!_isCurrent(generation)) return;

    if (result case AccountsSuccess<SessionPair>(:final data)) {
      await _acceptSignedIn(data, startedAt, generation);
      return;
    }
    final code = _errorCode(result);
    _publish(
      code == AccountsErrorCode.dependencyUnavailable
          ? FixtureSessionStatus.dependencyUnavailable
          : FixtureSessionStatus.authenticationFailure,
      error: code,
    );
  }

  Future<void> _acceptSignedIn(
    SessionPair pair,
    DateTime startedAt,
    int generation,
  ) async {
    if (!_clock().isBefore(_accessExpiry(pair, startedAt))) {
      await _end(FixtureSessionStatus.expired);
      return;
    }
    _establish(pair, startedAt);
    if (persistence != null) await _persist(_session!);
    if (!_hasSession(generation)) return;
    _publish(FixtureSessionStatus.authenticated);
  }

  /// Registration returns verification status without changing session identity.
  Future<AccountsResult<RegistrationResponse>?> register(
    RegistrationRequest request,
  ) async {
    if (_disposed) return null;
    final generation = _generation;
    final result = await _send(AccountsEndpoints.register, request);
    return _isCurrent(generation) ? result : null;
  }

  Future<AccountsResult<CurrentUserResponse>?> currentUser({
    bool allowRefresh = true,
  }) => _protected(
    AccountsEndpoints.me,
    const NoAccountsBody(),
    replayRead: true,
    allowRefresh: allowRefresh,
    validate: (data, user) => data.user.id == user.id,
    onSuccess: (data) {
      _identity = data.user;
      _authorizationSuspended = false;
    },
    onFailure: suspendAuthorization,
  );

  void clearProfile() {
    if (_disposed || _profile == null) return;
    _profile = null;
    notifyListeners();
  }

  Future<AccountsResult<ProfileResponse>?> loadProfile() => _protected(
    AccountsEndpoints.profile,
    const NoAccountsBody(),
    replayRead: true,
    validate: (data, user) => data.profile.id == user.id,
    onSuccess: _applyProfile,
    onFailure: clearProfile,
    requireCurrentToken: true,
  );

  Future<AccountsResult<ProfileResponse>?> updateProfile(
    ProfileUpdateRequest request,
  ) => _protected(
    AccountsEndpoints.updateProfile,
    request,
    validate: (data, user) => data.profile.id == user.id,
    onSuccess: _applyProfile,
    requireCurrentToken: true,
  );

  void _applyProfile(ProfileResponse data) {
    _profile = data.profile;
    _identity = AccountIdentity(
      id: data.profile.id,
      displayName: data.profile.displayName,
    );
  }

  Future<AccountsResult<GoogleLinkResponse>?> linkGoogle(
    GoogleLinkRequest request,
  ) => _protected(
    AccountsEndpoints.googleLink,
    request,
    requireCurrentToken: true,
  );

  Future<AccountsResult<PasswordChangeResponse>?> changePassword(
    PasswordChangeRequest request,
  ) async {
    final generation = _generation;
    if (_passwordChangeGeneration == generation) return null;
    _passwordChangeGeneration = generation;
    try {
      final result = await _protected(
        AccountsEndpoints.changePassword,
        request,
      );
      if (_isCurrent(generation) &&
          result is AccountsSuccess<PasswordChangeResponse> &&
          result.data.reauthenticate) {
        await _end(FixtureSessionStatus.reauthenticationRequired);
      }
      return result;
    } finally {
      if (_passwordChangeGeneration == generation)
        _passwordChangeGeneration = null;
    }
  }

  Future<AccountsResult<bool>?> requestAccountDeletion(
    AccountDeletionRequest request,
  ) => _protected(
    AccountsEndpoints.requestAccountDeletion,
    request,
    requireCurrentToken: true,
  );

  /// Clears local state before attempting optional fixture-side revocation.
  /// A null result means there is no confirmed response for this operation.
  Future<AccountsResult<LogoutResponse>?> signOut({bool all = false}) async {
    if (_disposed) return null;
    final session = _session;
    final generation = _clear();
    final removal = _forgetSaved();
    if (session == null || !_clock().isBefore(session.pair.sessionExpiresAt)) {
      _publish(FixtureSessionStatus.signingOut);
      if (removal != null) await removal;
      if (_isCurrent(generation)) _publish(FixtureSessionStatus.guest);
      return null;
    }

    _publish(FixtureSessionStatus.signingOut);
    if (!_isCurrent(generation)) return null;
    final result = await _send(
      all ? AccountsEndpoints.logoutAll : AccountsEndpoints.logout,
      const NoAccountsBody(),
      accessToken: session.pair.accessToken,
    );
    if (removal != null) await removal;
    if (!_isCurrent(generation)) return null;
    _publish(FixtureSessionStatus.guest);
    return result;
  }

  /// Rotates once through the existing single flight. The retired access token
  /// is used only for a read-only check and never enters session recovery.
  Future<({bool rotated, int? previousStatus, bool previousRejected})>
  verifyRotation() async {
    final generation = _generation;
    final previous = _session;
    if (previous == null ||
        !await _refresh(generation, previous) ||
        !_hasSession(generation) ||
        identical(previous, _session)) {
      return (rotated: false, previousStatus: null, previousRejected: false);
    }
    final result = await _send(
      AccountsEndpoints.me,
      const NoAccountsBody(),
      accessToken: previous.pair.accessToken,
    );
    if (!_hasSession(generation)) {
      return (rotated: false, previousStatus: null, previousRejected: false);
    }
    return (
      rotated: true,
      previousStatus: result?.status,
      previousRejected: _errorCode(result) == AccountsErrorCode.sessionRevoked,
    );
  }

  /// An absent result means the call was skipped, offline, or superseded.
  /// An expired mutation returns its original failure after refresh.
  Future<AccountsResult<Response>?>
  _protected<Request extends AccountsRequest, Response>(
    AccountsEndpoint<Request, Response> endpoint,
    Request request, {
    bool replayRead = false,
    bool allowRefresh = true,
    bool requireCurrentToken = false,
    bool Function(Response, AccountIdentity)? validate,
    void Function(Response)? onSuccess,
    VoidCallback? onFailure,
  }) => _readSession(
    (token) => _send(endpoint, request, accessToken: token),
    replayRead: replayRead,
    allowRefresh: allowRefresh,
    validate: validate,
    onSuccess: onSuccess,
    onFailure: onFailure,
    requireCurrentToken: requireCurrentToken || onFailure != null,
  );

  /// A separately authorized read uses the same session and single-flight
  /// refresh. Results for a replaced access token cannot authorize this read.
  Future<AccountsResult<Response>?> readWithSession<Response>(
    Future<AccountsResult<Response>> Function(String token) read, {
    VoidCallback? onVerified,
    bool reportDependencyFailure = true,
  }) => _readSession(
    read,
    replayRead: true,
    allowRefresh: true,
    requireCurrentToken: true,
    onVerified: onVerified,
    reportDependencyFailure: reportDependencyFailure,
  );

  /// May rotate an expired session after rejection. The caller must never
  /// replay the submitted mutation automatically.
  Future<AccountsResult<Response>?> writeWithSession<Response>(
    Future<AccountsResult<Response>?> Function(String token) write, {
    bool reportDependencyFailure = true,
    bool evaluateAuthenticationFailure = true,
  }) => _readSession(
    write,
    evaluateAuthenticationFailure: evaluateAuthenticationFailure,
    replayRead: false,
    allowRefresh: true,
    requireCurrentToken: true,
    reportDependencyFailure: reportDependencyFailure,
  );

  Future<AccountsResult<Response>?> _readSession<Response>(
    Future<AccountsResult<Response>?> Function(String token) send, {
    required bool replayRead,
    required bool allowRefresh,
    bool requireCurrentToken = false,
    bool reportDependencyFailure = true,
    bool evaluateAuthenticationFailure = true,
    bool Function(Response, AccountIdentity)? validate,
    void Function(Response)? onSuccess,
    VoidCallback? onFailure,
    VoidCallback? onVerified,
  }) async {
    if (_disposed || _expireAbsoluteSession()) return null;
    final generation = _generation;
    if (coordinateProductionSession) {
      await _restoreFlight;
      if (await _refreshFlight == false) return null;
      if (!_hasSession(generation)) return null;
      if (accessTokenExpired &&
          allowRefresh &&
          !await _refresh(generation, _session!))
        return null;
      if (!_hasSession(generation)) return null;
    }
    final previous = _session;
    if (previous == null) return null;
    var authorization = _authorizationRevision;
    var used = previous;
    var result = await send(used.pair.accessToken);
    if (!_hasSession(generation)) return null;

    if (coordinateProductionSession && _refreshFlight != null) {
      if (await _refreshFlight == false || !_hasSession(generation))
        return null;
    }
    final stale = !identical(used, _session);
    final expired = _errorCode(result) == AccountsErrorCode.tokenExpired;
    if (allowRefresh &&
        ((evaluateAuthenticationFailure && expired) ||
            (coordinateProductionSession &&
                replayRead &&
                stale &&
                result?.status == 401))) {
      if ((!stale && !await _refresh(generation, previous)) ||
          !_hasSession(generation)) {
        return null;
      }
      if (!replayRead) return result;
      used = _session!;
      authorization = _authorizationRevision;
      result = await send(used.pair.accessToken);
      if (!_hasSession(generation)) return null;
    }

    if (requireCurrentToken &&
        (!identical(used, _session) ||
            authorization != _authorizationRevision)) {
      _trace('discarded_stale_protected_response');
      return null;
    }
    if (identical(used, _session)) {
      if (result case AccountsSuccess<Response>(:final data)) {
        if (validate != null && !validate(data, used.pair.user)) {
          await _end(FixtureSessionStatus.reauthenticationRequired);
          return null;
        }
        onSuccess?.call(data);
        onVerified?.call();
        if (_refreshFlight == null &&
            (onSuccess != null ||
                _status == FixtureSessionStatus.dependencyUnavailable)) {
          _publish(FixtureSessionStatus.authenticated);
        }
      } else {
        final failure =
            _errorCode(result) ??
            (persistence != null && result?.status == 401
                ? (coordinateProductionSession
                      ? null
                      : AccountsErrorCode.authRequired)
                : null);
        if (evaluateAuthenticationFailure &&
            (reportDependencyFailure ||
                failure != AccountsErrorCode.dependencyUnavailable)) {
          await _applyProtectedFailure(failure);
        }
        if (_hasSession(generation) && identical(used, _session)) {
          onFailure?.call();
        }
      }
    }
    return result;
  }

  Future<void> _applyProtectedFailure(AccountsErrorCode? code) async {
    switch (code) {
      case AccountsErrorCode.tokenExpired:
        // This can only come from the single allowed replay.
        if (coordinateProductionSession) {
          suspendAuthorization();
        } else {
          await _end(FixtureSessionStatus.expired, error: code);
        }
      case AccountsErrorCode.sessionRevoked:
        await _end(FixtureSessionStatus.revoked, error: code);
      case AccountsErrorCode.authRequired:
        await _end(FixtureSessionStatus.reauthenticationRequired, error: code);
      case AccountsErrorCode.dependencyUnavailable:
        if (_refreshFlight == null) {
          _publish(FixtureSessionStatus.dependencyUnavailable, error: code);
        }
      default:
        break;
    }
  }

  Future<bool> _refresh(int generation, _HeldSession previous) {
    if (!_hasSession(generation)) return Future.value(false);
    final active = _refreshFlight;
    if (active != null) return active;
    if (_refreshUncertain) return Future.value(false);
    // A late TOKEN_EXPIRED for the old pair can use the completed rotation.
    if (!identical(_session, previous)) return Future.value(true);

    late final Future<bool> flight;
    flight = Future<bool>.microtask(() => _rotate(generation, previous))
        .whenComplete(() {
          if (identical(_refreshFlight, flight)) _refreshFlight = null;
        });
    _refreshFlight = flight;
    return flight;
  }

  Future<bool> _rotate(int generation, _HeldSession previous) async {
    if (!_hasSession(generation)) return false;
    _authorizationRevision++;
    _trace('rotation_started');
    _profile = null;
    _publish(FixtureSessionStatus.refreshing);
    if (!_hasSession(generation)) return false;
    final startedAt = _clock();
    final result = await _requestRotation(previous, generation);
    if (!_hasSession(generation)) return false;

    if (result case AccountsSuccess<SessionPair>(:final data)) {
      final rotated = _rotatedSession(previous, data, startedAt);
      if (rotated != null) {
        if (persistence != null) await _persist(rotated);
        if (!_hasSession(generation)) return false;
        if (coordinateProductionSession && _persistenceUnavailable) {
          suspendAuthorization();
          _publish(FixtureSessionStatus.dependencyUnavailable);
          return false;
        }
        _session = rotated;
        _identity = data.user;
        _refreshUncertain =
            coordinateProductionSession && _persistenceUnavailable;
        _publish(FixtureSessionStatus.authenticated);
        return true;
      } else if (_validRotation(previous, data)) {
        await _end(FixtureSessionStatus.expired);
        return false;
      }
    }
    if (coordinateProductionSession && !_definitiveRefreshRejection(result)) {
      suspendAuthorization();
      _publish(
        FixtureSessionStatus.dependencyUnavailable,
        error: _errorCode(result),
      );
      return false;
    }
    if (persistence != null &&
        (result == null || result.status == 429 || result.status >= 500)) {
      _clear();
      _deferRestoration(previous, error: _errorCode(result));
      return false;
    }
    await _end(
      FixtureSessionStatus.reauthenticationRequired,
      error: _errorCode(result),
    );
    return false;
  }

  Future<AccountsResult<SessionPair>?> _requestRotation(
    _HeldSession previous,
    int generation,
  ) async {
    if (coordinateProductionSession) {
      _refreshUncertain = true;
      if (persistence?.storage is RefreshAwareSessionStorage) {
        await _storage(
          (target) => (target.storage as RefreshAwareSessionStorage)
              .writeRefreshPending(target.origin, (
                session: previous.pair,
                accessExpiresAt: previous.accessExpiresAt,
              )),
        );
        if (!_isCurrent(generation) || _persistenceUnavailable) return null;
      }
    }
    final result = await _send(
      AccountsEndpoints.refresh,
      RefreshRequest(
        refreshToken: previous.pair.refreshToken,
        expectedUserId: previous.pair.user.id,
      ),
    );
    if (coordinateProductionSession) {
      debugPrint(
        'JMC_SESSION refresh generation=$generation revision=$_authorizationRevision status=${result?.status} '
        'outcome=${result is AccountsSuccess<SessionPair> && _validRotation(previous, result.data) ? 'replacement_received' : _errorCode(result)?.name ?? 'uncertain'} '
        'request_id=${safeSessionRequestId(result?.requestId)}',
      );
    }
    return result;
  }

  bool _definitiveRefreshRejection(AccountsResult<Object?>? result) =>
      result?.status == 401 &&
      const {
        AccountsErrorCode.sessionRevoked,
        AccountsErrorCode.authRequired,
        AccountsErrorCode.tokenExpired,
      }.contains(_errorCode(result));

  bool _validRotation(_HeldSession previous, SessionPair pair) =>
      pair.user.id == previous.pair.user.id &&
      pair.sessionExpiresAt == previous.pair.sessionExpiresAt &&
      pair.accessToken != previous.pair.accessToken &&
      pair.refreshToken != previous.pair.refreshToken;

  _HeldSession? _rotatedSession(
    _HeldSession previous,
    SessionPair pair,
    DateTime startedAt,
  ) {
    final expiry = _accessExpiry(pair, startedAt);
    return _validRotation(previous, pair) && _clock().isBefore(expiry)
        ? _HeldSession(pair, expiry)
        : null;
  }

  Future<T?> _storage<T>(Future<T> Function(SessionPersistence) operation) {
    final target = persistence!;
    final next = _storageTail.then((_) async {
      try {
        final result = await operation(target);
        _persistenceUnavailable = false;
        return result;
      } on Exception {
        _persistenceUnavailable = true;
        return null;
      }
    });
    _storageTail = next.then<void>((_) {});
    return next;
  }

  Future<void>? _forgetSaved() => persistence == null
      ? null
      : _storage((target) => target.storage.remove(target.origin));

  Future<void> _persist(_HeldSession session) => _storage(
    (target) => target.storage.write(
      target.origin,
      session.pair,
      session.accessExpiresAt,
    ),
  );

  Future<AccountsResult<Response>?>
  _send<Request extends AccountsRequest, Response>(
    AccountsEndpoint<Request, Response> endpoint,
    Request request, {
    String? accessToken,
  }) async {
    try {
      return await _repository.send(
        endpoint,
        request,
        accessToken: accessToken,
      );
    } on AccountsFixtureOffline {
      return null;
    }
  }

  bool _hasSession(int generation) =>
      _isCurrent(generation) && _session != null && !_expireAbsoluteSession();

  bool _expireAbsoluteSession() {
    final session = _session ?? _restoreCandidate;
    if (session == null || _clock().isBefore(session.pair.sessionExpiresAt)) {
      return false;
    }
    unawaited(_end(FixtureSessionStatus.expired));
    return true;
  }

  void _establish(SessionPair pair, DateTime startedAt) {
    _session = _HeldSession(pair, _accessExpiry(pair, startedAt));
    _identity = pair.user;
  }

  DateTime _accessExpiry(SessionPair pair, DateTime startedAt) {
    final accessExpiry = startedAt.add(Duration(seconds: pair.expiresIn));
    return accessExpiry.isBefore(pair.sessionExpiresAt)
        ? accessExpiry
        : pair.sessionExpiresAt;
  }

  bool _isCurrent(int generation) => !_disposed && generation == _generation;

  int _clear() {
    _authorizationSuspended = false;
    _foregroundChecking = false;
    _session = null;
    _identity = null;
    _profile = null;
    _refreshFlight = null;
    _restoreFlight = null;
    _restoreCandidate = null;
    _restoring = false;
    _restorationPending = false;
    _refreshUncertain = false;
    _generation++;
    return _generation;
  }

  Future<void> _end(
    FixtureSessionStatus status, {
    AccountsErrorCode? error,
  }) async {
    final generation = _clear();
    final removal = _forgetSaved();
    _publish(status, error: error);
    if (removal != null) {
      await removal;
      if (_isCurrent(generation)) notifyListeners();
    }
  }

  void _publish(FixtureSessionStatus status, {AccountsErrorCode? error}) {
    _status = status;
    _error = error;
    _trace(status.name);
    notifyListeners();
  }

  void _trace(String reason) {
    if (coordinateProductionSession)
      debugPrint(
        'JMC_SESSION readiness reason=$reason generation=$_generation '
        'revision=$_authorizationRevision ready=${authorizationContext != null}',
      );
  }

  @override
  void dispose() {
    _disposed = true;
    _clear();
    _status = FixtureSessionStatus.guest;
    _error = null;
    super.dispose();
  }
}

AccountsErrorCode? _errorCode(AccountsResult<Object?>? result) =>
    switch (result) {
      AccountsApiFailure(:final code) => code,
      _ => null,
    };

final class _HeldSession {
  const _HeldSession(this.pair, this.accessExpiresAt);

  final SessionPair pair;
  final DateTime accessExpiresAt;
}

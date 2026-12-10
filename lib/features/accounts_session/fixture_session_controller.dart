import 'dart:async';

import 'package:flutter/foundation.dart';

import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_contract/accounts_requests.dart';
import '../accounts_contract/accounts_responses.dart';
import '../accounts_repository/accounts_repository.dart';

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

/// In-memory session orchestration shared by fixture, controlled-local and demonstration Accounts.
final class FixtureSessionController extends ChangeNotifier {
  FixtureSessionController({
    required AccountsRepository repository,
    required DateTime Function() clock,
  }) : _repository = repository,
       _clock = clock;

  final AccountsRepository _repository;
  final DateTime Function() _clock;
  FixtureSessionStatus _status = FixtureSessionStatus.guest;
  AccountIdentity? _identity;
  AccountProfile? _profile;
  AccountsErrorCode? _error;
  _HeldSession? _session;
  Future<bool>? _refreshFlight;
  int _generation = 0;
  bool _disposed = false;

  /// Identifies the local account session for route isolation across sign-in.
  int? get accountScope => presentation.identity == null ? null : _generation;

  bool get accessTokenExpired {
    final session = _session;
    return session != null && !_clock().isBefore(session.accessExpiresAt);
  }

  Duration? get remainingAccessTime =>
      _session?.accessExpiresAt.difference(_clock());

  Duration? get remainingSessionTime =>
      _session?.pair.sessionExpiresAt.difference(_clock());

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
      status: accessExpired && _status == FixtureSessionStatus.authenticated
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

  Future<void> _authenticate<Request extends AccountsRequest>(
    AccountsEndpoint<Request, SessionPair> endpoint,
    Request request,
  ) async {
    if (_disposed) return;
    final generation = _clear();
    _publish(FixtureSessionStatus.authenticating);
    if (!_isCurrent(generation)) return;
    final startedAt = _clock();
    final result = await _send(endpoint, request);
    if (!_isCurrent(generation)) return;

    if (result case AccountsSuccess<SessionPair>(:final data)) {
      if (!_clock().isBefore(_accessExpiry(data, startedAt))) {
        _end(FixtureSessionStatus.expired);
        return;
      }
      _establish(data, startedAt);
      _publish(FixtureSessionStatus.authenticated);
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
    onSuccess: (data) => _identity = data.user,
  );

  Future<AccountsResult<ProfileResponse>?> loadProfile() => _protected(
    AccountsEndpoints.profile,
    const NoAccountsBody(),
    replayRead: true,
    onSuccess: (data) => _profile = data.profile,
  );

  Future<AccountsResult<ProfileResponse>?> updateProfile(
    ProfileUpdateRequest request,
  ) => _protected(
    AccountsEndpoints.updateProfile,
    request,
    onSuccess: (data) => _profile = data.profile,
  );

  Future<AccountsResult<GoogleLinkResponse>?> linkGoogle(
    GoogleLinkRequest request,
  ) => _protected(AccountsEndpoints.googleLink, request);

  Future<AccountsResult<PasswordChangeResponse>?> changePassword(
    PasswordChangeRequest request,
  ) async {
    final generation = _generation;
    final result = await _protected(AccountsEndpoints.changePassword, request);
    if (_isCurrent(generation) &&
        result is AccountsSuccess<PasswordChangeResponse> &&
        result.data.reauthenticate) {
      _end(FixtureSessionStatus.reauthenticationRequired);
    }
    return result;
  }

  /// Clears local state before attempting optional fixture-side revocation.
  /// A null result means there is no confirmed response for this operation.
  Future<AccountsResult<LogoutResponse>?> signOut({bool all = false}) async {
    if (_disposed) return null;
    final session = _session;
    final generation = _clear();
    if (session == null || !_clock().isBefore(session.pair.sessionExpiresAt)) {
      _publish(FixtureSessionStatus.guest);
      return null;
    }

    _publish(FixtureSessionStatus.signingOut);
    if (!_isCurrent(generation)) return null;
    final result = await _send(
      all ? AccountsEndpoints.logoutAll : AccountsEndpoints.logout,
      const NoAccountsBody(),
      accessToken: session.pair.accessToken,
    );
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
    bool Function(Response, AccountIdentity)? validate,
    void Function(Response)? onSuccess,
  }) => _readSession(
    (token) => _send(endpoint, request, accessToken: token),
    replayRead: replayRead,
    allowRefresh: allowRefresh,
    validate: validate,
    onSuccess: onSuccess,
  );

  /// A separately authorized read uses the same session and single-flight
  /// refresh. Results for a replaced access token cannot authorize this read.
  Future<AccountsResult<Response>?> readWithSession<Response>(
    Future<AccountsResult<Response>> Function(String token) read,
  ) => _readSession(
    read,
    replayRead: true,
    allowRefresh: true,
    requireCurrentToken: true,
  );

  /// May rotate an expired session after rejection. The caller must never
  /// replay the submitted mutation automatically.
  Future<AccountsResult<Response>?> writeWithSession<Response>(
    Future<AccountsResult<Response>> Function(String token) write,
  ) => _readSession(
    write,
    replayRead: false,
    allowRefresh: true,
    requireCurrentToken: true,
  );

  Future<AccountsResult<Response>?> _readSession<Response>(
    Future<AccountsResult<Response>?> Function(String token) send, {
    required bool replayRead,
    required bool allowRefresh,
    bool requireCurrentToken = false,
    bool Function(Response, AccountIdentity)? validate,
    void Function(Response)? onSuccess,
  }) async {
    if (_disposed || _expireAbsoluteSession()) return null;
    final previous = _session;
    if (previous == null) return null;

    final generation = _generation;
    var used = previous;
    var result = await send(used.pair.accessToken);
    if (!_hasSession(generation)) return null;

    if (allowRefresh && _errorCode(result) == AccountsErrorCode.tokenExpired) {
      if (!await _refresh(generation, previous) || !_hasSession(generation)) {
        return null;
      }
      if (!replayRead) return result;
      used = _session!;
      result = await send(used.pair.accessToken);
      if (!_hasSession(generation)) return null;
    }

    if (requireCurrentToken && !identical(used, _session)) return null;
    if (identical(used, _session)) {
      if (result case AccountsSuccess<Response>(:final data)) {
        if (validate != null && !validate(data, used.pair.user)) {
          _end(FixtureSessionStatus.reauthenticationRequired);
          return null;
        }
        onSuccess?.call(data);
        if (_refreshFlight == null &&
            (onSuccess != null ||
                _status == FixtureSessionStatus.dependencyUnavailable)) {
          _publish(FixtureSessionStatus.authenticated);
        }
      } else {
        _applyProtectedFailure(_errorCode(result));
      }
    }
    return result;
  }

  void _applyProtectedFailure(AccountsErrorCode? code) {
    switch (code) {
      case AccountsErrorCode.tokenExpired:
        // This can only come from the single allowed replay.
        _end(FixtureSessionStatus.expired, error: code);
      case AccountsErrorCode.sessionRevoked:
        _end(FixtureSessionStatus.revoked, error: code);
      case AccountsErrorCode.authRequired:
        _end(FixtureSessionStatus.reauthenticationRequired, error: code);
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
    _publish(FixtureSessionStatus.refreshing);
    if (!_hasSession(generation)) return false;
    final startedAt = _clock();
    final result = await _send(
      AccountsEndpoints.refresh,
      RefreshRequest(refreshToken: previous.pair.refreshToken),
    );
    if (!_hasSession(generation)) return false;

    if (result case AccountsSuccess<SessionPair>(:final data)) {
      if (data.user.id == previous.pair.user.id &&
          data.sessionExpiresAt == previous.pair.sessionExpiresAt &&
          data.accessToken != previous.pair.accessToken &&
          data.refreshToken != previous.pair.refreshToken) {
        if (!_clock().isBefore(_accessExpiry(data, startedAt))) {
          _end(FixtureSessionStatus.expired);
          return false;
        }
        _establish(data, startedAt);
        _publish(FixtureSessionStatus.authenticated);
        return true;
      }
    }
    _end(
      FixtureSessionStatus.reauthenticationRequired,
      error: _errorCode(result),
    );
    return false;
  }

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
    final session = _session;
    if (session == null || _clock().isBefore(session.pair.sessionExpiresAt)) {
      return false;
    }
    _end(FixtureSessionStatus.expired);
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
    _session = null;
    _identity = null;
    _profile = null;
    _refreshFlight = null;
    return ++_generation;
  }

  void _end(FixtureSessionStatus status, {AccountsErrorCode? error}) {
    _clear();
    _publish(status, error: error);
  }

  void _publish(FixtureSessionStatus status, {AccountsErrorCode? error}) {
    _status = status;
    _error = error;
    notifyListeners();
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

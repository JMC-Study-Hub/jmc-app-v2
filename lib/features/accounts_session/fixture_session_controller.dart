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

/// In-memory session orchestration for the offline Accounts fixture boundary.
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
      if (!_clock().isBefore(data.sessionExpiresAt)) {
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

  Future<AccountsResult<CurrentUserResponse>?> currentUser() => _protected(
    AccountsEndpoints.me,
    const NoAccountsBody(),
    replayRead: true,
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

  /// An absent result means the call was skipped, offline, or superseded.
  /// An expired mutation returns its original failure after refresh.
  Future<AccountsResult<Response>?>
  _protected<Request extends AccountsRequest, Response>(
    AccountsEndpoint<Request, Response> endpoint,
    Request request, {
    bool replayRead = false,
    void Function(Response)? onSuccess,
  }) async {
    if (_disposed || _expireAbsoluteSession()) return null;
    final previous = _session;
    if (previous == null) return null;

    final generation = _generation;
    var used = previous;
    var result = await _send(
      endpoint,
      request,
      accessToken: used.pair.accessToken,
    );
    if (!_hasSession(generation)) return null;

    if (_errorCode(result) == AccountsErrorCode.tokenExpired) {
      if (!await _refresh(generation, previous) || !_hasSession(generation)) {
        return null;
      }
      if (!replayRead) return result;
      used = _session!;
      result = await _send(
        endpoint,
        request,
        accessToken: used.pair.accessToken,
      );
      if (!_hasSession(generation)) return null;
    }

    if (identical(used, _session)) {
      if (result case AccountsSuccess<Response>(:final data)) {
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
    final accessExpiry = startedAt.add(Duration(seconds: pair.expiresIn));
    _session = _HeldSession(
      pair,
      accessExpiry.isBefore(pair.sessionExpiresAt)
          ? accessExpiry
          : pair.sessionExpiresAt,
    );
    _identity = pair.user;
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

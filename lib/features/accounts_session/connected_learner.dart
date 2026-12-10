import 'dart:async';

import '../accounts_contract/accounts_responses.dart';
import '../accounts_repository/accounts_repository.dart';
import '../courses_repository/local_learning_repository.dart';
import '../courses_repository/session_courses_repository.dart';
import 'fixture_session_controller.dart';

/// Environment-specific bindings for the existing learner session.
final class ConnectedLearner {
  ConnectedLearner({
    required this.accounts,
    required this.session,
    this.courses,
    required Future<BootstrapResponse?> Function() bootstrap,
    this.localLearning,
    this.validateIdentifier,
  }) : _readBootstrap = bootstrap {
    session.addListener(_scheduleExpiry);
    _scheduleExpiry();
  }

  final AccountsRepository accounts;
  final FixtureSessionController session;
  final SessionCoursesRepository? courses;
  final LocalLearningRepository? localLearning;
  final String? Function(String)? validateIdentifier;
  final Future<BootstrapResponse?> Function() _readBootstrap;
  Future<BootstrapResponse?>? _bootstrap;
  Timer? _expiry;

  Future<BootstrapResponse?> bootstrap({bool retry = false}) {
    if (retry) _bootstrap = null;
    return _bootstrap ??= _readBootstrap();
  }

  void _scheduleExpiry() {
    _expiry?.cancel();
    final access = session.remainingAccessTime;
    final remaining = access != null && access > Duration.zero
        ? access
        : session.remainingSessionTime;
    if (remaining != null && remaining > Duration.zero) {
      _expiry = Timer(remaining, session.recheckClockExpiry);
    }
  }

  void dispose() {
    _expiry?.cancel();
    session.removeListener(_scheduleExpiry);
    session.dispose();
  }
}

/// Future implementations must use the platform's secure credential store.
/// No persistence provider is registered by the current environments.
abstract interface class SecureSessionStorage {
  Future<({SessionPair session, DateTime accessExpiresAt})?> read(
    Uri apiOrigin,
  );
  Future<void> write(
    Uri apiOrigin,
    SessionPair session,
    DateTime accessExpiresAt,
  );
  Future<void> remove(Uri apiOrigin);
}

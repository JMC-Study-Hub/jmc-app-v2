import 'dart:async';

import 'package:flutter/foundation.dart';

import '../accounts_contract/account_lifecycle.dart';
import '../accounts_contract/accounts_responses.dart';
import '../accounts_repository/accounts_repository.dart';
import '../courses_repository/protected_learning_repository.dart';
import '../courses_repository/session_courses_repository.dart';
import 'fixture_session_controller.dart';

export 'secure_session_storage.dart';

/// Environment-specific bindings for the existing learner session.
final class ConnectedLearner {
  ConnectedLearner({
    required this.accounts,
    required this.session,
    this.courses,
    required Future<BootstrapResponse?> Function() bootstrap,
    this.localLearning,
    this.remoteLearning,
    this.remoteMyLearningAvailable,
    this.capabilityChanges,
    this.openPreviewTerms,
    this.validateIdentifier,
    this.acceptedLifecycle = const {},
  }) : _readBootstrap = bootstrap {
    session.addListener(_scheduleExpiry);
    capabilityChanges?.addListener(session.recheckClockExpiry);
    _scheduleExpiry();
  }

  final AccountsRepository accounts;
  final FixtureSessionController session;
  final SessionCoursesRepository? courses;
  final ProtectedLearningRepository? localLearning;
  final ProtectedLearningRepository? Function(int courseId)? remoteLearning;
  final bool Function()? remoteMyLearningAvailable;
  final Listenable? capabilityChanges;
  final Future<bool> Function()? openPreviewTerms;
  final String? Function(String)? validateIdentifier;
  final Set<AccountLifecycle> acceptedLifecycle;
  final Future<BootstrapResponse?> Function() _readBootstrap;
  Future<BootstrapResponse?>? _bootstrap;
  Timer? _expiry;

  Future<BootstrapResponse?>? _bootstrapFlight;
  bool _revalidating = false;

  Future<BootstrapResponse?> bootstrap({bool retry = false}) {
    if (_bootstrapFlight case final flight?) return flight;
    if (_bootstrap case final saved? when !retry) return saved;
    late final Future<BootstrapResponse?> flight;
    flight = Future<BootstrapResponse?>.sync(_readBootstrap).whenComplete(() {
      if (identical(_bootstrapFlight, flight)) _bootstrapFlight = null;
    });
    return _bootstrap = _bootstrapFlight = flight;
  }

  Future<void> restoreSession({bool retry = false}) => session.restore(
    authorize: () async {
      final config = await bootstrap(retry: retry);
      return config?.features[AccountsFeature.emailLogin] == true;
    },
  );

  bool lifecycleAvailable(
    AccountLifecycle capability,
    BootstrapResponse? bootstrap,
  ) => capability.available(acceptedLifecycle, bootstrap);

  /// Native verification and reset links are handled in the browser. On
  /// return, Accounts owns the authoritative session validity decision.
  Future<void> revalidateOnResume() async {
    if (_revalidating ||
        (capabilityChanges == null &&
            !acceptedLifecycle.contains(AccountLifecycle.passwordRecovery)) ||
        session.accountScope == null) {
      return;
    }
    _revalidating = true;
    try {
      if (capabilityChanges != null) {
        final config = await bootstrap(retry: true);
        if (config?.features[AccountsFeature.emailLogin] != true) return;
      }
      await session.currentUser();
    } finally {
      _revalidating = false;
    }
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
    capabilityChanges?.removeListener(session.recheckClockExpiry);
    session.removeListener(_scheduleExpiry);
    session.dispose();
  }
}

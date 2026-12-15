import 'dart:async';

import 'package:flutter/foundation.dart';

import '../accounts_contract/account_lifecycle.dart';
import '../accounts_contract/accounts_responses.dart';
import '../accounts_repository/accounts_repository.dart';
import '../courses_repository/protected_learning_repository.dart';
import '../courses_repository/local_quiz_repository.dart';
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
    this.additionalLocalLearning = const [],
    this.localQuiz,
    this.remoteLearning,
    this.remoteMyLearningAvailable,
    this.capabilityChanges,
    this.openPreviewTerms,
    this.validateIdentifier,
    this.acceptedLifecycle = const {},
    this.accountMutationStudent,
    DateTime Function()? clock,
  }) : _readBootstrap = bootstrap,
       _clock = clock ?? DateTime.now {
    session.addListener(_scheduleExpiry);
    capabilityChanges?.addListener(session.recheckClockExpiry);
    _scheduleExpiry();
  }

  final AccountsRepository accounts;
  final FixtureSessionController session;
  final SessionCoursesRepository? courses;
  final ProtectedLearningRepository? localLearning;
  final List<ProtectedLearningRepository> additionalLocalLearning;
  final LocalQuizRepository? localQuiz;
  final ProtectedLearningRepository? Function(int courseId)? remoteLearning;
  final bool Function()? remoteMyLearningAvailable;
  ProtectedLearningRepository? localLearningFor(int courseId) {
    final primary = localLearning;
    if (primary?.courseId == courseId && primary!.canRead) return primary;
    return additionalLocalLearning
        .where(
          (repository) => repository.courseId == courseId && repository.canRead,
        )
        .firstOrNull;
  }

  final Listenable? capabilityChanges;
  final Future<bool> Function()? openPreviewTerms;
  final String? Function(String)? validateIdentifier;
  final Set<AccountLifecycle> acceptedLifecycle;
  final int? accountMutationStudent;
  final Future<BootstrapResponse?> Function() _readBootstrap;
  final DateTime Function() _clock;
  static const _bootstrapFreshness = Duration(minutes: 5);
  static const _bootstrapFailureCooldown = Duration(seconds: 20);
  Future<BootstrapResponse?>? _bootstrap;
  DateTime? _bootstrapAt;
  bool _bootstrapAvailable = false;
  Timer? _expiry;

  Future<BootstrapResponse?>? _bootstrapFlight;
  bool _revalidating = false;

  Future<BootstrapResponse?> bootstrap({bool retry = false}) {
    if (_bootstrapFlight case final flight?) return flight;
    final age = _bootstrapAt == null
        ? null
        : _clock().difference(_bootstrapAt!);
    if (!retry &&
        _bootstrap != null &&
        age != null &&
        !age.isNegative &&
        age <
            (_bootstrapAvailable
                ? _bootstrapFreshness
                : _bootstrapFailureCooldown)) {
      return _bootstrap!;
    }
    late final Future<BootstrapResponse?> flight;
    flight = Future<BootstrapResponse?>.microtask(_readBootstrap)
        .then(
          (value) {
            _bootstrapAt = _clock();
            _bootstrapAvailable = value != null;
            return value;
          },
          onError: (Object _) {
            _bootstrapAt = _clock();
            _bootstrapAvailable = false;
            return null;
          },
        )
        .whenComplete(() {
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

  bool canManageAccount(
    AccountLifecycle capability,
    BootstrapResponse? bootstrap,
  ) =>
      accountMutationStudent != null &&
      session.authorizationContext != null &&
      session.presentation.identity?.id == accountMutationStudent &&
      lifecycleAvailable(capability, bootstrap);

  /// Native verification and reset links are handled in the browser. On
  /// return, Accounts owns the authoritative session validity decision.
  Future<void> revalidateOnResume({bool explicit = false}) async {
    if (_revalidating ||
        (!explicit &&
            capabilityChanges == null &&
            !acceptedLifecycle.contains(AccountLifecycle.passwordRecovery)) ||
        session.accountScope == null) {
      return;
    }
    _revalidating = true;
    try {
      session.suspendAuthorization();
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
    if (localLearning case final RichLearningRepository reader) {
      reader.disposeRichReading();
    }
    for (final repository in additionalLocalLearning) {
      if (repository case final RichLearningRepository reader) {
        reader.disposeRichReading();
      }
    }
    localQuiz?.dispose();
    courses?.dispose();
    session.dispose();
  }
}

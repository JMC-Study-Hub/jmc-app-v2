import 'dart:async';

import 'package:flutter/foundation.dart';
import '../catalogue/local_course_client.dart' show LocalCourseGet;

import '../accounts_contract/account_lifecycle.dart';
import '../accounts_contract/accounts_responses.dart';
import '../accounts_repository/accounts_repository.dart';
import '../auth/google_authentication.dart';
import '../courses_repository/protected_learning_repository.dart';
import '../courses_repository/local_quiz_repository.dart';
import '../courses_repository/session_courses_repository.dart';
import 'fixture_session_controller.dart';
import '../mock_tests/mock_test_repository.dart';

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
    this.academicLearning,
    this.localStageACourses = const {},
    this.localQuiz,
    this.localServerCatalogue,
    this.mockTests,
    this.remoteLearning,
    this.remoteMyLearningAvailable,
    this.capabilityChanges,
    this.openPreviewTerms,
    this.googleAuthentication,
    this.validateIdentifier,
    this.acceptedLifecycle = const {},
    this.accountMutationStudent,
    this.account1 = false,
    this.isDisposableAccount,
    this.isProfileOnlyAccount,
    this.readOnlyProfile = false,
    this.productionAccounts = false,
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
  final ProtectedLearningRepository? Function(int)? academicLearning;
  final LocalCourseGet? localServerCatalogue;
  final MockTestRepository? mockTests;
  final Map<int, String> localStageACourses;
  final ProtectedLearningRepository? Function(int courseId)? remoteLearning;
  final bool Function()? remoteMyLearningAvailable;
  ProtectedLearningRepository? localLearningFor(int courseId) {
    final primary = localLearning;
    if (primary?.courseId == courseId && primary!.canRead) return primary;
    return academicLearning?.call(courseId) ??
        additionalLocalLearning
            .where(
              (repository) =>
                  repository.courseId == courseId && repository.canRead,
            )
            .firstOrNull;
  }

  final Listenable? capabilityChanges;
  final Future<bool> Function()? openPreviewTerms;
  final GoogleAuthentication? googleAuthentication;
  final String? Function(String)? validateIdentifier;
  final Set<AccountLifecycle> acceptedLifecycle;
  final bool readOnlyProfile;
  final bool productionAccounts;
  bool get emailOnlyRecovery => account1 || productionAccounts;
  final int? accountMutationStudent;
  final bool account1;
  final bool Function(int)? isDisposableAccount;
  final bool Function(int)? isProfileOnlyAccount;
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

  Future<BootstrapResponse?> bootstrapForLogin() async {
    if (!productionAccounts) return bootstrap(retry: true);
    final result = await bootstrap();
    return result ?? await bootstrap(retry: true);
  }

  Future<void> restoreSession({bool retry = false}) => session.restore(
    authorize: () async {
      final config = await bootstrap(retry: retry);
      return _canVerifySession(config);
    },
  );

  bool googleAvailable(BootstrapResponse? bootstrap) =>
      googleAuthentication != null &&
      (productionAccounts
              ? bootstrap?.supportsProductionGoogle
              : bootstrap?.supportsGoogleContinuations) ==
          true;

  bool _canVerifySession(BootstrapResponse? bootstrap) =>
      bootstrap?.features[AccountsFeature.emailLogin] == true ||
      googleAvailable(bootstrap);

  bool lifecycleAvailable(
    AccountLifecycle capability,
    BootstrapResponse? bootstrap,
  ) => capability.available(acceptedLifecycle, bootstrap);

  bool canManageAccount(
    AccountLifecycle capability,
    BootstrapResponse? bootstrap,
  ) {
    final id = session.presentation.identity?.id;
    return id != null &&
        session.authorizationContext != null &&
        lifecycleAvailable(capability, bootstrap) &&
        ((productionAccounts &&
                (capability == AccountLifecycle.profile ||
                    capability == AccountLifecycle.passwordChange)) ||
            isDisposableAccount?.call(id) == true ||
            (capability != AccountLifecycle.accountDeletion &&
                id == accountMutationStudent) ||
            (capability == AccountLifecycle.profile &&
                isProfileOnlyAccount?.call(id) == true));
  }

  bool canReadProfile(BootstrapResponse? bootstrap) =>
      session.authorizationContext != null &&
      (canManageAccount(AccountLifecycle.profile, bootstrap) ||
          (readOnlyProfile &&
              bootstrap?.features[AccountsFeature.profile] == true));

  /// Returning to the foreground is independent of session validity.
  /// Local account acceptance still checks browser-based lifecycle changes.
  Future<void> revalidateOnResume({bool explicit = false}) async {
    if (_revalidating) return;
    if (productionAccounts && !explicit) {
      if (session.authorizationContext != null) {
        debugPrint('JMC_SESSION resume action=retain_authorization');
        return;
      }
      if (session.remainingSessionTime case final remaining?
          when remaining <= Duration.zero) {
        session.recheckClockExpiry();
        return;
      }
      // A refresh or restoration already in progress owns its outcome.
      if (session.coordinating || session.refreshUncertain) return;
    }
    if ((!productionAccounts &&
            !explicit &&
            capabilityChanges == null &&
            !acceptedLifecycle.contains(AccountLifecycle.passwordRecovery)) ||
        !session.canResumeSession) {
      return;
    }
    _revalidating = true;
    final timing = productionAccounts ? (Stopwatch()..start()) : null;
    if (productionAccounts)
      debugPrint(
        'JMC_SESSION foreground start generation=${session.sessionGeneration} revision=${session.authorizationRevision}',
      );
    try {
      if (session.accountScope == null) {
        await restoreSession(retry: true);
        return;
      }
      session.suspendAuthorization(reason: 'foreground');
      if (capabilityChanges != null) {
        final config = await bootstrap(retry: explicit || !productionAccounts);
        if (!_canVerifySession(config)) return;
      }
      final result = await session.currentUser();
      if (productionAccounts &&
          session.authorizationSuspended &&
          !session.refreshUncertain &&
          (result == null || result.status >= 500)) {
        await session.currentUser();
      }
    } finally {
      _revalidating = false;
      session.finishForegroundVerification();
      if (productionAccounts)
        debugPrint(
          'JMC_SESSION foreground complete generation=${session.sessionGeneration} '
          'revision=${session.authorizationRevision} ready=${session.authorizationContext != null} elapsed_ms=${timing?.elapsedMilliseconds}',
        );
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
    mockTests?.dispose();
    courses?.dispose();
    session.dispose();
  }
}

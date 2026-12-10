// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_contract/accounts_requests.dart';
import '../accounts_contract/accounts_responses.dart';
import '../accounts_repository/accounts_repository.dart';
import '../accounts_session/fixture_session_controller.dart';
import '../auth/auth_presentation.dart';
import '../learner/account_support_page.dart';
import '../learner/authenticated_my_learning.dart';
import '../courses_repository/session_courses_repository.dart';
import '../courses_repository/local_learning_repository.dart';
import '../catalogue/local_course_client.dart';
import '../learner/enrolled_curriculum_page.dart';
import '../learner/learner_presentation.dart';
import '../student_resources/resource_page.dart';
import 'controlled_accounts_repository.dart';

class ControlledAccountsDemoPage extends StatefulWidget {
  const ControlledAccountsDemoPage({
    super.key,
    required this.repository,
    required this.verifyHttps,
    required this.openCatalogue,
    this.openEntitlementCourse,
    this.learningRepository,
    this.protectedLearning,
  });

  final AccountsRepository repository;
  final Future<void> Function() verifyHttps;
  final Widget Function(BuildContext, FixtureSessionController) openCatalogue;
  final Widget Function(FixtureSessionController)? openEntitlementCourse;
  final SessionCoursesRepository Function(FixtureSessionController)?
  learningRepository;
  final LocalLearningRepository Function(SessionCoursesRepository)?
  protectedLearning;

  @override
  State<ControlledAccountsDemoPage> createState() =>
      _ControlledAccountsDemoPageState();
}

class _ControlledAccountsDemoPageState
    extends State<ControlledAccountsDemoPage> {
  late final _primary = _newSession();
  late final _secondary = _newSession();
  late final _bootstrap = _loadBootstrap();
  bool _busy = false;
  bool _initialLogin = true;
  String? _notice;

  FixtureSessionController _newSession() => FixtureSessionController(
    repository: widget.repository,
    clock: DateTime.now,
  );

  Future<AccountsSuccess<BootstrapResponse>?> _loadBootstrap() async {
    await widget.verifyHttps();
    try {
      final result = await widget.repository.send(
        AccountsEndpoints.bootstrap,
        const NoAccountsBody(),
      );
      return result is AccountsSuccess<BootstrapResponse> ? result : null;
    } on AccountsFixtureOffline {
      return null;
    }
  }

  @override
  void dispose() {
    _primary.dispose();
    _secondary.dispose();
    super.dispose();
  }

  void _open(WidgetBuilder builder) {
    Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: builder));
  }

  Future<void> _login(FixtureSessionController session, int? expectedId) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => LoginPage.controlledLocal(
          form: SessionLoginForm(
            repository: widget.repository,
            session: session,
            identifierLabel: 'Synthetic username',
            instructions:
                'Use an approved synthetic account. Enter credentials on this device.',
            optionsUnavailable: 'Local login options are unavailable.',
            unconfirmedMessage:
                'Sign-in could not be confirmed. Use logout-all after signing in to clean up any unconfirmed session.',
            validateIdentifier: (identifier) {
              final id = approvedLocalStudents[identifier];
              if (id != null && (expectedId == null || id == expectedId)) {
                return null;
              }
              return expectedId == null
                  ? 'Enter an approved synthetic username.'
                  : 'Use the approved synthetic account with ID $expectedId.';
            },
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (_primary.presentation.identity != null)
      setState(() => _initialLogin = false);
  }

  Future<void> _run(Future<String> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      final message = await action();
      if (mounted) setState(() => _notice = message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String> _checkIdentity() async {
    final result = await _primary.currentUser();
    return result is AccountsSuccess<CurrentUserResponse>
        ? 'Identity verified through HTTP ${result.status}.'
        : 'Identity could not be verified.';
  }

  Future<String> _rotate() async {
    final result = await _primary.verifyRotation();
    if (!result.rotated) return 'Token rotation could not be verified.';
    if (result.previousRejected) {
      return 'Both tokens rotated. The previous access token was rejected (HTTP ${result.previousStatus}).';
    }
    return 'Both tokens rotated. Rejection of the previous access token could not be verified.';
  }

  Future<String> _signOut(
    FixtureSessionController session, {
    bool all = false,
  }) async {
    final siblingId = _secondary.presentation.identity?.id;
    final verifySibling =
        all &&
        session.presentation.identity?.id == siblingId &&
        siblingId != null;
    final result = await session.signOut(all: all);
    if (result is! AccountsSuccess<LogoutResponse> || !result.data.revoked) {
      return 'Revocation could not be confirmed. Sign in again and use Sign out all sessions before ending the demo.';
    }
    if (verifySibling) {
      final sibling = await _secondary.currentUser(allowRefresh: false);
      if (sibling is AccountsApiFailure<CurrentUserResponse> &&
          sibling.code == AccountsErrorCode.sessionRevoked) {
        return 'Logout-all confirmed (HTTP ${result.status}). The separate session was rejected (HTTP ${sibling.status}).';
      }
      return 'Logout-all confirmed (HTTP ${result.status}). Rejection of the separate session could not be verified.';
    }
    return all
        ? 'Logout-all confirmed (HTTP ${result.status}).'
        : 'Logout confirmed (HTTP ${result.status}).';
  }

  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<AccountsSuccess<BootstrapResponse>?>(
    future: _bootstrap,
    builder: (context, snapshot) {
      final data = snapshot.data?.data;
      final canLogin = data?.features[AccountsFeature.emailLogin] == true;
      final disabled = data?.features.values.where((value) => !value).length;
      return ListenableBuilder(
        listenable: Listenable.merge([_primary, _secondary]),
        builder: (context, _) {
          final primary = _primary.presentation;
          final primaryId = primary.identity?.id;
          final secondaryId = _secondary.presentation.identity?.id;
          return PopScope<void>(
            canPop: !_busy && primaryId == null && secondaryId == null,
            child: ResourcePage(
              title: 'Controlled local Account',
              children: [
                Text(switch (snapshot.connectionState) {
                  ConnectionState.waiting =>
                    'Checking trusted HTTPS and bootstrap.',
                  _ when data == null =>
                    'Bootstrap unavailable. Sign-in is disabled.',
                  _ =>
                    'Bootstrap HTTP ${snapshot.data!.status}, API ${data.apiVersion}, $disabled of 11 flags disabled.',
                }),
                if (data != null)
                  Text(
                    canLogin
                        ? 'Email sign-in enabled by the server.'
                        : 'Email sign-in disabled by the server.',
                  ),
                AccountContent(
                  controlledLocal: true,
                  presentation: primaryId == null
                      ? LearnerPresentation.guest
                      : LearnerPresentation.registered,
                  fixtureSession: primary,
                  onSignIn: !_busy && canLogin
                      ? () =>
                            _login(_primary, _initialLogin ? 8983 : secondaryId)
                      : null,
                  onRegister: () {},
                  onSignOut: _busy
                      ? null
                      : (_) => _run(() => _signOut(_primary)),
                  onOpenDestination: (destination) => _open(
                    (_) => AccountSupportPage(destination: destination),
                  ),
                ),
                if (primaryId != null) ...[
                  if (widget.learningRepository case final learning?)
                    OutlinedButton(
                      onPressed: _busy
                          ? null
                          : () {
                              final repository = learning(_primary);
                              final native = widget.protectedLearning?.call(
                                repository,
                              );
                              _open(
                                (_) => ResourcePage(
                                  title: 'My Learning',
                                  children: [
                                    AuthenticatedMyLearning(
                                      repository: repository,
                                      active: true,
                                      courseActions: native == null
                                          ? null
                                          : (course) =>
                                                course.id ==
                                                    localSyntheticCourseId
                                                ? LocalLearningActions(
                                                    key: ValueKey((
                                                      repository
                                                          .session
                                                          .accountScope,
                                                      course.id,
                                                    )),
                                                    courseTitle: course.title,
                                                    repository: native,
                                                  )
                                                : null,
                                    ),
                                  ],
                                ),
                              );
                            },
                      child: const Text('My Learning'),
                    ),
                  if (widget.openEntitlementCourse case final course?)
                    OutlinedButton(
                      onPressed: _busy
                          ? null
                          : () => _open((_) => course(_primary)),
                      child: const Text('Open course 26539'),
                    ),
                  OutlinedButton(
                    onPressed: _busy ? null : () => _run(_checkIdentity),
                    child: const Text('Check authenticated identity'),
                  ),
                  OutlinedButton(
                    onPressed: _busy ? null : () => _run(_rotate),
                    child: const Text(
                      'Rotate tokens and check old access token',
                    ),
                  ),
                  if (secondaryId == null)
                    OutlinedButton(
                      onPressed: _busy || !canLogin
                          ? null
                          : () => _login(_secondary, primaryId),
                      child: const Text('Sign in to a separate session'),
                    ),
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _run(() => _signOut(_primary, all: true)),
                    child: const Text('Sign out all sessions'),
                  ),
                ],
                if (secondaryId != null) ...[
                  Text('Separate session active for ID $secondaryId.'),
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _run(() => _signOut(_secondary)),
                    child: const Text('Sign out separate session'),
                  ),
                ],
                if (_busy)
                  const LinearProgressIndicator(
                    semanticsLabel: 'Checking local Accounts',
                  ),
                if (_notice case final notice?)
                  Semantics(liveRegion: true, child: Text(notice)),
                OutlinedButton(
                  onPressed:
                      snapshot.connectionState == ConnectionState.done &&
                          !snapshot.hasError
                      ? () => _open(
                          (context) => widget.openCatalogue(context, _primary),
                        )
                      : null,
                  child: const Text('Open local public catalogue'),
                ),
              ],
            ),
          );
        },
      );
    },
  );
}

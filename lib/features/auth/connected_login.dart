// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../accounts_contract/account_lifecycle.dart';
import '../accounts_contract/accounts_responses.dart';
import '../accounts_session/connected_learner.dart';
import '../accounts_session/fixture_session_controller.dart';
import '../../shared/rich_content.dart';
import '../../shared/jmc_logo.dart';
import '../../shared/jmc_theme.dart';
import 'auth_presentation.dart';

Future<void> openConnectedLogin(
  BuildContext context,
  ConnectedLearner learner,
) => Navigator.of(context).push<void>(connectedLoginRoute(learner));

MaterialPageRoute<void> connectedLoginRoute(ConnectedLearner learner) =>
    MaterialPageRoute<void>(
      builder: (context) {
        final form = _ConnectedLoginForm(learner);
        if (!learner.productionAccounts) return LoginPage.session(form: form);
        final theme = Theme.of(context);
        final dark = theme.brightness == Brightness.dark;
        final background = dark
            ? theme.scaffoldBackgroundColor
            : JmcColors.paleLemon;
        return Scaffold(
          backgroundColor: background,
          appBar: AppBar(
            backgroundColor: background,
            foregroundColor: theme.colorScheme.onSurface,
            toolbarHeight: 48,
            systemOverlayStyle: dark
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark,
          ),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
                  children: [form],
                ),
              ),
            ),
          ),
        );
      },
    );

class _ConnectedLoginForm extends StatefulWidget {
  const _ConnectedLoginForm(this.learner);
  final ConnectedLearner learner;

  @override
  State<_ConnectedLoginForm> createState() => _ConnectedLoginFormState();
}

class _ConnectedLoginFormState extends State<_ConnectedLoginForm> {
  late Future<BootstrapResponse?> _request;
  late final AppLifecycleListener _lifecycle;
  bool _bootstrapFailed = false;
  bool _authenticating = false;
  bool _observedRestoration = false;

  bool get _restorationBlocked =>
      widget.learner.session.restoring ||
      widget.learner.session.restorationPending ||
      widget.learner.session.presentation.status ==
          FixtureSessionStatus.signingOut;

  void _sessionChanged() {
    final session = widget.learner.session;
    if (session.restoring) _observedRestoration = true;
    if (!_observedRestoration || session.authorizationContext == null) return;
    _observedRestoration = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          session.authorizationContext != null &&
          ModalRoute.of(context)?.isCurrent == true)
        Navigator.of(context).pop();
    });
  }

  @override
  void initState() {
    super.initState();
    widget.learner.session.addListener(_sessionChanged);
    _observedRestoration = widget.learner.session.restoring;
    _request = widget.learner.bootstrapForLogin();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (_bootstrapFailed &&
            !_authenticating &&
            ModalRoute.of(context)?.isCurrent == true) {
          _retryBootstrap();
        }
      },
    );
  }

  @override
  void dispose() {
    widget.learner.session.removeListener(_sessionChanged);
    _lifecycle.dispose();
    super.dispose();
  }

  void _retryBootstrap() => setState(() {
    _bootstrapFailed = false;
    _request = widget.learner.bootstrap(retry: true);
  });

  bool _beginAttempt() {
    if (_authenticating || _restorationBlocked) return false;
    setState(() => _authenticating = true);
    return true;
  }

  void _finishAttempt() {
    if (mounted) setState(() => _authenticating = false);
  }

  void _openLifecycle(AccountLifecycle operation) {
    Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ConnectedLifecyclePage(
          learner: widget.learner,
          operation: operation,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.learner.session,
    builder: (context, _) => FutureBuilder<BootstrapResponse?>(
      future: _request,
      builder: (context, snapshot) {
        final pending = snapshot.connectionState != ConnectionState.done;
        final stable = widget.learner.productionAccounts;
        if (pending && !stable) {
          return const LinearProgressIndicator(
            semanticsLabel: 'Checking sign-in availability',
          );
        }
        final bootstrap = pending ? null : snapshot.data;
        _bootstrapFailed = !pending && bootstrap == null;
        final blocked = _authenticating || _restorationBlocked;
        final google = widget.learner.googleAvailable(bootstrap)
            ? widget.learner.googleAuthentication
            : null;
        final password =
            bootstrap?.features[AccountsFeature.emailLogin] == true;
        final learner = widget.learner;
        final recovery = learner.lifecycleAvailable(
          AccountLifecycle.passwordRecovery,
          bootstrap,
        );
        final verification =
            learner.account1 &&
            learner.lifecycleAvailable(
              AccountLifecycle.verificationResend,
              bootstrap,
            );
        final registrationUrl = bootstrap?.registrationUrl;
        final websiteRegistration =
            learner.productionAccounts &&
            bootstrap?.registrationMode == RegistrationMode.website &&
            registrationUrl ==
                'https://jmcstudyhub.com/student-registration-page/';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (stable) ...[
              const Center(child: JmcLightLogo(height: 66)),
              const SizedBox(height: 16),
              Text(
                'Welcome Back!',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 4),
              const Text(
                'Sign in to continue your learning journey.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
            ] else
              Text(
                'Welcome to JMC Study Hub',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            const SizedBox(height: 8),
            if (password || stable)
              SessionLoginForm(
                repository: learner.accounts,
                session: learner.session,
                instructions: 'Sign in to continue learning.',
                validateIdentifier: learner.validateIdentifier,
                openPreviewTerms: learner.openPreviewTerms,
                blocked: blocked,
                stableLayout: stable,
                optionsEnabled: password,
                checkingCapabilities: pending && !_restorationBlocked,
                beginAttempt: _beginAttempt,
                finishAttempt: _finishAttempt,
                onForgotPassword: recovery
                    ? () => _openLifecycle(AccountLifecycle.passwordRecovery)
                    : null,
              ),
            if (stable && learner.googleAuthentication != null) ...[
              const SizedBox(height: 12),
              const Row(
                children: [
                  Expanded(child: Divider()),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: Text('or continue with'),
                  ),
                  Expanded(child: Divider()),
                ],
              ),
              const SizedBox(height: 8),
              if (google != null)
                GoogleAuthForm(
                  authentication: google,
                  session: learner.session,
                  blocked: blocked,
                  beginAttempt: _beginAttempt,
                  finishAttempt: _finishAttempt,
                  fullWidth: true,
                )
              else
                GoogleAuthForm.button(onPressed: null, fullWidth: true),
            ],
            if (!stable && google != null) ...[
              if (password) ...[
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Expanded(child: Divider()),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        'or',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    const Expanded(child: Divider()),
                  ],
                ),
                const SizedBox(height: 8),
              ],
              GoogleAuthForm(
                authentication: google,
                session: widget.learner.session,
                blocked: blocked,
                beginAttempt: _beginAttempt,
                finishAttempt: _finishAttempt,
                onResendVerification: verification
                    ? () => _openLifecycle(AccountLifecycle.verificationResend)
                    : null,
              ),
            ],
            if (!pending && !password && google == null) ...[
              Text(
                bootstrap == null
                    ? 'Could not check sign-in availability. Check your connection and try again.'
                    : 'Sign-in is unavailable in this environment.',
              ),
              TextButton(
                onPressed: _retryBootstrap,
                child: const Text('Check again'),
              ),
            ],
            if (websiteRegistration || stable) ...[
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text("Don't have an account?"),
                  TextButton(
                    onPressed: blocked || !websiteRegistration
                        ? null
                        : () async {
                            try {
                              await openRichContentLink(
                                Uri.parse(registrationUrl!),
                              );
                            } on Exception {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Could not open registration.',
                                    ),
                                  ),
                                );
                              }
                            }
                          },
                    child: const Text(
                      'Create Account',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              Text(
                'Register on the website, verify your email, then return here to sign in.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (learner.lifecycleAvailable(
              AccountLifecycle.registration,
              bootstrap,
            )) ...[
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('New student?'),
                  TextButton(
                    onPressed: _authenticating
                        ? null
                        : () => _openLifecycle(AccountLifecycle.registration),
                    child: const Text('Create account'),
                  ),
                ],
              ),
            ],
            if (recovery && !password && !stable)
              TextButton(
                onPressed: _authenticating
                    ? null
                    : () => _openLifecycle(AccountLifecycle.passwordRecovery),
                child: const Text('Forgot password?'),
              ),
            if (verification)
              TextButton(
                onPressed: _authenticating
                    ? null
                    : () => _openLifecycle(AccountLifecycle.verificationResend),
                child: const Text('Resend verification email'),
              ),
            if (learner.session.restoring)
              const Text('Restoring your session…')
            else if (learner.session.restorationPending) ...[
              const Text('Your saved session could not be verified.'),
              TextButton(
                onPressed: () => learner.restoreSession(retry: true),
                child: const Text('Retry saved sign-in'),
              ),
              TextButton(
                onPressed: () => learner.session.signOut(),
                child: const Text('Clear saved sign-in and continue'),
              ),
            ],
          ],
        );
      },
    ),
  );
}

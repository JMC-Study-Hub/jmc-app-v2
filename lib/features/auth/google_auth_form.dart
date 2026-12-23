part of 'auth_presentation.dart';

class GoogleAuthForm extends StatefulWidget {
  const GoogleAuthForm({
    super.key,
    required this.authentication,
    required this.session,
    required this.blocked,
    required this.beginAttempt,
    required this.finishAttempt,
    this.onResendVerification,
    this.fullWidth = false,
  });

  final GoogleAuthentication authentication;
  final FixtureSessionController session;
  final bool blocked;
  final bool Function() beginAttempt;
  final VoidCallback finishAttempt;
  final VoidCallback? onResendVerification;
  final bool fullWidth;

  static Widget button({
    required VoidCallback? onPressed,
    bool fullWidth = false,
  }) {
    final artwork = Opacity(
      opacity: onPressed == null ? 0.55 : 1,
      child: Image.asset(
        'assets/brand/google-sign-in-light.png',
        semanticLabel: 'Sign in with Google',
        height: 40,
        fit: BoxFit.contain,
      ),
    );
    if (fullWidth)
      return TextButton(
        key: const ValueKey('google-sign-in'),
        style: TextButton.styleFrom(
          backgroundColor: Colors.transparent,
          minimumSize: const Size.fromHeight(48),
          padding: EdgeInsets.zero,
        ),
        onPressed: onPressed,
        child: artwork,
      );
    return Align(
      child: TextButton(
        key: const ValueKey('google-sign-in'),
        style: TextButton.styleFrom(
          padding: EdgeInsets.zero,
          minimumSize: const Size(48, 48),
        ),
        onPressed: onPressed,
        child: artwork,
      ),
    );
  }

  @override
  State<GoogleAuthForm> createState() => _GoogleAuthFormState();
}

class _GoogleAuthFormState extends State<GoogleAuthForm> {
  bool _busy = false;
  bool _awaitingDecision = false;
  bool _verificationPending = false;
  String? _notice;
  Timer? _retryAfter;

  VoidCallback? _invalidate;

  @override
  void didUpdateWidget(GoogleAuthForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session ||
        oldWidget.authentication != widget.authentication) {
      _invalidate?.call();
    }
  }

  @override
  void dispose() {
    _invalidate?.call();
    _retryAfter?.cancel();
    super.dispose();
  }

  Future<GoogleAuthOutcome> _prompt(
    GooglePrompt prompt,
    bool Function() current,
  ) async {
    if (prompt.remaining <= Duration.zero)
      return GoogleAuthStopped.continuationExpired;
    final session = widget.session;
    final nav = Navigator.of(context);
    final route = DialogRoute<GoogleFormInput>(
      context: context,
      builder: (_) => _GoogleConfirmation(prompt),
    );
    var expired = false;
    void dismiss() {
      scheduleMicrotask(() {
        if (nav.mounted && route.isActive) nav.removeRoute(route);
      });
    }

    void checkSession() {
      if (!current()) dismiss();
    }

    _invalidate = dismiss;
    session.addListener(checkSession);
    final timer = Timer(prompt.remaining, () {
      expired = true;
      dismiss();
    });
    setState(() => _awaitingDecision = true);
    GoogleFormInput? input;
    try {
      input = await nav.push(route);
    } finally {
      timer.cancel();
      _invalidate = null;
      session.removeListener(checkSession);
      if (mounted) setState(() => _awaitingDecision = false);
      if (input == null || !current()) unawaited(prompt.cancel());
    }
    if (prompt.afterRegistration &&
        (expired || input == null || prompt.remaining <= Duration.zero)) {
      return GoogleAuthStopped.registrationCompleted;
    }
    if (expired || prompt.remaining <= Duration.zero)
      return GoogleAuthStopped.continuationExpired;
    if (input == null || !current()) return GoogleAuthStopped.cancelled;
    return prompt.submit(input);
  }

  Future<void> _start() async {
    final session = widget.session;
    final revision = session.externalSignInRevision;
    if (_busy ||
        _retryAfter != null ||
        widget.blocked ||
        revision == null ||
        !widget.beginAttempt())
      return;
    final finish = widget.finishAttempt;
    final authentication = widget.authentication;
    bool isCurrent() =>
        mounted &&
        identical(session, widget.session) &&
        authentication == widget.authentication &&
        session.externalSignInRevision == revision;
    int? signedInScope;
    setState(() {
      _busy = true;
      _notice = null;
      _verificationPending = false;
    });
    try {
      var outcome = await requestGoogleOutcome(
        authentication,
        isCurrent: isCurrent,
        submit: authentication.exchange,
      );
      while (isCurrent()) {
        switch (outcome) {
          case GoogleSessionIssued(session: final pair):
            signedInScope = await session.completeVerifiedSignIn(
              pair,
              revision: revision,
            );
            if (signedInScope == null) {
              _notice = 'Sign-in could not be confirmed.';
            }
          case GooglePrompt():
            final completed = outcome.afterRegistration;
            outcome = await _prompt(outcome, isCurrent);
            if (completed && outcome == GoogleAuthStopped.continuationExpired) {
              outcome = GoogleAuthStopped.registrationCompleted;
            }
            if (!isCurrent() && outcome is GooglePrompt)
              unawaited(outcome.cancel());
            continue;
          case GoogleAuthStopped():
            _verificationPending =
                outcome == GoogleAuthStopped.verificationRequired;
            if (outcome == GoogleAuthStopped.rateLimited) {
              _retryAfter = Timer(const Duration(seconds: 300), () {
                setState(() {
                  _retryAfter = null;
                  _notice = null;
                });
              });
            }
            _notice = switch (outcome) {
              GoogleAuthStopped.legalUnavailable =>
                'The legal information is unavailable right now. Please try again later.',
              GoogleAuthStopped.continuationExpired =>
                'This sign-in has expired. Start a new sign-in to continue.',
              GoogleAuthStopped.registrationCompleted =>
                'Account created. Sign in with the same Google account when available. Do not register again.',
              GoogleAuthStopped.alreadyLinked =>
                'Account already linked. Sign in with Google again.',
              GoogleAuthStopped.registrationPending =>
                'Registration is in progress. Wait, then sign in with Google again.',
              GoogleAuthStopped.reviewRequired =>
                'Your account needs review. Contact support before trying again.',
              GoogleAuthStopped.linked => 'Google account linked.',
              GoogleAuthStopped.rateLimited =>
                'Too many requests. Wait five minutes before signing in again.',
              GoogleAuthStopped.unconfirmed =>
                'The result could not be confirmed. Check your account before starting a new sign-in. Do not repeat a submission.',
              GoogleAuthStopped.cancelled => 'Google sign-in was cancelled.',
              GoogleAuthStopped.interrupted =>
                'Google sign-in was interrupted. Tap Sign in with Google to start again.',
              GoogleAuthStopped.verificationRequired =>
                'Follow the account verification link in your Tutor email in a browser. Return to this app and sign in with the same Google account.',
              GoogleAuthStopped.conflict =>
                'This Google account could not be linked. Sign in to your existing JMC account for help.',
              GoogleAuthStopped.denied =>
                'Google sign-in was not approved for this account.',
              GoogleAuthStopped.challengeRejected =>
                'Google sign-in could not be verified. Start a new sign-in to try again.',
              GoogleAuthStopped.unavailable =>
                'Google sign-in is unavailable. Try again later.',
            };
          case null:
            break;
        }
        break;
      }
    } on Exception {
      _notice =
          'Google sign-in could not be confirmed. Check your connection and try again.';
    } finally {
      if (mounted) setState(() => _busy = false);
      finish();
    }
    if (signedInScope != null && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            session.accountScope == signedInScope &&
            ModalRoute.of(context)?.isCurrent == true) {
          Navigator.of(context).pop();
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<void>(
    canPop: !_busy,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_verificationPending) ...[
          Text(
            'Check your email',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          if (_notice case final notice?)
            _AuthNotice(
              message: notice,
              icon: Icons.mark_email_unread_outlined,
            ),
          if (widget.onResendVerification != null)
            TextButton(
              onPressed: _busy || widget.blocked
                  ? null
                  : widget.onResendVerification,
              child: const Text('Resend Google verification email'),
            ),
          const SizedBox(height: 12),
        ],
        GoogleAuthForm.button(
          onPressed: _busy || _retryAfter != null || widget.blocked
              ? null
              : _start,
          fullWidth: widget.fullWidth,
        ),
        if (_busy && !_awaitingDecision)
          const LinearProgressIndicator(
            semanticsLabel: 'Signing in with Google',
          ),
        if (!_verificationPending && _notice != null)
          _AuthNotice(message: _notice!),
      ],
    ),
  );
}

class _GoogleConfirmation extends StatefulWidget {
  const _GoogleConfirmation(this.prompt);
  final GooglePrompt prompt;

  @override
  State<_GoogleConfirmation> createState() => _GoogleConfirmationState();
}

class _GoogleConfirmationState extends State<_GoogleConfirmation> {
  late final _first = TextEditingController(text: widget.prompt.firstName);
  late final _last = TextEditingController(text: widget.prompt.lastName);
  final _password = TextEditingController();
  final _choices = <String, bool>{};
  final _recognizers = <Uri, TapGestureRecognizer>{};
  final _failedLinks = <Uri>{};
  bool _submitted = false;
  bool _opening = false;
  bool _visible = false;

  @override
  void dispose() {
    for (final recognizer in _recognizers.values) {
      recognizer.dispose();
    }
    _password.dispose();
    _first.dispose();
    _last.dispose();
    super.dispose();
  }

  Future<void> _open(Uri uri) async {
    if (_opening || _submitted) return;
    setState(() => _opening = true);
    var opened = false;
    try {
      opened =
          await MethodChannel(
                widget.prompt.production
                    ? 'jmc/public_links'
                    : 'jmc/local_legal',
              )
              .invokeMethod<bool>(
                widget.prompt.production ? 'openHttps' : 'openLegal',
                uri.toString(),
              )
              .timeout(const Duration(seconds: 5)) ==
          true;
    } on Exception {
      opened = false;
    } finally {
      if (mounted)
        setState(() {
          _opening = false;
          if (opened) {
            _failedLinks.remove(uri);
          } else {
            _failedLinks.add(uri);
            _choices.clear();
          }
        });
    }
  }

  Widget _notice(ConsentField field) {
    final theme = Theme.of(context);
    final runs = googleLegalNotice(
      field.html,
      production: widget.prompt.production,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!field.textOnly)
            Checkbox(
              key: ValueKey(field.name),
              semanticLabel: field.title,
              value: _choices[field.name] ?? false,
              onChanged: (value) =>
                  setState(() => _choices[field.name] = value == true),
            ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text.rich(
                TextSpan(
                  children: [
                    for (final run in runs)
                      if (run.destination case final uri?)
                        TextSpan(
                          text: run.text,
                          style: TextStyle(
                            color: theme.colorScheme.primary,
                            decoration: TextDecoration.underline,
                            fontWeight: FontWeight.w700,
                          ),
                          recognizer: _recognizers.putIfAbsent(
                            uri,
                            () =>
                                TapGestureRecognizer()
                                  ..onTap = () => unawaited(_open(uri)),
                          ),
                        )
                      else
                        TextSpan(text: run.text),
                    if (!field.textOnly && !field.required)
                      const TextSpan(text: ' (optional)'),
                  ],
                ),
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _confirm() {
    if (_submitted) return;
    _submitted = true;
    final value = GoogleFormInput(
      firstName: _first.text.trim(),
      lastName: _last.text.trim(),
      password: _password.text,
      choices: Map.unmodifiable(_choices),
    );
    _password.clear();
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final prompt = widget.prompt;
    final signup = prompt.operation == GoogleOperation.register;
    final link = prompt.operation == GoogleOperation.link;
    final theme = Theme.of(context);
    final fields = prompt.options.fields;
    final namesOk = validGoogleName(_first.text) && validGoogleName(_last.text);
    final tooLong = utf8.encode(_password.text).length > 4096;
    final ready =
        (!_opening && _failedLinks.isEmpty && !_submitted) &&
        (!signup || namesOk) &&
        (!link || (_password.text.isNotEmpty && !tooLong)) &&
        fields.every(
          (f) => f.textOnly || !f.required || _choices[f.name] == true,
        );
    final warning = switch (prompt.reason) {
      AccountsErrorCode.invalidCredentials =>
        'That password was incorrect. Enter it again to continue.',
      AccountsErrorCode.validationFailed =>
        'Check your name and confirm your details again.',
      AccountsErrorCode.consentRequired when signup || link =>
        'Review the current terms and confirm again.',
      _ => null,
    };
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      backgroundColor: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    backgroundColor: JmcColors.paleLemon,
                    foregroundColor: JmcColors.navy,
                    child: Icon(
                      signup
                          ? Icons.person_add_alt_1_outlined
                          : link
                          ? Icons.link
                          : Icons.fact_check_outlined,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'JMC Study Hub',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Text(
                signup
                    ? 'Create your student account'
                    : link
                    ? 'Link your JMC account'
                    : 'Review sign-in terms',
                style: theme.textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(
                signup
                    ? 'Confirm how your name should appear on your student profile.'
                    : link
                    ? 'Enter your JMC password to link this Google account and sign in.'
                    : 'Review these notices before signing in with Google.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
              if (prompt.verificationRequired)
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: Text(
                    'Check your email after registration to verify your account.',
                  ),
                ),
              if (warning != null) ...[
                const SizedBox(height: 14),
                Text(warning, style: TextStyle(color: theme.colorScheme.error)),
              ],
              if (signup) ...[
                const SizedBox(height: 24),
                _registrationNameField(
                  'First name',
                  controller: _first,
                  onChanged: (_) => setState(() {}),
                  errorText:
                      _first.text.isNotEmpty && !validGoogleName(_first.text)
                      ? 'Use plain text up to 100 UTF-8 bytes.'
                      : null,
                ),
                const SizedBox(height: 18),
                _registrationNameField(
                  'Last name',
                  controller: _last,
                  onChanged: (_) => setState(() {}),
                  errorText:
                      _last.text.isNotEmpty && !validGoogleName(_last.text)
                      ? 'Use plain text up to 100 UTF-8 bytes.'
                      : null,
                ),
              ],
              if (link) ...[
                const SizedBox(height: 22),
                TextField(
                  controller: _password,
                  obscureText: !_visible,
                  autocorrect: false,
                  enableSuggestions: false,
                  enableIMEPersonalizedLearning: false,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) {
                    if (ready) _confirm();
                  },
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'JMC password',
                    errorText: tooLong ? 'Password exceeds 4,096 bytes.' : null,
                    suffixIcon: _passwordVisibility(
                      visible: _visible,
                      label: 'JMC password',
                      onPressed: () => setState(() => _visible = !_visible),
                    ),
                  ),
                ),
              ],
              for (final field in fields) _notice(field),
              if (_failedLinks.isNotEmpty)
                const Text(
                  'This notice could not be opened. Try the link again before continuing.',
                ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: ready ? _confirm : null,
                child: Text(
                  signup
                      ? 'Create account'
                      : link
                      ? 'Link and sign in'
                      : 'Accept and continue',
                ),
              ),
              const SizedBox(height: 4),
              TextButton(
                onPressed: () {
                  if (_submitted) return;
                  _submitted = true;
                  _password.clear();
                  Navigator.of(context).pop();
                },
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

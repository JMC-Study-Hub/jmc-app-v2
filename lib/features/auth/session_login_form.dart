part of 'auth_presentation.dart';

class SessionLoginForm extends StatefulWidget {
  const SessionLoginForm({
    super.key,
    required this.repository,
    required this.session,
    this.validateIdentifier,
    this.openPreviewTerms,
    this.identifierLabel = 'Username or email',
    this.instructions = 'Use the account provided for this demonstration.',
    this.optionsUnavailable = 'Sign-in options are unavailable.',
    this.unconfirmedMessage = 'Sign-in could not be confirmed.',
    this.blocked = false,
    this.beginAttempt,
    this.finishAttempt,
    this.onForgotPassword,
    this.optionsEnabled = true,
    this.stableLayout = false,
    this.checkingCapabilities = false,
  });

  final AccountsRepository repository;
  final FixtureSessionController session;
  final String? Function(String)? validateIdentifier;
  final Future<bool> Function()? openPreviewTerms;
  final String identifierLabel;
  final String instructions;
  final String optionsUnavailable;
  final String unconfirmedMessage;
  final bool blocked;
  final bool Function()? beginAttempt;
  final VoidCallback? finishAttempt;
  final VoidCallback? onForgotPassword;
  final bool optionsEnabled;
  final bool stableLayout;
  final bool checkingCapabilities;

  @override
  State<SessionLoginForm> createState() => _SessionLoginFormState();
}

class _SessionLoginFormState extends State<SessionLoginForm> {
  final _identifier = TextEditingController();
  final _password = TextEditingController();
  final _choices = <String, bool>{};
  late Future<LoginOptions?> _options = _loadOptions();
  bool _busy = false;
  bool _showPassword = false;
  String? _notice;
  String? _identifierError;
  String? _passwordError;

  @override
  void didUpdateWidget(covariant SessionLoginForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.optionsEnabled != oldWidget.optionsEnabled)
      _options = _loadOptions();
    if (widget.blocked && !oldWidget.blocked) {
      _password.clear();
      _showPassword = false;
    }
  }

  void _retryOptions() {
    final request = _loadOptions();
    setState(() {
      _options = request;
    });
  }

  Future<LoginOptions?> _loadOptions() async {
    if (!widget.optionsEnabled) return null;
    try {
      final result = await widget.repository.send(
        AccountsEndpoints.loginOptions,
        const NoAccountsBody(),
      );
      if (result is! AccountsSuccess<LoginOptions>) return null;
      return widget.openPreviewTerms == null ||
              isPreviewLoginSchema(result.data)
          ? result.data
          : null;
    } on AccountsFixtureOffline {
      return null;
    }
  }

  Future<void> _submit(LoginOptions options) async {
    if (_busy || widget.blocked || !widget.optionsEnabled) return;
    final identifier = _identifier.text.trim();
    final identifierError = identifier.isEmpty
        ? 'Enter your username or email.'
        : utf8.encode(identifier).length > 254
        ? 'Use no more than 254 bytes.'
        : widget.validateIdentifier?.call(identifier);
    final passwordError = _password.text.isEmpty
        ? 'Enter your password.'
        : utf8.encode(_password.text).length > 4096
        ? 'Use no more than 4,096 bytes.'
        : null;
    setState(() {
      _identifierError = identifierError;
      _passwordError = passwordError;
      _notice = null;
    });
    if (identifierError != null || passwordError != null) {
      return;
    }
    final LoginRequest request;
    try {
      request = LoginRequest(
        identifier: identifier,
        password: _password.text,
        consent: options.fields.isEmpty
            ? null
            : ConsentSubmission(options: options, choices: _choices),
      );
    } on ArgumentError {
      setState(() => _notice = 'Accept the required terms to sign in.');
      return;
    }
    if (widget.beginAttempt?.call() == false) return;
    final finish = widget.finishAttempt;
    _password.clear();
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _showPassword = false;
      _notice = null;
    });
    try {
      await widget.session.login(request);
    } finally {
      finish?.call();
    }
    if (!mounted) return;
    setState(() => _busy = false);
    final state = widget.session.presentation;
    if (state.error == AccountsErrorCode.consentRequired) {
      setState(() {
        _identifier.text = identifier;
        _choices.clear();
        _notice = 'Review the updated terms and accept them again to sign in.';
        _options = _loadOptions();
      });
      return;
    }
    final scope = widget.session.accountScope;
    if (state.status == FixtureSessionStatus.authenticated && scope != null) {
      // Let the route rebuild with its busy pop guard released.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            widget.session.accountScope == scope &&
            ModalRoute.of(context)?.isCurrent == true) {
          Navigator.of(context).pop();
        }
      });
    } else {
      setState(
        () => _notice = switch (state.error) {
          AccountsErrorCode.invalidCredentials =>
            'Check your username and password. If you just registered, verify your email before signing in.',
          AccountsErrorCode.verificationRequired =>
            'Verify your email in your browser, then return here and sign in.',
          AccountsErrorCode.rateLimited =>
            'Too many sign-in attempts. Wait five minutes and try again.',
          _ => widget.unconfirmedMessage,
        },
      );
    }
  }

  Future<void> _openTerms() async {
    if (await widget.openPreviewTerms?.call() == false && mounted) {
      setState(
        () => _notice = 'The Terms of Service link could not be opened.',
      );
    }
  }

  @override
  void dispose() {
    _identifier.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope<void>(
    canPop: !_busy,
    child: FutureBuilder<LoginOptions?>(
      future: _options,
      builder: (context, snapshot) {
        final waiting = snapshot.connectionState != ConnectionState.done;
        final options = !waiting && widget.optionsEnabled
            ? snapshot.data
            : null;
        if (!widget.stableLayout && options == null) {
          return !waiting
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _AuthNotice(message: widget.optionsUnavailable),
                    TextButton(
                      onPressed: widget.blocked ? null : _retryOptions,
                      child: const Text('Check again'),
                    ),
                  ],
                )
              : const LinearProgressIndicator(
                  semanticsLabel: 'Loading login options',
                );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!widget.stableLayout) ...[
              Text(widget.instructions),
              const SizedBox(height: 16),
            ],
            TextField(
              controller: _identifier,
              enabled: !_busy && !widget.blocked,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              textInputAction: TextInputAction.next,
              onChanged: (_) {
                if (_identifierError != null)
                  setState(() => _identifierError = null);
              },
              decoration: InputDecoration(
                labelText: widget.identifierLabel,
                floatingLabelBehavior: widget.stableLayout
                    ? FloatingLabelBehavior.always
                    : null,
                filled: widget.stableLayout ? true : null,
                fillColor: widget.stableLayout
                    ? Theme.of(context).colorScheme.surface
                    : null,
                border: widget.stableLayout
                    ? OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      )
                    : null,
                errorText: _identifierError,
                prefixIcon: const Icon(Icons.person_outline),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              enabled: !_busy && !widget.blocked,
              obscureText: !_showPassword,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              textInputAction: TextInputAction.done,
              onSubmitted: options == null ? null : (_) => _submit(options),
              onChanged: (_) {
                if (_passwordError != null)
                  setState(() => _passwordError = null);
              },
              decoration: InputDecoration(
                labelText: 'Password',
                floatingLabelBehavior: widget.stableLayout
                    ? FloatingLabelBehavior.always
                    : null,
                filled: widget.stableLayout ? true : null,
                fillColor: widget.stableLayout
                    ? Theme.of(context).colorScheme.surface
                    : null,
                border: widget.stableLayout
                    ? OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      )
                    : null,
                errorText: _passwordError,
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: _passwordVisibility(
                  visible: _showPassword,
                  label: 'password',
                  onPressed: _busy || widget.blocked
                      ? null
                      : () => setState(() => _showPassword = !_showPassword),
                ),
              ),
            ),
            if (widget.stableLayout || widget.onForgotPassword != null)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: _busy || widget.blocked
                      ? null
                      : widget.onForgotPassword,
                  child: const Text('Forgot password?'),
                ),
              ),
            SizedBox(height: widget.stableLayout ? 4 : 12),
            for (final field in options?.fields ?? const <ConsentField>[])
              if (field.textOnly)
                Text(field.title)
              else
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(field.title),
                  subtitle: field.required ? const Text('Required') : null,
                  value: _choices[field.name] ?? false,
                  onChanged: _busy || widget.blocked
                      ? null
                      : (checked) => setState(() {
                          _choices[field.name] = checked ?? false;
                        }),
                ),
            if (widget.openPreviewTerms != null)
              for (final field in options?.fields ?? const <ConsentField>[])
                if (previewTerms(field) case final terms?) ...[
                  if (terms.text != terms.linkLabel && terms.text.isNotEmpty)
                    Text(terms.text),
                  TextButton(
                    onPressed: _busy || widget.blocked ? null : _openTerms,
                    child: Text(terms.linkLabel),
                  ),
                ],
            for (final field in options?.fields ?? const <ConsentField>[])
              if (widget.openPreviewTerms == null ||
                  previewTerms(field) == null)
                _ReviewAccountTerms(
                  field: field,
                  enabled: !_busy && !widget.blocked,
                  showAll: true,
                ),
            if (_busy)
              const LinearProgressIndicator(semanticsLabel: 'Signing in'),
            if (_notice case final notice?) _AuthNotice(message: notice),
            SizedBox(height: widget.stableLayout ? 4 : 12),
            FilledButton(
              onPressed: _busy || widget.blocked || options == null
                  ? null
                  : () => _submit(options),
              child: Text(_busy ? 'Signing in…' : 'Sign in'),
            ),
            if (widget.stableLayout)
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 36),
                child: Center(
                  child:
                      widget.checkingCapabilities ||
                          (widget.optionsEnabled && waiting)
                      ? Semantics(
                          liveRegion: true,
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox.square(
                                dimension: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                              SizedBox(width: 8),
                              Flexible(
                                child: Text('Checking sign-in requirements...'),
                              ),
                            ],
                          ),
                        )
                      : widget.optionsEnabled && options == null
                      ? TextButton(
                          onPressed: widget.blocked ? null : _retryOptions,
                          child: const Text('Retry sign-in options'),
                        )
                      : null,
                ),
              ),
          ],
        );
      },
    ),
  );
}

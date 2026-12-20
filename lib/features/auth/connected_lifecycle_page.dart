part of 'auth_presentation.dart';

class ConnectedLifecyclePage extends StatefulWidget {
  const ConnectedLifecyclePage({
    super.key,
    required this.learner,
    required this.operation,
  });

  final ConnectedLearner learner;
  final AccountLifecycle operation;

  @override
  State<ConnectedLifecyclePage> createState() => _ConnectedLifecyclePageState();
}

class _ConnectedLifecyclePageState extends State<ConnectedLifecyclePage> {
  bool get _registration => widget.operation == AccountLifecycle.registration;
  bool get _verificationResend =>
      widget.operation == AccountLifecycle.verificationResend;
  String get _title => _verificationPending || _verificationResend
      ? 'Email verification'
      : _registration
      ? 'Registration'
      : 'Password recovery';

  final _fields = <String, TextEditingController>{};
  final _form = GlobalKey<FormState>();
  final _consents = <String, bool>{};
  final _visiblePasswords = <String>{};
  final _serverErrors = <String, String>{};
  late Future<({bool available, RegistrationOptions? options})> _options =
      _load();
  bool _busy = false;
  bool _submitted = false;
  bool _verificationPending = false;
  bool _deliveryFailed = false;
  bool _uncertain = false;
  bool _incomplete = false;
  bool _canResend = false;
  int _resendSeconds = 0;
  Timer? _resendTimer;
  bool _sendingVerification = false;
  String? _recoveryUrl;
  String? _consentVersion;
  String? _notice;

  Future<({bool available, RegistrationOptions? options})> _load({
    bool retry = false,
  }) async {
    final learner = widget.learner;
    try {
      final bootstrap = await learner.bootstrap(retry: retry);
      if (!learner.lifecycleAvailable(widget.operation, bootstrap)) {
        return (available: false, options: null);
      }
      _canResend =
          learner.account1 &&
          learner.lifecycleAvailable(
            AccountLifecycle.verificationResend,
            bootstrap,
          );
      _recoveryUrl = bootstrap?.recoveryUrl;
      if (!_registration) return (available: true, options: null);
      final result = await learner.accounts.send(
        learner.account1
            ? AccountsEndpoints.account1RegistrationOptions
            : AccountsEndpoints.registrationOptions,
        const NoAccountsBody(),
      );
      if (result case AccountsSuccess<RegistrationOptions>(
        :final data,
      ) when data.nativeRegistration) {
        if (_consentVersion != null && _consentVersion != data.consentVersion) {
          _consents.clear();
        }
        _consentVersion = data.consentVersion;
        return (available: true, options: data);
      }
    } on AccountsFixtureOffline {
      // Keep the form closed until the options are verified.
    }
    return (available: false, options: null);
  }

  String _value(String name) => _fields[name]?.text ?? '';

  bool _validEmail(String email) =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email);

  String? _validateField(String label, String? input) {
    final value = input ?? '';
    switch (label) {
      case 'Email':
        final email = value.trim();
        if (!_validEmail(email) ||
            utf8.encode(email).length > (_registration ? 100 : 254)) {
          return 'Enter a valid email address.';
        }
        if (_registration &&
            widget.learner.account1 &&
            !ControlledAccountsRepository.isDisposableRegistrationEmail(
              email,
            )) {
          return 'Use the LocalWP lab format shown below.';
        }
        if (widget.learner.accounts
            case final ControlledAccountsRepository repository
            when _verificationResend &&
                !repository.isAllowedVerificationEmail(email)) {
          return 'Enter your approved LocalWP registration email.';
        }
      case 'Username':
        if (value.isEmpty) return 'This field is required.';
        if (value.trim() != value) return 'Remove leading or trailing spaces.';
        if (utf8.encode(value).length > 60) return 'Use no more than 60 bytes.';
      case 'Password':
        final bytes = utf8.encode(value).length;
        if (bytes < 8) return 'Use at least 8 bytes.';
        if (bytes > 4096) return 'Use no more than 4,096 bytes.';
        if (value.contains(String.fromCharCode(0)))
          return 'Remove the invalid character.';
      case 'Confirm password':
        if (value.isEmpty) return 'Confirm your password.';
        if (value != _value('Password')) return 'Passwords do not match.';
      case 'First name':
      case 'Last name':
        final name = value.trim();
        if (name.isEmpty) return 'Enter your ${label.toLowerCase()}.';
        if (utf8.encode(name).length > 100)
          return 'Use no more than 100 bytes.';
        if (widget.learner.account1 &&
            RegExp(r'[<>\x00-\x1F\x7F]|%[a-fA-F0-9]{2}').hasMatch(name)) {
          return 'Use a single line of plain text.';
        }
      default:
        if (value.trim().isEmpty) return 'This field is required.';
    }
    return null;
  }

  Future<void> _submit(RegistrationOptions? options) async {
    if (_busy || _submitted) return;
    if ((_registration && options == null) ||
        _form.currentState?.validate() != true)
      return;
    if (options?.fields.any(
          (field) =>
              field.required &&
              !field.textOnly &&
              _consents[field.name] != true,
        ) ==
        true) {
      setState(
        () =>
            _notice = 'Accept the required legal agreement before continuing.',
      );
      return;
    }
    final learner = widget.learner;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _visiblePasswords.clear();
      _notice = null;
      _serverErrors.clear();
    });
    try {
      if (_registration && options != null) {
        final email = _value('Email').trim();
        final deriveUsername = learner.account1 && !options.selectableUsername;
        final request = RegistrationRequest(
          firstName: _value('First name').trim(),
          lastName: _value('Last name').trim(),
          email: email,
          username: deriveUsername
              ? email.split('@').first
              : _value('Username'),
          deriveUsername: deriveUsername,
          password: _value('Password'),
          passwordConfirmation: _value('Confirm password'),
          consent: options.fields.isEmpty
              ? null
              : ConsentSubmission.registration(
                  options: options,
                  choices: _consents,
                ),
        );
        final result = await learner.session.register(request);
        if (!mounted) return;
        if (result case AccountsSuccess<RegistrationResponse>(:final data)) {
          _fields['Password']?.clear();
          _fields['Confirm password']?.clear();
          _submitted = true;
          _verificationPending =
              data.status == RegistrationStatus.verificationRequired;
          _deliveryFailed =
              data.verificationDelivery == VerificationDelivery.resendRequired;
          if (!_verificationPending)
            _notice = 'Account created. Return to Login to sign in.';
        } else if (result case AccountsApiFailure<RegistrationResponse>(
          code: AccountsErrorCode.consentRequired,
        )) {
          _options = _load(retry: true);
          _notice = 'Review the updated terms before submitting again.';
        } else if (result case AccountsApiFailure<RegistrationResponse>(
          code: AccountsErrorCode.validationFailed,
          :final fieldErrors,
        )) {
          _applyRegistrationErrors(fieldErrors);
          _notice = fieldErrors.isEmpty
              ? 'Check your registration details and try again.'
              : 'Correct the indicated fields and try again.';
        } else if (result case AccountsApiFailure<RegistrationResponse>(
          code: AccountsErrorCode.useWebsiteRegistration,
        )) {
          _submitted = true;
          _notice =
              'Registration is available through the JMC Study Hub website.';
        } else if (result is AccountsApiFailure<RegistrationResponse> &&
            (result.code == AccountsErrorCode.accountExists ||
                (result.status == 409 &&
                    result.wireCode == 'REGISTRATION_UNAVAILABLE'))) {
          _notice =
              'Registration is unavailable for these details. Check what you entered or return to sign in or recover access.';
        } else if (result case AccountsApiFailure<RegistrationResponse>(
          code: AccountsErrorCode.registrationIncomplete,
        )) {
          _submitted = true;
          _incomplete = true;
          _clearPasswords();
          _notice =
              'Your account was created, but setup is incomplete. Contact JMC support to complete registration.';
        } else if (result == null ||
            result is InvalidAccountsResponse<RegistrationResponse> ||
            result.status >= 500 ||
            (result is AccountsApiFailure<RegistrationResponse> &&
                result.code == AccountsErrorCode.registrationUncertain)) {
          _submitted = true;
          _uncertain = true;
          _clearPasswords();
          _notice =
              'Registration could not be confirmed. Check your email and try signing in. Contact JMC support if you cannot access your account.';
        } else {
          _notice = switch (result) {
            AccountsApiFailure<RegistrationResponse>(
              code: AccountsErrorCode.invalidRequest,
              message: 'Check names.',
            ) =>
              'Check your first and last names. Use plain text and at most 100 bytes per name.',
            AccountsApiFailure<RegistrationResponse>(
              code: AccountsErrorCode.invalidRequest,
            ) =>
              'Check your email, names and password against the requirements, then try again.',
            _ => _failure(result),
          };
        }
      } else if (!_registration) {
        final field = learner.emailOnlyRecovery ? 'Email' : 'Username or email';
        final identifier = _value(field).trim();
        final result = await learner.accounts.send(
          AccountsEndpoints.passwordForgot,
          PasswordRecoveryRequest(
            identifier: identifier,
            emailOnly: learner.emailOnlyRecovery,
          ),
        );
        if (!mounted) return;
        if (result is AccountsSuccess<RecoveryResponse>) {
          _fields[field]?.clear();
          _submitted = true;
          _notice =
              'If the account is eligible, follow the official password reset link when it becomes available.';
        } else {
          _notice = _failure(result);
        }
      }
    } on ArgumentError {
      _notice = _registration
          ? 'Check the approved registration details, password confirmation and required terms.'
          : 'Check the approved account identifier and required fields.';
    } on AccountsFixtureOffline {
      _notice = _registration
          ? 'Registration could not be confirmed. Check your email and try signing in. Contact JMC support if you cannot access your account.'
          : 'The reset request could not be confirmed. Check your email before trying again.';
      _submitted = true;
      _uncertain = _registration;
      _clearPasswords();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _clearPasswords() {
    _fields['Password']?.clear();
    _fields['Confirm password']?.clear();
  }

  void _applyRegistrationErrors(Map<String, String> errors) {
    const labels = {
      'first_name': 'First name',
      'last_name': 'Last name',
      'email': 'Email',
      'username': 'Username',
      'password': 'Password',
      'password_confirmation': 'Confirm password',
    };
    for (final entry in errors.entries) {
      final label = labels[entry.key];
      if (label == null) continue;
      _serverErrors[label] = switch (entry.value) {
        'INVALID_NAME' => 'Enter a plain-text name, up to 100 bytes.',
        'INVALID_EMAIL' => 'Enter a valid email address, up to 100 bytes.',
        'LOCAL_TEST_EMAIL_REQUIRED' => 'Use the LocalWP lab email format.',
        'INVALID_USERNAME' =>
          'Enter a valid WordPress username, up to 60 bytes, without leading or trailing spaces.',
        'INVALID_PASSWORD_LENGTH' =>
          'Use 8–4,096 bytes and remove invalid characters.',
        'PASSWORD_MISMATCH' => 'Passwords do not match.',
        _ => 'Check this field.',
      };
    }
  }

  void _startResendCooldown(int seconds) {
    _resendTimer?.cancel();
    _resendSeconds = seconds;
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() => _resendSeconds--);
      if (_resendSeconds <= 0) timer.cancel();
    });
  }

  Future<void> _resend() async {
    if (_busy || !_canResend || _resendSeconds > 0) return;
    if (_verificationResend && _form.currentState?.validate() != true) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _sendingVerification = true;
      _notice = null;
    });
    try {
      final config = await widget.learner.bootstrap(retry: true);
      if (!mounted) return;
      if (!widget.learner.lifecycleAvailable(
        AccountLifecycle.verificationResend,
        config,
      )) {
        _notice = 'Verification resend is currently unavailable.';
        return;
      }
      final result = await widget.learner.accounts.send(
        AccountsEndpoints.accountVerificationResend,
        AccountVerificationRequest(_value('Email').trim()),
      );
      if (!mounted) return;
      _startResendCooldown(result.status == 429 ? 300 : 120);
      _notice = result is AccountsSuccess<RecoveryResponse>
          ? 'If eligible, your verification request was accepted. Check your inbox and use the latest verification link.'
          : _failure(result);
    } on AccountsFixtureOffline {
      if (mounted) {
        _startResendCooldown(120);
        _notice =
            'The resend request could not be confirmed. Check your email before trying again.';
      }
    } on ArgumentError {
      if (mounted) _notice = 'Verification resend is currently unavailable.';
    } finally {
      if (mounted)
        setState(() {
          _busy = false;
          _sendingVerification = false;
        });
    }
  }

  String _failure(AccountsResult<Object?> result) => switch (result.status) {
    429 => 'Too many requests. Wait five minutes and try again.',
    503 => 'This account action is currently unavailable.',
    _ => 'The account action could not be completed.',
  };

  Widget _field(String label, {bool secret = false}) {
    void changed(String _) {
      if (_serverErrors.containsKey(label)) {
        setState(() => _serverErrors.remove(label));
      }
    }

    if (label == 'First name' || label == 'Last name') {
      return _registrationNameField(
        label,
        controller: _fields.putIfAbsent(label, TextEditingController.new),
        enabled: !_busy,
        validator: (value) => _validateField(label, value),
        errorText: _serverErrors[label],
        onChanged: changed,
      );
    }
    return TextFormField(
      controller: _fields.putIfAbsent(label, TextEditingController.new),
      enabled: !_busy,
      obscureText: secret && !_visiblePasswords.contains(label),
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      keyboardType: label == 'Email' ? TextInputType.emailAddress : null,
      textInputAction: !_registration || label == 'Confirm password'
          ? TextInputAction.done
          : TextInputAction.next,
      validator: (value) => _validateField(label, value),
      forceErrorText: _serverErrors[label],
      onChanged: changed,
      onFieldSubmitted: _registration
          ? null
          : (_) => _verificationResend ? _resend() : _submit(null),
      decoration: InputDecoration(
        labelText: label,
        helperText: switch (label) {
          'Password' =>
            '8–4,096 bytes. Some characters use more than one byte.',
          'Email' when _registration && widget.learner.account1 =>
            'LocalWP only: jmc_account_lab_ followed by 12 lowercase hexadecimal characters, then @example.invalid.',
          'Username' when widget.learner.account1 =>
            'Choose a username for signing in. Up to 60 bytes.',
          _ => null,
        },
        helperMaxLines: 3,
        suffixIcon: secret
            ? _passwordVisibility(
                visible: _visiblePasswords.contains(label),
                label: label == 'Confirm password'
                    ? 'password confirmation'
                    : 'password',
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        if (!_visiblePasswords.remove(label))
                          _visiblePasswords.add(label);
                      }),
              )
            : null,
      ),
    );
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _options,
    builder: (context, snapshot) => PopScope<void>(
      canPop: !_busy,
      child: _AuthPage(
        key: ValueKey(_submitted),
        title: _title,
        branded: true,
        children: [
          if (_verificationPending)
            Semantics(
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Align(
                    child: CircleAvatar(
                      radius: 36,
                      backgroundColor: JmcColors.yellow,
                      foregroundColor: JmcColors.navy,
                      child: Icon(Icons.mark_email_unread_outlined, size: 36),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Semantics(
                    header: true,
                    child: Text(
                      'Check your email',
                      style: Theme.of(context).textTheme.headlineMedium,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Your account has been created. Verification is required before you can sign in.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 8,
                        children: [
                          const Text('Registered email'),
                          Text(
                            _value('Email').trim(),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          if (_value('Username').isNotEmpty) ...[
                            const Divider(),
                            const Text('Your username'),
                            Text(
                              _value('Username'),
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    '1. Open the verification email from JMC Study Hub. Check your spam folder if needed.',
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    '2. Follow the latest verification link in your browser.',
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    '3. Return to this app and sign in with your username or email and password.',
                  ),
                  if (_deliveryFailed) ...[
                    const SizedBox(height: 16),
                    const _AuthNotice(
                      message:
                          'Your account was created, but email delivery could not be confirmed. Request another verification email.',
                    ),
                  ],
                ],
              ),
            ),
          if (!_submitted && !_verificationResend) ...[
            Text(
              _registration
                  ? 'Create your student account'
                  : 'Reset your password',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            Text(
              _registration
                  ? 'Enter your details to get started with JMC Study Hub.'
                  : 'Enter your account email to receive a password reset link.',
            ),
          ],
          if (_verificationResend && !_submitted) ...[
            Text(
              'Request a verification email',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const Text(
              'Enter the email you registered with. If eligible, you can use the latest link to verify your account, then return to the app to sign in.',
            ),
          ],
          if (_uncertain) ...[
            Text(
              'Check your account',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            Text(_value('Email').trim()),
          ],
          if (!_verificationPending && _notice != null)
            _AuthNotice(message: _notice!),
          if (snapshot.connectionState != ConnectionState.done || _busy)
            LinearProgressIndicator(
              semanticsLabel: _busy
                  ? _sendingVerification
                        ? 'Sending verification request'
                        : 'Submitting account details'
                  : 'Checking account options',
            ),
          if (_submitted && !_incomplete)
            FilledButton(
              onPressed: _busy
                  ? null
                  : () => Navigator.of(context).pop(_registration),
              child: const Text('Back to sign in'),
            ),
          if (_submitted && _incomplete)
            FilledButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Close'),
            ),
          if ((_verificationPending || _uncertain) && _canResend)
            TextButton(
              onPressed: _busy || _resendSeconds > 0 ? null : _resend,
              child: Text(_resendLabel),
            ),
          if (_verificationPending && _notice != null)
            _AuthNotice(message: _notice!),
          if (!_registration &&
              !_verificationResend &&
              widget.learner.account1 &&
              _recoveryUrl != null)
            TextButton(
              onPressed: () async {
                final url = Uri.tryParse(_recoveryUrl!);
                if (url == null ||
                    url.scheme != 'https' ||
                    url.host != 'jmc-dev.local' ||
                    url.userInfo.isNotEmpty ||
                    url.port != 443 ||
                    url.hasFragment ||
                    url.queryParameters.keys.any((key) => key != 'action'))
                  return;
                try {
                  final opened = await const MethodChannel(
                    'jmc/local_legal',
                  ).invokeMethod<bool>('openLegal', url.toString());
                  if (mounted && opened != true)
                    setState(
                      () => _notice =
                          'Open the official recovery link in your browser.',
                    );
                } on PlatformException {
                  if (mounted)
                    setState(
                      () => _notice =
                          'Open the official recovery link in your browser.',
                    );
                }
              },
              child: const Text('Open browser recovery'),
            ),
          if (snapshot.connectionState == ConnectionState.done && !_submitted)
            if (snapshot.data?.available != true) ...[
              const Text('This account action is currently unavailable.'),
              TextButton(
                onPressed: () => setState(() => _options = _load(retry: true)),
                child: const Text('Check again'),
              ),
            ] else
              Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    if (_registration)
                      for (final label in [
                        'First name',
                        'Last name',
                        'Email',
                        if (!widget.learner.account1 ||
                            snapshot.data!.options!.selectableUsername)
                          'Username',
                      ])
                        _field(label)
                    else
                      _field(
                        widget.learner.emailOnlyRecovery ? 'Email' : 'Username or email',
                      ),
                    if (_registration) ...[
                      _field('Password', secret: true),
                      _field('Confirm password', secret: true),
                      ..._consentWidgets(
                        snapshot.data!.options!.fields,
                        _consents,
                        _busy
                            ? null
                            : (name, value) =>
                                  setState(() => _consents[name] = value),
                        showDetails: true,
                      ),
                      for (final field in snapshot.data!.options!.fields)
                        _ReviewAccountTerms(
                          field: field,
                          enabled: !_busy,
                          openPreviewTerms: widget.learner.openPreviewTerms,
                        ),
                    ],
                    FilledButton(
                      onPressed:
                          _busy || (_verificationResend && _resendSeconds > 0)
                          ? null
                          : () => _verificationResend
                                ? _resend()
                                : _submit(snapshot.data?.options),
                      child: Text(
                        _verificationResend
                            ? _resendLabel
                            : _registration
                            ? (_busy ? 'Creating account…' : 'Create account')
                            : widget.learner.emailOnlyRecovery
                            ? 'Send reset link'
                            : _title,
                      ),
                    ),
                    if (_verificationResend)
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => Navigator.of(context).pop(true),
                        child: const Text('Back to sign in'),
                      ),
                  ],
                ),
              ),
        ],
      ),
    ),
  );

  String get _resendLabel => _sendingVerification
      ? 'Sending verification…'
      : _resendSeconds > 0
      ? 'Resend in ${_resendSeconds ~/ 60}:${(_resendSeconds % 60).toString().padLeft(2, '0')}'
      : 'Resend verification';
}

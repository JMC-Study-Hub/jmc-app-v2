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
  String get _title => _registration ? 'Registration' : 'Password recovery';

  final _fields = <String, TextEditingController>{};
  final _consents = <String, bool>{};
  late Future<({bool available, RegistrationOptions? options})> _options =
      _load();
  bool _busy = false;
  bool _submitted = false;
  String? _notice;

  Future<({bool available, RegistrationOptions? options})> _load() async {
    final learner = widget.learner;
    try {
      final bootstrap = await learner.bootstrap();
      if (!learner.lifecycleAvailable(widget.operation, bootstrap)) {
        return (available: false, options: null);
      }
      if (!_registration) return (available: true, options: null);
      final result = await learner.accounts.send(
        AccountsEndpoints.registrationOptions,
        const NoAccountsBody(),
      );
      if (result case AccountsSuccess<RegistrationOptions>(
        :final data,
      ) when data.nativeRegistration) {
        return (available: true, options: data);
      }
    } on AccountsFixtureOffline {
      // Keep the form closed until the options are verified.
    }
    return (available: false, options: null);
  }

  String _value(String name) => _fields[name]?.text ?? '';

  Future<void> _submit(RegistrationOptions? options) async {
    if (_busy || _submitted) return;
    final learner = widget.learner;
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      if (_registration && options != null) {
        final email = _value('Email').trim();
        if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
          throw ArgumentError('Invalid registration email.');
        }
        final request = RegistrationRequest(
          firstName: _value('First name').trim(),
          lastName: _value('Last name').trim(),
          email: email,
          username: _value('Username').trim(),
          password: _value('Password'),
          passwordConfirmation: _value('Confirm password'),
          consent: options.fields.isEmpty
              ? null
              : ConsentSubmission.registration(
                  options: options,
                  choices: _consents,
                ),
        );
        _fields['Password']?.clear();
        _fields['Confirm password']?.clear();
        final result = await learner.session.register(request);
        if (!mounted) return;
        if (result case AccountsSuccess<RegistrationResponse>(:final data)) {
          _submitted = true;
          _notice = data.status == RegistrationStatus.verificationRequired
              ? 'Verification is required. Follow the official Tutor verification link, then return to Login.'
              : 'Account created. Return to Login to sign in.';
        } else if (result case AccountsApiFailure<RegistrationResponse>(
          code: AccountsErrorCode.consentRequired,
        )) {
          _consents.clear();
          _options = _load();
          _notice = 'Review the updated terms before submitting again.';
        } else if (result is AccountsApiFailure<RegistrationResponse> &&
            (result.code == AccountsErrorCode.accountExists ||
                (result.status == 409 &&
                    result.wireCode == 'REGISTRATION_UNAVAILABLE'))) {
          _submitted = true;
          _notice =
              'Registration is unavailable for these details. If you already have an account, return to Login.';
        } else if (result == null ||
            result is InvalidAccountsResponse<RegistrationResponse> ||
            (result.status >= 500 && result.status != 503) ||
            (result is AccountsApiFailure<RegistrationResponse> &&
                result.code == AccountsErrorCode.verificationDeliveryFailed)) {
          _submitted = true;
          _notice =
              'Registration could not be confirmed. Check its status before submitting again.';
        } else {
          _notice = _failure(result);
        }
      } else if (!_registration) {
        final identifier = _value('Username or email').trim();
        final result = await learner.accounts.send(
          AccountsEndpoints.passwordForgot,
          PasswordRecoveryRequest(identifier: identifier),
        );
        if (!mounted) return;
        if (result is AccountsSuccess<RecoveryResponse>) {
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
      _notice =
          'The request could not be confirmed. Check its status before submitting again.';
      _submitted = true;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _failure(AccountsResult<Object?> result) => switch (result.status) {
    429 => 'Too many requests. Try again later.',
    503 => 'This account action is currently unavailable.',
    _ => 'The account action could not be completed.',
  };

  Widget _field(String label, {bool secret = false}) => TextField(
    controller: _fields.putIfAbsent(label, TextEditingController.new),
    enabled: !_busy,
    obscureText: secret,
    autocorrect: false,
    enableSuggestions: false,
    enableIMEPersonalizedLearning: false,
    decoration: InputDecoration(labelText: label),
  );

  @override
  void dispose() {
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
        title: _title,
        children: [
          if (_notice case final notice?)
            Semantics(liveRegion: true, child: Text(notice)),
          if (snapshot.connectionState != ConnectionState.done || _busy)
            const LinearProgressIndicator(),
          if (snapshot.connectionState == ConnectionState.done && !_submitted)
            if (snapshot.data?.available != true)
              const Text('This account action is currently unavailable.')
            else ...[
              if (_registration)
                for (final label in [
                  'First name',
                  'Last name',
                  'Email',
                  'Username',
                ])
                  _field(label)
              else
                _field('Username or email'),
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
              ],
              FilledButton(
                onPressed: _busy ? null : () => _submit(snapshot.data?.options),
                child: Text(_registration ? 'Create account' : _title),
              ),
            ],
        ],
      ),
    ),
  );
}

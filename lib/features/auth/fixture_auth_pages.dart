part of 'auth_presentation.dart';

enum AuthFixtureScenario {
  demo,
  websiteRegistration,
  deliveryUncertain,
  rateLimited,
  dependencyUnavailable,
  malformedResponse,
  offline,
  recoveryWebsite,
  googleLinkRequired,
  googleEmailMismatch,
  googleInvalidProof,
  googleLinkConflict,
  sessionRevoked,
  logoutUnavailable;

  static AuthFixtureScenario? fromEnvironment() {
    const selection = String.fromEnvironment('AUTH_FIXTURE_SCENARIO');
    return values.where((scenario) => scenario.name == selection).firstOrNull;
  }
}

/// Owned by the fixture navigation shell and shared by the three auth routes.
final class FixtureAuthFlow {
  factory FixtureAuthFlow(AuthFixtureScenario scenario) {
    DateTime clock() => DateTime.now().toUtc();
    return FixtureAuthFlow.withRepository(
      FixtureAccountsRepository(
        clock: clock,
        nativeRegistration: scenario != AuthFixtureScenario.websiteRegistration,
        verificationDeliveryFails:
            scenario == AuthFixtureScenario.deliveryUncertain,
        loginConsentVersion: 'fixture-consent-version',
        registrationConsentVersion: 'fixture-consent-version',
        googleEnabled: scenario != AuthFixtureScenario.dependencyUnavailable,
        googleIdentity: switch (scenario) {
          AuthFixtureScenario.googleLinkRequired =>
            FixtureGoogleIdentity.unlinked,
          AuthFixtureScenario.googleEmailMismatch =>
            FixtureGoogleIdentity.emailMismatch,
          AuthFixtureScenario.googleLinkConflict =>
            FixtureGoogleIdentity.linkConflict,
          _ => FixtureGoogleIdentity.linked,
        },
        faults: switch (scenario) {
          AuthFixtureScenario.rateLimited => {
            AccountsEndpoints.login: const AccountsFixtureFault.jmc(
              AccountsErrorCode.rateLimited,
            ),
            AccountsEndpoints.passwordForgot: const AccountsFixtureFault.jmc(
              AccountsErrorCode.rateLimited,
            ),
          },
          AuthFixtureScenario.dependencyUnavailable => {
            AccountsEndpoints.login:
                const AccountsFixtureFault.wordpressDependency(),
            AccountsEndpoints.passwordForgot:
                const AccountsFixtureFault.wordpressDependency(),
          },
          AuthFixtureScenario.malformedResponse => {
            AccountsEndpoints.login: const AccountsFixtureFault.malformed(),
          },
          AuthFixtureScenario.offline => {
            AccountsEndpoints.login: const AccountsFixtureFault.offline(),
          },
          AuthFixtureScenario.recoveryWebsite => {
            AccountsEndpoints.passwordForgot: const AccountsFixtureFault.jmc(
              AccountsErrorCode.recoveryWebsiteRequired,
            ),
          },
          AuthFixtureScenario.googleInvalidProof => {
            AccountsEndpoints.googleLogin: const AccountsFixtureFault.jmc(
              AccountsErrorCode.googleProofInvalid,
            ),
          },
          AuthFixtureScenario.sessionRevoked => {
            AccountsEndpoints.profile: const AccountsFixtureFault.jmc(
              AccountsErrorCode.sessionRevoked,
            ),
          },
          AuthFixtureScenario.logoutUnavailable => {
            AccountsEndpoints.logout: const AccountsFixtureFault.offline(),
            AccountsEndpoints.logoutAll: const AccountsFixtureFault.offline(),
          },
          _ => const {},
        },
      ),
      clock: clock,
    );
  }

  FixtureAuthFlow.withRepository(
    this._repository, {
    required DateTime Function() clock,
  }) : _session = FixtureSessionController(
         repository: _repository,
         clock: clock,
       );

  final AccountsRepository _repository;
  final FixtureSessionController _session;
  FixtureSessionController get session => _session;

  void dispose() => _session.dispose();
}

const _simulationDisclosure = 'Development simulation. Use sample values only.';
const _sampleIdentifier = 'student@example.invalid';
const _samplePassword = 'fixture-only-password';
const _sampleProof = 'fixture-google-proof-not-a-jwt';
const _unmatchedIdentifier = 'unmatched@example.invalid';
const _noBody = NoAccountsBody();

String _fixtureError(AccountsErrorCode? code) => switch (code) {
  AccountsErrorCode.invalidCredentials =>
    'The sample sign-in details were rejected.',
  AccountsErrorCode.consentRequired =>
    'Review the current terms and accept them again.',
  AccountsErrorCode.rateLimited =>
    'Too many simulated attempts. Try again later.',
  AccountsErrorCode.dependencyUnavailable =>
    'This simulation is temporarily unavailable.',
  AccountsErrorCode.useWebsiteRegistration =>
    'Registration uses the JMC Study Hub website. The website link is inactive here.',
  AccountsErrorCode.recoveryWebsiteRequired =>
    'Recovery uses the JMC Study Hub website. The website link is inactive here.',
  AccountsErrorCode.accountExists => 'The sample account already exists.',
  AccountsErrorCode.validationFailed =>
    'Review the sample values and try again.',
  AccountsErrorCode.verificationDeliveryFailed =>
    'The simulated registration outcome is uncertain. Avoid submitting it again. No email was sent.',
  AccountsErrorCode.googleLinkRequired =>
    'This sample Google account needs to be linked from an existing account.',
  AccountsErrorCode.googleEmailMismatch =>
    'The sample Google and account emails do not match.',
  AccountsErrorCode.googleProofInvalid =>
    'The simulated Google proof was rejected.',
  AccountsErrorCode.googleLinkConflict =>
    'The sample Google account is already linked elsewhere.',
  AccountsErrorCode.authRequired =>
    'Use a signed-in sample account to continue.',
  _ => 'The simulated response is unavailable or could not be verified.',
};

String _resultError(AccountsResult<Object?>? result) =>
    _fixtureError(result is AccountsApiFailure<Object?> ? result.code : null);

abstract class _FixturePageState<T extends StatefulWidget> extends State<T> {
  bool busy = false;
  String? notice;

  Future<void> runFixture(Future<void> Function() operation) async {
    if (busy || !mounted) return;
    setState(() {
      busy = true;
      notice = null;
    });
    try {
      await operation();
    } on AccountsFixtureOffline {
      notice = _fixtureError(null);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Iterable<Widget> get feedback sync* {
    if (busy) {
      yield const LinearProgressIndicator(
        semanticsLabel: 'Simulation in progress',
      );
    }
    final message = notice;
    if (message != null)
      yield Semantics(liveRegion: true, child: Text(message));
  }
}

class _FixtureLogin extends StatefulWidget {
  const _FixtureLogin({required this.fixture, this.onContinue});
  final FixtureAuthFlow fixture;
  final VoidCallback? onContinue;

  @override
  State<_FixtureLogin> createState() => _FixtureLoginState();
}

class _FixtureLoginState extends _FixturePageState<_FixtureLogin> {
  LoginOptions? _options;
  final _choices = <String, bool>{};
  bool _useUnmatched = false;
  bool _useUpdatedPassword = false;
  bool _leftRoute = false;
  bool _ownsPendingLogin = false;

  FixtureSessionController get _session => widget.fixture._session;
  String get _selectedPassword =>
      _useUpdatedPassword ? 'new-fixture-only-password' : _samplePassword;

  @override
  void initState() {
    super.initState();
    unawaited(runFixture(_loadOptions));
  }

  Future<void> _loadOptions() async {
    _options = null;
    _choices.clear();
    final result = await widget.fixture._repository.send(
      AccountsEndpoints.loginOptions,
      _noBody,
    );
    if (result is AccountsSuccess<LoginOptions>) {
      _options = result.data;
    } else {
      notice = _resultError(result);
    }
  }

  Future<void> _signIn({required bool google}) => runFixture(() async {
    final options = _options;
    if (options == null) return;
    if (!_hasConsent(options.fields, _choices)) {
      notice = 'Accept the required terms to continue.';
      return;
    }
    final consent = options.fields.isEmpty
        ? null
        : ConsentSubmission(options: options, choices: _choices);
    if (google) {
      final challenge = await _challenge();
      if (challenge == null || _leftRoute || !mounted) return;
      await _authenticate(
        () => _session.googleLogin(
          GoogleLoginRequest(
            idToken: _sampleProof,
            nonce: challenge.nonce,
            consent: consent,
          ),
        ),
      );
    } else {
      await _authenticate(
        () => _session.login(
          LoginRequest(
            identifier: _useUnmatched
                ? _unmatchedIdentifier
                : _sampleIdentifier,
            password: _selectedPassword,
            consent: consent,
          ),
        ),
      );
    }
  });

  Future<void> _authenticate(Future<void> Function() operation) async {
    _ownsPendingLogin = true;
    try {
      await operation();
    } finally {
      _ownsPendingLogin = false;
    }
    if (!mounted || _leftRoute) return;
    final state = _session.presentation;
    if (state.status == FixtureSessionStatus.authenticated) return;

    if (state.error == AccountsErrorCode.consentRequired) {
      await _loadOptions();
      notice ??= _fixtureError(state.error);
    } else {
      notice = _fixtureError(state.error);
    }
  }

  Future<GoogleChallenge?> _challenge() async {
    final result = await widget.fixture._repository.send(
      AccountsEndpoints.googleChallenge,
      _noBody,
    );
    if (result is AccountsSuccess<GoogleChallenge>) return result.data;
    notice = _resultError(result);
    return null;
  }

  Future<void> _linkGoogle() => runFixture(() async {
    final challenge = await _challenge();
    if (challenge == null || _leftRoute || !mounted) return;
    final result = await _session.linkGoogle(
      GoogleLinkRequest(
        idToken: _sampleProof,
        nonce: challenge.nonce,
        password: _selectedPassword,
      ),
    );
    notice = result is AccountsSuccess<GoogleLinkResponse>
        ? 'Sample Google account linked in this simulation.'
        : _resultError(result);
  });

  @override
  Widget build(BuildContext context) => PopScope<void>(
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) return;
      _leftRoute = true;
      if (_ownsPendingLogin &&
          _session.presentation.status == FixtureSessionStatus.authenticating) {
        unawaited(_session.signOut());
      }
    },
    child: ListenableBuilder(
      listenable: _session,
      builder: (context, _) {
        final state = _session.presentation;
        final options = _options;
        return _AuthPage(
          title: 'Login',
          children: [
            const Text(_simulationDisclosure),
            _SampleIdentifier(
              unmatched: _useUnmatched,
              onChanged: busy
                  ? null
                  : (value) => setState(() => _useUnmatched = value),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => setState(
                      () => _useUpdatedPassword = !_useUpdatedPassword,
                    ),
              child: Text(
                _useUpdatedPassword
                    ? 'Use original sample password'
                    : 'Use updated sample password',
              ),
            ),
            if (options != null)
              ..._consentWidgets(
                options.fields,
                _choices,
                busy
                    ? null
                    : (name, accepted) =>
                          setState(() => _choices[name] = accepted),
              ),
            ...feedback,
            if (state.status == FixtureSessionStatus.authenticated &&
                state.identity != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  'Simulated sign-in complete for ${state.identity!.displayName}. Course access still requires enrolment.',
                ),
              ),
            if (options == null && !busy)
              TextButton(
                onPressed: () => runFixture(_loadOptions),
                child: const Text('Reload login options'),
              ),
            FilledButton(
              onPressed: busy || options == null
                  ? null
                  : () => _signIn(google: false),
              child: const Text('Sign in'),
            ),
            OutlinedButton(
              onPressed: busy || options == null
                  ? null
                  : () => _signIn(google: true),
              child: const Text('Sign in with Google'),
            ),
            if (state.status == FixtureSessionStatus.authenticated)
              TextButton(
                onPressed: busy ? null : _linkGoogle,
                child: const Text('Simulate Google linking'),
              ),
            if (state.status == FixtureSessionStatus.authenticated &&
                widget.onContinue != null)
              FilledButton(
                onPressed: busy ? null : widget.onContinue,
                child: const Text('Continue to app'),
              ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => RegistrationPage(
                          fromLogin: true,
                          fixture: widget.fixture,
                        ),
                      ),
                    ),
              child: const Text('Register'),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            PasswordRecoveryPage(fixture: widget.fixture),
                      ),
                    ),
              child: const Text('Forgot password?'),
            ),
          ],
        );
      },
    ),
  );
}

class _FixtureRegistration extends StatefulWidget {
  const _FixtureRegistration({
    required this.fixture,
    required this.fromLogin,
    this.onLoginContinue,
  });
  final FixtureAuthFlow fixture;
  final bool fromLogin;
  final VoidCallback? onLoginContinue;

  @override
  State<_FixtureRegistration> createState() => _FixtureRegistrationState();
}

enum _RegistrationSample {
  pending('New sample account', 'pending@example.invalid', 'pending_student'),
  existing('Existing sample account', _sampleIdentifier, 'sample_student'),
  invalid('Invalid sample email', 'invalid-fixture-email', 'pending_student');

  const _RegistrationSample(this.label, this.email, this.username);
  final String label;
  final String email;
  final String username;
}

class _FixtureRegistrationState
    extends _FixturePageState<_FixtureRegistration> {
  RegistrationOptions? _options;
  final _choices = <String, bool>{};
  _RegistrationSample _sample = _RegistrationSample.pending;
  bool _matchingConfirmation = false;
  ({String identifier, bool deliveryUncertain})? _verification;

  @override
  void initState() {
    super.initState();
    unawaited(runFixture(_loadOptions));
  }

  Future<void> _loadOptions() async {
    _options = null;
    _choices.clear();
    final result = await widget.fixture._repository.send(
      AccountsEndpoints.registrationOptions,
      _noBody,
    );
    if (result is AccountsSuccess<RegistrationOptions>) {
      _options = result.data;
    } else {
      notice = _resultError(result);
    }
  }

  Future<void> _register() => runFixture(() async {
    final options = _options;
    if (options == null || !options.nativeRegistration || _verification != null)
      return;
    if (!_matchingConfirmation) {
      notice = 'The sample passwords must match.';
      return;
    }
    if (!_hasConsent(options.fields, _choices)) {
      notice = 'Accept the required terms to continue.';
      return;
    }
    final sample = _sample;
    final result = await widget.fixture._session.register(
      RegistrationRequest(
        firstName: 'Sample',
        lastName: 'Student',
        email: sample.email,
        username: sample.username,
        password: _samplePassword,
        passwordConfirmation: _samplePassword,
        consent: options.fields.isEmpty
            ? null
            : ConsentSubmission.registration(
                options: options,
                choices: _choices,
              ),
      ),
    );
    if (result is AccountsSuccess<RegistrationResponse>) {
      _verification = (identifier: sample.email, deliveryUncertain: false);
    } else if (result is AccountsApiFailure<RegistrationResponse> &&
        result.code == AccountsErrorCode.consentRequired) {
      await _loadOptions();
      notice ??= _fixtureError(result.code);
    } else if (result is AccountsApiFailure<RegistrationResponse> &&
        result.code == AccountsErrorCode.verificationDeliveryFailed) {
      _verification = (identifier: sample.email, deliveryUncertain: true);
    } else {
      notice = _resultError(result);
    }
  });

  Future<void> _resend() => runFixture(() async {
    final verification = _verification;
    if (verification == null) return;
    const unavailable =
        'Verification resend is unavailable in this simulation. Try again later.';
    try {
      final result = await widget.fixture._repository.send(
        AccountsEndpoints.verificationResend,
        VerificationResendRequest(
          identifier: verification.identifier,
          password: _samplePassword,
        ),
      );
      notice = switch (result) {
        AccountsSuccess<RecoveryResponse>() =>
          'Simulated resend accepted. No email was sent.',
        AccountsApiFailure<RecoveryResponse>(
          code: AccountsErrorCode.rateLimited,
        ) =>
          _fixtureError(AccountsErrorCode.rateLimited),
        _ => unavailable,
      };
    } on AccountsFixtureOffline {
      notice = unavailable;
    }
  });

  void _backToLogin() {
    final navigator = Navigator.of(context);
    if (widget.fromLogin) {
      navigator.pop();
    } else {
      navigator.pushReplacement<void, void>(
        MaterialPageRoute<void>(
          builder: (_) => LoginPage(
            fixture: widget.fixture,
            onContinue: widget.onLoginContinue,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final options = _options;
    return _AuthPage(
      title: 'Registration',
      children: [
        const Text(_simulationDisclosure),
        if (options != null && !options.nativeRegistration)
          Text(_fixtureError(AccountsErrorCode.useWebsiteRegistration)),
        if (_verification case final verification?) ...[
          Text(
            'Account verification',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Semantics(
            liveRegion: true,
            child: Text(
              verification.deliveryUncertain
                  ? _fixtureError(AccountsErrorCode.verificationDeliveryFailed)
                  : 'Verification required in this simulation.',
            ),
          ),
          Text('Sample email: ${verification.identifier}'),
          const Text(
            'Actual verification uses the link in the website email. After verifying on the website, return to sign in. This simulation sends no email.',
          ),
          FilledButton(
            onPressed: busy ? null : _resend,
            child: const Text('Simulate verification resend'),
          ),
        ] else if (options != null && options.nativeRegistration) ...[
          Semantics(
            label: 'Sample registration account',
            child: DropdownButton<_RegistrationSample>(
              isExpanded: true,
              itemHeight: null,
              value: _sample,
              onChanged: busy
                  ? null
                  : (value) {
                      if (value != null) setState(() => _sample = value);
                    },
              items: [
                for (final sample in _RegistrationSample.values)
                  DropdownMenuItem(value: sample, child: Text(sample.label)),
              ],
            ),
          ),
          const Text('First name: Sample'),
          const Text('Last name: Student'),
          Text('Email: ${_sample.email}'),
          Text('Username: ${_sample.username}'),
          const Text('Password: Predefined sample password'),
          CheckboxListTile(
            value: _matchingConfirmation,
            onChanged: busy
                ? null
                : (value) =>
                      setState(() => _matchingConfirmation = value ?? false),
            title: const Text('Use matching sample password confirmation'),
            controlAffinity: ListTileControlAffinity.leading,
          ),
          ..._consentWidgets(
            options.fields,
            _choices,
            busy
                ? null
                : (name, accepted) => setState(() => _choices[name] = accepted),
          ),
          FilledButton(
            onPressed: busy ? null : _register,
            child: const Text('Create account'),
          ),
        ],
        ...feedback,
        if (options == null && !busy)
          TextButton(
            onPressed: () => runFixture(_loadOptions),
            child: const Text('Reload registration options'),
          ),
        TextButton(
          onPressed: busy ? null : _backToLogin,
          child: const Text('Back to Login'),
        ),
      ],
    );
  }
}

class _FixtureRecovery extends StatefulWidget {
  const _FixtureRecovery({required this.fixture});
  final FixtureAuthFlow fixture;

  @override
  State<_FixtureRecovery> createState() => _FixtureRecoveryState();
}

class _FixtureRecoveryState extends _FixturePageState<_FixtureRecovery> {
  bool _useUnmatched = false;

  Future<void> _recover() => runFixture(() async {
    final result = await widget.fixture._repository.send(
      AccountsEndpoints.passwordForgot,
      PasswordRecoveryRequest(
        identifier: _useUnmatched ? _unmatchedIdentifier : _sampleIdentifier,
      ),
    );
    notice = result is AccountsSuccess<RecoveryResponse>
        ? 'Simulated recovery request accepted. No email was sent.'
        : _resultError(result);
  });

  @override
  Widget build(BuildContext context) => _AuthPage(
    title: 'Password recovery',
    children: [
      const Text(_simulationDisclosure),
      _SampleIdentifier(
        unmatched: _useUnmatched,
        onChanged: busy
            ? null
            : (value) => setState(() => _useUnmatched = value),
      ),
      ...feedback,
      FilledButton(
        onPressed: busy ? null : _recover,
        child: const Text('Recover password'),
      ),
    ],
  );
}

class _SampleIdentifier extends StatelessWidget {
  const _SampleIdentifier({required this.unmatched, required this.onChanged});
  final bool unmatched;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Sample account identifier',
    child: DropdownButton<bool>(
      isExpanded: true,
      itemHeight: null,
      value: unmatched,
      items: const [
        DropdownMenuItem(value: false, child: Text('Sample student')),
        DropdownMenuItem(
          value: true,
          child: Text('Unmatched sample identifier'),
        ),
      ],
      onChanged: onChanged == null
          ? null
          : (value) {
              if (value != null) onChanged!(value);
            },
    ),
  );
}

bool _hasConsent(List<ConsentField> fields, Map<String, bool> choices) =>
    fields.every(
      (field) =>
          field.textOnly || !field.required || choices[field.name] == true,
    );

Iterable<Widget> _consentWidgets(
  List<ConsentField> fields,
  Map<String, bool> choices,
  void Function(String, bool)? onChanged, {
  bool showDetails = false,
}) sync* {
  for (final field in fields) {
    final details = showDetails ? richContentPlainText(field.html) : null;
    final title = field.title.trim().isEmpty ? details ?? '' : field.title;
    if (field.textOnly) {
      yield Text(title);
      if (details != null && details.isNotEmpty && details != title)
        yield Text(details);
    } else {
      yield CheckboxListTile(
        value: choices[field.name] ?? false,
        title: Text(title),
        subtitle: details != null && details.isNotEmpty && details != title
            ? Text(field.required ? 'Required\n$details' : details)
            : field.required
            ? const Text('Required')
            : null,
        controlAffinity: ListTileControlAffinity.leading,
        onChanged: onChanged == null
            ? null
            : (accepted) => onChanged(field.name, accepted ?? false),
      );
    }
  }
}

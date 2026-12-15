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
  });

  final AccountsRepository repository;
  final FixtureSessionController session;
  final String? Function(String)? validateIdentifier;
  final Future<bool> Function()? openPreviewTerms;
  final String identifierLabel;
  final String instructions;
  final String optionsUnavailable;
  final String unconfirmedMessage;

  @override
  State<SessionLoginForm> createState() => _SessionLoginFormState();
}

class _SessionLoginFormState extends State<SessionLoginForm> {
  final _identifier = TextEditingController();
  final _password = TextEditingController();
  final _choices = <String, bool>{};
  late Future<LoginOptions?> _options = _loadOptions();
  bool _busy = false;
  String? _notice;

  Future<LoginOptions?> _loadOptions() async {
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
    if (_busy) return;
    final identifier = _identifier.text.trim();
    if (widget.validateIdentifier?.call(identifier) case final message?) {
      setState(() => _notice = message);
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
      setState(() => _notice = 'Enter the password and accept required terms.');
      return;
    }
    _password.clear();
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _notice = null;
    });
    await widget.session.login(request);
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
            'Sign-in rejected. Check your username and password.',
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
        final options = snapshot.data;
        if (options == null ||
            snapshot.connectionState != ConnectionState.done) {
          return snapshot.connectionState == ConnectionState.done
              ? Text(widget.optionsUnavailable)
              : const LinearProgressIndicator(
                  semanticsLabel: 'Loading login options',
                );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.instructions),
            const SizedBox(height: 16),
            TextField(
              controller: _identifier,
              enabled: !_busy,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(labelText: widget.identifierLabel),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              enabled: !_busy,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(labelText: 'Password'),
            ),
            const SizedBox(height: 12),
            for (final field in options.fields)
              if (field.textOnly)
                Text(field.title)
              else
                CheckboxListTile(
                  title: Text(field.title),
                  subtitle: field.required ? const Text('Required') : null,
                  value: _choices[field.name] ?? false,
                  onChanged: _busy
                      ? null
                      : (checked) => setState(() {
                          _choices[field.name] = checked ?? false;
                        }),
                ),
            if (widget.openPreviewTerms != null)
              for (final field in options.fields)
                if (previewTerms(field) case final terms?) ...[
                  if (terms.text != terms.linkLabel && terms.text.isNotEmpty)
                    Text(terms.text),
                  TextButton(
                    onPressed: _busy ? null : _openTerms,
                    child: Text(terms.linkLabel),
                  ),
                ],
            if (_busy)
              const LinearProgressIndicator(semanticsLabel: 'Signing in'),
            if (_notice case final notice?)
              Semantics(liveRegion: true, child: Text(notice)),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy ? null : () => _submit(options),
              child: const Text('Sign in'),
            ),
          ],
        );
      },
    ),
  );
}

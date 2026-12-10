part of 'account_support_page.dart';

String? fixtureSessionNotice(FixtureSessionStatus? status) => switch (status) {
  FixtureSessionStatus.expired =>
    'Your sample session expired. Sign in again if prompted.',
  FixtureSessionStatus.revoked =>
    'Your sample session was revoked. Sign in again.',
  FixtureSessionStatus.reauthenticationRequired =>
    'Sign in again to continue the simulation.',
  FixtureSessionStatus.refreshing => 'Refreshing the sample session.',
  FixtureSessionStatus.signingOut => 'Signing out of the sample account.',
  FixtureSessionStatus.dependencyUnavailable =>
    'The account simulation is temporarily unavailable.',
  _ => null,
};

class _FixtureAccountContent extends StatefulWidget {
  const _FixtureAccountContent({
    required this.destination,
    required this.session,
    required this.accountScope,
    required this.onSignOut,
  });

  final AccountDestination destination;
  final FixtureSessionController session;
  final int? accountScope;
  final Future<void> Function(bool)? onSignOut;

  @override
  State<_FixtureAccountContent> createState() => _FixtureAccountContentState();
}

class _FixtureAccountContentState extends State<_FixtureAccountContent> {
  bool _busy = false;
  bool _editing = false;
  bool _alternateNames = false;
  bool _rejectSamplePassword = false;
  String? _message;

  FixtureSessionController get _session => widget.session;
  bool get _sameAccount =>
      widget.accountScope != null &&
      _session.accountScope == widget.accountScope;

  @override
  void initState() {
    super.initState();
    if (widget.destination == AccountDestination.profile) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadProfile();
      });
    }
  }

  Future<void> _run(Future<void> Function() operation) async {
    if (_busy || !_sameAccount) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await operation();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadProfile() => _run(() async {
    final result = await _session.loadProfile();
    if (result is! AccountsSuccess<ProfileResponse>)
      _message = _accountError(result);
  });

  Future<void> _saveNames() => _run(() async {
    final result = await _session.updateProfile(
      ProfileUpdateRequest(
        firstName: _alternateNames ? 'Taylor' : 'Sample',
        lastName: 'Student',
        displayName: _alternateNames ? 'Taylor Student' : 'Sample Student',
      ),
    );
    if (result is AccountsSuccess<ProfileResponse>) {
      if (!mounted || !_sameAccount) return;
      await _session.currentUser();
      _editing = false;
      _message = 'Sample names updated.';
    } else {
      _message = _accountError(result);
    }
  });

  Future<void> _changePassword() => _run(() async {
    const replacement = 'new-fixture-only-password';
    final result = await _session.changePassword(
      PasswordChangeRequest(
        previousPassword: _rejectSamplePassword
            ? 'incorrect-fixture-password'
            : 'fixture-only-password',
        newPassword: replacement,
        passwordConfirmation: replacement,
      ),
    );
    if (result is! AccountsSuccess<PasswordChangeResponse>) {
      _message = _accountError(result);
    }
  });

  Future<void> _signOut(bool all) => _run(() async {
    await widget.onSignOut?.call(all);
    if (mounted && !_sameAccount && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _session,
    builder: (context, _) {
      final state = _session.presentation;
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!_sameAccount) ...[
            Text(
              fixtureSessionNotice(state.status) ??
                  'This page belongs to a previous sample session.',
            ),
            TextButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: const Text('Back to Account'),
            ),
          ] else ...[
            if (widget.destination == AccountDestination.profile)
              ..._profileWidgets(state.profile)
            else
              ..._settingsWidgets(state.status),
            if (_busy)
              const LinearProgressIndicator(
                semanticsLabel: 'Account simulation in progress',
              ),
            if (_message case final message?)
              Semantics(liveRegion: true, child: Text(message)),
          ],
        ],
      );
    },
  );

  Iterable<Widget> _profileWidgets(AccountProfile? profile) sync* {
    if (profile == null) {
      if (!_busy) {
        yield TextButton(
          onPressed: _loadProfile,
          child: const Text('Load sample profile'),
        );
      }
      return;
    }
    yield const Text('Simulated student profile');
    for (final (label, value) in [
      ('Username', profile.username),
      ('Email', profile.email),
      ('First name', profile.firstName),
      ('Last name', profile.lastName),
      ('Display name', profile.displayName),
    ]) {
      yield ListTile(title: Text(label), subtitle: Text(value));
    }
    if (_editing) {
      yield CheckboxListTile(
        title: const Text('Use alternate sample names'),
        value: _alternateNames,
        onChanged: _busy
            ? null
            : (value) => setState(() => _alternateNames = value ?? false),
      );
      yield FilledButton(
        onPressed: _busy ? null : _saveNames,
        child: const Text('Save sample names'),
      );
    } else {
      yield OutlinedButton(
        onPressed: _busy
            ? null
            : () => setState(() {
                _alternateNames = profile.firstName == 'Taylor';
                _editing = true;
              }),
        child: const Text('Edit profile'),
      );
    }
  }

  Iterable<Widget> _settingsWidgets(FixtureSessionStatus status) sync* {
    yield const Text('Simulated account settings');
    yield CheckboxListTile(
      title: const Text('Use incorrect sample password'),
      value: _rejectSamplePassword,
      onChanged: _busy
          ? null
          : (value) => setState(() => _rejectSamplePassword = value ?? false),
    );
    yield OutlinedButton(
      onPressed: _busy ? null : _changePassword,
      child: const Text('Simulate password change'),
    );
    yield OutlinedButton(
      onPressed: _busy || widget.onSignOut == null
          ? null
          : () => _signOut(false),
      child: const Text('Sign out'),
    );
    yield OutlinedButton(
      onPressed: _busy || widget.onSignOut == null
          ? null
          : () => _signOut(true),
      child: const Text('Sign out all sample sessions'),
    );
    yield const OutlinedButton(onPressed: null, child: Text('Delete account'));
    yield const Text('Account deletion is unavailable in this simulation.');

    yield ListTile(
      title: const Text('Sample session'),
      subtitle: Text(
        fixtureSessionNotice(status) ?? 'Signed in for this app session.',
      ),
    );
    yield ListTile(
      title: const Text('Reduce motion'),
      subtitle: Text(
        MediaQuery.disableAnimationsOf(context)
            ? 'On in device accessibility settings.'
            : 'Off in device accessibility settings.',
      ),
    );
    yield const ListTile(
      title: Text('Notification delivery'),
      subtitle: Text(
        'Delivery settings are unavailable in the sample account.',
      ),
    );
  }
}

String _accountError(AccountsResult<Object?>? result) =>
    switch (result is AccountsApiFailure<Object?> ? result.code : null) {
      AccountsErrorCode.invalidCredentials =>
        'The sample password was rejected.',
      AccountsErrorCode.tokenExpired =>
        'The sample session was refreshed. Submit the change again to proceed.',
      AccountsErrorCode.dependencyUnavailable =>
        'The account simulation is temporarily unavailable.',
      _ => 'The simulated account response could not be verified.',
    };

part of 'account_support_page.dart';

class _ConnectedAccountContent extends StatefulWidget {
  const _ConnectedAccountContent({
    required this.learner,
    required this.destination,
    required this.accountScope,
    required this.onSignOut,
  });

  final ConnectedLearner learner;
  final AccountDestination destination;
  final int? accountScope;
  final Future<void> Function(bool)? onSignOut;

  @override
  State<_ConnectedAccountContent> createState() =>
      _ConnectedAccountContentState();
}

class _ConnectedAccountContentState extends State<_ConnectedAccountContent> {
  FixtureSessionController get _session => widget.learner.session;
  bool get _current =>
      mounted &&
      widget.accountScope != null &&
      widget.accountScope == _session.accountScope;
  bool get _settings => widget.destination == AccountDestination.settings;

  BootstrapResponse? _capabilities;
  bool _busy = false;
  bool _editing = false;
  String? _notice;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_settings) {
        if (widget.learner.acceptedLifecycle.contains(
          AccountLifecycle.passwordChange,
        )) {
          _run(() => _loadCapabilities());
        }
      } else {
        _run(_loadProfile);
      }
    });
  }

  bool _canManage(AccountLifecycle capability) =>
      _current && widget.learner.canManageAccount(capability, _capabilities);

  Future<void> _run(Future<void> Function() operation) async {
    if (!_current || _busy) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      await operation();
    } on ArgumentError {
      if (_current) _notice = 'This account action is currently unavailable.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestDeletion() async {
    if (_busy || !_canManage(AccountLifecycle.accountDeletion)) return;
    final form = GlobalKey<FormState>();
    var password = '';
    var confirmation = '';
    final request = await showDialog<AccountDeletionRequest>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Request account deletion'),
        content: Form(
          key: form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'This records a request for retention review. Your account and current session remain active.',
                ),
                TextFormField(
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  enableIMEPersonalizedLearning: false,
                  decoration: const InputDecoration(
                    labelText: 'Current password',
                  ),
                  onChanged: (value) => password = value,
                  validator: (value) =>
                      value == null ||
                          value.isEmpty ||
                          utf8.encode(value).length > 4096
                      ? 'Enter your current password.'
                      : null,
                ),
                TextFormField(
                  decoration: const InputDecoration(labelText: 'Type DELETE'),
                  onChanged: (value) => confirmation = value,
                  validator: (_) => confirmation == 'DELETE'
                      ? null
                      : 'Type DELETE to confirm.',
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState?.validate() == true) {
                Navigator.pop(
                  context,
                  AccountDeletionRequest(password, confirmation),
                );
              }
            },
            child: const Text('Record deletion request'),
          ),
        ],
      ),
    );
    password = '';
    confirmation = '';
    if (request == null || !_current) return;
    await _run(() async {
      await _loadCapabilities(retry: true);
      if (!_canManage(AccountLifecycle.accountDeletion)) return;
      final result = await _session.requestAccountDeletion(request);
      if (!_current) return;
      _notice = switch (result) {
        AccountsSuccess<bool>(data: true) =>
          'Your deletion request was recorded. Your account remains active while retention review is pending.',
        AccountsApiFailure<bool>(code: AccountsErrorCode.invalidCredentials) =>
          'The current password was rejected.',
        _ =>
          'The deletion request could not be confirmed. Check its status before retrying.',
      };
    });
  }

  Future<void> _loadCapabilities({bool retry = false}) async {
    final result = await widget.learner.bootstrap(retry: retry);
    if (_current) _capabilities = result;
  }

  Future<void> _loadProfile() async {
    _session.clearProfile();
    _capabilities = null;
    final identity = await _session.currentUser();
    if (!_current) return;
    if (identity is! AccountsSuccess<CurrentUserResponse>) {
      _notice = 'The account could not be verified. Try refreshing.';
      return;
    }
    if (!widget.learner.readOnlyProfile &&
        !widget.learner.acceptedLifecycle.contains(AccountLifecycle.profile))
      return;
    // Opening or explicitly refreshing Profile must see LocalWP capability
    // changes even when sign-in bootstrap is still fresh.
    await _loadCapabilities(retry: true);
    if (!_current) return;
    if (!widget.learner.canReadProfile(_capabilities)) {
      _notice = _capabilities?.features[AccountsFeature.profile] == true
          ? 'Full profile information is unavailable for this account.'
          : 'Full profile information is currently unavailable.';
      return;
    }
    final result = await _session.loadProfile();
    if (!_current || result is AccountsSuccess<ProfileResponse>) return;
    _notice = switch (result) {
      AccountsApiFailure<ProfileResponse>(status: 503) =>
        'The profile service is currently unavailable. Try refreshing.',
      AccountsApiFailure<ProfileResponse>(status: 429) =>
        'Too many profile requests. Try again shortly.',
      InvalidAccountsResponse<ProfileResponse>() =>
        'The profile response could not be verified. Try refreshing.',
      _ => 'The profile could not be loaded. Try refreshing.',
    };
  }

  Future<void> _saveProfile(ProfileUpdateRequest request) => _run(() async {
    await _loadCapabilities(retry: true);
    if (!_canManage(AccountLifecycle.profile)) {
      if (_current) {
        _session.clearProfile();
        _editing = false;
        _notice = 'Profile editing is currently unavailable.';
      }
      return;
    }
    final result = await _session.updateProfile(request);
    if (!_current) return;
    if (result is! AccountsSuccess<ProfileResponse>) {
      final invalid =
          result is AccountsApiFailure<ProfileResponse> &&
          {
            AccountsErrorCode.validationFailed,
            AccountsErrorCode.invalidRequest,
          }.contains(result.code);
      if (!invalid) {
        _editing = false;
        _session.clearProfile();
      }
      _notice = invalid
          ? 'Check the edited names and try again.'
          : 'The profile update could not be confirmed. Refresh the profile before submitting again.';
      return;
    }
    _editing = false;
    final profile = await _session.loadProfile();
    if (_current) {
      _notice = profile is AccountsSuccess<ProfileResponse>
          ? 'Profile updated.'
          : 'Profile updated. The latest profile could not be reloaded.';
    }
  });

  Future<void> _changePassword(PasswordChangeRequest request) => _run(() async {
    await _loadCapabilities(retry: true);
    if (!_canManage(AccountLifecycle.passwordChange)) {
      if (_current) _notice = 'Password change is currently unavailable.';
      return;
    }
    final result = await _session.changePassword(request);
    if (!mounted) return;
    if (result is AccountsSuccess<PasswordChangeResponse> &&
        _session.presentation.status ==
            FixtureSessionStatus.reauthenticationRequired &&
        _session.accountScope == null) {
      _editing = false;
      _notice = _session.persistenceUnavailable
          ? 'Password changed. The saved sign-in could not be cleared from this device. Sign in again with your new password.'
          : 'Password changed. Sign in again with your new password.';
      if (widget.learner.productionAccounts &&
          !_session.persistenceUnavailable) {
        Navigator.of(
          context,
        ).pushReplacement<void, void>(connectedLoginRoute(widget.learner));
      }
    } else if (_current) {
      _notice =
          result is AccountsApiFailure<PasswordChangeResponse> &&
              {
                AccountsErrorCode.validationFailed,
                AccountsErrorCode.invalidCredentials,
                AccountsErrorCode.invalidRequest,
              }.contains(result.code)
          ? 'Check the current password and the new password requirements.'
          : 'The password change could not be confirmed. Verify your account before submitting again.';
    }
  });

  Future<void> _signOut(bool all) => _run(() async {
    final signOut = widget.onSignOut;
    if (signOut == null) return;
    await signOut(all);
    if (mounted && ModalRoute.of(context)?.isCurrent == true)
      Navigator.of(context).pop();
  });

  void _setEditing(bool value) => setState(() {
    _editing = value;
    _notice = null;
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _session,
    builder: (context, _) {
      final authorized = _current && _session.authorizationContext != null;
      final identity = authorized ? _session.presentation.identity : null;
      final profile = authorized && widget.learner.canReadProfile(_capabilities)
          ? _session.presentation.profile
          : null;
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!_current) ...[
            if (_busy)
              const Text('Finishing the account action.')
            else ...[
              if (_notice == null)
                const Text('Sign in again to view this account.'),
              TextButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Back to Account'),
              ),
            ],
          ] else if (_settings) ...[
            const AppearanceSettings(),
            if (identity != null)
              _AccountIdentity(
                name: identity.displayName,
                detail: 'Student account',
              )
            else
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  _session.accessRecoveryMessage ??
                      'Your account identity is temporarily unavailable.',
                ),
              ),
            _AccountPanel(
              title: 'Account security',
              children: [
                if (_canManage(AccountLifecycle.passwordChange)) ...[
                  if (_editing)
                    _AccountPasswordForm(
                      busy: _busy,
                      onChange: _changePassword,
                      onCancel: () => _setEditing(false),
                    )
                  else
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.lock_outline),
                      title: const Text('Change password'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _busy ? null : () => _setEditing(true),
                    ),
                  const Divider(),
                ],
                if (_canManage(AccountLifecycle.accountDeletion))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.delete_outline),
                    title: const Text('Request account deletion'),
                    onTap: _busy ? null : _requestDeletion,
                  ),
                if (widget.learner.mockTests?.dynamicLocalDemo != true)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.shield_outlined),
                    title: const Text('Sign out all sessions'),
                    subtitle: const Text(
                      'Sign out of the JMC app on every device',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _busy || widget.onSignOut == null
                        ? null
                        : () => _signOut(true),
                  ),
              ],
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: Theme.of(context).colorScheme.primary),
              ),
              onPressed: _busy || widget.onSignOut == null
                  ? null
                  : () => _signOut(false),
              icon: const Icon(Icons.logout),
              label: const Text('Sign out'),
            ),
          ] else ...[
            if (identity != null)
              _AccountIdentity(
                name: profile != null && profile.displayName.trim().isNotEmpty
                    ? profile.displayName
                    : identity.displayName,
                detail: 'Student ID ${identity.id}',
              ),
            if (profile != null) ...[
              _AccountPanel(
                title: 'Account details',
                children: [
                  _ProfileField(label: 'Username', value: profile.username),
                  _ProfileField(label: 'Email', value: profile.email),
                ],
              ),
              _AccountPanel(
                title: _editing ? 'Edit your name' : 'Personal details',
                children: [
                  if (_editing && _canManage(AccountLifecycle.profile))
                    _AccountProfileForm(
                      profile: profile,
                      busy: _busy,
                      onSave: _saveProfile,
                      onCancel: () => _setEditing(false),
                    )
                  else ...[
                    _ProfileField(
                      label: 'First name',
                      value: profile.firstName,
                    ),
                    _ProfileField(label: 'Last name', value: profile.lastName),
                    _ProfileField(
                      label: 'Display name',
                      value: profile.displayName,
                    ),
                    if (_canManage(AccountLifecycle.profile))
                      OutlinedButton.icon(
                        onPressed: _busy ? null : () => _setEditing(true),
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('Edit profile'),
                      ),
                  ],
                ],
              ),
            ] else if (!_busy && _notice == null) ...[
              _AccountPanel(
                title: 'Profile details',
                children: [
                  Text(
                    identity == null
                        ? _session.accessRecoveryMessage ??
                              'Your profile is unavailable. Refresh to verify your account.'
                        : 'Profile details and editing are unavailable for this account.',
                  ),
                ],
              ),
            ],
            if (!_editing)
              TextButton(
                onPressed:
                    _busy ||
                        _session.foregroundChecking ||
                        _session.coordinating ||
                        _session.refreshUncertain
                    ? null
                    : () => _run(_loadProfile),
                child: const Text('Refresh profile'),
              ),
          ],
          if (_busy)
            const LinearProgressIndicator(
              semanticsLabel: 'Account action in progress',
            ),
          if (_notice case final notice?)
            Semantics(liveRegion: true, child: Text(notice)),
        ],
      );
    },
  );
}

class _AccountPanel extends StatelessWidget {
  const _AccountPanel({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    ),
  );
}

class _AccountIdentity extends StatelessWidget {
  const _AccountIdentity({required this.name, required this.detail});

  final String name;
  final String detail;

  @override
  Widget build(BuildContext context) => JmcReveal(
    child: Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        contentPadding: const EdgeInsets.all(16),
        leading: JmcAccountAvatar(name: name),
        title: Text(name, style: Theme.of(context).textTheme.titleMedium),
        subtitle: Text(detail),
      ),
    ),
  );
}

class _ProfileField extends StatelessWidget {
  const _ProfileField({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelMedium),
        Text(value.trim().isEmpty ? 'Not provided' : value),
      ],
    ),
  );
}

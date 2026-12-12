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
      widget.accountScope != null &&
      widget.accountScope == _session.accountScope;
  late Future<ProfileResponse?> _profile = _loadProfile();
  ({int scope, int revision})? _profileAuthorization;
  bool _signingOut = false;

  Future<ProfileResponse?> _loadProfile() async {
    if (!_current) return null;
    await _session.currentUser();
    if (!_current) return null;
    final bootstrap = await widget.learner.bootstrap();
    if (!_current || bootstrap?.features[AccountsFeature.profile] != true)
      return null;
    final profile = await _session.loadProfile();
    final authorization = _session.authorizationContext;
    if (!_current ||
        authorization == null ||
        profile is! AccountsSuccess<ProfileResponse>)
      return null;
    _profileAuthorization = authorization;
    return profile.data;
  }

  Future<void> _signOut(bool all) async {
    if (!_current || _signingOut || widget.onSignOut == null) return;
    setState(() => _signingOut = true);
    await widget.onSignOut!(all);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _session,
    builder: (context, _) {
      final identity = _current && _session.authorizationContext != null
          ? _session.presentation.identity
          : null;
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!_current)
            const Text('Sign in again to view this account.')
          else if (widget.destination == AccountDestination.settings) ...[
            if (identity != null) Text(identity.displayName),
            OutlinedButton(
              onPressed: _signingOut ? null : () => _signOut(false),
              child: const Text('Sign out'),
            ),
            OutlinedButton(
              onPressed: _signingOut ? null : () => _signOut(true),
              child: const Text('Sign out all sessions'),
            ),
          ] else ...[
            FutureBuilder<ProfileResponse?>(
              future: _profile,
              builder: (context, snapshot) {
                final profile =
                    _current &&
                        _profileAuthorization != null &&
                        _profileAuthorization == _session.authorizationContext
                    ? snapshot.data?.profile
                    : null;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (identity != null) Text(identity.displayName),
                    if (profile != null) ...[
                      ListTile(
                        title: const Text('Username'),
                        subtitle: Text(profile.username),
                      ),
                      ListTile(
                        title: const Text('Email'),
                        subtitle: Text(profile.email),
                      ),
                    ],
                    if (snapshot.connectionState == ConnectionState.waiting)
                      const LinearProgressIndicator(
                        semanticsLabel: 'Loading profile',
                      ),
                  ],
                );
              },
            ),
            TextButton(
              onPressed: () => setState(() => _profile = _loadProfile()),
              child: const Text('Refresh profile'),
            ),
          ],
        ],
      );
    },
  );
}

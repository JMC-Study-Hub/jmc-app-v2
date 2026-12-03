// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_contract/accounts_requests.dart';
import '../accounts_contract/accounts_responses.dart';
import '../accounts_session/fixture_session_controller.dart';

part 'fixture_account_content.dart';

enum AccountDestination {
  profile('Student Profile', requiresLearner: true),
  settings('Account Settings', requiresLearner: true),
  support('Help and Support'),
  legal('Legal and Privacy');

  const AccountDestination(this.title, {this.requiresLearner = false});

  final String title;
  final bool requiresLearner;
}

class AccountSupportPage extends StatelessWidget {
  const AccountSupportPage({
    super.key,
    required this.destination,
    this.session,
    this.accountScope,
    this.onSignOut,
  });

  final AccountDestination destination;
  final FixtureSessionController? session;
  final int? accountScope;
  final Future<void> Function(bool)? onSignOut;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(destination.title)),
    body: SafeArea(
      child: session != null && destination.requiresLearner
          ? _FixtureAccountContent(
              destination: destination,
              session: session!,
              accountScope: accountScope,
              onSignOut: onSignOut,
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: switch (destination) {
                AccountDestination.profile => const [
                  Text('Synthetic student profile'),
                  ListTile(
                    title: Text('Profile type'),
                    subtitle: Text('Student fixture'),
                  ),
                  OutlinedButton(onPressed: null, child: Text('Edit profile')),
                ],
                AccountDestination.settings => const [
                  Text(
                    'Account actions are unavailable in this offline fixture.',
                  ),
                  OutlinedButton(onPressed: null, child: Text('Log out')),
                  OutlinedButton(
                    onPressed: null,
                    child: Text('Delete account'),
                  ),
                ],
                AccountDestination.support => const [
                  Text(
                    'Verified support contact details are unavailable in this offline fixture.',
                  ),
                ],
                AccountDestination.legal => const [
                  Text(
                    'Verified policy links are unavailable in this offline fixture.',
                  ),
                  ListTile(enabled: false, title: Text('Privacy Policy')),
                  ListTile(enabled: false, title: Text('Terms of Use')),
                ],
              },
            ),
    ),
  );
}

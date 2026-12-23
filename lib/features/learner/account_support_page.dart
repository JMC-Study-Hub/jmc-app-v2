import 'dart:convert' show utf8;

import '../../shared/appearance.dart';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import '../../shared/jmc_logo.dart';

import '../auth/connected_login.dart';
import 'package:flutter/services.dart';

import '../accounts_contract/account_lifecycle.dart';
import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_contract/accounts_requests.dart';
import '../accounts_contract/accounts_responses.dart';
import '../accounts_session/fixture_session_controller.dart';
import '../accounts_session/connected_learner.dart';
import '../catalogue/consumption_only.dart';

part 'fixture_account_content.dart';
part 'support_information.dart';
part 'connected_account_content.dart';
part 'account_management_forms.dart';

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
    this.connected,
  });

  final AccountDestination destination;
  final FixtureSessionController? session;
  final int? accountScope;
  final Future<void> Function(bool)? onSignOut;
  final ConnectedLearner? connected;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(destination.title)),
    body: SafeArea(
      child: connected != null && destination.requiresLearner
          ? _ConnectedAccountContent(
              learner: connected!,
              destination: destination,
              accountScope: accountScope,
              onSignOut: onSignOut,
            )
          : session != null && destination.requiresLearner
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
                AccountDestination.support => _supportInformation,
                AccountDestination.legal => _legalInformation,
              },
            ),
    ),
  );
}

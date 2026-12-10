// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../accounts_contract/accounts_responses.dart';
import '../student_resources/resource_page.dart';
import 'local_accounts_client.dart';

class LocalAccountsPage extends StatefulWidget {
  const LocalAccountsPage({super.key, required this.client});

  final LocalAccountsClient client;

  @override
  State<LocalAccountsPage> createState() => _LocalAccountsPageState();
}

class _LocalAccountsPageState extends State<LocalAccountsPage> {
  late final _result = widget.client.load();

  @override
  Widget build(BuildContext context) => FutureBuilder<LocalAccountsResult>(
    future: _result,
    builder: (context, snapshot) => ResourcePage(
      title: 'Controlled local Accounts',
      children: [
        if (snapshot.data case final result?)
          ..._report(result)
        else if (snapshot.hasError)
          const Text(
            'Trusted local HTTPS could not be established. Accounts were not contacted.',
          )
        else
          const Center(
            child: CircularProgressIndicator(
              semanticsLabel: 'Checking local Accounts',
            ),
          ),
      ],
    ),
  );

  List<Widget> _report(LocalAccountsResult result) {
    final bootstrap = result.bootstrap?.data;
    final enabled = AccountsFeature.values
        .where((feature) => bootstrap?.features[feature] == true)
        .length;
    return [
      Text('Bootstrap: ${_http(result.bootstrapStatus)}'),
      if (bootstrap == null)
        const Text('Bootstrap unavailable. All capabilities are unavailable.')
      else ...[
        Text('API version: ${bootstrap.apiVersion}'),
        Text(
          'Bootstrap request ID: ${result.bootstrap?.requestId == null ? 'unavailable' : 'present'}',
        ),
        Text(
          'Registration mode: ${bootstrap.registrationMode == RegistrationMode.website ? 'website' : 'native candidate'}',
        ),
        Text(
          'Registration URL: ${bootstrap.registrationUrl == null ? 'unavailable' : 'supplied'}',
        ),
        Text(
          'Recovery URL: ${bootstrap.recoveryUrl == null ? 'unavailable' : 'supplied'}',
        ),
      ],
      const SizedBox(height: 16),
      Text('Anonymous account check: ${_http(result.anonymousStatus)}'),
      if (result.anonymousUnavailable) ...[
        const Text(
          'Authentication service unavailable (DEPENDENCY_UNAVAILABLE).',
        ),
        if (result.expectedDependencyMessage)
          const Text(LocalAccountsClient.dependencyMessage),
      ] else
        const Text(
          'The anonymous dependency-error response could not be verified.',
        ),
      const SizedBox(height: 16),
      if (bootstrap != null)
        Text(
          '${AccountsFeature.values.length - enabled} of ${AccountsFeature.values.length} server flags disabled',
        ),
      for (final feature in AccountsFeature.values)
        ListTile(
          dense: true,
          title: Text(feature.wireName),
          subtitle: Text(
            bootstrap?.features[feature] == true
                ? 'Enabled by server. Action unavailable in this check.'
                : 'Unavailable',
          ),
        ),
    ];
  }

  String _http(int? status) =>
      status == null ? 'No HTTP response' : 'HTTP $status';
}

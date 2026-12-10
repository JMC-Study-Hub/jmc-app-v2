// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../accounts_contract/accounts_responses.dart';
import '../accounts_session/connected_learner.dart';
import 'auth_presentation.dart';

Future<void> openConnectedLogin(
  BuildContext context,
  ConnectedLearner learner,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => LoginPage.session(form: _ConnectedLoginForm(learner)),
  ),
);

class _ConnectedLoginForm extends StatefulWidget {
  const _ConnectedLoginForm(this.learner);
  final ConnectedLearner learner;

  @override
  State<_ConnectedLoginForm> createState() => _ConnectedLoginFormState();
}

class _ConnectedLoginFormState extends State<_ConnectedLoginForm> {
  late Future<BootstrapResponse?> _request = widget.learner.bootstrap();

  @override
  Widget build(BuildContext context) => FutureBuilder<BootstrapResponse?>(
    future: _request,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const LinearProgressIndicator(
          semanticsLabel: 'Checking sign-in availability',
        );
      }
      if (snapshot.data?.features[AccountsFeature.emailLogin] != true) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Sign-in is unavailable in this environment.'),
            TextButton(
              onPressed: () => setState(() {
                _request = widget.learner.bootstrap(retry: true);
              }),
              child: const Text('Check again'),
            ),
          ],
        );
      }
      return SessionLoginForm(
        repository: widget.learner.accounts,
        session: widget.learner.session,
        instructions: 'Sign in to your JMC Study Hub account.',
        validateIdentifier: widget.learner.validateIdentifier,
      );
    },
  );
}

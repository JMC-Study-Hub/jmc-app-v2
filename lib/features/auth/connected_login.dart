// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../accounts_contract/account_lifecycle.dart';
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
      final bootstrap = snapshot.data;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (bootstrap?.features[AccountsFeature.emailLogin] == true)
            SessionLoginForm(
              repository: widget.learner.accounts,
              session: widget.learner.session,
              instructions: 'Sign in to your JMC Study Hub account.',
              validateIdentifier: widget.learner.validateIdentifier,
              openPreviewTerms: widget.learner.openPreviewTerms,
            )
          else ...[
            const Text('Sign-in is unavailable in this environment.'),
            TextButton(
              onPressed: () => setState(() {
                _request = widget.learner.bootstrap(retry: true);
              }),
              child: const Text('Check again'),
            ),
          ],
          for (final (operation, label) in const [
            (AccountLifecycle.registration, 'Register'),
            (AccountLifecycle.passwordRecovery, 'Forgot password?'),
          ])
            if (widget.learner.lifecycleAvailable(operation, bootstrap))
              TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => ConnectedLifecyclePage(
                      learner: widget.learner,
                      operation: operation,
                    ),
                  ),
                ),
                child: Text(label),
              ),
        ],
      );
    },
  );
}

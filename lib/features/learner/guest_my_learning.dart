// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../shared/jmc_theme.dart';

class GuestMyLearning extends StatelessWidget {
  const GuestMyLearning({super.key, this.onSignIn, this.onSignUp});

  final VoidCallback? onSignIn;
  final VoidCallback? onSignUp;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ColoredBox(
                color: Theme.of(context).colorScheme.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                  child: Column(
                    spacing: 12,
                    children: [
                      const CircleAvatar(
                        radius: 26,
                        backgroundColor: JmcColors.yellow,
                        foregroundColor: JmcColors.navy,
                        child: Icon(Icons.school_outlined, size: 26),
                      ),
                      Semantics(
                        header: true,
                        child: Text(
                          'My Learning',
                          style: theme.textTheme.headlineSmall,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    Text(
                      'Sign in to view your enrolled courses, continue learning, and track your progress.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (onSignIn case final signIn?)
                      FilledButton.icon(
                        onPressed: signIn,
                        icon: const Icon(Icons.login, size: 20),
                        label: const Text('Sign in'),
                      )
                    else
                      const Text(
                        'Sign-in is currently unavailable.',
                        textAlign: TextAlign.center,
                      ),
                    if (onSignUp case final signUp?)
                      OutlinedButton(
                        onPressed: signUp,
                        child: const Text('Create account'),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

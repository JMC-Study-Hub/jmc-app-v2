// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Offline display scenarios. These do not carry identity or permissions.
enum LearnerPresentation { guest, registered, enrolled }

const _syntheticCourses = [
  (title: 'Sample learning course A', progressPercent: 25),
  (title: 'Sample learning course B', progressPercent: 60),
];

class MyLearningContent extends StatelessWidget {
  const MyLearningContent({
    super.key,
    required this.presentation,
    required this.onBrowseCourses,
    required this.onSignIn,
  });

  final LearnerPresentation presentation;
  final VoidCallback onBrowseCourses;
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: switch (presentation) {
      LearnerPresentation.guest => [
        const Text('Sign in to view your courses. Sign-in is coming soon.'),
        FilledButton(onPressed: onSignIn, child: const Text('Sign in')),
      ],
      LearnerPresentation.registered => [
        const Text('Synthetic learning data'),
        const Text('No courses in this fixture.'),
        FilledButton(
          onPressed: onBrowseCourses,
          child: const Text('Browse courses'),
        ),
      ],
      LearnerPresentation.enrolled => [
        const Text('Synthetic learning data'),
        const Text('Continue Learning is unavailable in this preview.'),
        for (final course in _syntheticCourses)
          Card(
            child: ListTile(
              title: Text(course.title),
              subtitle: Text('Sample progress ${course.progressPercent}%'),
              trailing: const TextButton(
                onPressed: null,
                child: Text('Continue Learning'),
              ),
            ),
          ),
      ],
    },
  );
}

class AccountContent extends StatelessWidget {
  const AccountContent({
    super.key,
    required this.presentation,
    required this.onSignIn,
    required this.onRegister,
  });

  final LearnerPresentation presentation;
  final VoidCallback onSignIn;
  final VoidCallback onRegister;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (presentation == LearnerPresentation.guest) ...[
        const Text('Guest account. Account features are coming soon.'),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(onPressed: onSignIn, child: const Text('Sign in')),
            OutlinedButton(
              onPressed: onRegister,
              child: const Text('Register'),
            ),
          ],
        ),
      ] else ...[
        Text(
          presentation == LearnerPresentation.registered
              ? 'Synthetic account · Registered scenario'
              : 'Synthetic account · Enrolled scenario',
        ),
        for (final label in ['Profile', 'Settings', 'Support'])
          ListTile(
            enabled: false,
            title: Text(label),
            subtitle: const Text('Unavailable'),
          ),
      ],
    ],
  );
}

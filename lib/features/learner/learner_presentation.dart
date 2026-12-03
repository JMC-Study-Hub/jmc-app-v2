// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../accounts_session/fixture_session_controller.dart';
import 'account_support_page.dart';

/// Offline display scenarios. These do not carry identity or permissions.
enum LearnerPresentation { guest, registered, enrolled }

typedef SyntheticLearnerCourse = ({int id, String title, int progressPercent});

const syntheticLearnerCourses = <SyntheticLearnerCourse>[
  (id: 901, title: 'Sample learning course A', progressPercent: 25),
  (id: 902, title: 'Sample learning course B', progressPercent: 60),
];

class MyLearningContent extends StatelessWidget {
  const MyLearningContent({
    super.key,
    required this.presentation,
    required this.onBrowseCourses,
    required this.onSignIn,
    required this.onCurriculumPreview,
    this.simulationEnabled = false,
  });

  final LearnerPresentation presentation;
  final VoidCallback onBrowseCourses;
  final VoidCallback onSignIn;
  final ValueChanged<SyntheticLearnerCourse> onCurriculumPreview;
  final bool simulationEnabled;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: switch (presentation) {
      LearnerPresentation.guest => [
        Text(
          simulationEnabled
              ? 'Sign in with a sample account to try My Learning.'
              : 'Sign in to view your courses. Sign-in is coming soon.',
        ),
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
        for (final course in syntheticLearnerCourses)
          Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ListTile(
                  title: Text(course.title),
                  subtitle: Text('Sample progress ${course.progressPercent}%'),
                  trailing: const TextButton(
                    onPressed: null,
                    child: Text('Continue Learning'),
                  ),
                ),
                TextButton(
                  onPressed: () => onCurriculumPreview(course),
                  child: const Text('Curriculum preview (development fixture)'),
                ),
              ],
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
    required this.onOpenDestination,
    this.fixtureSession,
    this.signOutNotice,
    this.onSignOut,
  });

  final LearnerPresentation presentation;
  final VoidCallback onSignIn;
  final VoidCallback onRegister;
  final ValueChanged<AccountDestination> onOpenDestination;
  final FixtureSessionPresentation? fixtureSession;
  final String? signOutNotice;
  final ValueChanged<bool>? onSignOut;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (fixtureSessionNotice(fixtureSession?.status) case final message?)
        Semantics(liveRegion: true, child: Text(message)),
      if (signOutNotice case final message?)
        Semantics(liveRegion: true, child: Text(message)),
      if (presentation == LearnerPresentation.guest) ...[
        Text(
          fixtureSession == null
              ? 'Guest account. Account features are coming soon.'
              : 'Guest account',
        ),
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
      ] else if (fixtureSession?.identity case final identity?) ...[
        Text('Simulated account: ${identity.displayName}'),
        OutlinedButton(
          onPressed: onSignOut == null ? null : () => onSignOut!(false),
          child: const Text('Sign out'),
        ),
      ] else ...[
        Text(
          presentation == LearnerPresentation.registered
              ? 'Synthetic account · Registered scenario'
              : 'Synthetic account · Enrolled scenario',
        ),
      ],
      for (final destination in AccountDestination.values)
        if (!destination.requiresLearner ||
            presentation != LearnerPresentation.guest)
          ListTile(
            title: Text(destination.title),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => onOpenDestination(destination),
          ),
    ],
  );
}

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../accounts_session/fixture_session_controller.dart';
import '../../shared/jmc_logo.dart';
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
              : 'Sign in to view your courses. Sign-in is currently unavailable.',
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
    this.onLiveClassSchedule,
    this.onOrderHistory,
    this.controlledLocal = false,
    this.guestDemo = false,
    this.connected = false,
    this.onSwitchAccount,
    this.identityVerified = true,
    this.accessRecoveryMessage,
  });

  final LearnerPresentation presentation;
  final VoidCallback? onSignIn;
  final VoidCallback onRegister;
  final ValueChanged<AccountDestination> onOpenDestination;
  final FixtureSessionPresentation? fixtureSession;
  final String? signOutNotice;
  final ValueChanged<bool>? onSignOut;
  final VoidCallback? onLiveClassSchedule;
  final VoidCallback? onOrderHistory;
  final bool controlledLocal;
  final bool guestDemo;
  final bool connected;
  final VoidCallback? onSwitchAccount;
  final bool identityVerified;
  final String? accessRecoveryMessage;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if ((connected ? null : fixtureSessionNotice(fixtureSession?.status))
          case final message?)
        Semantics(liveRegion: true, child: Text(message)),
      if (connected && fixtureSession?.status == FixtureSessionStatus.expired)
        const Text('Your session expired. Sign in again to continue.'),
      if (connected && fixtureSession?.status == FixtureSessionStatus.revoked)
        const Text('Your session was revoked. Sign in again to continue.'),
      if (connected &&
          fixtureSession?.status ==
              FixtureSessionStatus.reauthenticationRequired)
        const Text('Sign in again to continue.'),
      if (signOutNotice case final message?)
        Semantics(liveRegion: true, child: Text(message)),
      if (presentation == LearnerPresentation.guest) ...[
        if (guestDemo)
          const Text('Account actions are unavailable in Guest Mode.')
        else ...[
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const JmcAccountAvatar(),
            title: Text(
              fixtureSession == null
                  ? 'Guest account. Sign-in and registration are currently unavailable.'
                  : 'Guest account',
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: onSignIn,
              child: const Text('Sign in'),
            ),
          ),
          if (!controlledLocal && !connected) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: onRegister,
                child: const Text('Register'),
              ),
            ),
          ],
          const SizedBox(height: 12),
        ],
      ] else if (fixtureSession?.identity case final identity?) ...[
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: JmcAccountAvatar(
            name: identityVerified ? identity.displayName : null,
          ),
          title: Text(
            connected
                ? (!identityVerified &&
                          fixtureSession?.status != FixtureSessionStatus.expired
                      ? accessRecoveryMessage ??
                            'Your account needs to be verified.'
                      : fixtureSession?.status == FixtureSessionStatus.expired
                      ? 'Session expired'
                      : identity.displayName)
                : controlledLocal
                ? '${identity.displayName} (ID ${identity.id})'
                : 'Simulated account: ${identity.displayName}',
          ),
        ),
        const SizedBox(height: 12),
        _AccountSessionActions(
          onSwitchAccount: onSwitchAccount,
          onPressed: onSignOut == null ? null : () => onSignOut!(false),
        ),
        const SizedBox(height: 12),
      ] else ...[
        Text(
          presentation == LearnerPresentation.registered
              ? 'Synthetic account · Registered scenario'
              : 'Synthetic account · Enrolled scenario',
        ),
      ],
      for (final destination in AccountDestination.values)
        if (!destination.requiresLearner ||
            (!controlledLocal &&
                !guestDemo &&
                presentation != LearnerPresentation.guest))
          ListTile(
            title: Text(destination.title),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => onOpenDestination(destination),
          ),
      if (onOrderHistory != null)
        ListTile(
          title: const Text('Order History'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onOrderHistory,
        ),
      if (onLiveClassSchedule != null)
        ListTile(
          title: const Text('Live class schedule'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onLiveClassSchedule,
        ),
    ],
  );
}

class _AccountSessionActions extends StatelessWidget {
  const _AccountSessionActions({required this.onPressed, this.onSwitchAccount});

  final VoidCallback? onPressed;
  final VoidCallback? onSwitchAccount;

  @override
  Widget build(BuildContext context) {
    final signOut = OutlinedButton(
      onPressed: onPressed,
      child: const Text('Sign out', textAlign: TextAlign.center),
    );
    if (onSwitchAccount == null) {
      return SizedBox(width: double.infinity, child: signOut);
    }
    final switchAccount = TextButton(
      onPressed: onSwitchAccount,
      child: const Text('Switch account', textAlign: TextAlign.center),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final minimumWidth = MediaQuery.textScalerOf(context).scale(14) * 19;
        if (constraints.maxWidth < minimumWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [switchAccount, const SizedBox(height: 8), signOut],
          );
        }
        return Row(
          children: [
            Expanded(child: switchAccount),
            const SizedBox(width: 12),
            Expanded(child: signOut),
          ],
        );
      },
    );
  }
}

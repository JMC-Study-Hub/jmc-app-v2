// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../accounts_session/fixture_session_controller.dart';
import 'resource_page.dart';

enum _CertificateStatus {
  eligible('Eligible. Certificate availability is pending.'),
  available('Available in this sample.'),
  unavailable('Certificate availability could not be confirmed.');

  const _CertificateStatus(this.message);

  final String message;
}

// Account eligibility and course certificate statuses are supplied by the local
// fixture. They are independent of course enrolment and progress.
const _certificateFixtures = {
  101: [
    (
      title: 'Foundations of study planning',
      status: _CertificateStatus.available,
    ),
    (title: 'Applied numeracy', status: _CertificateStatus.eligible),
    (
      title: 'Reading and interpreting data',
      status: _CertificateStatus.unavailable,
    ),
  ],
};

bool hasCertificateFixture(FixtureSessionController session) =>
    session.presentation.status == FixtureSessionStatus.authenticated &&
    _certificateFixtures.containsKey(session.presentation.identity?.id);

class CertificatesPage extends StatelessWidget {
  const CertificatesPage({
    super.key,
    required this.session,
    required this.accountScope,
  });

  final FixtureSessionController session;
  final int accountScope;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) {
      final entries =
          session.accountScope == accountScope && hasCertificateFixture(session)
          ? _certificateFixtures[session.presentation.identity?.id]
          : null;
      return ResourcePage(
        title: 'Certificates',
        children: [
          if (entries == null)
            const Text(
              'Certificate eligibility is unavailable for this session.',
            )
          else ...[
            const Text('Sample certificates'),
            for (final entry in entries)
              Card(
                child: ListTile(
                  title: Text(entry.title),
                  subtitle: Text(entry.status.message),
                ),
              ),
          ],
        ],
      );
    },
  );
}

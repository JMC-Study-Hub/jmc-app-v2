// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../shared/recovery_status.dart';
import 'resource_page.dart';

enum _ClassStatus {
  upcoming('Upcoming'),
  completed('Completed'),
  unavailable('Unavailable');

  const _ClassStatus(this.label);

  final String label;
}

// The labels and dates describe a fixed sample schedule, independent of today.
const _classFixtures = [
  (
    title: 'Working with equations',
    time: '12 December 2026, 5:00 PM IST',
    status: _ClassStatus.upcoming,
    note: 'Joining instructions are unavailable in this sample.',
  ),
  (
    title: 'Reading charts and tables',
    time: '5 December 2026, 5:00 PM IST',
    status: _ClassStatus.completed,
    note: 'This sample class has ended.',
  ),
  (
    title: 'Revision workshop',
    time: null,
    status: _ClassStatus.unavailable,
    note: 'Schedule details are unavailable.',
  ),
];

class LiveClassSchedulePage extends StatelessWidget {
  const LiveClassSchedulePage({super.key, this.showFixtures = false});

  final bool showFixtures;

  @override
  Widget build(BuildContext context) => ResourcePage(
    title: 'Live Class Schedule',
    children: !showFixtures
        ? const [
            StatusPanel(
              icon: Icons.calendar_month_outlined,
              title: 'Coming Soon',
              message:
                  'Your upcoming live classes will appear here when scheduling becomes available.',
            ),
          ]
        : [
            const Text('Sample schedule'),
            for (final classEntry in _classFixtures)
              Card(
                child: ListTile(
                  title: Text(classEntry.title),
                  subtitle: Text(
                    [
                      classEntry.status.label,
                      if (classEntry.time case final time?) time,
                      classEntry.note,
                    ].join('\n'),
                  ),
                ),
              ),
          ],
  );
}

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Offline screen scenarios independent of subscriptions and delivery.
enum NotificationPresentation {
  empty,
  populated,
  unavailable;

  static NotificationPresentation fromEnvironment() {
    const selection = String.fromEnvironment('NOTIFICATION_FIXTURE_SCENARIO');
    return values.where((fixture) => fixture.name == selection).firstOrNull ??
        empty;
  }
}

enum _NotificationFixture {
  notice('Sample notification', 'An example of how a notification appears.'),
  reminder('Sample reminder', 'An example reminder for this offline fixture.');

  const _NotificationFixture(this.title, this.message);

  final String title;
  final String message;
}

/// Read status for the local sample messages, owned by the navigation shell.
final class FixtureNotificationInbox extends ChangeNotifier {
  final _read = {_NotificationFixture.reminder};

  bool _isRead(_NotificationFixture item) => _read.contains(item);

  void _markRead(_NotificationFixture item) {
    if (_read.add(item)) notifyListeners();
  }
}

class NotificationPage extends StatelessWidget {
  const NotificationPage({
    super.key,
    required this.presentation,
    required this.inbox,
  });

  final NotificationPresentation? presentation;
  final FixtureNotificationInbox inbox;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Notifications')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: inbox,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: switch (presentation) {
            null => const [Text('Notifications are currently unavailable.')],
            NotificationPresentation.empty => const [
              Text('No notifications yet.'),
            ],
            NotificationPresentation.populated => [
              const Text('Synthetic notifications'),
              for (final item in _NotificationFixture.values)
                Card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ListTile(
                        title: Text(item.title),
                        subtitle: Text(item.message),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(inbox._isRead(item) ? 'Read' : 'Unread'),
                        ),
                      ),
                      if (!inbox._isRead(item))
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: TextButton(
                            onPressed: () => inbox._markRead(item),
                            child: const Text('Mark as read'),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
            NotificationPresentation.unavailable => const [
              Text('Notifications are unavailable in this offline fixture.'),
            ],
          },
        ),
      ),
    ),
  );
}

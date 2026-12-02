// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Offline screen scenarios independent of subscriptions and delivery.
enum NotificationPresentation { empty, populated, unavailable }

class NotificationPage extends StatelessWidget {
  const NotificationPage({super.key, required this.presentation});

  final NotificationPresentation presentation;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Notifications')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: switch (presentation) {
          NotificationPresentation.empty => const [
            Text('No notifications yet.'),
          ],
          NotificationPresentation.populated => const [
            Text('Synthetic notifications'),
            Card(
              child: ListTile(
                title: Text('Sample notification'),
                subtitle: Text('An example of how a notification appears.'),
              ),
            ),
            Card(
              child: ListTile(
                title: Text('Sample reminder'),
                subtitle: Text('An example reminder for this offline fixture.'),
              ),
            ),
          ],
          NotificationPresentation.unavailable => const [
            Text('Notifications are unavailable in this offline fixture.'),
          ],
        },
      ),
    ),
  );
}

import 'dart:async';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

String catalogueFailureMessage(Object? error) => switch (error) {
  SocketException() => 'You appear to be offline. Courses could not load.',
  TimeoutException() => 'Courses took too long to load.',
  FormatException() => 'The catalogue is unavailable.',
  _ => 'Could not load courses.',
};

class RecoveryStatus extends StatelessWidget {
  const RecoveryStatus({
    super.key,
    required this.message,
    required this.onRetry,
    this.retryLabel = 'Retry',
  });

  final String message;
  final VoidCallback onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(liveRegion: true, child: Text(message)),
      FilledButton(onPressed: onRetry, child: Text(retryLabel)),
    ],
  );
}

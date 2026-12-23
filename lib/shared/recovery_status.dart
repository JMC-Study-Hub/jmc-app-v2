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

class LoadingPulse extends StatefulWidget {
  const LoadingPulse({super.key, required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  State<LoadingPulse> createState() => _LoadingPulseState();
}

class _LoadingPulseState extends State<LoadingPulse>
    with SingleTickerProviderStateMixin {
  bool _animated = false;
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
    value: 1,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _controller.value = 1;
    } else if (!_animated) {
      _animated = true;
      _controller.repeat(reverse: true, count: 4);
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.label,
    excludeSemantics: true,
    liveRegion: true,
    child: FadeTransition(
      opacity: _controller.drive(Tween(begin: .6, end: 1.0)),
      child: widget.child,
    ),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}

class LoadingShape extends StatelessWidget {
  const LoadingShape({
    super.key,
    required this.height,
    this.width = double.infinity,
  });
  final double width, height;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.outlineVariant,
      borderRadius: BorderRadius.circular(8),
    ),
  );
}

class JmcCardSkeleton extends StatelessWidget {
  const JmcCardSkeleton({super.key, required this.label, this.lines = 3});

  final String label;
  final int lines;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.outlineVariant;
    return Semantics(
      label: label,
      liveRegion: true,
      excludeSemantics: true,
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Text(label, style: Theme.of(context).textTheme.labelLarge),
              for (var line = 0; line < lines; line++)
                FractionallySizedBox(
                  widthFactor: line == 0
                      ? 0.65
                      : line == lines - 1
                      ? 0.45
                      : 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: SizedBox(height: line == 0 ? 20 : 12),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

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
  Widget build(BuildContext context) => StatusPanel(
    message: message,
    icon: Icons.info_outline,
    action: FilledButton(onPressed: onRetry, child: Text(retryLabel)),
  );
}

class StatusPanel extends StatelessWidget {
  const StatusPanel({
    super.key,
    required this.message,
    this.title,
    this.icon,
    this.action,
  });

  final String message;
  final String? title;
  final IconData? icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon case final glyph?) ...[
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.primaryContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Icon(glyph, color: colors.onPrimaryContainer),
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (title case final title?) ...[
            Text(
              title,
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
          ],
          Semantics(
            liveRegion: true,
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          if (action case final action?) ...[
            const SizedBox(height: 12),
            action,
          ],
        ],
      ),
    );
  }
}

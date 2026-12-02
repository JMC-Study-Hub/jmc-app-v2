// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../shared/plain_fixture_text.dart';

/// Local visual states with no transport or authorization meaning.
enum VideoLessonScenario {
  unavailable('Video unavailable.'),
  loading('Loading video'),
  ready('Player preview ready'),
  buffering('Buffering video'),
  playbackError('Playback error.'),
  authenticationRequired('Authentication required.'),
  enrollmentRequired('Enrollment required.'),
  contentLocked('Content locked.'),
  dependencyUnavailable('Video dependency unavailable.');

  const VideoLessonScenario(this.message);

  final String message;
}

/// Standalone SCR-16 fixture without an application route or media source.
class VideoLessonPreview extends StatelessWidget {
  const VideoLessonPreview({
    super.key,
    required this.scenario,
    this.completed = false,
  });

  final VideoLessonScenario scenario;
  final bool completed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final showSampleControls =
        scenario == VideoLessonScenario.ready ||
        scenario == VideoLessonScenario.buffering;
    return Scaffold(
      appBar: AppBar(title: const Text('Video lesson')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('Synthetic video lesson · Development fixture'),
            Text('Sample video lesson', style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
            AspectRatio(
              aspectRatio: 16 / 9,
              child: ColoredBox(
                color: theme.colorScheme.primary,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (scenario == VideoLessonScenario.loading)
                          Icon(
                            Icons.hourglass_top,
                            color: theme.colorScheme.onPrimary,
                          ),
                        if (scenario == VideoLessonScenario.buffering)
                          Icon(Icons.sync, color: theme.colorScheme.onPrimary),
                        Text(
                          scenario.message,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: theme.colorScheme.onPrimary),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (showSampleControls) ...[
              const SizedBox(height: 8),
              const Text('Sample playback · Controls unavailable'),
              const LinearProgressIndicator(
                value: 0.25,
                semanticsLabel: 'Sample playback progress',
              ),
              const Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  IconButton(
                    tooltip: 'Play',
                    onPressed: null,
                    icon: Icon(Icons.play_arrow),
                  ),
                  Text('Sample time 0:30 / 2:00'),
                  IconButton(
                    tooltip: 'Fullscreen',
                    onPressed: null,
                    icon: Icon(Icons.fullscreen),
                  ),
                ],
              ),
              if (plainFixtureText(
                    '<p>Sample text for the offline video lesson.</p>',
                  )
                  case final description?)
                Text(description),
              Text(
                completed
                    ? 'Sample completion: complete'
                    : 'Sample completion: incomplete',
              ),
              const OutlinedButton(
                onPressed: null,
                child: Text('Mark complete'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

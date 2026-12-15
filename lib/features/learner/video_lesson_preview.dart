// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../shared/plain_fixture_text.dart';
import '../accounts_session/fixture_session_controller.dart';
import 'protected_vimeo_view.dart';
import 'vimeo_playback.dart';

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

/// SCR-16 video lesson and its offline visual fixture.
class VideoLessonPreview extends StatelessWidget {
  const VideoLessonPreview({
    super.key,
    required this.scenario,
    this.completed = false,
    this.title = 'Sample video lesson',
  }) : _fixture = true,
       _playbackGrant = null,
       _redemption = null,
       _session = null,
       _readingAvailable = null;

  const VideoLessonPreview.protectedUnavailable({
    super.key,
    required this.title,
  }) : scenario = VideoLessonScenario.unavailable,
       completed = false,
       _fixture = false,
       _playbackGrant = null,
       _redemption = null,
       _session = null,
       _readingAvailable = null;

  const VideoLessonPreview.protected({
    super.key,
    required this.title,
    required FixtureSessionController session,
    VimeoPlaybackGrant? grant,
    bool backendPlaybackEnabled = false,
  }) : scenario = VideoLessonScenario.unavailable,
       completed = false,
       _fixture = false,
       _session = session,
       _readingAvailable = null,
       _redemption = null,
       _playbackGrant = backendPlaybackEnabled ? grant : null;

  const VideoLessonPreview.redeem({
    super.key,
    required this.title,
    required FixtureSessionController session,
    required VimeoRedemption redemption,
    bool Function()? readingAvailable,
  }) : scenario = VideoLessonScenario.unavailable,
       completed = false,
       _fixture = false,
       _session = session,
       _readingAvailable = readingAvailable,
       _playbackGrant = null,
       _redemption = redemption;

  final VideoLessonScenario scenario;
  final bool completed;
  final String title;
  final bool _fixture;
  final VimeoPlaybackGrant? _playbackGrant;
  final VimeoRedemption? _redemption;
  final FixtureSessionController? _session;
  final bool Function()? _readingAvailable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final showSampleControls =
        _fixture &&
        (scenario == VideoLessonScenario.ready ||
            scenario == VideoLessonScenario.buffering);
    return Scaffold(
      appBar: AppBar(title: const Text('Video lesson')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_fixture)
              const Text('Synthetic video lesson · Development fixture'),
            Text(title, style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
            if (_redemption case final redemption?)
              ProtectedVimeoView.redeem(
                redemption: redemption,
                session: _session!,
                readingAvailable: _readingAvailable,
              )
            else if (_playbackGrant case final grant?)
              ProtectedVimeoView(grant: grant, session: _session!)
            else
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
                            Icon(
                              Icons.sync,
                              color: theme.colorScheme.onPrimary,
                            ),
                          Text(
                            scenario.message,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: theme.colorScheme.onPrimary,
                            ),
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

import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_repository/fixture_accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/fixture_session_controller.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/features/learner/video_lesson_preview.dart';
import 'package:jmc_app_v2/features/learner/vimeo_playback.dart';
import 'package:jmc_app_v2/main.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;

Future<void> _show(
  WidgetTester tester,
  VideoLessonScenario scenario, {
  bool completed = false,
}) => tester.pumpWidget(
  MaterialApp(
    home: VideoLessonPreview(scenario: scenario, completed: completed),
  ),
);

void main() {
  testWidgets(
    'ready placeholder is 16:9 with disabled controls and completion',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _show(tester, VideoLessonScenario.ready, completed: true);
      expect(
        find.text('Synthetic video lesson · Development fixture'),
        findsOneWidget,
      );
      expect(find.text('Sample video lesson'), findsOneWidget);
      expect(find.text('Player preview ready'), findsOneWidget);
      final size = tester.getSize(find.byType(AspectRatio));
      expect(size.width / size.height, closeTo(16 / 9, 0.001));
      expect(find.text('Sample time 0:30 / 2:00'), findsOneWidget);
      expect(
        find.text('Sample text for the offline video lesson.'),
        findsOneWidget,
      );
      final progress = find.byType(LinearProgressIndicator);
      expect(tester.widget<LinearProgressIndicator>(progress).value, 0.25);
      expect(find.byType(Slider), findsNothing);
      expect(find.byType(Image), findsNothing);
      expect(find.byIcon(Icons.download), findsNothing);
      expect(find.byIcon(Icons.share), findsNothing);
      expect(find.byType(IconButton), findsNWidgets(2));
      for (final icon in [Icons.play_arrow, Icons.fullscreen]) {
        final control = find.widgetWithIcon(IconButton, icon);
        expect(tester.widget<IconButton>(control).onPressed, isNull);
        await tester.tap(control);
      }
      final completion = find.widgetWithText(OutlinedButton, 'Mark complete');
      await tester.scrollUntilVisible(completion, 100);
      expect(tester.widget<OutlinedButton>(completion).onPressed, isNull);
      await tester.tap(completion);
      await tester.pumpAndSettle();
      expect(find.text('Sample completion: complete'), findsOneWidget);
    },
  );

  testWidgets('loading and buffering are injected, stable visual states', (
    tester,
  ) async {
    await _show(tester, VideoLessonScenario.loading);
    await tester.pumpAndSettle();
    expect(find.text('Loading video'), findsOneWidget);
    expect(find.byIcon(Icons.hourglass_top), findsOneWidget);
    expect(find.byTooltip('Play'), findsNothing);

    await _show(tester, VideoLessonScenario.buffering);
    await tester.pumpAndSettle();
    expect(find.text('Buffering video'), findsOneWidget);
    expect(find.byIcon(Icons.sync), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.play_arrow))
          .onPressed,
      isNull,
    );
    final incomplete = find.text('Sample completion: incomplete');
    await tester.scrollUntilVisible(incomplete, 100);
    expect(incomplete, findsOneWidget);
  });

  for (final (scenario, message) in [
    (VideoLessonScenario.unavailable, 'Video unavailable.'),
    (VideoLessonScenario.playbackError, 'Playback error.'),
    (VideoLessonScenario.authenticationRequired, 'Authentication required.'),
    (VideoLessonScenario.enrollmentRequired, 'Enrollment required.'),
    (VideoLessonScenario.contentLocked, 'Content locked.'),
    (
      VideoLessonScenario.dependencyUnavailable,
      'Video dependency unavailable.',
    ),
  ]) {
    testWidgets('${scenario.name} displays a message without media controls', (
      tester,
    ) async {
      await _show(tester, scenario);
      expect(find.text(message), findsOneWidget);
      expect(find.byType(IconButton), findsNothing);
      expect(find.byType(Slider), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text('Mark complete'), findsNothing);
      expect(find.byType(Image), findsNothing);
    });
  }

  testWidgets('controlled-live startup retains its separate catalogue gate', (
    tester,
  ) async {
    var requests = 0;
    final repository = ControlledCatalogueRepository(() {
      requests++;
      return const FixtureCourseRepository().fetch();
    });
    await tester.pumpWidget(
      JmcApp(repository: repository, source: CatalogueSource.controlledLive),
    );
    expect(find.byType(VideoLessonPreview), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Send one catalogue request'), findsOneWidget);
    expect(requests, 0);
  });

  testWidgets(
    'SCR-16 gates a grant, then disposes playback on session expiry',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      var now = fixture.fixtureClock;
      final session = FixtureSessionController(
        repository: FixtureAccountsRepository(clock: () => now),
        clock: () => now,
      );
      addTearDown(session.dispose);
      await session.login(
        LoginRequest(
          identifier: fixture.fixtureIdentifier,
          password: fixture.fixturePassword,
        ),
      );
      final grant = VimeoPlaybackGrant(
        page: Uri.parse('https://embed.example.com/player'),
        embeddingOrigin: Uri.parse('https://embed.example.com'),
        videoId: '185351',
        accountScope: session.accountScope!,
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        resourceHosts: const {},
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      final playerCalls = <String>[];
      MethodChannel? player;
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
        call,
      ) async {
        if (call.method == 'create') {
          player = MethodChannel('jmc/vimeo_player/${call.arguments['id']}');
          messenger.setMockMethodCallHandler(player!, (call) async {
            playerCalls.add(call.method);
            return null;
          });
          return 1;
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
        if (player != null) messenger.setMockMethodCallHandler(player!, null);
      });

      Future<void> show(bool enabled) => tester.pumpWidget(
        MaterialApp(
          home: VideoLessonPreview.protected(
            title: 'Protected lesson',
            session: session,
            grant: grant,
            backendPlaybackEnabled: enabled,
          ),
        ),
      );

      await show(false);
      expect(find.text('Video unavailable.'), findsOneWidget);
      expect(find.byType(AndroidView), findsNothing);
      expect(playerCalls, isEmpty);

      await show(true);
      await tester.pump();
      expect(find.byType(AndroidView), findsOneWidget);
      expect(playerCalls, ['start']);
      now = now.add(session.remainingAccessTime!);
      session.recheckClockExpiry();
      await tester.pump();
      expect(find.text('Video unavailable.'), findsOneWidget);
      expect(find.byType(AndroidView), findsNothing);
      expect(playerCalls, ['start', 'close']);
    },
  );
}

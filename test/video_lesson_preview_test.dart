// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/features/learner/video_lesson_preview.dart';
import 'package:jmc_app_v2/main.dart';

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
}

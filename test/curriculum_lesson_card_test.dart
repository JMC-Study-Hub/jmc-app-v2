import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/courses_contract/course_responses.dart';
import 'package:jmc_app_v2/features/learner/curriculum_lesson_card.dart';
import 'package:jmc_app_v2/shared/jmc_theme.dart';

CurriculumItem _lesson(
  int id,
  String title, {
  bool reading = true,
  bool completed = false,
  String? unlockReason,
}) => (
  id: id,
  topicId: id < 4 ? 1 : 2,
  title: title,
  type: CourseItemType.lesson,
  accessible: unlockReason == null,
  reason: unlockReason == null ? null : 'CONTENT_LOCKED',
  unlockMessage: unlockReason,
  mobileAvailable: reading,
  completed: completed,
);

const _longHindiTitle =
    'पाठ ०२ — शोध विधियाँ और संचार अध्ययन में उनके व्यावहारिक उपयोग';
const _longEnglishTitle =
    'Research approaches for studying audiences and public communication';
const _unlockReason = 'Complete the previous lesson to unlock';

void main() {
  testWidgets(
    'curriculum lesson cards fit long titles and gate the whole card',
    (tester) async {
      const boundary = ValueKey('curriculum fixture capture');
      final capture = Platform.environment['JMC_CAPTURE_CURRICULUM'] == '1';
      var lastOpened = 0;
      var theme = jmcTheme(reduceMotion: true);
      if (capture) {
        await tester.runAsync(() async {
          for (final (family, file) in [
            ('Roboto', 'Roboto-Regular.ttf'),
            ('Noto Sans Devanagari', 'NotoSansDevanagari-VF.ttf'),
            ('MaterialIcons', 'MaterialIcons-Regular.otf'),
          ]) {
            final bytes = File(
              'build/task94-final/fonts/$file',
            ).readAsBytesSync();
            final loader = FontLoader(family)
              ..addFont(Future.value(ByteData.sublistView(bytes)));
            await loader.load();
          }
        });
        theme = theme.copyWith(
          textTheme: theme.textTheme
              .apply(fontFamily: 'Roboto')
              .copyWith(
                bodyLarge: theme.textTheme.bodyLarge?.copyWith(
                  fontFamily: 'Roboto',
                  fontFamilyFallback: const ['Noto Sans Devanagari'],
                ),
              ),
        );
      }

      final cases = [
        (
          _lesson(1, 'Introduction to Research', reading: false),
          CurriculumLessonMedia.video,
        ),
        (_lesson(2, _longHindiTitle), CurriculumLessonMedia.reading),
        (_lesson(3, _longEnglishTitle), CurriculumLessonMedia.readingAndVideo),
        (
          _lesson(4, 'Research Ethics', completed: true),
          CurriculumLessonMedia.reading,
        ),
        (
          _lesson(5, 'Research Design', unlockReason: _unlockReason),
          CurriculumLessonMedia.reading,
        ),
      ];
      Future<void> show(Size size, double scale) async {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: RepaintBoundary(
              key: boundary,
              child: Scaffold(
                appBar: AppBar(title: const Text('Enrolled curriculum')),
                body: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    const Text('Research Methods · Design fixture'),
                    const SizedBox(height: 12),
                    for (final (lesson, media) in cases) ...[
                      if (lesson.id == 1 || lesson.id == 4)
                        Padding(
                          padding: const EdgeInsets.only(top: 8, bottom: 8),
                          child: Text(
                            lesson.id == 1
                                ? 'Unit 1 — Foundations'
                                : 'Unit 2 — Practice',
                          ),
                        ),
                      CurriculumLessonCard(
                        lesson: lesson,
                        number: lesson.id,
                        locked: !lesson.accessible,
                        available: lesson.accessible,
                        media: media,
                        onTap: () => lastOpened = lesson.id,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      addTearDown(() => tester.binding.setSurfaceSize(null));
      Future<void> screenshot(String filename) async {
        if (!capture) return;
        await tester.runAsync(() async {
          final surface = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(boundary),
          );
          final image = await surface.toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          File(
            'build/task94-final/$filename',
          ).writeAsBytesSync(data!.buffer.asUint8List());
          image.dispose();
        });
      }

      await show(const Size(410, 800), 1);
      expect(find.byIcon(Icons.play_circle_fill), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsNWidgets(4));
      expect(find.text('Available · Reading and video'), findsOneWidget);
      expect(find.text('Lesson 02'), findsNothing);
      expect(find.text(_unlockReason), findsOneWidget);
      await screenshot('curriculum-lesson-cards-fixture.png');
      await tester.tap(find.byIcon(Icons.play_circle_fill));
      expect(lastOpened, 1);
      await tester.tap(find.text(_longEnglishTitle));
      expect(lastOpened, 3);
      await tester.tap(find.text(_unlockReason));
      expect(lastOpened, 3);
      await show(const Size(320, 1020), 1.5);
      expect(find.text(_longHindiTitle), findsOneWidget);
      expect(find.text(_longEnglishTitle), findsOneWidget);
      expect(tester.takeException(), isNull);
      await screenshot('curriculum-lesson-cards-narrow-fixture.png');
    },
  );
}

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/features/catalogue/catalogue_page.dart';
import 'package:jmc_app_v2/features/catalogue/course.dart';
import 'package:jmc_app_v2/features/catalogue/course_details_metadata.dart';
import 'package:jmc_app_v2/features/catalogue/course_details_page.dart';
import 'package:jmc_app_v2/features/catalogue/course_discovery_tile.dart';
import 'package:jmc_app_v2/features/catalogue/course_thumbnail.dart';
import 'package:jmc_app_v2/features/catalogue/guest_thumbnail_cache.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/features/catalogue/wordpress_course_description.dart';
import 'package:jmc_app_v2/features/student_resources/article_repository.dart';
import 'package:jmc_app_v2/features/student_resources/live_articles_page.dart';
import 'package:jmc_app_v2/features/student_resources/live_class_schedule_page.dart';
import 'package:jmc_app_v2/shared/jmc_logo.dart';

import 'fixtures/ui_refinement_capture.dart';

final _snapshot = CourseCatalogue.fromJson(
  jsonDecode(
    File('assets/catalogue/jmc_catalogue_snapshot.json').readAsStringSync(),
  ),
);

class _Catalogue implements CourseRepository {
  @override
  Future<CourseCatalogue> fetch() async => _snapshot;
}

GuestThumbnailCache _images([Map<Uri, Uint8List> bytes = const {}]) =>
    GuestThumbnailCache(
      directory: () async =>
          throw const FileSystemException('Fixture memory only'),
      download: (uri) async =>
          bytes[uri] ??
          (throw const FileSystemException('No fixture thumbnail')),
    );

Future<void> _show(
  WidgetTester tester,
  Widget screen, {
  Size size = const Size(540, 980),
  double textScale = 1,
}) async {
  final theme = await refinementTheme(tester);
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      builder: (context, child) => refinementCapture(
        MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
      home: screen,
    ),
  );
  await tester.pumpAndSettle();
  if (captureUiRefinements) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await tester.pumpAndSettle();
  }
}

Object? _publicResponse(String file) =>
    (jsonDecode(File('build/ui-refinement/fixtures/$file').readAsStringSync())
        as Map)['response'];

Map<Uri, Uint8List> _publicImages() => {
  if (captureUiRefinements)
    for (final course in _snapshot.courses.where(
      (course) => {173275, 183055, 185351}.contains(course.id),
    ))
      course.thumbnailUrl!: File(
        'build/ui-refinement/fixtures/${course.id}.webp',
      ).readAsBytesSync(),
};

void main() {
  testWidgets(
    'refined catalogue uses 16:9 grid cards and keeps combined filters',
    (tester) async {
      final page = CourseThumbnailScope(
        cache: _images(_publicImages()),
        child: Scaffold(
          appBar: const JmcTabHeader(destination: 'Courses'),
          body: CataloguePage(
            repository: _Catalogue(),
            source: CatalogueSource.fixture,
            showAppBar: false,
          ),
        ),
      );
      await _show(tester, page, size: const Size(760, 810));
      final cards = find.byType(CourseDiscoveryTile);
      expect(
        tester.getTopLeft(cards.at(0)).dy,
        tester.getTopLeft(cards.at(1)).dy,
      );
      expect(find.byType(CourseFeaturedImage), findsWidgets);
      await tester.enterText(find.byType(TextFormField), 'journalism full course');
      await tester.tap(find.widgetWithText(ChoiceChip, 'Exam Preparation'));
      await tester.pumpAndSettle();
      expect(
        find.text('Canva Design Mastery: 50+ Creative Projects | Full Course'),
        findsNothing,
      );
      expect(find.text(_snapshot.courses.first.title), findsOneWidget);
      await captureRefinement(tester, '02-catalogue-search');
      await _show(tester, page, size: const Size(400, 960), textScale: 1.4);
      expect(
        tester.getTopLeft(cards.at(0)).dy,
        lessThan(tester.getTopLeft(cards.at(1)).dy),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'refined course details groups available sections and preserves the featured image',
    (tester) async {
      final course = _snapshot.courses.singleWhere(
        (course) => course.id == 185351,
      );
      final metadata = captureUiRefinements
          ? CourseDetailsMetadata.fromTutorJson(
              _publicResponse('native-185351.json'),
            )!
          : CourseDetailsMetadata(
              benefits: ['Fixture learning outcome'],
              requirements: ['Fixture requirement'],
              targetAudience: ['Fixture audience'],
              materials: ['Fixture study material'],
              priceType: NativeCoursePriceType.free,
            );
      final description = WordPressCourseDescription.fromJson(
        captureUiRefinements
            ? _publicResponse('wordpress-185351.json')
            : {
                'id': course.id,
                'slug': course.slug,
                'link': 'https://jmcstudyhub.com/${course.slug}/',
                'featured_media': 1,
                'title': {'rendered': course.title},
                'content': {
                  'rendered': '<p>Fixture description</p>',
                  'protected': false,
                },
                'excerpt': {'rendered': '', 'protected': false},
              },
        course.id,
      )!;
      await _show(
        tester,
        CourseThumbnailScope(
          cache: _images(_publicImages()),
          child: CourseDetailsPage(
            course: course,
            guestDemo: true,
            nativeMetadata: Future.value(metadata),
            wordpressDescription: Future.value(description),
          ),
        ),
        size: const Size(520, 960),
      );
      final featured = find.byType(CourseFeaturedImage);
      final dimensions = tester.getSize(featured);
      expect(dimensions.width / dimensions.height, closeTo(16 / 9, .001));
      expect(
        (tester.widget<CourseFeaturedImage>(featured)).fit,
        BoxFit.contain,
      );
      expect(find.byType(Chip), findsWidgets);
      await captureRefinement(tester, '05-featured-course-image');
      final descriptionCard = find.widgetWithText(Card, 'Course description');
      await tester.ensureVisible(descriptionCard);
      await tester.pumpAndSettle();
      expect(descriptionCard, findsOneWidget);
      if (captureUiRefinements) {
        await tester.scrollUntilVisible(find.text('Course requirements'), 200);
        await tester.pumpAndSettle();
      }
      await captureRefinement(tester, '01-course-details-sections');
      if (!captureUiRefinements) {
        for (final name in [
          'What you will learn',
          'Course requirements',
          'Who this course is for',
          'Study materials included',
          'Course access information',
        ]) {
          await tester.scrollUntilVisible(find.text(name), 120);
          expect(find.widgetWithText(Card, name), findsOneWidget);
        }
      }
    },
  );

  testWidgets('refined schedule uses a passive Coming Soon panel', (
    tester,
  ) async {
    await _show(tester, const LiveClassSchedulePage());
    expect(find.text('Coming Soon'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
    await captureRefinement(tester, '04-live-class-schedule');
  });

  testWidgets(
    'refined article results show text metadata without fetching media',
    (tester) async {
      final requests = <Uri>[];
      final repository = ArticleRepository(
        directory: () async =>
            throw const FileSystemException('Fixture memory only'),
        get: (uri) async {
          requests.add(uri);
          if (uri.path.endsWith('/categories')) {
            return (
              totalPages: 1,
              payload: [
                {
                  'id': 25,
                  'name': 'Film and visual communication',
                  'parent': 0,
                  'count': 2,
                },
                {'id': 2972, 'name': 'MCQ', 'parent': 0, 'count': 1},
              ],
            );
          }
          if (!uri.path.endsWith('/posts'))
            throw StateError('Unexpected fixture request');
          return (
            totalPages: 1,
            payload: [
              for (final (id, title) in [
                (
                  101,
                  'Understanding Cue Sheets in Film and Television Production',
                ),
                (
                  102,
                  'Camera Calibration Explained: How Cameras Understand the Real World',
                ),
              ])
                {
                  'id': id,
                  'title': {'rendered': title},
                  'categories': [25],
                  'featured_media': id + 10,
                  'date': '2026-12-12T08:00:00',
                  'author': 10,
                  '_embedded': {
                    'author': [
                      {'id': 10, 'name': 'Sample editorial byline'},
                    ],
                  },
                },
            ],
          );
        },
      );
      await _show(
        tester,
        LiveArticlesPage(
          repository: repository,
          session: ArticleBrowseSession(),
          images: _images(),
        ),
      );
      await tester.enterText(find.byType(TextField), 'film');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.textContaining('Sample editorial byline'), findsWidgets);
      expect(find.textContaining('Dec 12'), findsWidgets);
      expect(requests.last.queryParameters['search'], 'film');
      expect(requests.last.queryParameters['_embed'], 'author');
      expect(
        requests.last.queryParameters['_fields'],
        isNot(contains('featured_media')),
      );
      expect(
        requests.where((uri) => uri.pathSegments.contains('media')),
        isEmpty,
      );
      await captureRefinement(tester, '08-article-search');
    },
  );
}

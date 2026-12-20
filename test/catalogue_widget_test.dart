import 'dart:async';
import 'dart:io';

// Keep the SDK's Material library while it remains available in this toolchain.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/features/catalogue/course.dart';
import 'package:jmc_app_v2/features/catalogue/catalogue_page.dart';
import 'package:jmc_app_v2/features/catalogue/course_curriculum.dart';
import 'package:jmc_app_v2/features/catalogue/course_curriculum_fixture.dart';
import 'package:jmc_app_v2/features/catalogue/course_details_page.dart';
import 'package:jmc_app_v2/features/catalogue/course_details_metadata.dart';
import 'package:jmc_app_v2/features/catalogue/course_thumbnail.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/main.dart';
import 'package:jmc_app_v2/navigation_shell.dart';

import 'catalogue_test.dart' show post, response;
import 'fixtures/course_metadata_preview.dart' as preview;
import 'fixtures/ui_refinement_capture.dart';

class ControlledRepository implements CourseRepository {
  final requests = <Completer<CourseCatalogue>>[];

  @override
  Future<CourseCatalogue> fetch() {
    final request = Completer<CourseCatalogue>();
    requests.add(request);
    return request.future;
  }
}

Future<void> openCatalogue(
  WidgetTester tester,
  CourseRepository repository, {
  Map<int, CourseDetailsMetadata> syntheticDetailsByCourseId = const {},
  CurriculumViewer curriculumViewer = CurriculumViewer.guest,
}) async {
  final app = JmcApp(
    repository: repository,
    source: CatalogueSource.fixture,
    syntheticDetailsByCourseId: syntheticDetailsByCourseId,
    syntheticCurriculum: syntheticCurriculumByCourseId,
    curriculumViewer: curriculumViewer,
  );
  await tester.pumpWidget(app);
  await tester.tap(find.byKey(const ValueKey('home-view-all-courses')));
  await tester.pump();
}

void main() {
  testWidgets(
    'course details taxonomy opens the existing catalogue by native ID',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(700, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final theme = await refinementTheme(tester);
      final repository = ControlledRepository();
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme,
          builder: (_, child) => refinementCapture(child!),
          home: NavigationShell(
            fixtureMode: true,
            buildCatalogue: (key, _, _, onTaxonomy) => CataloguePage(
              key: key,
              repository: repository,
              source: CatalogueSource.fixture,
              onTaxonomy: onTaxonomy,
              showAppBar: false,
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('home-view-all-courses')));
      await tester.pump();
      Map<String, Object?> course(
        int id,
        String title,
        int category,
        int tag,
      ) => {
        ...post(),
        'ID': id,
        'post_title': title,
        'thumbnail_url': null,
        'course_category': [
          for (var i = 0; i < 2; i++)
            {
              'term_id': category,
              'name': 'Media studies',
              'slug': 'media-$category',
            },
        ],
        'course_tag': [
          for (var i = 0; i < 2; i++)
            {'term_id': tag, 'name': 'पत्रकारिता', 'slug': 'journalism-$tag'},
        ],
      };
      repository.requests.single.complete(
        CourseCatalogue.fromJson(
          response([
            course(81, 'Media Workshop', 31, 41),
            course(82, 'Media Seminar', 41, 31),
          ]),
        ),
      );
      await tester.pumpAndSettle();
      final search = find.byType(TextFormField);
      for (final id in [31, 41]) {
        expect(
          find.widgetWithText(ChoiceChip, 'Media studies (#$id)'),
          findsOneWidget,
        );
      }
      await tester.enterText(search, 'Media');
      await tester.tap(find.text('Media Workshop'));
      await tester.pumpAndSettle();
      final category = find.widgetWithText(ActionChip, 'Media studies');
      expect(category, findsOneWidget);
      await tester.ensureVisible(category);
      await tester.tap(category);
      await tester.pumpAndSettle();
      expect(find.text('Category: Media studies'), findsOneWidget);
      expect(tester.widget<TextFormField>(search).controller!.text, 'Media');
      expect(find.text('Media Seminar'), findsNothing);
      await captureRefinement(tester, 'stakeholder-taxonomy-category-fixture');
      await tester.tap(find.text('Media Workshop'));
      await tester.pumpAndSettle();
      final tag = find.widgetWithText(ActionChip, 'पत्रकारिता');
      expect(tag, findsOneWidget);
      await tester.ensureVisible(tag);
      await tester.tap(tag);
      await tester.pumpAndSettle();
      expect(find.text('Tag: पत्रकारिता'), findsOneWidget);
      expect(find.text('Media Seminar'), findsNothing);
      await captureRefinement(tester, 'stakeholder-taxonomy-tag-fixture');
      await tester.enterText(search, 'Seminar');
      await tester.pumpAndSettle();
      expect(find.text('No matching courses.'), findsOneWidget);
      final chip = find.byType(InputChip);
      tester.widget<InputChip>(chip).onDeleted!();
      await tester.pumpAndSettle();
      expect(find.text('Media Seminar'), findsOneWidget);
      expect(repository.requests, hasLength(1));
    },
  );
  testWidgets(
    'compact catalogue scrolls with enlarged text and restores its offset',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 500));
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(() => tester.binding.setSurfaceSize(null));
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(tester.view.resetViewInsets);
      final repository = ControlledRepository();
      await tester.pumpWidget(
        JmcApp(repository: repository, source: CatalogueSource.fixture),
      );
      await tester.tap(find.widgetWithText(NavigationDestination, 'Courses'));
      await tester.pump();
      repository.requests.single.complete(
        CourseCatalogue.fromJson(
          response([
            for (var index = 0; index < 20; index++)
              {
                ...post(),
                'ID': index + 1,
                'post_name': 'sample-$index',
                'post_title': 'Sample course $index',
              },
          ]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField), 'Sample');
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isFalse);

      final results = find.byKey(
        const PageStorageKey('course-catalogue-results'),
      );
      final course = find.text('Sample course 8');
      await tester.scrollUntilVisible(
        course,
        140,
        scrollable: find
            .descendant(of: results, matching: find.byType(Scrollable))
            .first,
      );
      await tester.pumpAndSettle();
      final offset = tester.widget<ListView>(results).controller!.offset;
      expect(offset, greaterThan(0));
      await tester.tap(course.hitTestable());
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Course details'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        tester.widget<ListView>(results).controller!.offset,
        closeTo(offset, 1),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'shows loading, then titles, categories and missing-image fallbacks',
    (tester) async {
      final repository = ControlledRepository();
      await openCatalogue(tester, repository);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      repository.requests.single.complete(
        await const FixtureCourseRepository().fetch(),
      );
      await tester.pumpAndSettle();
      expect(find.text('Fixture data'), findsOneWidget);
      expect(find.text('Algebra & Functions'), findsOneWidget);
      expect(find.text('Introduction to Biology'), findsOneWidget);
      expect(find.text('Mathematics'), findsWidgets);
      expect(
        find.descendant(
          of: find.byType(CourseFeaturedImage),
          matching: find.byIcon(Icons.school_outlined),
        ),
        findsNWidgets(2),
      );
    },
  );

  testWidgets('shows an empty catalogue and refreshes by pulling down', (
    tester,
  ) async {
    final repository = ControlledRepository();
    await openCatalogue(tester, repository);
    repository.requests.single.complete(CourseCatalogue.fromJson(response([])));
    await tester.pumpAndSettle();
    expect(find.text('No courses available.'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(repository.requests, hasLength(2));
    repository.requests.last.complete(
      await const FixtureCourseRepository().fetch(),
    );
    await tester.pumpAndSettle();
    expect(find.text('Introduction to Biology'), findsOneWidget);
  });

  testWidgets('shows a network error and retries on demand', (tester) async {
    final repository = ControlledRepository();
    await openCatalogue(tester, repository);
    repository.requests.single.completeError(const SocketException('Offline'));
    await tester.pumpAndSettle();
    expect(
      find.text('You appear to be offline. Courses could not load.'),
      findsOneWidget,
    );
    expect(repository.requests, hasLength(1));

    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(repository.requests, hasLength(2));
    repository.requests.last.complete(
      await const FixtureCourseRepository().fetch(),
    );
    await tester.pumpAndSettle();
    expect(find.text('Algebra & Functions'), findsOneWidget);
  });

  testWidgets('combines the local title search and category selection', (
    tester,
  ) async {
    final repository = ControlledRepository();
    await openCatalogue(tester, repository);
    repository.requests.single.complete(
      await const FixtureCourseRepository().fetch(),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'algebra');
    await tester.pumpAndSettle();
    expect(find.text('Algebra & Functions'), findsOneWidget);
    expect(find.text('Introduction to Biology'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Science'));
    await tester.pumpAndSettle();
    expect(find.text('No matching courses.'), findsOneWidget);
    expect(repository.requests, hasLength(1));
  });

  testWidgets(
    'opens the selected course and restores search and category on back',
    (tester) async {
      final repository = ControlledRepository();
      final catalogue = await const FixtureCourseRepository().fetch();
      await openCatalogue(
        tester,
        repository,
        syntheticDetailsByCourseId: preview.syntheticDetailsByCourseId,
      );
      repository.requests.single.complete(catalogue);
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField), 'algebra');
      await tester.tap(find.widgetWithText(ChoiceChip, 'Mathematics'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Algebra & Functions'));
      await tester.pumpAndSettle();

      final details = tester.widget<CourseDetailsPage>(
        find.byType(CourseDetailsPage),
      );
      expect(details.course, same(catalogue.courses.first));
      expect(details.curriculum, isNotEmpty);
      expect(repository.requests, hasLength(1));

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(CourseDetailsPage), findsNothing);
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        'algebra',
      );
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Mathematics'))
            .selected,
        isTrue,
      );
      expect(find.text('Algebra & Functions'), findsOneWidget);
      expect(find.text('Introduction to Biology'), findsNothing);
      expect(repository.requests, hasLength(1));
    },
  );

  testWidgets('shows unavailable states for a course with missing metadata', (
    tester,
  ) async {
    final repository = ControlledRepository();
    await openCatalogue(tester, repository);
    repository.requests.single.complete(
      CourseCatalogue.fromJson(
        response([
          {
            'ID': 9,
            'post_title': 'Course with no metadata',
            'post_name': 'no-metadata',
            'thumbnail_url': 'https://example.invalid/course.png',
          },
        ]),
      ),
    );
    await tester.pumpAndSettle();
    final courseImages = find.descendant(
      of: find.byType(CourseFeaturedImage),
      matching: find.byType(Image),
    );
    expect(courseImages, findsNothing);
    await tester.tap(find.text('Course with no metadata'));
    await tester.pumpAndSettle();

    expect(find.text('Categories'), findsNothing);
    expect(find.text('Tags'), findsNothing);
    expect(
      find.text('Curriculum unavailable for this course.'),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(CourseFeaturedImage),
        matching: find.byIcon(Icons.school_outlined),
      ),
      findsOneWidget,
    );
    expect(courseImages, findsNothing);
    expect(repository.requests, hasLength(1));
  });

  for (final viewer in CurriculumViewer.values) {
    testWidgets(
      'shows the ordered outline with no lesson actions for ${viewer.name}',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(400, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final repository = ControlledRepository();
        await openCatalogue(tester, repository, curriculumViewer: viewer);
        repository.requests.single.complete(
          await const FixtureCourseRepository().fetch(),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Algebra & Functions'));
        await tester.pumpAndSettle();

        expect(
          find.text('Synthetic fixture · ${viewer.label}'),
          findsOneWidget,
        );
        expect(
          find.text('Lesson access requires verified permissions.'),
          findsOneWidget,
        );
        final labels = [
          'Equations',
          '1. Reading an equation',
          '2. Solving one-step equations',
          'Functions',
          '3. Recognizing function patterns',
        ];
        for (var i = 1; i < labels.length; i++) {
          expect(
            tester.getTopLeft(find.text(labels[i])).dy,
            greaterThan(tester.getTopLeft(find.text(labels[i - 1])).dy),
          );
        }
        expect(
          find.text('Synthetic preview candidate · Public access unverified'),
          findsOneWidget,
        );
        expect(find.text('Restricted · Access unverified'), findsOneWidget);
        expect(find.text('Unavailable'), findsOneWidget);
        expect(find.byIcon(Icons.lock_outline), findsNWidgets(2));
        expect(find.byIcon(Icons.remove_circle_outline), findsOneWidget);

        final details = find.byType(CourseDetailsPage);
        for (final row
            in find
                .descendant(of: details, matching: find.byType(ListTile))
                .evaluate()
                .toList()) {
          final tile = row.widget as ListTile;
          expect(tile.onTap, isNull);
          expect(tile.onLongPress, isNull);
          await tester.ensureVisible(find.byWidget(tile));
          await tester.tap(find.byWidget(tile));
          await tester.pumpAndSettle();
          expect(details, findsOneWidget);
          expect(find.byType(Dialog), findsNothing);
        }
        expect(find.byType(Image), findsNothing);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('Course catalogue'), findsOneWidget);
        expect(repository.requests, hasLength(1));
      },
    );
  }

  testWidgets('renders labelled synthetic metadata without another fetch', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = ControlledRepository();
    await openCatalogue(
      tester,
      repository,
      syntheticDetailsByCourseId: preview.syntheticDetailsByCourseId,
    );
    repository.requests.single.complete(
      await const FixtureCourseRepository().fetch(),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Algebra & Functions'));
    await tester.pumpAndSettle();

    for (final label in [
      'Algebra & Functions',
      'Mathematics',
      'Synthetic fixture metadata',
      'Duration',
      '2 hours',
      'Course level',
      'Beginner',
      'Benefits',
      'Practice solving equations',
      'Recognize common function patterns',
      'Requirements',
      'Basic arithmetic',
      'Target audience',
      'Learners new to algebra',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.byType(Image), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(repository.requests, hasLength(1));
  });

  testWidgets(
    'hides empty and malformed fixture inputs and keeps valid items',
    (tester) async {
      final repository = ControlledRepository();
      await openCatalogue(
        tester,
        repository,
        syntheticDetailsByCourseId: {
          1: preview.syntheticCourseMetadata(
            duration: 42,
            level: '  ',
            benefits: <Object?>[
              '',
              false,
              ' Useful practice ',
              'Useful practice',
            ],
            requirements: 'wrong shape',
            targetAudience: <Object?>[null, ' '],
          ),
        },
      );
      repository.requests.single.complete(
        await const FixtureCourseRepository().fetch(),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Algebra & Functions'));
      await tester.pumpAndSettle();

      expect(find.text('Synthetic fixture metadata'), findsOneWidget);
      expect(find.text('Useful practice'), findsOneWidget);
      for (final label in [
        'Duration',
        'Course level',
        'Requirements',
        'Target audience',
      ]) {
        expect(find.text(label), findsNothing);
      }
      expect(repository.requests, hasLength(1));
    },
  );
}

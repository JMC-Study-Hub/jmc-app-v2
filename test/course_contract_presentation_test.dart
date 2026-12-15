// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/features/catalogue/course_contract_fixtures.dart';
import 'package:jmc_app_v2/features/catalogue/course_contract_presentation.dart';
import 'package:jmc_app_v2/features/catalogue/course_details_metadata.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/features/courses_contract/course_fixture_adapter.dart';
import 'package:jmc_app_v2/main.dart' as app;

import 'fixtures/tab_header_finder.dart';

final _fixture = courseContractFixtures[1]!;

CourseContractFixture _with({
  required CoursesFixtureResponse? details,
  required CoursesFixtureResponse? outline,
}) => (
  catalogueSlug: _fixture.catalogueSlug,
  courseId: _fixture.courseId,
  details: details,
  outline: outline,
);

CoursesFixtureResponse _outline(String topics) => CoursesFixtureResponse(
  200,
  '{"success":true,"data":{"course_id":101,"access_mode":"outline_only",'
  '"topics":$topics},"meta":{"request_id":"fixture-outline-test"}}',
);

Future<void> _openAlgebra(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('home-view-all-courses')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Algebra & Functions'));
  await tester.pumpAndSettle();
}

Future<void> _largeViewport(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(800, 1250));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

void main() {
  testWidgets(
    'explicit fixture maps ordered topics and inert lesson and quiz rows',
    (tester) async {
      await _largeViewport(tester);
      await tester.pumpWidget(
        const app.JmcApp(
          repository: FixtureCourseRepository(),
          source: CatalogueSource.fixture,
          contractFixtures: courseContractFixtures,
        ),
      );
      await tester.pumpAndSettle();
      await _openAlgebra(tester);

      expect(find.text('Synthetic contract fixtures'), findsOneWidget);
      expect(find.text('Mathematics'), findsOneWidget);
      expect(find.text('Algebra'), findsOneWidget);
      expect(
        find.text(
          'Practice reading equations & recognizing function patterns.',
        ),
        findsOneWidget,
      );
      expect(find.text('Advertised previews'), findsOneWidget);
      expect(find.text('Preview access is unverified.'), findsOneWidget);
      expect(find.text('Public outline · Access unverified'), findsOneWidget);
      final rows = [
        find.widgetWithText(ListTile, 'Reading an equation'),
        find.widgetWithText(ListTile, 'Equation practice'),
        find.widgetWithText(ListTile, 'Recognizing function patterns'),
      ];
      expect(find.text('Lesson'), findsNWidgets(2));
      expect(find.text('Quiz'), findsOneWidget);
      final ordered = [
        find.text('Equations'),
        rows[0],
        rows[1],
        find.text('Functions'),
        rows[2],
      ];
      for (var i = 1; i < ordered.length; i++) {
        expect(
          tester.getTopLeft(ordered[i]).dy,
          greaterThan(tester.getTopLeft(ordered[i - 1]).dy),
        );
      }
      for (final row in rows) {
        final tile = tester.widget<ListTile>(row);
        expect(tile.onTap, isNull);
        expect(tile.onLongPress, isNull);
        await tester.ensureVisible(row);
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(find.text('Course details'), findsOneWidget);
        expect(find.byType(Dialog), findsNothing);
      }
      expect(find.byType(Image), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(findTabHeader('Courses'), findsOneWidget);
    },
  );

  testWidgets('supplementary metadata stays separate from contract details', (
    tester,
  ) async {
    await _largeViewport(tester);
    final details = CoursesFixtureResponse(
      200,
      _fixture.details!.json.replaceFirst(
        '"title": "Algebra & Functions"',
        '"title": "Synthetic contract title"',
      ),
    );
    await tester.pumpWidget(
      app.JmcApp(
        repository: const FixtureCourseRepository(),
        source: CatalogueSource.fixture,
        contractFixtures: {
          1: _with(details: details, outline: _fixture.outline),
        },
        syntheticDetailsByCourseId: {
          1: CourseDetailsMetadata(duration: '2 hours'),
        },
      ),
    );
    await _openAlgebra(tester);
    expect(find.text('Synthetic contract title'), findsOneWidget);
    expect(find.text('Synthetic contract fixtures'), findsOneWidget);
    expect(find.text('Synthetic fixture metadata'), findsOneWidget);
    expect(find.text('2 hours'), findsOneWidget);
  });

  for (final (topics, message) in [
    ('[]', 'No topics in the public outline.'),
    (
      '[{"id":151,"title":"Empty topic","items":[]}]',
      'No items in this topic.',
    ),
  ]) {
    testWidgets(message, (tester) async {
      await _largeViewport(tester);
      await tester.pumpWidget(
        app.JmcApp(
          repository: const FixtureCourseRepository(),
          source: CatalogueSource.fixture,
          contractFixtures: {
            1: _with(details: _fixture.details, outline: _outline(topics)),
          },
        ),
      );
      await _openAlgebra(tester);
      expect(find.text(message), findsOneWidget);
      expect(find.byType(ListTile), findsNothing);
    });
  }

  const failure = CoursesFixtureResponse(
    503,
    '{"success":false,"error":{"code":"DEPENDENCY_UNAVAILABLE",'
    '"message":"Synthetic dependency unavailable."},"meta":{"request_id":"fixture-failure"}}',
  );
  for (final (scenario, details, outline, message) in [
    ('missing', null, null, 'is missing.'),
    (
      'malformed',
      const CoursesFixtureResponse(200, '{'),
      const CoursesFixtureResponse(200, '[]'),
      'could not be verified.',
    ),
    (
      'mismatched',
      CoursesFixtureResponse(
        200,
        _fixture.details!.json.replaceFirst('"id": 101', '"id": 999'),
      ),
      CoursesFixtureResponse(
        200,
        _fixture.outline!.json.replaceFirst(
          '"course_id": 101',
          '"course_id": 999',
        ),
      ),
      'could not be verified.',
    ),
    ('unavailable', failure, failure, 'is unavailable.'),
  ]) {
    testWidgets('$scenario contract fixtures fail closed', (tester) async {
      await _largeViewport(tester);
      await tester.pumpWidget(
        app.JmcApp(
          repository: const FixtureCourseRepository(),
          source: CatalogueSource.fixture,
          contractFixtures: {1: _with(details: details, outline: outline)},
        ),
      );
      await _openAlgebra(tester);
      expect(find.text('Course details fixture $message'), findsOneWidget);
      expect(find.text('Public outline fixture $message'), findsOneWidget);
      expect(find.text('Algebra & Functions'), findsOneWidget);
      expect(find.text('Advertised previews'), findsNothing);
      expect(find.byType(ListTile), findsNothing);
    });
  }

  test('description uses limited text markup and declines unsupported HTML', () {
    final details = CoursesFixtureResponse(
      200,
      _fixture.details!.json.replaceFirst(
        '<p>Practice reading equations &amp; recognizing function patterns.</p>',
        "<img src='https://example.invalid/image.png'><p>Unsupported fixture HTML</p>",
      ),
    );
    final presentation = CourseContractPresentation(
      _with(details: details, outline: _fixture.outline),
    );
    expect(presentation.details.state, CourseFixtureState.ready);
    expect(presentation.details.data?.description, isNull);
  });

  testWidgets(
    'controlled-live ignores an explicitly injected matching fixture',
    (tester) async {
      var requests = 0;
      final repository = ControlledCatalogueRepository(() {
        requests++;
        return const FixtureCourseRepository().fetch();
      });
      await tester.pumpWidget(
        app.JmcApp(
          repository: repository,
          source: CatalogueSource.controlledLive,
          contractFixtures: courseContractFixtures,
        ),
      );
      expect(requests, 0);
      await tester.tap(find.text('Send one catalogue request'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Algebra & Functions'));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic contract fixtures'), findsNothing);
      expect(find.text('Advertised previews'), findsNothing);
      expect(
        find.text('Curriculum unavailable for this course.'),
        findsOneWidget,
      );
      expect(requests, 1);
    },
  );
}

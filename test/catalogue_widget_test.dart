import 'dart:async';
import 'dart:io';

// Keep the SDK's Material library while it remains available in this toolchain.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/features/catalogue/course.dart';
import 'package:jmc_app_v2/features/catalogue/course_details_page.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/main.dart';

import 'catalogue_test.dart' show response;

class ControlledRepository implements CourseRepository {
  final requests = <Completer<CourseCatalogue>>[];

  @override
  Future<CourseCatalogue> fetch() {
    final request = Completer<CourseCatalogue>();
    requests.add(request);
    return request.future;
  }
}

Future<void> openCatalogue(WidgetTester tester, CourseRepository repository) =>
    tester.pumpWidget(
      JmcApp(repository: repository, source: CatalogueSource.fixture),
    );

void main() {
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
      expect(find.byIcon(Icons.image_not_supported_outlined), findsNWidgets(2));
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
    expect(find.text('Could not load courses.'), findsOneWidget);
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
      await openCatalogue(tester, repository);
      repository.requests.single.complete(catalogue);
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField), 'biology');
      await tester.tap(find.widgetWithText(ChoiceChip, 'Science'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Introduction to Biology'));
      await tester.pumpAndSettle();

      final details = tester.widget<CourseDetailsPage>(
        find.byType(CourseDetailsPage),
      );
      expect(details.course, same(catalogue.courses.last));
      expect(details.course.id, 2);
      expect(find.text('Introduction to Biology'), findsOneWidget);
      expect(find.text('Science'), findsOneWidget);
      expect(repository.requests, hasLength(1));

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(CourseDetailsPage), findsNothing);
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        'biology',
      );
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Science'))
            .selected,
        isTrue,
      );
      expect(find.text('Introduction to Biology'), findsOneWidget);
      expect(find.text('Algebra & Functions'), findsNothing);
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
          },
        ]),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Course with no metadata'));
    await tester.pumpAndSettle();

    expect(find.text('No categories available.'), findsOneWidget);
    expect(find.text('No tags available.'), findsOneWidget);
    expect(
      find.text(
        'Description, curriculum, and other course details are unavailable in the catalogue.',
      ),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.image_not_supported_outlined), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(repository.requests, hasLength(1));
  });
}

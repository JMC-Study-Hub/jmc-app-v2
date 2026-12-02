// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/features/catalogue/course.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/main.dart' as app;

class _CountingFixtureRepository implements CourseRepository {
  int loads = 0;

  @override
  Future<CourseCatalogue> fetch() {
    loads++;
    return const FixtureCourseRepository().fetch();
  }
}

Future<void> _select(WidgetTester tester, String label) async {
  await tester.tap(find.widgetWithText(NavigationDestination, label));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'default entry opens guest Home and Browse courses opens fixtures',
    (tester) async {
      app.main();
      await tester.pumpAndSettle();

      expect(find.widgetWithText(AppBar, 'Home'), findsOneWidget);
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        0,
      );
      expect(find.byType(TextFormField), findsNothing);
      expect(find.text('Send one catalogue request'), findsNothing);

      await tester.tap(find.widgetWithText(FilledButton, 'Browse courses'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Course catalogue'), findsOneWidget);
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        1,
      );
      expect(find.text('Fixture data'), findsOneWidget);
      expect(find.text('Algebra & Functions'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
    },
  );

  testWidgets(
    'all five destinations are selectable with clear guest placeholders',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repository = _CountingFixtureRepository();
      await tester.pumpWidget(
        app.JmcApp(repository: repository, source: CatalogueSource.fixture),
      );

      await _select(tester, 'Tests');
      expect(find.widgetWithText(AppBar, 'Tests'), findsOneWidget);
      expect(find.text('Coming Soon'), findsOneWidget);
      await _select(tester, 'My Learning');
      expect(find.widgetWithText(AppBar, 'My Learning'), findsOneWidget);
      expect(
        find.text('Sign in to view your courses. Sign-in is coming soon.'),
        findsOneWidget,
      );
      await _select(tester, 'Account');
      expect(find.widgetWithText(AppBar, 'Account'), findsOneWidget);
      expect(
        find.text('Guest account. Account features are coming soon.'),
        findsOneWidget,
      );
      expect(repository.loads, 0);

      await _select(tester, 'Courses');
      expect(find.widgetWithText(AppBar, 'Course catalogue'), findsOneWidget);
      await _select(tester, 'Home');
      expect(find.widgetWithText(AppBar, 'Home'), findsOneWidget);
      expect(repository.loads, 1);
    },
  );

  testWidgets(
    'Courses retains search and category across tabs and platform Back',
    (tester) async {
      final repository = _CountingFixtureRepository();
      await tester.pumpWidget(
        app.JmcApp(repository: repository, source: CatalogueSource.fixture),
      );
      await _select(tester, 'Courses');
      await tester.enterText(find.byType(TextFormField), 'biology');
      final science = find.widgetWithText(ChoiceChip, 'Science');
      await tester.tap(science);
      await tester.pumpAndSettle();

      await _select(tester, 'Tests');
      expect(find.byType(TextFormField).hitTestable(), findsNothing);
      await _select(tester, 'Courses');
      expect(find.text('Introduction to Biology'), findsOneWidget);
      expect(find.text('Algebra & Functions'), findsNothing);
      expect(tester.widget<ChoiceChip>(science).selected, isTrue);
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        'biology',
      );

      await tester.tap(find.text('Introduction to Biology'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Course details'), findsOneWidget);
      expect(
        find.text('Curriculum unavailable for this course.'),
        findsOneWidget,
      );
      expect(find.byType(NavigationBar), findsNothing);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Course catalogue'), findsOneWidget);
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        1,
      );
      expect(tester.widget<ChoiceChip>(science).selected, isTrue);
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        'biology',
      );
      expect(repository.loads, 1);
    },
  );
}

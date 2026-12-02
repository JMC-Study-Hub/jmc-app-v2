// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/features/catalogue/course_contract_fixtures.dart';
import 'package:jmc_app_v2/features/catalogue/course.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/features/learner/learner_presentation.dart';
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

Future<void> _platformBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'guest entry points open offline routes and Back restores the tab',
    (tester) async {
      app.main();
      await tester.pumpAndSettle();
      await _select(tester, 'My Learning');
      expect(
        find.text('Sign in to view your courses. Sign-in is coming soon.'),
        findsOneWidget,
      );
      final signIn = find.widgetWithText(FilledButton, 'Sign in');
      await tester.tap(signIn);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Login'), findsOneWidget);
      await _platformBack(tester);
      expect(find.widgetWithText(AppBar, 'My Learning'), findsOneWidget);
      expect(signIn, findsOneWidget);

      await _select(tester, 'Account');
      expect(
        find.text('Guest account. Account features are coming soon.'),
        findsOneWidget,
      );
      await tester.tap(signIn);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Login'), findsOneWidget);
      await _platformBack(tester);
      expect(find.widgetWithText(AppBar, 'Account'), findsOneWidget);

      final register = find.widgetWithText(OutlinedButton, 'Register');
      await tester.tap(register);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Registration'), findsOneWidget);
      await _platformBack(tester);
      expect(find.widgetWithText(AppBar, 'Account'), findsOneWidget);
      expect(register, findsOneWidget);
      expect(find.text('Synthetic learning data'), findsNothing);
    },
  );

  testWidgets('Login placeholders cannot collect credentials or submit', (
    tester,
  ) async {
    final repository = _CountingFixtureRepository();
    await tester.pumpWidget(
      app.JmcApp(repository: repository, source: CatalogueSource.fixture),
    );
    await _select(tester, 'My Learning');
    final signIn = find.widgetWithText(FilledButton, 'Sign in');
    await tester.tap(signIn);
    await tester.pumpAndSettle();

    expect(
      find.text('Authentication is unavailable in this development fixture.'),
      findsOneWidget,
    );
    expect(find.byType(EditableText), findsNothing);
    final placeholders = tester.widgetList<InputDecorator>(
      find.byType(InputDecorator),
    );
    expect(placeholders, hasLength(2));
    expect(
      placeholders.every((placeholder) => !placeholder.decoration.enabled),
      isTrue,
    );
    expect(tester.widget<FilledButton>(signIn).onPressed, isNull);
    final google = find.widgetWithText(OutlinedButton, 'Sign in with Google');
    expect(tester.widget<OutlinedButton>(google).onPressed, isNull);
    await tester.tap(signIn);
    await tester.tap(google);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Login'), findsOneWidget);
    await _platformBack(tester);
    expect(find.widgetWithText(AppBar, 'My Learning'), findsOneWidget);
    expect(signIn, findsOneWidget);
    expect(find.text('Continue Learning'), findsNothing);
    expect(repository.loads, 0);
  });

  testWidgets('Login opens registration and recovery with inactive submissions', (
    tester,
  ) async {
    await tester.pumpWidget(
      const app.JmcApp(
        repository: FixtureCourseRepository(),
        source: CatalogueSource.fixture,
      ),
    );
    await _select(tester, 'Account');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Register'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Registration'), findsOneWidget);
    expect(
      find.text(
        'Account creation will follow the existing JMC Study Hub registration process.',
      ),
      findsOneWidget,
    );
    final create = find.widgetWithText(FilledButton, 'Create account');
    expect(tester.widget<FilledButton>(create).onPressed, isNull);
    expect(find.byType(EditableText), findsNothing);
    await tester.tap(find.text('Back to Login'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Login'), findsOneWidget);

    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Password recovery'), findsOneWidget);
    final recover = find.widgetWithText(FilledButton, 'Recover password');
    expect(tester.widget<FilledButton>(recover).onPressed, isNull);
    expect(find.byType(EditableText), findsNothing);
    await _platformBack(tester);
    expect(find.widgetWithText(AppBar, 'Login'), findsOneWidget);
    await _platformBack(tester);
    expect(find.widgetWithText(AppBar, 'Account'), findsOneWidget);
  });

  testWidgets('direct Registration can switch to Login and return to Account', (
    tester,
  ) async {
    await tester.pumpWidget(
      const app.JmcApp(
        repository: FixtureCourseRepository(),
        source: CatalogueSource.fixture,
      ),
    );
    await _select(tester, 'Account');
    await tester.tap(find.widgetWithText(OutlinedButton, 'Register'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Back to Login'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Login'), findsOneWidget);
    await _platformBack(tester);
    expect(find.widgetWithText(AppBar, 'Account'), findsOneWidget);
  });

  testWidgets('registered Browse courses reuses the filtered catalogue', (
    tester,
  ) async {
    final repository = _CountingFixtureRepository();
    await tester.pumpWidget(
      app.JmcApp(
        repository: repository,
        source: CatalogueSource.fixture,
        learnerPresentation: LearnerPresentation.registered,
      ),
    );
    await _select(tester, 'My Learning');
    expect(find.text('Synthetic learning data'), findsOneWidget);
    expect(find.text('No courses in this fixture.'), findsOneWidget);
    expect(find.byType(Card), findsNothing);
    expect(repository.loads, 0);

    final browse = find.widgetWithText(FilledButton, 'Browse courses');
    await tester.tap(browse);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Course catalogue'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'biology');
    final science = find.widgetWithText(ChoiceChip, 'Science');
    await tester.tap(science);
    await tester.pumpAndSettle();

    await _select(tester, 'Account');
    await _select(tester, 'My Learning');
    await tester.tap(browse);
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(science).selected, isTrue);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      'biology',
    );
    expect(find.text('Algebra & Functions'), findsNothing);
    expect(repository.loads, 1);
  });

  testWidgets(
    'enrolled presentation shows sample progress without granting access',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repository = _CountingFixtureRepository();
      await tester.pumpWidget(
        app.JmcApp(
          repository: repository,
          source: CatalogueSource.fixture,
          contractFixtures: courseContractFixtures,
          learnerPresentation: LearnerPresentation.enrolled,
        ),
      );
      await _select(tester, 'My Learning');
      expect(find.text('Synthetic learning data'), findsOneWidget);
      expect(find.text('Sample learning course A'), findsOneWidget);
      expect(find.text('Sample learning course B'), findsOneWidget);
      expect(find.text('Sample progress 25%'), findsOneWidget);
      expect(find.text('Sample progress 60%'), findsOneWidget);
      final actions = find.widgetWithText(TextButton, 'Continue Learning');
      expect(actions, findsNWidgets(2));
      for (final button in tester.widgetList<TextButton>(actions)) {
        expect(button.onPressed, isNull);
      }
      for (final card in tester.widgetList<ListTile>(find.byType(ListTile))) {
        expect(card.onTap, isNull);
      }
      await tester.tap(actions.first);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'My Learning'), findsOneWidget);
      expect(repository.loads, 0);

      await _select(tester, 'Courses');
      await tester.tap(find.text('Algebra & Functions'));
      await tester.pumpAndSettle();
      expect(find.text('Preview access is unverified.'), findsOneWidget);
      final lesson = find.widgetWithText(ListTile, 'Reading an equation');
      expect(lesson.hitTestable(), findsOneWidget);
      expect(tester.widget<ListTile>(lesson).onTap, isNull);
      await tester.tap(lesson);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Course details'), findsOneWidget);
      expect(repository.loads, 1);
    },
  );

  for (final (presentation, label) in [
    (LearnerPresentation.registered, 'Registered'),
    (LearnerPresentation.enrolled, 'Enrolled'),
  ]) {
    testWidgets('$label Account shows only inactive synthetic entries', (
      tester,
    ) async {
      final repository = _CountingFixtureRepository();
      await tester.pumpWidget(
        app.JmcApp(
          repository: repository,
          source: CatalogueSource.fixture,
          learnerPresentation: presentation,
        ),
      );
      await _select(tester, 'Account');
      expect(find.text('Synthetic account · $label scenario'), findsOneWidget);
      for (final name in ['Profile', 'Settings', 'Support']) {
        final row = tester.widget<ListTile>(
          find.widgetWithText(ListTile, name),
        );
        expect(row.enabled, isFalse);
        expect(row.onTap, isNull);
      }
      expect(find.text('Unavailable'), findsNWidgets(3));
      expect(find.text('Sign in'), findsNothing);
      expect(repository.loads, 0);
    });
  }

  testWidgets('controlled-live bypasses the injected learner presentation', (
    tester,
  ) async {
    final repository = _CountingFixtureRepository();
    await tester.pumpWidget(
      app.JmcApp(
        repository: repository,
        source: CatalogueSource.controlledLive,
        learnerPresentation: LearnerPresentation.enrolled,
      ),
    );
    expect(find.text('Send one catalogue request'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Synthetic learning data'), findsNothing);
    expect(find.text('Sign in'), findsNothing);
    expect(find.text('Register'), findsNothing);
    expect(repository.loads, 0);
  });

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

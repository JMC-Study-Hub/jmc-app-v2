// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/features/catalogue/cached_catalogue_repository.dart';
import 'package:jmc_app_v2/features/catalogue/course_contract_fixtures.dart';
import 'package:jmc_app_v2/features/catalogue/course.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/features/courses_contract/course_fixture_adapter.dart';
import 'package:jmc_app_v2/features/learner/enrolled_curriculum_page.dart';
import 'package:jmc_app_v2/features/learner/learner_presentation.dart';
import 'package:jmc_app_v2/features/notifications/notification_page.dart';
import 'package:jmc_app_v2/main.dart' as app;

class _CountingFixtureRepository implements CourseRepository {
  int loads = 0;

  @override
  Future<CourseCatalogue> fetch() {
    loads++;
    return const FixtureCourseRepository().fetch();
  }
}

List<String> _captureClipboard(WidgetTester tester) {
  final copied = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') {
      final arguments = call.arguments as Map<Object?, Object?>;
      copied.add(arguments['text'] as String);
    }
    return null;
  });
  addTearDown(() {
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });
  return copied;
}

Future<void> _select(WidgetTester tester, String label) async {
  await tester.tap(find.widgetWithText(NavigationDestination, label));
  await tester.pumpAndSettle();
}

Future<void> _platformBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

const _progressEntry = 'Learning progress preview (development fixture)';

Future<void> _openProgress(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(OutlinedButton, _progressEntry));
  await tester.pumpAndSettle();
}

void main() {
  for (final presentation in [
    LearnerPresentation.guest,
    LearnerPresentation.registered,
  ]) {
    testWidgets('${presentation.name} has no enrolled curriculum entry', (
      tester,
    ) async {
      await tester.pumpWidget(
        app.JmcApp(
          repository: const FixtureCourseRepository(),
          source: CatalogueSource.fixture,
          learnerPresentation: presentation,
        ),
      );
      await _select(tester, 'My Learning');
      expect(
        find.text('Curriculum preview (development fixture)'),
        findsNothing,
      );
      expect(find.text(_progressEntry), findsNothing);
    });
  }

  testWidgets(
    'enrolled curriculum preserves fixture order and independent states',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repository = _CountingFixtureRepository();
      await tester.pumpWidget(
        app.JmcApp(
          repository: repository,
          source: CatalogueSource.fixture,
          learnerPresentation: LearnerPresentation.enrolled,
        ),
      );
      await _select(tester, 'My Learning');
      final entries = find.widgetWithText(
        TextButton,
        'Curriculum preview (development fixture)',
      );
      expect(entries, findsNWidgets(2));
      await tester.tap(entries.first);
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(AppBar, 'Enrolled curriculum'),
        findsOneWidget,
      );
      expect(find.text('Sample learning course A'), findsOneWidget);
      expect(find.text('Sample progress 25%'), findsOneWidget);
      expect(
        find.text('Synthetic curriculum · Development fixture'),
        findsOneWidget,
      );
      final rows = find.byType(ListTile);
      expect(
        tester
            .widgetList<ListTile>(rows)
            .map((row) => (row.title! as Text).data),
        ['Sample introduction', 'Sample core lesson', 'Sample practice quiz'],
      );
      for (final (index, labels) in [
        (
          0,
          [
            'Lesson',
            'Sample access: accessible',
            'Mobile available',
            'Completed',
          ],
        ),
        (
          1,
          [
            'Lesson',
            'Sample access: restricted',
            'Mobile available',
            'Incomplete',
            'Content locked',
          ],
        ),
        (
          2,
          [
            'Quiz',
            'Sample access: restricted',
            'Mobile unavailable',
            'Completion unavailable',
            'Dependency unavailable',
          ],
        ),
      ]) {
        final row = rows.at(index);
        for (final label in labels) {
          expect(
            find.descendant(of: row, matching: find.text(label)),
            findsOneWidget,
          );
        }
        expect(tester.widget<ListTile>(row).onTap, isNull);
        expect(tester.widget<ListTile>(row).onLongPress, isNull);
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(
          find.widgetWithText(AppBar, 'Enrolled curriculum'),
          findsOneWidget,
        );
      }
      await _openProgress(tester);
      expect(find.widgetWithText(AppBar, 'Learning progress'), findsOneWidget);
      expect(find.text('Sample progress 25%'), findsOneWidget);
      expect(
        find.text(
          'Learning progress synchronization is unavailable in this fixture.',
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widgetList<ListTile>(find.byType(ListTile))
            .map((row) => (row.title! as Text).data),
        ['Sample introduction', 'Sample core lesson', 'Sample practice quiz'],
      );
      for (final label in [
        'Completed',
        'Incomplete',
        'Completion unavailable',
        'Content locked',
        'Mobile unavailable',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      for (final row in tester.widgetList<ListTile>(find.byType(ListTile))) {
        expect(row.onTap, isNull);
        expect(row.onLongPress, isNull);
      }
      expect(find.text('Mark complete'), findsNothing);
      await _platformBack(tester);
      expect(
        find.widgetWithText(AppBar, 'Enrolled curriculum'),
        findsOneWidget,
      );
      await _platformBack(tester);
      expect(find.widgetWithText(AppBar, 'My Learning'), findsOneWidget);
      expect(entries, findsNWidgets(2));
      expect(
        tester
            .widget<TextButton>(
              find.widgetWithText(TextButton, 'Continue Learning').first,
            )
            .onPressed,
        isNull,
      );
      expect(repository.loads, 0);
    },
  );

  const empty =
      '{"success":true,"data":{"course_id":901,"items":[],'
      '"next_lesson_id":null,"resume_strategy":"first_incomplete_accessible",'
      '"progress_percent":0},"meta":{"request_id":"empty-curriculum"}}';
  for (final (fixture, message) in <(CoursesFixtureResponse?, String)>[
    (null, 'Curriculum fixture is missing.'),
    (
      CoursesFixtureResponse(200, empty),
      'No curriculum items in this fixture.',
    ),
    (
      CoursesFixtureResponse(200, '{'),
      'Curriculum fixture could not be verified.',
    ),
    (
      CoursesFixtureResponse(200, empty.replaceFirst('901', '902')),
      'Curriculum fixture could not be verified.',
    ),
    (
      CoursesFixtureResponse(
        503,
        '{"success":false,"error":'
        '{"code":"DEPENDENCY_UNAVAILABLE","message":"Synthetic failure"},'
        '"meta":{"request_id":"fixture-failure"}}',
      ),
      'Curriculum is unavailable in this fixture.',
    ),
  ]) {
    testWidgets(
      'curriculum fixture state ${fixture?.status} ${fixture?.json.length}: $message',
      (tester) async {
        await tester.pumpWidget(
          app.JmcApp(
            repository: const FixtureCourseRepository(),
            source: CatalogueSource.fixture,
            learnerPresentation: LearnerPresentation.enrolled,
            curriculumFixtures: {if (fixture != null) 901: fixture},
          ),
        );
        await _select(tester, 'My Learning');
        await tester.tap(
          find
              .widgetWithText(
                TextButton,
                'Curriculum preview (development fixture)',
              )
              .first,
        );
        await tester.pumpAndSettle();
        expect(find.text(message), findsOneWidget);
        expect(find.byType(ListTile), findsNothing);
        await _openProgress(tester);
        expect(find.text(message), findsOneWidget);
        final hasData = message == 'No curriculum items in this fixture.';
        expect(
          find.text('Sample progress 0%'),
          hasData ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('Sample progress unavailable.'),
          hasData ? findsNothing : findsOneWidget,
        );
        expect(find.byType(ListTile), findsNothing);
      },
    );
  }

  for (final percent in [0, 100]) {
    testWidgets(
      'progress uses the supplied $percent% without inferring completion',
      (tester) async {
        final fixture = enrolledCurriculumFixtures[901]!;
        await tester.pumpWidget(
          app.JmcApp(
            repository: const FixtureCourseRepository(),
            source: CatalogueSource.fixture,
            learnerPresentation: LearnerPresentation.enrolled,
            curriculumFixtures: {
              901: CoursesFixtureResponse(
                fixture.status,
                fixture.json.replaceFirst(
                  '"progress_percent": 25',
                  '"progress_percent": $percent',
                ),
              ),
            },
          ),
        );
        await _select(tester, 'My Learning');
        await tester.tap(
          find
              .widgetWithText(
                TextButton,
                'Curriculum preview (development fixture)',
              )
              .first,
        );
        await tester.pumpAndSettle();
        await _openProgress(tester);
        expect(find.text('Sample progress $percent%'), findsOneWidget);
        expect(find.text('Sample progress unavailable.'), findsNothing);
        expect(find.text('Completed'), findsOneWidget);
        expect(find.text('Incomplete'), findsOneWidget);
        expect(
          find.text(
            'Course completion and certificate eligibility are unverified.',
          ),
          percent == 100 ? findsOneWidget : findsNothing,
        );
      },
    );
  }

  testWidgets('guest Home shows notification availability by default', (
    tester,
  ) async {
    app.main();
    await tester.pumpAndSettle();
    final entry = find.byTooltip('Notifications');
    expect(entry, findsOneWidget);
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Notifications'), findsOneWidget);
    expect(
      find.text('Notifications are currently unavailable.'),
      findsOneWidget,
    );
    expect(find.byType(Card), findsNothing);
    await _platformBack(tester);
    expect(find.text('Welcome. Explore as a guest.'), findsOneWidget);
    expect(entry, findsOneWidget);
  });

  testWidgets(
    'fixture notifications can be marked as read and retain state on reopening',
    (tester) async {
      final repository = _CountingFixtureRepository();
      await tester.pumpWidget(
        app.JmcApp(
          repository: repository,
          source: CatalogueSource.fixture,
          learnerPresentation: LearnerPresentation.registered,
          notificationPresentation: NotificationPresentation.populated,
        ),
      );
      await tester.tap(find.byTooltip('Notifications'));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic notifications'), findsOneWidget);
      expect(find.text('No notifications yet.'), findsNothing);
      for (final title in ['Sample notification', 'Sample reminder']) {
        final row = find.widgetWithText(ListTile, title);
        final tile = tester.widget<ListTile>(row);
        expect(tile.onTap, isNull);
        expect(tile.onLongPress, isNull);
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(find.widgetWithText(AppBar, 'Notifications'), findsOneWidget);
      }
      expect(find.text('Unread'), findsOneWidget);
      expect(find.text('Read'), findsOneWidget);
      await tester.tap(find.text('Mark as read'));
      await tester.pumpAndSettle();
      expect(find.text('Unread'), findsNothing);
      expect(find.text('Read'), findsNWidgets(2));
      await _platformBack(tester);
      await tester.tap(find.byTooltip('Notifications'));
      await tester.pumpAndSettle();
      expect(find.text('Read'), findsNWidgets(2));
      await _platformBack(tester);
      expect(
        find.text('Welcome back. Explore the course catalogue.'),
        findsOneWidget,
      );
      expect(repository.loads, 0);
    },
  );

  testWidgets('unavailable notifications return to enrolled Home', (
    tester,
  ) async {
    final repository = _CountingFixtureRepository();
    await tester.pumpWidget(
      app.JmcApp(
        repository: repository,
        source: CatalogueSource.fixture,
        learnerPresentation: LearnerPresentation.enrolled,
        notificationPresentation: NotificationPresentation.unavailable,
      ),
    );
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Notifications'), findsOneWidget);
    expect(
      find.text('Notifications are unavailable in this offline fixture.'),
      findsOneWidget,
    );
    expect(find.text('No notifications yet.'), findsNothing);
    await _platformBack(tester);
    expect(
      find.text('Welcome back. Explore courses and sample learning progress.'),
      findsOneWidget,
    );
    expect(repository.loads, 0);
  });

  testWidgets(
    'guest entry points open offline routes and Back restores the tab',
    (tester) async {
      app.main();
      await tester.pumpAndSettle();
      await _select(tester, 'My Learning');
      expect(
        find.text(
          'Sign in to view your courses. Sign-in is currently unavailable.',
        ),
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
        find.text(
          'Guest account. Sign-in and registration are currently unavailable.',
        ),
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

    expect(find.text('Sign-in is currently unavailable.'), findsOneWidget);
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
    testWidgets('$label Account opens offline profile and settings', (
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
      for (final title in ['Help and Support', 'Legal and Privacy']) {
        expect(find.widgetWithText(ListTile, title), findsOneWidget);
      }
      await tester.tap(find.widgetWithText(ListTile, 'Student Profile'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Student Profile'), findsOneWidget);
      expect(find.text('Synthetic student profile'), findsOneWidget);
      final edit = find.widgetWithText(OutlinedButton, 'Edit profile');
      expect(tester.widget<OutlinedButton>(edit).onPressed, isNull);
      await tester.tap(edit);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Student Profile'), findsOneWidget);
      await _platformBack(tester);
      expect(find.text('Synthetic account · $label scenario'), findsOneWidget);

      await tester.tap(find.widgetWithText(ListTile, 'Account Settings'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Account Settings'), findsOneWidget);
      for (final action in ['Log out', 'Delete account']) {
        final button = find.widgetWithText(OutlinedButton, action);
        expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
        await tester.tap(button);
      }
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Account Settings'), findsOneWidget);
      expect(find.byType(EditableText), findsNothing);
      await _platformBack(tester);
      expect(find.text('Synthetic account · $label scenario'), findsOneWidget);
      expect(find.text('Sign in'), findsNothing);
      expect(repository.loads, 0);
    });
  }

  testWidgets('guest can open support without profile or settings access', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = _CountingFixtureRepository();
    await tester.pumpWidget(
      app.JmcApp(repository: repository, source: CatalogueSource.fixture),
    );
    await _select(tester, 'Account');
    expect(find.widgetWithText(ListTile, 'Student Profile'), findsNothing);
    expect(find.widgetWithText(ListTile, 'Account Settings'), findsNothing);
    await tester.tap(find.widgetWithText(ListTile, 'Help and Support'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Help and Support'), findsOneWidget);
    expect(find.text('support@jmcstudyhub.com'), findsOneWidget);
    expect(find.text('+91 82986 28674'), findsNWidgets(2));
    expect(find.textContaining('Tiger Chowk, Shatabdipuram'), findsOneWidget);
    expect(find.textContaining('Mr. Shyam Sundar'), findsOneWidget);
    final clipboard = _captureClipboard(tester);
    for (final label in [
      'Copy support email',
      'Copy telephone number',
      'Copy WhatsApp link',
    ]) {
      await tester.tap(find.byTooltip(label));
      await tester.pumpAndSettle();
    }
    expect(clipboard, [
      'support@jmcstudyhub.com',
      '+918298628674',
      'https://wa.me/918298628674',
    ]);
    await tester.tap(find.text('Account and sign-in'));
    await tester.pumpAndSettle();
    expect(find.text('Where can I start password recovery?'), findsOneWidget);
    await _platformBack(tester);
    expect(find.widgetWithText(AppBar, 'Account'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Student Profile'), findsNothing);
    expect(repository.loads, 0);
  });

  testWidgets('guest can copy official policy references pending V2 approval', (
    tester,
  ) async {
    await tester.pumpWidget(
      const app.JmcApp(
        repository: FixtureCourseRepository(),
        source: CatalogueSource.fixture,
      ),
    );
    await _select(tester, 'Account');
    await tester.tap(find.widgetWithText(ListTile, 'Legal and Privacy'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Legal and Privacy'), findsOneWidget);
    expect(find.text('Application disclosures'), findsOneWidget);
    expect(
      find.text('Paid courses are purchased on the website.'),
      findsOneWidget,
    );
    expect(find.textContaining('Approval for V2 is pending'), findsOneWidget);
    expect(find.textContaining('references Proctur'), findsOneWidget);
    expect(
      find.text('https://jmcstudyhub.com/privacy-policy/'),
      findsOneWidget,
    );
    expect(
      find.text('https://jmcstudyhub.com/terms-of-service/'),
      findsOneWidget,
    );
    final copied = _captureClipboard(tester);
    await tester.tap(find.byTooltip('Copy privacy policy link'));
    await tester.pumpAndSettle();
    expect(copied, ['https://jmcstudyhub.com/privacy-policy/']);
    expect(find.text('Copied to clipboard.'), findsOneWidget);
    expect(find.widgetWithText(AppBar, 'Legal and Privacy'), findsOneWidget);
    await _platformBack(tester);
    expect(find.widgetWithText(AppBar, 'Account'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Register'), findsOneWidget);
  });

  testWidgets('controlled-live bypasses the injected learner presentation', (
    tester,
  ) async {
    final repository = _CountingFixtureRepository();
    await tester.pumpWidget(
      app.JmcApp(
        repository: repository,
        source: CatalogueSource.controlledLive,
        learnerPresentation: LearnerPresentation.enrolled,
        notificationPresentation: NotificationPresentation.populated,
      ),
    );
    expect(find.text('Send one catalogue request'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Synthetic learning data'), findsNothing);
    expect(find.text('Sign in'), findsNothing);
    expect(find.text('Register'), findsNothing);
    expect(find.text('Discover New Courses'), findsNothing);
    expect(find.text('Help and Support'), findsNothing);
    expect(find.byTooltip('Notifications'), findsNothing);
    expect(find.byType(NotificationPage), findsNothing);
    expect(find.text(_progressEntry), findsNothing);
    expect(find.text('Curriculum preview (development fixture)'), findsNothing);
    expect(repository.loads, 0);
  });

  testWidgets(
    'default Home, category browsing and details use the saved actual catalogue',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1150));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const asset = 'assets/catalogue/jmc_catalogue_snapshot.json';
      final savedAsset = await tester.runAsync(
        () => rootBundle.loadString(asset, cache: false),
      );
      expect(savedAsset, isNotNull);
      await tester.pumpWidget(
        app.JmcApp(
          source: AppConfig.fromEnvironment().catalogueSource,
          repository: CachedCatalogueRepository(
            readCache: () async => null,
            readBundledSnapshot: () async => savedAsset!,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.widgetWithText(AppBar, 'Home'), findsOneWidget);
      expect(find.text('JMC Study Hub'), findsOneWidget);
      expect(find.text('Welcome. Explore as a guest.'), findsOneWidget);
      expect(find.text('Synthetic promotion'), findsNothing);
      expect(find.text('Discover New Courses'), findsOneWidget);
      expect(find.text('Saved JMC Study Hub catalogue'), findsOneWidget);
      expect(
        find.widgetWithText(ActionChip, 'AI & Creativity'),
        findsOneWidget,
      );
      expect(
        find.text(
          'UGC NET Mass Communication & Journalism Full Course (English Version)',
        ),
        findsOneWidget,
      );
      expect(find.text('My Enrolled Courses'), findsNothing);
      expect(find.text('Continue Learning'), findsNothing);
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        0,
      );
      expect(find.byType(TextFormField), findsNothing);
      expect(find.text('Send one catalogue request'), findsNothing);

      await tester.tap(find.widgetWithText(ActionChip, 'AI & Creativity'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Course catalogue'), findsOneWidget);
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        1,
      );
      expect(find.text('Saved JMC Study Hub catalogue'), findsOneWidget);
      expect(find.text('Algebra & Functions'), findsNothing);
      final course = find.text(
        'Canva Design Mastery: 50+ Creative Projects | Full Course',
      );
      expect(course, findsOneWidget);
      await tester.enterText(find.byType(TextFormField), 'Canva');
      await tester.pumpAndSettle();
      expect(find.textContaining('HeyGen AI'), findsNothing);
      await tester.tap(course);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Course details'), findsOneWidget);
      expect(course, findsOneWidget);
      expect(
        find.text('Description is unavailable in the catalogue.'),
        findsOneWidget,
      );
      expect(
        find.text('Curriculum unavailable for this course.'),
        findsOneWidget,
      );
      expect(
        find.text('You can purchase this course on our website.'),
        findsNothing,
      );
      expect(find.byType(Image), findsNothing);
    },
  );

  testWidgets('registered Home keeps enrolled sections hidden', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = _CountingFixtureRepository();
    await tester.pumpWidget(
      app.JmcApp(
        repository: repository,
        source: CatalogueSource.fixture,
        learnerPresentation: LearnerPresentation.registered,
      ),
    );
    expect(
      find.text('Welcome back. Explore the course catalogue.'),
      findsOneWidget,
    );
    expect(find.text('Discover New Courses'), findsOneWidget);
    expect(find.text('My Enrolled Courses'), findsNothing);
    expect(find.text('Continue Learning'), findsNothing);
    final quickLink = find.widgetWithText(OutlinedButton, 'My Learning');
    await tester.tap(quickLink);
    await tester.pumpAndSettle();
    expect(find.text('No courses in this fixture.'), findsOneWidget);
    expect(repository.loads, 0);
  });

  testWidgets('enrolled Home shows synthetic progress and inactive learning', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = _CountingFixtureRepository();
    await tester.pumpWidget(
      app.JmcApp(
        repository: repository,
        source: CatalogueSource.fixture,
        learnerPresentation: LearnerPresentation.enrolled,
      ),
    );
    expect(
      find.text('Welcome back. Explore courses and sample learning progress.'),
      findsOneWidget,
    );
    expect(find.text('My Enrolled Courses'), findsOneWidget);
    expect(find.text('Synthetic learning data'), findsOneWidget);
    expect(find.text('Sample learning course A'), findsOneWidget);
    expect(find.text('Sample progress 25%'), findsOneWidget);
    final course = find.widgetWithText(ListTile, 'Sample learning course A');
    expect(tester.widget<ListTile>(course).onTap, isNull);
    final action = find.widgetWithText(FilledButton, 'Continue Learning');
    expect(tester.widget<FilledButton>(action).onPressed, isNull);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Home'), findsOneWidget);
    expect(repository.loads, 0);
  });

  testWidgets('Home search and category use the retained catalogue', (
    tester,
  ) async {
    final repository = _CountingFixtureRepository();
    await tester.pumpWidget(
      app.JmcApp(repository: repository, source: CatalogueSource.fixture),
    );
    await tester.tap(find.text('Search courses'));
    await tester.pumpAndSettle();
    final search = find.byType(EditableText);
    expect(tester.widget<EditableText>(search).focusNode.hasFocus, isTrue);
    await tester.enterText(find.byType(TextFormField), 'algebra');
    await _select(tester, 'Home');
    await tester.tap(find.widgetWithText(ActionChip, 'Science'));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(search).controller.text, isEmpty);
    final science = find.widgetWithText(ChoiceChip, 'Science');
    expect(tester.widget<ChoiceChip>(science).selected, isTrue);
    expect(find.text('Introduction to Biology'), findsOneWidget);
    expect(find.text('Algebra & Functions'), findsNothing);
    await _select(tester, 'Home');
    await _select(tester, 'Courses');
    expect(tester.widget<ChoiceChip>(science).selected, isTrue);
    expect(repository.loads, 1);
  });

  testWidgets('Home discovery uses Course Details and platform Back', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = _CountingFixtureRepository();
    await tester.pumpWidget(
      app.JmcApp(
        repository: repository,
        source: CatalogueSource.fixture,
        contractFixtures: courseContractFixtures,
      ),
    );
    await tester.tap(find.widgetWithText(ListTile, 'Algebra & Functions'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Course details'), findsOneWidget);
    expect(find.text('Synthetic contract fixtures'), findsOneWidget);
    expect(find.text('Preview access is unverified.'), findsOneWidget);
    expect(
      tester
          .widget<ListTile>(
            find.widgetWithText(ListTile, 'Reading an equation'),
          )
          .onTap,
      isNull,
    );
    await _platformBack(tester);
    expect(find.widgetWithText(AppBar, 'Home'), findsOneWidget);
    expect(repository.loads, 0);
    expect(find.byType(Image), findsNothing);
  });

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
      expect(
        find.text('Practice tests are currently unavailable.'),
        findsOneWidget,
      );
      expect(find.byType(FilledButton), findsNothing);
      expect(find.byType(OutlinedButton), findsNothing);
      await _select(tester, 'My Learning');
      expect(find.widgetWithText(AppBar, 'My Learning'), findsOneWidget);
      expect(
        find.text(
          'Sign in to view your courses. Sign-in is currently unavailable.',
        ),
        findsOneWidget,
      );
      await _select(tester, 'Account');
      expect(find.widgetWithText(AppBar, 'Account'), findsOneWidget);
      expect(
        find.text(
          'Guest account. Sign-in and registration are currently unavailable.',
        ),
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
      expect(tester.testTextInput.isVisible, isFalse);
      await _platformBack(tester);
      expect(find.widgetWithText(AppBar, 'Home'), findsOneWidget);
      await _select(tester, 'Courses');
      expect(tester.widget<ChoiceChip>(science).selected, isTrue);
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        'biology',
      );
      expect(repository.loads, 1);
    },
  );

  testWidgets('Reduce Motion removes page and tab transition durations', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
      const app.JmcApp(
        repository: FixtureCourseRepository(),
        source: CatalogueSource.fixture,
      ),
    );
    expect(
      tester
          .widget<NavigationBar>(find.byType(NavigationBar))
          .animationDuration,
      Duration.zero,
    );
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    final route =
        ModalRoute.of(tester.element(find.text('No notifications yet.')))!
            as MaterialPageRoute<void>;
    expect(route.transitionDuration, Duration.zero);
    expect(route.reverseTransitionDuration, Duration.zero);
    await _platformBack(tester);
    expect(find.widgetWithText(AppBar, 'Home'), findsOneWidget);
  });
}

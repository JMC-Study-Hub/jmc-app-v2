// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/features/courses_contract/course_fixture_adapter.dart';
import 'package:jmc_app_v2/features/learner/reading_lesson_preview.dart';
import 'package:jmc_app_v2/main.dart';

const _preview =
    '{"id":941,"course_id":940,"title":"Sample reading",'
    '"content_html":"<p>First paragraph &amp; <strong>sample text</strong>.</p>'
    '<!-- hidden sample comment --><p>Second paragraph.</p>",'
    '"access_mode":"preview","can_complete":false}';
const _enrolled =
    '{"id":941,"course_id":940,"title":"Sample reading",'
    '"content_html":"<p>Synthetic enrolled reading text.</p>","completed":false}';

CoursesFixtureResponse _success(String data) => CoursesFixtureResponse(
  200,
  '{"success":true,"data":$data,"meta":{"request_id":"reading-fixture"}}',
);

CoursesFixtureResponse _failure(
  int status,
  String code,
) => CoursesFixtureResponse(
  status,
  '{"success":false,"error":{"code":"$code","message":"Hidden fixture diagnostic"},'
  '"meta":{"request_id":"reading-failure"}}',
);

Future<void> _show(
  WidgetTester tester,
  CoursesFixtureResponse? fixture, {
  ReadingLessonScenario scenario = ReadingLessonScenario.preview,
  int courseId = 940,
  int lessonId = 941,
}) => tester.pumpWidget(
  MaterialApp(
    home: ReadingLessonPreview(
      scenario: scenario,
      courseId: courseId,
      lessonId: lessonId,
      fixture: fixture,
    ),
  ),
);

void _expectNoReadingContent() {
  expect(find.text('Sample reading'), findsNothing);
  expect(find.textContaining('First paragraph'), findsNothing);
  expect(find.text('Synthetic enrolled reading text.'), findsNothing);
  expect(find.text('Mark complete'), findsNothing);
  expect(find.textContaining('hidden sample comment'), findsNothing);
}

void main() {
  testWidgets('preview decodes plain text and preserves paragraph breaks', (
    tester,
  ) async {
    await _show(tester, _success(_preview));
    expect(
      find.text('Synthetic reading lesson · Development fixture'),
      findsOneWidget,
    );
    expect(find.text('Sample reading'), findsOneWidget);
    expect(find.text('Reading preview fixture'), findsOneWidget);
    expect(
      find.text('Completion is unavailable in this preview.'),
      findsOneWidget,
    );
    expect(
      find.text('First paragraph & sample text.\n\nSecond paragraph.'),
      findsOneWidget,
    );
    expect(find.text('Mark complete'), findsNothing);
    expect(find.byType(ListView), findsOneWidget);
    expect(
      find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
      findsNothing,
    );
    expect(find.byType(Image), findsNothing);
  });

  for (final completed in [true, false]) {
    testWidgets(
      'enrolled reading shows sample completed=$completed with inert action',
      (tester) async {
        await _show(
          tester,
          _success(_enrolled.replaceFirst('false', '$completed')),
          scenario: ReadingLessonScenario.enrolled,
        );
        expect(find.text('Enrolled reading fixture'), findsOneWidget);
        expect(find.text('Synthetic enrolled reading text.'), findsOneWidget);
        expect(
          find.text(
            'Sample completion: ${completed ? 'complete' : 'incomplete'}',
          ),
          findsOneWidget,
        );
        final action = find.widgetWithText(OutlinedButton, 'Mark complete');
        expect(tester.widget<OutlinedButton>(action).onPressed, isNull);
        await tester.tap(action);
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Sample completion: ${completed ? 'complete' : 'incomplete'}',
          ),
          findsOneWidget,
        );
        expect(
          find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
          findsOneWidget,
        );
      },
    );
  }

  for (final markup in [
    "<a href='https://example.invalid'>embedded link</a>",
    "<img src='https://example.invalid/sample.png'>",
    '<video>embedded media</video>',
    '<p onclick=sample()>styled text</p>',
  ]) {
    testWidgets(
      'unsupported markup falls back without exposing the body: $markup',
      (tester) async {
        await _show(
          tester,
          _success(_preview.replaceFirst('<p>Second paragraph.</p>', markup)),
        );
        expect(
          find.text('Reading text is unavailable in this fixture.'),
          findsOneWidget,
        );
        expect(find.textContaining('First paragraph'), findsNothing);
        expect(find.byType(Image), findsNothing);
      },
    );
  }

  for (final (status, code, message) in [
    (401, 'AUTH_REQUIRED', 'Authentication required.'),
    (403, 'ENROLLMENT_REQUIRED', 'Enrollment required.'),
    (403, 'CONTENT_LOCKED', 'Content locked.'),
    (503, 'DEPENDENCY_UNAVAILABLE', 'Reading lesson dependency unavailable.'),
    (404, 'TEST_UNKNOWN', 'Reading lesson unavailable.'),
  ]) {
    testWidgets('fixture $status $code exposes only the safe state', (
      tester,
    ) async {
      await _show(
        tester,
        _failure(status, code),
        scenario: ReadingLessonScenario.enrolled,
      );
      expect(find.text(message), findsOneWidget);
      expect(find.text('Hidden fixture diagnostic'), findsNothing);
      _expectNoReadingContent();
    });
  }

  testWidgets('missing, malformed and contradictory fixtures have no body', (
    tester,
  ) async {
    await _show(tester, null);
    expect(find.text('Reading lesson fixture is missing.'), findsOneWidget);
    _expectNoReadingContent();
    for (final fixture in [
      const CoursesFixtureResponse(200, '{'),
      CoursesFixtureResponse(403, _success(_preview).json),
      _success(_preview.replaceFirst('false', 'true')),
      _success(_enrolled),
    ]) {
      await _show(tester, fixture);
      expect(
        find.text('Reading lesson fixture could not be verified.'),
        findsOneWidget,
      );
      _expectNoReadingContent();
    }
  });

  for (final scenario in ReadingLessonScenario.values) {
    testWidgets('${scenario.name} rejects either mismatched ID', (
      tester,
    ) async {
      final fixture = _success(
        scenario == ReadingLessonScenario.preview ? _preview : _enrolled,
      );
      await _show(tester, fixture, scenario: scenario, courseId: 999);
      expect(
        find.text('Reading lesson fixture could not be verified.'),
        findsOneWidget,
      );
      _expectNoReadingContent();
      await _show(tester, fixture, scenario: scenario, lessonId: 999);
      expect(
        find.text('Reading lesson fixture could not be verified.'),
        findsOneWidget,
      );
      _expectNoReadingContent();
    });
  }

  testWidgets('controlled-live keeps its separate request gate', (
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
    expect(find.byType(ReadingLessonPreview), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Send one catalogue request'), findsOneWidget);
    expect(requests, 0);
  });
}

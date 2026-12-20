import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_local/controlled_accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/connected_learner.dart';
import 'package:jmc_app_v2/features/accounts_session/fixture_session_controller.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/features/courses_contract/course_fixture_adapter.dart';
import 'package:jmc_app_v2/features/courses_contract/course_requests.dart';
import 'package:jmc_app_v2/features/courses_contract/quiz_overview.dart';
import 'package:jmc_app_v2/features/courses_repository/local_learning_repository.dart';
import 'package:jmc_app_v2/features/courses_repository/local_quiz_repository.dart';
import 'package:jmc_app_v2/features/quiz/local_quiz_overview.dart';
import 'package:jmc_app_v2/features/quiz/quiz_practice_question.dart';
import 'package:jmc_app_v2/main.dart';
import 'package:jmc_app_v2/shared/json_client.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixtures;
import 'fixtures/ui_refinement_capture.dart';

const _title = 'Media Research Quiz';
const _route = '/wp-json/jmc-mobile/v1/quizzes/26553';
const _quiz = {
  'quiz_id': 26553,
  'course_id': 26551,
  'title': _title,
  'settings': {
    'question_count': 5,
    'total_marks': 5,
    'time_limit_seconds': 300,
    'passing_grade': 60,
    'attempt_limit': 3,
    'answer_reveal': false,
  },
  'question_types': {
    'single_choice': 2,
    'multiple_choice': 1,
    'matching': 1,
    'ordering': 1,
  },
  'attempts_used': 0,
  'active_attempt_exists': false,
  'attempts_remaining': 3,
  'attempt_history': <Object?>[],
  'can_start': false,
  'can_submit': false,
  'mode': 'read_only',
};

final class _Harness {
  late final accounts = ControlledAccountsRepository((
    method,
    uri, {
    body,
    bearer,
    onResponse,
  }) async {
    if (uri.path == AccountsEndpoints.logout.route) {
      return (
        status: 200,
        payload: jsonDecode(fixtures.success({'revoked': true})),
      );
    }
    expect(uri.path, AccountsEndpoints.login.route);
    return (
      status: 200,
      payload: jsonDecode(
        fixtures.success({
          ...fixtures.session(),
          'user': {
            'id': approvedLocalStudents[body!['identifier']],
            'display_name': 'Fixture learner',
          },
        }),
      ),
    );
  });

  late final session = FixtureSessionController(
    repository: accounts,
    clock: () => fixtures.fixtureClock,
  );
  late final courses = controlledLocalCourses(
    session: session,
    request: _request,
  );
  late final repository = LocalQuizRepository(
    session: session,
    request: _request,
  );
  Future<JsonResponse> _request(
    String method,
    Uri uri, {
    Map<String, Object?>? body,
    String? bearer,
    void Function(int, Duration)? onResponse,
  }) async {
    requests++;
    expect(uri.origin, 'https://jmc-dev.local');
    expect(uri.path, _route);
    expect(method, 'GET');
    expect(uri.hasQuery, isFalse);
    expect(body, isNull);
    expect(bearer, isNotNull);
    return pending == null ? response : pending!.future;
  }

  int requests = 0;
  Completer<JsonResponse>? pending;
  JsonResponse response = (
    status: 200,
    payload: jsonDecode(fixtures.success(_quiz)),
  );

  Future<void> login([String username = 'jmc_test_quiz_01']) => session.login(
    LoginRequest(identifier: username, password: fixtures.fixturePassword),
  );

  void dispose() {
    repository.dispose();
    courses.dispose();
    session.dispose();
  }
}

void main() {
  test(
    'quiz read contract validates identity, metadata and read-only capabilities',
    () {
      final request = CoursesRequests.quizOverview(26551, 26553);
      final parsed =
          request.parse(CoursesFixtureResponse.success(_quiz))
              as CoursesSuccess<QuizOverview>;
      expect(parsed.data.questionTypes.values, [2, 1, 1, 1]);
      expect(parsed.data.attemptsRemaining, 3);
      expect(parsed.data.canStart || parsed.data.canSubmit, isFalse);
      final active =
          request.parse(
                CoursesFixtureResponse.success({
                  ..._quiz,
                  'attempts_used': 1,
                  'attempts_remaining': 2,
                  'active_attempt_exists': true,
                  'attempt_history': [
                    {'attempt_id': 9, 'status': 'attempt_started'},
                  ],
                }),
              )
              as CoursesSuccess<QuizOverview>;
      expect(active.data.activeAttemptExists, isTrue);
      for (final changes in [
        {'quiz_id': 26554},
        {'course_id': 26555},
        {'can_start': true},
        {'can_submit': true},
        {
          'question_types': {'single_choice': 3},
        },
        {'attempts_remaining': 1},
        {
          'questions': [
            {'correct_answer': 'fixture'},
          ],
        },
      ]) {
        expect(
          () => request.parse(
            CoursesFixtureResponse.success({..._quiz, ...changes}),
          ),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'quiz access is limited to the approved account and exact GET route',
    () async {
      final h = _Harness();
      addTearDown(h.dispose);
      expect(await h.repository.overview(), isNull);
      await h.login('jmc_test_student_01');
      expect(await h.repository.overview(), isNull);
      await h.login();
      expect(h.courses.accountOutsideLearningScope, isTrue);
      expect(await h.courses.learning(), isNull);
      final otherCourse = LocalLearningRepository(
        h.courses,
        completionEnabled: true,
      );
      expect(otherCourse.canRead || otherCourse.canSubmitCourse, isFalse);
      expect(await otherCourse.entitlement(), isNull);
      expect(
        await h.repository.overview(),
        isA<AccountsSuccess<QuizOverview>>(),
      );
      expect(h.requests, 1);
      expect(LocalQuizRepository.overviewRoute, (
        path: _route,
        method: 'GET',
        query: null,
        bearer: true,
        body: false,
      ));
    },
  );

  test(
    'a delayed quiz response is discarded after switching accounts',
    () async {
      final h = _Harness();
      addTearDown(h.dispose);
      await h.login();
      final pending = h.pending = Completer<JsonResponse>();
      final overview = h.repository.overview();
      await h.login('jmc_test_student_01');
      pending.complete(h.response);
      expect(await overview, isNull);
      expect(h.requests, 1);
    },
  );

  testWidgets('Tests opens the authorized overview and clears it on logout', (
    tester,
  ) async {
    final h = _Harness();
    await h.login();
    final learner = ConnectedLearner(
      accounts: h.accounts,
      session: h.session,
      courses: h.courses,
      localQuiz: h.repository,
      bootstrap: () async => null,
    );
    await tester.pumpWidget(
      JmcApp.guestDemo(
        repository: const FixtureCourseRepository(),
        connectedLearner: learner,
      ),
    );
    await tester.pumpAndSettle();
    expect(h.requests, 0);
    await tester.tap(find.widgetWithText(NavigationDestination, 'Tests'));
    await tester.pumpAndSettle();
    expect(find.text(_title), findsOneWidget);
    expect(find.text('5 minutes'), findsOneWidget);
    expect(find.text('60%'), findsOneWidget);
    expect(find.text('3 of 3'), findsOneWidget);
    expect(find.text('Start Quiz'), findsNothing);
    expect(h.requests, 1);
    await h.session.signOut();
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    expect(find.text('Coming Soon'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'overview loading, locked, disabled and invalid responses are recoverable',
    (tester) async {
      final h = _Harness();
      addTearDown(h.dispose);
      await h.login();
      h.pending = Completer<JsonResponse>();
      await _show(tester, LocalQuizOverview(repository: h.repository));
      expect(find.text('Loading quiz details…'), findsOneWidget);
      h.pending!.complete((
        status: 403,
        payload: jsonDecode(fixtures.jmcError('CONTENT_LOCKED')),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Quiz locked'), findsOneWidget);
      expect(find.text(_title), findsNothing);
      h.pending = null;
      h.response = (
        status: 503,
        payload: jsonDecode(fixtures.jmcError('DEPENDENCY_UNAVAILABLE')),
      );
      await tester.tap(find.text('Check access'));
      await tester.pumpAndSettle();
      expect(find.text('Quiz unavailable'), findsOneWidget);
      expect(h.session.presentation.status, FixtureSessionStatus.authenticated);
      h.response = (
        status: 200,
        payload: jsonDecode(fixtures.success({..._quiz, 'can_submit': true})),
      );
      await tester.tap(find.text('Check availability'));
      await tester.pumpAndSettle();
      expect(find.text('Quiz details could not be loaded.'), findsOneWidget);
      h.response = (status: 200, payload: jsonDecode(fixtures.success(_quiz)));
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text(_title), findsOneWidget);
      expect(find.text('Submit Quiz'), findsNothing);
      await captureRefinement(tester, 'quiz-readonly-01-overview-fixture');
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final (kind, prompt, options, matchingPrompts, screenshot) in const [
    (
      QuizQuestionKind.singleChoice,
      'Which method uses a standardized questionnaire?',
      ['Interview', 'Survey', 'Observation'],
      <String>[],
      '02-single-choice',
    ),
    (
      QuizQuestionKind.multipleChoice,
      'Which materials can be primary research sources?',
      ['Interview transcript', 'Field notes', 'Literature review'],
      <String>[],
      '03-multiple-choice',
    ),
    (
      QuizQuestionKind.matching,
      'मीडिया अनुसंधान में प्रत्येक पद्धति का मिलान करें।',
      ['Questionnaire', 'Field notes'],
      ['सर्वेक्षण', 'अवलोकन'],
      '04-matching',
    ),
    (
      QuizQuestionKind.ordering,
      'Arrange the stages of a research study.',
      ['Collect data', 'Define the research question', 'Analyze findings'],
      <String>[],
      '05-ordering',
    ),
  ]) {
    testWidgets(
      'fixture question control ${kind.name} supports local interactions',
      (tester) async {
        await _show(
          tester,
          QuizPracticeQuestionCard(
            question: QuizPracticeQuestion(
              kind: kind,
              prompt: prompt,
              options: options,
              matchingPrompts: matchingPrompts,
            ),
          ),
        );
        switch (kind) {
          case QuizQuestionKind.singleChoice:
            await tester.tap(find.text('Interview'));
            await tester.tap(find.text('Survey'));
            await tester.pumpAndSettle();
            expect(
              tester
                  .widget<RadioGroup<String>>(find.byType(RadioGroup<String>))
                  .groupValue,
              'Survey',
            );
          case QuizQuestionKind.multipleChoice:
            await tester.tap(find.text('Interview transcript'));
            await tester.pump();
            await tester.tap(find.text('Field notes'));
            await tester.pumpAndSettle();
            expect(
              tester
                  .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
                  .map((box) => box.value),
              [true, true, false],
            );
          case QuizQuestionKind.matching:
            await tester.tap(
              find.byType(DropdownButtonFormField<String>).first,
            );
            await tester.pumpAndSettle();
            await tester.tap(find.text('Questionnaire').last);
            await tester.pumpAndSettle();
            expect(find.text('Questionnaire'), findsOneWidget);
            expect(find.text('Choose a match'), findsOneWidget);
          case QuizQuestionKind.ordering:
            await tester.tap(
              find.byTooltip('Move Define the research question up'),
            );
            await tester.pumpAndSettle();
            expect(
              tester.getTopLeft(find.text('Define the research question')).dy,
              lessThan(tester.getTopLeft(find.text('Collect data')).dy),
            );
        }
        expect(find.text('Submit Quiz'), findsNothing);
        await captureRefinement(tester, 'quiz-readonly-$screenshot-fixture');
        tester.platformDispatcher.textScaleFactorTestValue = 1.6;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.binding.setSurfaceSize(const Size(320, 640));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
}

Future<void> _show(WidgetTester tester, Widget content) async {
  final theme = await refinementTheme(tester);
  await tester.binding.setSurfaceSize(const Size(430, 780));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      builder: (_, child) => refinementCapture(child!),
      home: Scaffold(
        appBar: AppBar(title: const Text('Tests')),
        body: ListView(padding: const EdgeInsets.all(16), children: [content]),
      ),
    ),
  );
}

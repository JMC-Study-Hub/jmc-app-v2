import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_repository/accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/fixture_session_controller.dart';
import 'package:jmc_app_v2/features/courses_contract/course_fixture_adapter.dart';
import 'package:jmc_app_v2/features/courses_contract/course_requests.dart';
import 'package:jmc_app_v2/features/courses_contract/quiz_attempt.dart';
import 'package:jmc_app_v2/features/courses_contract/quiz_overview.dart';
import 'package:jmc_app_v2/features/courses_repository/local_quiz_repository.dart';
import 'package:jmc_app_v2/features/quiz/local_quiz_overview.dart';
import 'package:jmc_app_v2/features/quiz/quiz_attempt_flow.dart';
import 'package:jmc_app_v2/features/quiz/quiz_draft.dart';
import 'package:jmc_app_v2/features/quiz/quiz_exam_page.dart';
import 'package:jmc_app_v2/shared/json_client.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;
import 'fixtures/stage_a_rc1.dart';

const _course = 780;
const _quiz = 781;
const _attempt = 951;
const _path = '/wp-json/jmc-mobile/v1/quizzes/$_quiz/attempts';
const _startedAt = '2026-12-21T10:00:00Z';
const _deadline = '2026-12-21T10:01:30Z';
const _types = ['single_choice', 'multiple_choice', 'matching', 'ordering'];
const _settings = {
  'question_count': 4,
  'time_limit_seconds': 90,
  'passing_grade': 60,
  'total_marks': 10,
  'attempt_limit': 7,
  'answer_reveal': false,
};
String _token(int value) => value.toRadixString(16).padLeft(64, '0');

List<Map<String, Object?>> _options(int first, int count) => [
  for (var index = 0; index < count; index++)
    {'id': _token(first + index), 'text': 'Option ${index + 1}'},
];

List<Map<String, Object?>> _questions({int firstToken = 10}) => [
  for (final (index, type) in _types.indexed)
    {
      'question_id': index + 1,
      'type': type,
      'title': 'Question ${index + 1}',
      'description': '',
      'instruction': 'Choose an answer.',
      'required': index == 0,
      if (type == 'matching') ...{
        'left': _options(30, 5),
        'right': _options(40, 5),
      } else
        'options': _options(
          index == 0 ? firstToken : (index + 1) * 100,
          index == 3 ? 6 : 3,
        ),
    },
];

Map<String, Object?> _active({
  bool expired = false,
  bool writable = true,
  int firstToken = 10,
}) => {
  'attempt_id': _attempt,
  'status': expired ? 'expired_pending' : 'attempt_started',
  'server_now': expired ? _deadline : _startedAt,
  'deadline': _deadline,
  'remaining_seconds': expired ? 0 : 90,
  'timer_visible': false,
  'answer_reveal': false,
  'can_submit': !expired && writable,
  'can_expire': expired && writable,
  if (!expired && writable) 'questions': _questions(firstToken: firstToken),
};

Map<String, Object?> _result({bool timeout = false}) => {
  'attempt_id': _attempt,
  'status': timeout ? 'attempt_timeout' : 'attempt_ended',
  'result': timeout ? null : 'fail',
  'total_marks': 10,
  'earned_marks': timeout ? 0 : 2,
  'percent': timeout ? 0 : 20,
  'answered': timeout ? 0 : 3,
  'total_questions': 4,
  'started_at': _startedAt,
  'ended_at': _deadline,
  'duration_seconds': 90,
  'deadline': _deadline,
  'answer_reveal': false,
};

JsonResponse _ok(Map<String, Object?> data) =>
    (status: 200, payload: jsonDecode(fixture.success(data)));
JsonResponse _error(int status, String code) =>
    (status: status, payload: jsonDecode(fixture.jmcError(code)));

class _Accounts implements AccountsRepository {
  int id = 101;
  int refreshes = 0;

  @override
  Future<AccountsResult<Response>>
  send<Request extends AccountsRequest, Response>(
    AccountsEndpoint<Request, Response> endpoint,
    Request request, {
    String? accessToken,
  }) async {
    final rotated = endpoint.route == AccountsEndpoints.refresh.route;
    if (rotated) refreshes++;
    return endpoint.parse(
      status: 200,
      json: fixture.success(
        endpoint.route == AccountsEndpoints.logout.route
            ? fixture.revoked
            : {
                ...fixture.session(rotated: rotated),
                'user': {...fixture.identity, 'id': id},
              },
      ),
    );
  }
}

class _Draft implements QuizDraftStore {
  String? saved;
  @override
  Future<String?> read() async => saved;
  @override
  Future<void> write(String value) async => saved = value;
  @override
  Future<void> clear() async => saved = null;
}

class _Server {
  final accounts = _Accounts();
  final draft = _Draft();
  final posts = <String>[];
  final reads = <String>[];
  bool api = true;
  bool writable = true;
  bool accessible = true;
  bool active = false;
  bool expired = false;
  bool ended = false;
  bool reveal = false;
  bool malformed = false;
  bool startLostWithoutCommit = false;
  bool loseStart = false;
  bool loseSubmit = false;
  bool loseExpire = false;
  bool expireBearer = false;
  bool rejectSubmitForExpiredSession = false;
  int firstToken = 10;
  Duration elapsed = Duration.zero;
  String? submitted;

  late final session = FixtureSessionController(
    repository: accounts,
    clock: () => fixture.fixtureClock,
    coordinateProductionSession: true,
  );

  late final repository = LocalQuizRepository.production(
    session: session,
    request: request,
    quizId: _quiz,
    courseId: _course,
    verifyAccess: () async => accessible,
    readOverview: () async => AccountsSuccess(200, 'test', overview),
    invalidateLearning: () {},
  );

  static final overview =
      (CoursesRequests.stageAQuizOverview(_course, _quiz).parse(
                CoursesFixtureResponse.success({
                  'quiz_id': _quiz,
                  'course_id': _course,
                  'title': 'Native quiz fixture',
                  'settings': _settings,
                  'question_types': {for (final type in _types) type: 1},
                  'attempts_used': 0,
                  'attempts_remaining': 7,
                  'active_attempt_exists': false,
                  'attempt_history': [],
                  'can_start': false,
                  'can_submit': false,
                  'mode': 'read_only',
                }),
              )
              as CoursesSuccess<QuizOverview>)
          .data;

  Map<String, Object?> listing() => {
    'quiz_id': _quiz,
    'course_id': _course,
    'title': overview.title,
    'settings': {
      ..._settings,
      'question_order': 'rand',
      'max_questions': 4,
      'pass_required': true,
      'timer_visible': false,
    },
    'question_types': {for (final type in _types) type: 1},
    'attempts_used': active || ended ? 1 : 0,
    'attempts_remaining': active || ended ? 6 : 7,
    'active_attempt_id': active ? _attempt : null,
    'active_attempt_exists': active,
    'attempt_history': [
      if (active)
        {
          'attempt_id': _attempt,
          'status': expired ? 'expired_pending' : 'attempt_started',
        },
      if (ended) _result(timeout: expired),
    ],
    if (!malformed) 'can_start': writable && !active && !ended,
    'can_submit': false,
    'mode': writable ? 'attempt_api' : 'read_only',
    'reconciliation_required': false,
    'answer_reveal': false,
  };

  Future<void> login() => session.login(
    LoginRequest(
      identifier: fixture.fixtureIdentifier,
      password: fixture.fixturePassword,
    ),
  );

  QuizAttemptFlow flow() {
    final flow = QuizAttemptFlow(repository, draft, elapsed: () => elapsed);
    addTearDown(flow.dispose);
    return flow;
  }

  Future<void> setUp() async {
    await login();
    addTearDown(session.dispose);
    addTearDown(repository.dispose);
  }

  Future<JsonResponse> request(
    String method,
    Uri uri, {
    Map<String, Object?>? body,
    String? bearer,
    void Function(int, Duration)? onResponse,
  }) async {
    expect(uri.origin, 'https://jmcstudyhub.com');
    expect(uri.hasQuery, isFalse);
    final path = uri.path;
    if (method == 'GET') {
      reads.add(path);
      if (!api) return (status: 404, payload: {'code': 'rest_no_route'});
      if (expireBearer && bearer == 'a' * 64) {
        return _error(401, 'TOKEN_EXPIRED');
      }
      return switch (path) {
        _path => _ok(listing()),
        '$_path/$_attempt' =>
          ended
              ? _ok(_result(timeout: expired))
              : _ok(
                  _active(
                    expired: expired,
                    writable: writable,
                    firstToken: firstToken,
                  ),
                ),
        '$_path/$_attempt/result' =>
          ended
              ? _ok(_result(timeout: expired))
              : _error(409, 'RESULT_NOT_AVAILABLE'),
        '$_path/history' => _ok({
          'quiz_id': _quiz,
          'course_id': _course,
          'attempts_used': 1,
          'attempts_remaining': 6,
          'active_attempt_id': null,
          'attempt_history': [
            {..._result(), 'review_available': reveal},
          ],
        }),
        '$_path/$_attempt/review' => _error(403, 'REVIEW_HIDDEN'),
        _ => throw StateError('Unexpected read $path'),
      };
    }
    expect(method, 'POST');
    expect(writable, isTrue);
    posts.add(path);
    final requestId = body!['request_id']! as String;
    expect(quizRequestIdPattern.hasMatch(requestId), isTrue);
    expect(
      QuizJournal.decode(draft.saved, quiz: _quiz).pending?.key,
      requestId,
    );
    if (path == _path) {
      expect(body.keys, ['request_id']);
      if (startLostWithoutCommit) throw TimeoutException('start response lost');
      active = true;
      if (loseStart) throw TimeoutException('start response lost');
      return _ok(_active());
    }
    if (path.endsWith('/submit')) {
      expect(path, '$_path/$_attempt/submit');
      submitted = jsonEncode(body);
      expect(
        QuizJournal.decode(draft.saved, quiz: _quiz).submissionPayload,
        submitted,
      );
      if (rejectSubmitForExpiredSession) {
        return _error(401, 'TOKEN_EXPIRED');
      }
      active = false;
      ended = true;
      if (loseSubmit) throw TimeoutException('submit response lost');
      return _ok(_result());
    }
    expect(path, '$_path/$_attempt/expire');
    expect(body.keys, ['request_id']);
    expect(expired, isTrue);
    active = false;
    ended = true;
    if (loseExpire) throw TimeoutException('expiry response lost');
    return _ok(_result(timeout: true));
  }
}

void main() {
  test('missing dedicated review eligibility is unknown', () {
    final history = QuizReviewHistory.parse(
      {
        'quiz_id': _quiz,
        'course_id': _course,
        'attempts_used': 1,
        'attempts_remaining': 6,
        'active_attempt_id': null,
        'attempt_history': [_result()],
      },
      quizId: _quiz,
      courseId: _course,
      production: true,
    );
    expect(history.entries.single.reviewAvailable, isNull);
  });

  testWidgets(
    'result reads dedicated history before offering exact-attempt review',
    (tester) async {
      final server = _Server()..reveal = true;
      await server.setUp();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: QuizResultPanel(
                quiz: _Server.overview,
                result: QuizResult.parse(_result(), production: true),
                history: null,
                onReturn: () {},
                repository: server.repository,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(server.reads, ['$_path/history']);
      await tester.tap(find.text('Review answers'));
      await tester.pumpAndSettle();
      expect(server.reads.last, '$_path/$_attempt/review');
      expect(
        find.text('You cannot view the requested quiz records.'),
        findsOneWidget,
      );
    },
  );
  test('variable snapshots and required answers use native token shapes', () {
    final attempt =
        QuizAttempt.parse(_active(), production: true, questionCount: 4)
            as ActiveQuizAttempt;
    expect(attempt.timerVisible, isFalse);
    expect(attempt.questions.map((q) => q.options.length), [3, 3, 5, 6]);
    expect(() => quizSubmission(attempt, {}), throwsFormatException);
    final answers = quizSubmission(attempt, {
      1: [_token(10)],
      2: [_token(201), _token(200)],
      3: {for (var i = 0; i < 5; i++) _token(30 + i): _token(44 - i)},
      4: [for (var i = 5; i >= 0; i--) _token(400 + i)],
    });
    expect(answers[1]['answer'], [_token(201), _token(200)]);
    expect(answers[2]['answer'], hasLength(5));
    expect(answers[3]['answer'], [
      for (var i = 5; i >= 0; i--) _token(400 + i),
    ]);
    expect(
      quizSubmission(attempt, {
        1: [_token(10)],
      })[3]['answer'],
      isNull,
    );
    final unsupported = _questions()..first['type'] = 'fill_in_the_blank';
    expect(
      () => QuizAttempt.parse(
        {..._active(), 'questions': unsupported},
        production: true,
        questionCount: 4,
      ),
      throwsFormatException,
    );
    expect(
      () => QuizAttempt.parse(
        {..._active()}..remove('timer_visible'),
        production: true,
        questionCount: 4,
      ),
      throwsFormatException,
    );
  });

  test(
    'qualified overview does not grant writes and native curriculum can carry its quiz next item',
    () {
      final server = _Server();
      final summary =
          CoursesRequests.quizOverview(
                _course,
                _quiz,
                academic: true,
                stageAReadOnly: true,
                stageCOverview: true,
              ).parse(CoursesFixtureResponse.success(server.listing()))
              as CoursesSuccess<QuizOverview>;
      expect(summary.data.canStart, isFalse);
      expect(summary.data.attemptLimit, 7);
      final doc =
          jsonDecode(jsonEncode(stageACurriculum)) as Map<String, dynamic>;
      final quiz = doc['topics'][0]['items'][1] as Map<String, dynamic>;
      quiz['mobile_available'] = true;
      doc['next_item_id'] = quiz['id'];
      final reply = CoursesRequests.stageAFullCurriculum(
        26580,
        nativeQuizNavigation: true,
      ).parse(CoursesFixtureResponse.success(doc));
      switch (reply) {
        case CoursesSuccess(:final data):
          expect(data.nextItemId, quiz['id']);
          expect(data.curriculum.nextLessonId, isNull);
        default:
          fail('Expected the server-selected available quiz');
      }
    },
  );

  testWidgets(
    'disabled routes retain read-only production overview without write controls',
    (tester) async {
      final server = _Server()..api = false;
      await server.setUp();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LocalQuizOverview(
              repository: server.repository,
              drafts: server.draft,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Native quiz fixture'), findsOneWidget);
      expect(
        find.text('Attempt details are read-only in the app.'),
        findsOneWidget,
      );
      expect(find.text('Start Quiz'), findsNothing);
      expect(find.text('Resume Quiz'), findsNothing);
      expect(find.text('Review previous attempts'), findsNothing);
      expect(server.posts, isEmpty);
    },
  );

  test(
    'denied or malformed capabilities and denied ownership cannot start',
    () async {
      final server = _Server()..writable = false;
      await server.setUp();
      final flow = server.flow();
      await flow.initialize();
      expect(flow.history?.interactive, isFalse);
      expect(flow.canStart, isFalse);
      expect(
        await server.repository.start(newQuizRequestId()),
        isA<AccountsMutationNotDispatched>(),
      );
      server.writable = true;
      server.malformed = true;
      await flow.initialize();
      expect(flow.canStart, isFalse);
      server.accessible = false;
      await flow.initialize();
      expect(flow.canStart, isFalse);
      expect(server.posts, isEmpty);
    },
  );

  test(
    'interrupted start is recovered once and an unconfirmed start stays blocked',
    () async {
      final server = _Server()..loseStart = true;
      await server.setUp();
      final flow = server.flow();
      await flow.initialize();
      expect(flow.canStart, isTrue);
      await Future.wait([flow.start(), flow.start()]);
      expect(flow.current?.id, _attempt);
      expect(flow.needsReconciliation, isFalse);
      expect(server.posts, [_path]);

      server.active = false;
      server.startLostWithoutCommit = true;
      await flow.initialize();
      await flow.start();
      final key = flow.journal.pending?.key;
      expect(key, isNotNull);
      final reopened = server.flow();
      await reopened.initialize();
      await reopened.start();
      expect(reopened.journal.pending?.key, key);
      expect(server.posts, [_path, _path]);
    },
  );

  test(
    'resume restores scoped drafts and discards answers from a replaced snapshot',
    () async {
      final server = _Server()..active = true;
      await server.setUp();
      final first = server.flow();
      await first.initialize();
      await first.open(_attempt);
      first.answer((first.current! as ActiveQuizAttempt).questions.first, [
        _token(10),
      ]);
      await Future<void>.delayed(Duration.zero);
      final reopened = server.flow();
      await reopened.initialize();
      await reopened.open(_attempt);
      expect(reopened.journal.answers[1], [_token(10)]);
      server.firstToken = 50;
      await reopened.refreshAttempt();
      expect(reopened.journal.answers, isEmpty);
      await server.session.signOut();
      server.accounts.id = 102;
      await server.login();
      expect(reopened.current, isNull);
      expect(reopened.canEdit, isFalse);
      expect(await server.repository.history(), isNull);
    },
  );

  test(
    'interrupted submit reads the authoritative result without sending again',
    () async {
      final server = _Server()
        ..active = true
        ..loseSubmit = true;
      await server.setUp();
      final flow = server.flow();
      await flow.initialize();
      await flow.open(_attempt);
      flow.answer((flow.current! as ActiveQuizAttempt).questions.first, [
        _token(10),
      ]);
      await Future.wait([flow.submit(), flow.submit()]);
      expect(server.posts, ['$_path/$_attempt/submit']);
      expect(server.reads, contains('$_path/$_attempt/result'));
      expect((flow.current! as QuizResult).earned, 2);
      expect(flow.needsReconciliation, isFalse);
      expect(server.repository.learningChanged, isTrue);
    },
  );

  test(
    'coordinated token recovery never replays a rejected quiz submit',
    () async {
      final server = _Server()..active = true;
      await server.setUp();
      final flow = server.flow();
      await flow.initialize();
      await flow.open(_attempt);
      flow.answer((flow.current! as ActiveQuizAttempt).questions.first, [
        _token(10),
      ]);
      server.rejectSubmitForExpiredSession = true;
      await flow.submit();
      expect(server.accounts.refreshes, 1);
      expect(flow.needsReconciliation, isTrue);
      expect(
        QuizJournal.decode(server.draft.saved, quiz: _quiz).submissionPayload,
        server.submitted,
      );
      await flow.refreshAttempt();
      expect(server.posts, ['$_path/$_attempt/submit']);
      expect(flow.canEdit, isFalse);
    },
  );

  test(
    'timer remains monotonic and expiry reconciles to the native timeout',
    () async {
      final server = _Server()
        ..active = true
        ..loseExpire = true;
      await server.setUp();
      final flow = server.flow();
      await flow.initialize();
      await flow.open(_attempt);
      server.elapsed = const Duration(seconds: 70);
      await flow.refreshAttempt();
      expect(flow.remainingSeconds, 20);
      server.elapsed = const Duration(seconds: 90);
      expect(flow.canEdit, isFalse);
      await flow.submit();
      expect(server.posts, isEmpty);
      server.expired = true;
      await flow.refreshAttempt();
      expect(server.posts, isEmpty);
      expect(flow.canFinalizeExpiry, isTrue);
      await flow.expireForDevelopment();
      expect(server.posts, ['$_path/$_attempt/expire']);
      expect((flow.current! as QuizResult).status, 'attempt_timeout');
      expect((flow.current! as QuizResult).answered, 0);
      expect(flow.needsReconciliation, isFalse);
    },
  );

  test(
    'authenticated quiz reads recover after an expired access token',
    () async {
      final server = _Server()
        ..active = true
        ..expireBearer = true;
      await server.setUp();
      final flow = server.flow();
      await flow.initialize();
      await flow.open(_attempt);
      expect(server.accounts.refreshes, 1);
      expect(flow.canEdit, isTrue);
      expect(server.posts, isEmpty);
    },
  );

  testWidgets(
    'timer visibility is presentation only and review uses the verified history path',
    (tester) async {
      final server = _Server()..active = true;
      await server.setUp();
      final flow = server.flow();
      await flow.initialize();
      await flow.open(_attempt);
      await tester.pumpWidget(
        MaterialApp(
          home: QuizExamPage(quiz: _Server.overview, flow: flow),
        ),
      );
      expect(find.byIcon(Icons.timer_outlined), findsNothing);
      expect(flow.remainingSeconds, 90);
      final history =
          await server.repository.reviewHistory()
              as AccountsSuccess<QuizReviewHistory>;
      expect(history.data.entries.single.reviewAvailable, isFalse);
      expect(server.reads, contains('$_path/history'));
      expect(
        await server.repository.review(_attempt),
        isA<AccountsApiFailure<QuizReview>>(),
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
}

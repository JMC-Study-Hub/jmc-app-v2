import 'package:jmc_app_v2/features/courses_repository/academic_write_gate.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_local/controlled_accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/fixture_session_controller.dart';
import 'package:jmc_app_v2/features/courses_contract/quiz_attempt.dart';
import 'package:jmc_app_v2/features/courses_contract/course_fixture_adapter.dart';
import 'package:jmc_app_v2/features/courses_contract/quiz_overview.dart';
import 'package:jmc_app_v2/features/courses_repository/local_quiz_repository.dart';
import 'package:jmc_app_v2/features/learner/enrolled_curriculum_page.dart';
import 'package:jmc_app_v2/features/quiz/local_quiz_overview.dart';
import 'package:jmc_app_v2/features/quiz/quiz_attempt_flow.dart';
import 'package:jmc_app_v2/features/quiz/quiz_draft.dart';
import 'package:jmc_app_v2/features/quiz/quiz_exam_page.dart';
import 'package:jmc_app_v2/shared/json_client.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixtures;
import 'fixtures/ui_refinement_capture.dart';

const _quizPath = '/wp-json/jmc-mobile/v1/quizzes/26553';
const _attempts = '$_quizPath/attempts';
const _attempt = '$_attempts/123';
const _now = '2026-12-15T12:00:00Z';
const _deadline = '2026-12-15T12:05:00Z';

String _id(int id) => id.toRadixString(16).padLeft(64, '0');
Map<String, Object?> _option(int id, String text) => {
  'id': _id(id),
  'text': text,
};
Map<String, Object?> _question(
  int id,
  String type,
  String title,
  List<Map<String, Object?>> choices, {
  List<Map<String, Object?>>? left,
}) => {
  'question_id': id,
  'type': type,
  'title': title,
  'description': '',
  'required': false,
  'instruction': switch (type) {
    'matching' => 'Choose one match for every prompt.',
    'ordering' => 'Arrange the items in order.',
    _ => 'Select your answer.',
  },
  if (left == null) 'options': choices else ...{'left': left, 'right': choices},
};

final _questions = [
  _question(
    8207,
    'single_choice',
    'Which method uses a standardized questionnaire?',
    [_option(8, 'Interview'), _option(6, 'Survey'), _option(7, 'Observation')],
  ),
  _question(8208, 'multiple_choice', 'Which items can be qualitative data?', [
    _option(13, 'Field notes'),
    _option(11, 'Interview transcript'),
    _option(12, 'Temperature'),
  ]),
  _question(
    8209,
    'matching',
    'Match each research method.',
    [
      _option(34, 'Questionnaire'),
      _option(33, 'Conversation'),
      _option(35, 'Field work'),
    ],
    left: [
      _option(27, 'साक्षात्कार'),
      _option(25, 'Survey research'),
      _option(26, 'Observation'),
    ],
  ),
  _question(8210, 'ordering', 'Arrange the stages of a research study.', [
    _option(17, 'Analyze findings'),
    _option(16, 'Collect data'),
    _option(19, 'Define the question'),
    _option(18, 'Report results'),
  ]),
  _question(8211, 'single_choice', 'Which item describes a sample?', [
    _option(22, 'Selected participants'),
    _option(21, 'Every member'),
  ]),
];

List<Map<String, Object?>> _academicQuestions() => [
  _questions[0],
  _questions[1],
  _question(
    9301,
    'matching',
    'Match the four items.',
    [for (var i = 1; i <= 4; i++) _option(9400 + i, 'Choice $i')],
    left: [for (var i = 1; i <= 4; i++) _option(9500 + i, 'Prompt $i')],
  ),
  _questions[3],
  _questions[4],
];

const _overview = {
  'quiz_id': 26553,
  'course_id': 26551,
  'title': 'Media Research Quiz',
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
  'attempts_used': 2,
  'attempts_remaining': 1,
  'active_attempt_exists': false,
  'attempt_history': [
    {
      'attempt_id': 68,
      'status': 'attempt_ended',
      'result': 'pass',
      'total_marks': 5,
      'earned_marks': 5,
    },
    {
      'attempt_id': 69,
      'status': 'attempt_ended',
      'result': 'pass',
      'total_marks': 5,
      'earned_marks': 5,
    },
  ],
  'can_start': false,
  'can_submit': false,
  'mode': 'read_only',
};

Map<String, Object?> _result(int attempt) => {
  'attempt_id': attempt,
  'status': 'attempt_ended',
  'result': 'pass',
  'total_marks': 5,
  'earned_marks': 5,
  'percent': 100,
  'answered': 5,
  'total_questions': 5,
  'started_at': _now,
  'ended_at': '2026-12-15T12:01:00Z',
  'duration_seconds': 60,
  'deadline': _deadline,
  'answer_reveal': false,
};

Map<String, Object?> _reviewFixture({required bool reveal}) => {
  'quiz_id': 26553,
  'course_id': 26551,
  'result': {
    ..._result(68),
    'result': 'fail',
    'earned_marks': 2.5,
    'percent': 50,
    'answered': 4,
    'answer_reveal': reveal,
  },
  'instructor_feedback': reveal ? 'Review the sampling steps.' : null,
  'questions': [
    for (final (index, row) in [
      (
        'single_choice',
        'Which method uses a representative sample?',
        'incorrect',
        0.5,
        ['Interview'],
        ['Survey'],
      ),
      ('single_choice', 'Select a source', 'skipped', 0, null, ['Journal']),
      (
        'multiple_choice',
        'Select research methods',
        'correct',
        1,
        ['Survey'],
        ['Survey'],
      ),
      (
        'matching',
        'Match research terms',
        'incorrect',
        0,
        [
          {'left': 'Sample', 'right': 'Population'},
          {'left': 'Population', 'right': 'Response'},
          {'left': 'Response', 'right': 'Sample'},
        ],
        [
          {'left': 'Sample', 'right': 'Sample'},
          {'left': 'Population', 'right': 'Population'},
          {'left': 'Response', 'right': 'Response'},
        ],
      ),
      (
        'ordering',
        'Order the study steps',
        'correct',
        1,
        ['Plan', 'Collect', 'Analyse', 'Report'],
        ['Plan', 'Collect', 'Analyse', 'Report'],
      ),
    ].indexed)
      {
        'question_id': 8207 + index,
        'type': row.$1,
        'title': row.$2,
        'description': '',
        'status': row.$3,
        'awarded_marks': row.$4,
        'possible_marks': 1,
        'submitted_answer': row.$5,
        if (reveal) ...{
          'correct_answer': row.$6,
          'explanation': index == 0
              ? 'प्रतिनिधि नमूना सर्वेक्षण में उपयोग होता है।'
              : null,
          'instructor_feedback': null,
        },
      },
  ],
};

JsonResponse _ok(Map<String, Object?> data) =>
    (status: 200, payload: jsonDecode(fixtures.success(data)));
JsonResponse _error(int status, String code) =>
    (status: status, payload: jsonDecode(fixtures.jmcError(code)));

class _Draft implements QuizDraftStore {
  String? saved;
  bool rejectWrites = false;
  @override
  Future<String?> read() async => saved;
  @override
  Future<void> write(String value) async {
    if (rejectWrites) throw StateError('Fixture storage unavailable');
    saved = value;
  }

  @override
  Future<void> clear() async => saved = null;
}

class _Server {
  _Server({
    this.enabled = true,
    this.devExpiry = false,
    this.reviewEnabled = false,
    this.fullCurriculum = false,
    this.academic = false,
  });
  final bool enabled;
  final bool devExpiry;
  final bool reviewEnabled;
  final bool fullCurriculum;
  final bool academic;
  int get quizId => academic ? 26610 : 26553;
  int get courseId => academic ? 26607 : 26551;
  String get quizPath => '/wp-json/jmc-mobile/v1/quizzes/$quizId';
  String get attemptsPath => '$quizPath/attempts';
  String get attemptPath => '$attemptsPath/123';
  Map<String, Object?>? reviewFixture;
  Future<JsonResponse>? reviewReply;
  int reviewReads = 0;
  bool emptyReviewHistory = false;
  final draft = _Draft();
  var expired = false;
  var active = false;
  var ended = false;
  var blocked = false;
  var reveal = false;
  var ambiguousStart = false;
  var unknownStart = false;
  var ambiguousSubmit = false;
  var unknownSubmit = false;
  var invalidAnswers = false;
  var revoked = false;
  var lockedCurriculum = false;
  var nextQuiz = false;
  var readingScopeOmitsQuiz = false;
  var mixedCurriculum = false;
  var lessonsOnly = false;
  var startLimit = false;
  String? submitFailure;
  Map<String, Object?>? terminalResult;
  int? denied;
  int startCalls = 0;
  int submitCalls = 0;
  int attemptReads = 0;
  int historyReads = 0;
  int resultReads = 0;
  int expireCalls = 0;
  int invalidations = 0;
  String? startKey;
  String? submitKey;
  List<Object?>? submitted;
  int serverElapsed = 0;
  Duration elapsed = Duration.zero;
  Completer<void>? holdStart;
  Completer<void>? holdSubmit;

  late final session = FixtureSessionController(
    repository: ControlledAccountsRepository((
      method,
      uri, {
      body,
      bearer,
      onResponse,
    }) async {
      if (uri.path == AccountsEndpoints.logout.route)
        return _ok({'revoked': true});
      expect(uri.path, AccountsEndpoints.login.route);
      return _ok({
        ...fixtures.session(),
        'user': {
          'id': approvedLocalStudents[body!['identifier']],
          'display_name': 'Fixture learner',
        },
      });
    }),
    clock: () => fixtures.fixtureClock,
  );
  late final repository = LocalQuizRepository(
    session: session,
    request: request,
    academic: academic,
    quizId: quizId,
    courseId: courseId,
    attemptRoutesEnabled: enabled,
    reviewRoutesEnabled: reviewEnabled,
    fullCurriculum: fullCurriculum,
    expiryDevelopmentEnabled: devExpiry,
    clearDraft: draft.clear,
    invalidateLearning: () => invalidations++,
  );

  Future<void> login([String username = 'jmc_test_quiz_01']) => session.login(
    LoginRequest(identifier: username, password: fixtures.fixturePassword),
  );

  QuizAttemptFlow flow() =>
      QuizAttemptFlow(repository, draft, elapsed: () => elapsed);
  void dispose() {
    repository.dispose();
    session.dispose();
  }

  Future<JsonResponse> request(
    String method,
    Uri uri, {
    Map<String, Object?>? body,
    String? bearer,
    void Function(int, Duration)? onResponse,
  }) async {
    expectSync(uri.origin, 'https://jmc-dev.local');
    if (uri.path == '/wp-json/jmc-mobile/v1/learning') {
      expectSync(uri.query, 'page=1&per_page=20');
    } else {
      expectSync(uri.hasQuery, isFalse);
    }
    expectSync(bearer, fixtures.session()['access_token']);
    expectSync(method == 'GET', body == null);
    if (uri.path == '/wp-json/jmc-mobile/v1/academic/write-authorization' &&
        academic) {
      final now = DateTime.now().toUtc();
      return _ok({
        'contract_version': 'academic.6.1',
        'actor_id': 8997,
        'server_now': now.toIso8601String(),
        'window_open': true,
        'window_expires_at': now
            .add(const Duration(minutes: 1))
            .toIso8601String(),
        'quiz_write_ids': [quizId],
        'lesson_completion_ids': <int>[],
        'course_completion': false,
      });
    }
    if (uri.path == quizPath) {
      if (!academic) return _ok(_overview);
      return _ok({
        ..._overview,
        'quiz_id': quizId,
        'course_id': courseId,
        'mode': 'attempt_api',
        'can_start': !active,
        'settings': {
          ...(_overview['settings'] as Map<String, Object?>),
          'answer_reveal': true,
          'time_limit_seconds': 720,
          'total_marks': 10,
        },
      });
    }
    if (uri.path == '$attemptsPath/history') {
      return _ok({
        'quiz_id': quizId,
        'course_id': courseId,
        'attempts_used': (emptyReviewHistory ? 0 : 1) + (active ? 1 : 0),
        'attempts_remaining': (emptyReviewHistory ? 3 : 2) - (active ? 1 : 0),
        'active_attempt_id': active ? 123 : null,
        'attempt_history': [
          if (!emptyReviewHistory)
            {..._result(68), 'review_available': !active},
        ],
      });
    }
    if (uri.path == '$attemptsPath/68/review') {
      reviewReads++;
      return reviewReply ?? _ok(reviewFixture!);
    }
    if (uri.path == '/wp-json/jmc-mobile/v1/learning')
      return _ok({
        'items': <Object?>[],
        'pagination': {
          'page': 1,
          'per_page': 20,
          'total_items': 0,
          'total_pages': 0,
          'counts_are_candidates': false,
        },
      });
    final courseRoute = fullCurriculum ? '/curriculum/full' : '/curriculum';
    if (uri.path == '/wp-json/jmc-mobile/v1/courses/26551$courseRoute') {
      if (readingScopeOmitsQuiz) return _error(404, 'RESOURCE_NOT_FOUND');
      return _ok({
        'course_id': courseId,
        'access_mode': 'enrolled',
        'next_item_id': nextQuiz ? 26553 : null,
        if (fullCurriculum) 'drip_mode': 'off',
        'progress': mixedCurriculum
            ? {'completed_items': 1, 'total_items': 5, 'percent': 20}
            : {'completed_items': 0, 'total_items': 1, 'percent': 0},
        'topics': [
          if (mixedCurriculum)
            {
              'id': 26550,
              'title': 'पहली इकाई',
              'items': [
                for (var n = 1; n <= 4; n++)
                  {
                    'id': 26600 + n,
                    'type': 'lesson',
                    'title': 'Lesson $n',
                    'access': n == 4 ? 'locked' : 'available',
                    'lesson_type': 'reading',
                    'completed': n == 1,
                    if (n == 4) 'unlock_message': 'Complete Lesson 3 first.',
                  },
              ],
            },
          if (!lessonsOnly)
            {
              'id': 26552,
              'title': 'Media Research',
              'items': [
                {
                  'id': 26553,
                  'type': 'quiz',
                  'title': 'Media Research Quiz',
                  'access': lockedCurriculum ? 'locked' : 'available',
                  'lesson_type': null,
                  'completed': false,
                  if (fullCurriculum) ...{
                    'mobile_available': true,
                    'native_type': 'tutor_quiz',
                    'lock_reason': lockedCurriculum ? 'CONTENT_LOCKED' : null,
                    'quiz_progress': {
                      'attempted': true,
                      'passed': false,
                      'completed': false,
                      'pass_required': true,
                    },
                  },
                  'unlock_message':
                      '<p>Complete the <strong>previous</strong> activity.</p>',
                },
                if (fullCurriculum)
                  {
                    'id': 26699,
                    'type': 'assignment',
                    'title': 'Field report',
                    'access': 'available',
                    'lesson_type': null,
                    'completed': false,
                    'mobile_available': false,
                    'native_type': 'tutor_assignments',
                    'lock_reason': null,
                    'quiz_progress': null,
                  },
              ],
            },
        ],
      });
    }
    if (uri.path == attemptsPath && method == 'GET') {
      historyReads++;
      if (denied != null)
        return _error(
          denied!,
          denied == 403 ? 'CONTENT_LOCKED' : 'DEPENDENCY_UNAVAILABLE',
        );
      return _ok({
        'quiz_id': quizId,
        'course_id': courseId,
        'attempts_used': active || ended ? 3 : 2,
        'attempts_remaining': active || ended ? 0 : 1,
        'active_attempt_id': active ? 123 : null,
        'can_start': !active && !ended && !blocked,
        'reconciliation_required': blocked,
        'attempt_history': [
          _result(68),
          _result(69),
          if (ended) terminalResult ?? _result(123),
        ],
        'answer_reveal': reveal,
      });
    }
    if (uri.path == attemptsPath && method == 'POST') {
      startCalls++;
      expectSync(body!.keys, ['request_id']);
      startKey = body['request_id']! as String;
      expectSync(quizRequestIdPattern.hasMatch(startKey!), isTrue);
      if (holdStart case final pending?) await pending.future;
      if (startLimit) {
        ended = true;
        return _error(409, 'ATTEMPT_LIMIT_REACHED');
      }
      active = !unknownStart;
      if (ambiguousStart || unknownStart) return (status: 302, payload: null);
      return _active();
    }
    if (uri.path == attemptPath) {
      attemptReads++;
      if (revoked) return _error(401, 'SESSION_REVOKED');
      if (ended) return _ok(terminalResult ?? _result(123));
      if (!active) return _error(404, 'RESOURCE_NOT_FOUND');
      return _active();
    }
    if (uri.path.endsWith('/result')) {
      resultReads++;
      final id = int.parse(uri.pathSegments[uri.pathSegments.length - 2]);
      return id != 123 || ended
          ? _ok(id == 123 ? terminalResult ?? _result(id) : _result(id))
          : _error(409, 'RESULT_NOT_AVAILABLE');
    }
    if (uri.path == '$attemptPath/submit') {
      submitCalls++;
      expectSync(body!.keys.toSet(), {'request_id', 'answers'});
      submitKey = body['request_id']! as String;
      expectSync(quizRequestIdPattern.hasMatch(submitKey!), isTrue);
      submitted = body['answers']! as List<Object?>;
      expectSync(submitted!.length, 5);
      if (holdSubmit case final pending?) await pending.future;
      if (submitFailure case final code?) {
        if (code == 'ATTEMPT_EXPIRED') {
          expired = true;
        } else if (code == 'ATTEMPT_FINALIZED') {
          active = false;
          ended = true;
        }
        return _error(409, code);
      }
      if (invalidAnswers) return _error(422, 'INVALID_ANSWERS');
      if (unknownSubmit) return _error(503, 'DEPENDENCY_UNAVAILABLE');
      active = false;
      ended = true;
      if (ambiguousSubmit) return (status: 302, payload: null);
      return _ok(terminalResult ?? _result(123));
    }
    if (uri.path == '$attemptPath/expire') {
      expireCalls++;
      expectSync(body!.keys, ['request_id']);
      expectSync(
        quizRequestIdPattern.hasMatch(body['request_id']! as String),
        isTrue,
      );
      expectSync(
        QuizJournal.decode(draft.saved).pending!.key,
        body['request_id'],
      );
      expectSync(expired, isTrue);
      active = false;
      ended = true;
      return _ok({
        ..._result(123),
        'status': 'attempt_timeout',
        'result': null,
        'earned_marks': 0,
        'percent': 0,
        'answered': 0,
        'ended_at': '2026-12-15T12:06:15Z',
        'duration_seconds': 375,
      });
    }
    throw StateError('Unexpected fixture route: ${uri.path}');
  }

  JsonResponse _active() => _ok({
    'attempt_id': 123,
    'status': expired ? 'expired_pending' : 'attempt_started',
    'server_now': DateTime.parse(
      _now,
    ).add(Duration(seconds: serverElapsed)).toIso8601String(),
    'deadline': academic ? '2026-12-15T12:12:00Z' : _deadline,
    'remaining_seconds': expired ? 0 : (academic ? 720 : 300) - serverElapsed,
    'answer_reveal': false,
    'can_submit': !expired,
    'can_expire': expired,
    if (!expired) 'questions': academic ? _academicQuestions() : _questions,
  });
}

void main() {
  test(
    'Academic owned review decodes four matching pairs within reveal policy',
    () {
      for (final reveal in [false, true]) {
        final payload = _reviewFixture(reveal: reveal)
          ..['quiz_id'] = 26610
          ..['course_id'] = 26607;
        final result = payload['result']! as Map<String, Object?>;
        result['total_marks'] = 10;
        result['earned_marks'] = 5;
        final questions = payload['questions']! as List<Map<String, Object?>>;
        final matching = questions.singleWhere(
          (row) => row['type'] == 'matching',
        );
        final pairs = [
          for (var index = 1; index <= 4; index++)
            {'left': 'Prompt $index', 'right': 'Choice $index'},
        ];
        matching['submitted_answer'] = pairs;
        if (reveal) {
          matching['correct_answer'] = pairs;
          matching['explanation'] = 'Authorized teacher explanation.';
        }
        QuizReview decode() => QuizReview.parse(
          payload,
          quizId: 26610,
          courseId: 26607,
          totalMarks: 10,
        );
        final reviewed = decode().questions.singleWhere(
          (item) => item.kind == QuizQuestionKind.matching,
        );
        expect(reviewed.submitted, hasLength(4));
        expect(reviewed.correct, reveal ? hasLength(4) : isNull);
        expect(reviewed.explanation, reveal ? isNotNull : isNull);
        matching['submitted_answer'] = [...pairs, pairs.first];
        expect(decode, throwsFormatException);
      }
    },
  );

  test(
    'expired owned attempt resolves an uncertain start without finalizing',
    () async {
      final server = _Server()..unknownStart = true;
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      addTearDown(flow.dispose);
      await flow.initialize();
      await flow.start();
      expect(flow.needsReconciliation, isTrue);
      server.active = true;
      server.expired = true;
      await flow.initialize();
      expect(flow.current, isA<ExpiredQuizAttempt>());
      expect(flow.needsReconciliation, isFalse);
      final recovered = QuizJournal.decode(server.draft.saved);
      expect(recovered.pending, isNull);
      expect(recovered.attemptId, 123);
      expect(server.startCalls, 1);
      expect(server.expireCalls, 0);
    },
  );

  test('matching rejects unsupported sizes, imbalance, and reused tokens', () {
    List<Map<String, Object?>> side(int first, int count) => [
      for (var i = 0; i < count; i++) _option(first + i, 'Option $i'),
    ];
    QuizAttempt decode(
      List<Map<String, Object?>> left,
      List<Map<String, Object?>> right,
    ) {
      final questions = _academicQuestions();
      questions[2] = {...questions[2], 'left': left, 'right': right};
      return QuizAttempt.parse({
        'attempt_id': 123,
        'status': 'attempt_started',
        'server_now': _now,
        'deadline': _deadline,
        'remaining_seconds': 300,
        'questions': questions,
        'can_submit': true,
        'can_expire': false,
        'answer_reveal': false,
      });
    }

    for (final size in [3, 4]) {
      final result =
          decode(side(20, size), side(30, size)) as ActiveQuizAttempt;
      expect(result.questions[2].left, hasLength(size));
    }
    for (final (left, right) in [
      (side(20, 2), side(30, 2)),
      (side(20, 5), side(30, 5)),
      (side(20, 3), side(30, 4)),
      (side(20, 4), side(30, 3)),
      ([...side(20, 3), _option(20, 'Duplicate')], side(30, 4)),
      (side(20, 4), [...side(30, 3), _option(30, 'Duplicate')]),
      (side(20, 4), [...side(30, 3), _option(20, 'Overlap')]),
      (
        side(20, 4),
        [
          ...side(30, 3),
          {'id': 'plain-id', 'text': 'Invalid'},
        ],
      ),
    ]) {
      expect(() => decode(left, right), throwsFormatException);
    }
  });

  for (final uncertain in [false, true]) {
    testWidgets(
      'Academic matching ${uncertain ? 'uncertain start reconciles without replay' : 'start opens exam and preserves all selected pairs'}',
      (tester) async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        final server = _Server(academic: true)..ambiguousStart = uncertain;
        addTearDown(server.dispose);
        await server.login('jmc_v2_physical_lab');
        await tester.binding.setSurfaceSize(const Size(400, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ListView(
                children: [
                  LocalQuizOverview(
                    repository: server.repository,
                    drafts: server.draft,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final start = find.widgetWithText(FilledButton, 'Start Quiz');
        await tester.ensureVisible(start);
        await tester.tap(start);
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(of: find.byType(AlertDialog), matching: start),
        );
        await tester.pumpAndSettle();
        final exam = find.byType(QuizExamPage);
        expect(exam, findsOneWidget);
        expect(server.startCalls, 1);
        if (uncertain) expect(server.attemptReads, greaterThan(0));
        final flow = tester.widget<QuizExamPage>(exam).flow;
        expect(flow.needsReconciliation, isFalse);
        expect(find.text('Question 1 of 5'), findsOneWidget);

        final detail = await server.repository.attempt(123);
        expect(detail, isA<AccountsSuccess<QuizAttempt>>());
        final active =
            (detail as AccountsSuccess<QuizAttempt>).data as ActiveQuizAttempt;
        expect(active.remainingSeconds, 720);
        final matching = active.questions[2];
        expect(matching.options, hasLength(4));
        if (!uncertain) {
          for (var i = 0; i < 2; i++) {
            final next = find.widgetWithText(FilledButton, 'Next');
            await tester.ensureVisible(next);
            await tester.tap(next);
            await tester.pumpAndSettle();
          }
          expect(
            find.byType(DropdownButtonFormField<String>),
            findsNWidgets(4),
          );
          for (var i = 0; i < 4; i++) {
            final prompt = find.byType(DropdownButtonFormField<String>).at(i);
            expect(find.text('Prompt ${i + 1}'), findsOneWidget);
            await tester.ensureVisible(prompt);
            await tester.tap(prompt);
            await tester.pumpAndSettle();
            await tester.tap(find.text('Choice ${i + 1}').last);
            await tester.pumpAndSettle();
            expect(
              quizAnswerState(matching, flow.journal.answers[matching.id]),
              i == 3 ? QuizAnswerState.complete : QuizAnswerState.partial,
            );
          }
          final submission = quizSubmission(active, flow.journal.answers);
          expect(
            submission.singleWhere(
              (row) => row['question_id'] == matching.id,
            )['answer'],
            [
              for (var i = 1; i <= 4; i++)
                {'left_id': _id(9500 + i), 'right_id': _id(9400 + i)},
            ],
          );
        }
        expect(find.textContaining('Correct answer'), findsNothing);
        expect(find.textContaining('Teacher explanation'), findsNothing);
        expect(server.submitCalls, 0);
        expect(server.startCalls, 1);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  test('Academic discovery accepts reveal metadata without answer data', () {
    for (final mode in ['read_only', 'attempt_api']) {
      final payload = {
        ..._overview,
        'quiz_id': 26610,
        'course_id': 26607,
        'mode': mode,
        'can_start': mode == 'attempt_api',
        'settings': {
          ...(_overview['settings'] as Map<String, Object?>),
          'answer_reveal': true,
          'total_marks': 10,
          'time_limit_seconds': 720,
        },
      };
      CoursesResult<QuizOverview> decode(Map<String, Object?> data) =>
          CoursesFixtureAdapter.decoded(
            200,
            _ok(data).payload,
          ).quizOverview(courseId: 26607, quizId: 26610, academic: true);
      expect(
        (decode(payload) as CoursesSuccess<QuizOverview>).data.totalMarks,
        10,
      );
      expect(
        () => decode({
          ...payload,
          'correct_answer': ['unexpected'],
        }),
        throwsFormatException,
      );
    }
  });

  test(
    'Academic attempt and result preserve hidden answers at native marks',
    () {
      final active = {
        'attempt_id': 123,
        'status': 'attempt_started',
        'server_now': _now,
        'deadline': '2026-12-15T12:12:00Z',
        'remaining_seconds': 720,
        'questions': _questions,
        'can_submit': true,
        'can_expire': false,
        'answer_reveal': false,
      };
      final decoded = QuizAttempt.parse(
        active,
        timeLimitSeconds: 720,
        totalMarks: 10,
      );
      expect((decoded as ActiveQuizAttempt).remainingSeconds, 720);
      expect(
        () => QuizAttempt.parse(
          {...active, 'answer_reveal': true},
          timeLimitSeconds: 720,
          totalMarks: 10,
        ),
        throwsFormatException,
      );
      final result = {..._result(68), 'total_marks': 10, 'earned_marks': 10};
      expect(QuizResult.parse(result, totalMarks: 10).earned, 10);
      expect(
        () => QuizResult.parse({
          ...result,
          'answer_reveal': true,
        }, totalMarks: 10),
        throwsFormatException,
      );
    },
  );

  test(
    'Academic reveal-disabled review stays hidden with reveal-enabled discovery',
    () {
      final original = _reviewFixture(reveal: false);
      final payload = {
        ...original,
        'course_id': 26607,
        'quiz_id': 26610,
        'result': {
          ...(original['result'] as Map<String, Object?>),
          'total_marks': 10,
          'earned_marks': 5,
        },
      };
      QuizReview decode() => QuizReview.parse(
        payload,
        courseId: 26607,
        quizId: 26610,
        totalMarks: 10,
      );
      expect(decode().canReveal, isFalse);
      expect(
        decode().questions.every(
          (q) => q.correct == null && q.explanation == null,
        ),
        isTrue,
      );
      final questions = payload['questions'] as List<Map<String, Object?>>;
      questions.first['explanation'] = 'Unexpected disclosure';
      expect(decode, throwsFormatException);
    },
  );

  testWidgets(
    'academic dispatch requires fresh policy and current native eligibility',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final server = _Server();
      addTearDown(server.dispose);
      await server.login('jmc_v2_physical_lab');
      expect(server.session.presentation.identity?.id, 8997);
      var native = true;
      var requests = 0;
      var writes = 0;
      var open = false;
      var unavailable = false;
      var revoked = false;
      var revokeEligibility = false;
      Future<AccountsResult<String>?> call() => server.session.writeWithSession(
        (bearer) => withAcademicWriteAuthorization(
          session: server.session,
          bearer: bearer,
          request: (method, uri, {bearer, body, onResponse}) async {
            requests++;
            expect(method, 'GET');
            expect(
              uri.path,
              '/wp-json/jmc-mobile/v1/academic/write-authorization',
            );
            expect(uri.hasQuery, isFalse);
            expect(body, isNull);
            if (revoked) return _error(401, 'SESSION_REVOKED');
            if (unavailable) return _error(503, 'DEPENDENCY_UNAVAILABLE');
            if (revokeEligibility) native = false;
            return _ok({
              'contract_version': 'academic.6.1',
              'actor_id': 8997,
              'server_now': _now,
              'window_open': open,
              'window_expires_at': open ? '2026-12-15T12:01:00Z' : null,
              'quiz_write_ids': <int>[],
              'lesson_completion_ids': open ? [26604] : <int>[],
              'course_completion': false,
            });
          },
          resourceId: 26604,
          clock: () => DateTime.parse(_now),
          lesson: true,
          nativeEligible: () => native,
          stillCurrent: () => true,
          dispatch: () async {
            writes++;
            return const AccountsSuccess(200, 'fixture', 'recorded');
          },
        ),
        reportDependencyFailure: false,
      );
      await call();
      expect(writes, 0);
      open = true;
      unavailable = true;
      await call();
      expect(writes, 0);
      unavailable = false;
      await call();
      expect(writes, 1);
      revokeEligibility = true;
      await call();
      expect(writes, 1);
      expect(requests, 4);
      native = true;
      revokeEligibility = false;
      revoked = true;
      await call();
      expect(writes, 1);
      expect(requests, 5);
      expect(server.session.accountScope, isNull);
    },
  );

  testWidgets('full curriculum shows quiz progress and website-only items', (
    tester,
  ) async {
    final server = _Server(enabled: false, fullCurriculum: true)
      ..nextQuiz = true;
    addTearDown(server.dispose);
    await server.login();
    await tester.pumpWidget(
      MaterialApp(home: LocalQuizCurriculumPage(repository: server.repository)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Quiz · Attempted'), findsOneWidget);
    expect(
      tester
          .widget<ListTile>(find.widgetWithText(ListTile, 'Field report'))
          .onTap,
      isNull,
    );
    expect(find.text('Continue Learning'), findsOneWidget);
  });
  group('native read-only review', () {
    Future<_Server> openHistory(
      WidgetTester tester, {
      bool reveal = true,
      bool active = false,
      bool empty = false,
    }) async {
      final server = _Server(enabled: false, reviewEnabled: true)
        ..reviewFixture = _reviewFixture(reveal: reveal)
        ..active = active
        ..emptyReviewHistory = empty;
      addTearDown(server.dispose);
      await server.login();
      await tester.binding.setSurfaceSize(const Size(390, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final theme = await refinementTheme(tester);
      if (captureUiRefinements) {
        Directory('build/ui-refinement').createSync(recursive: true);
      }
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme,
          builder: (_, child) => refinementCapture(child!),
          home: Scaffold(
            body: ListView(
              children: [LocalQuizOverview(repository: server.repository)],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await captureRefinement(tester, 'optimized-quiz-overview');
      await tester.tap(find.text('Review previous attempts'));
      await tester.pumpAndSettle();
      return server;
    }

    testWidgets(
      'opens history and shows native answers, marks and teacher text',
      (tester) async {
        final server = await openHistory(tester);
        expect(find.text('Attempt 68'), findsOneWidget);
        expect(server.startCalls, 0);
        await captureRefinement(tester, 'quiz-review-history');
        await tester.tap(find.text('Review answers'));
        await tester.pumpAndSettle();
        expect(
          find.text('Incorrect · Partial marks · 0.5 / 1 marks'),
          findsOneWidget,
        );
        expect(
          find.text('प्रतिनिधि नमूना सर्वेक्षण में उपयोग होता है।'),
          findsOneWidget,
        );
        await captureRefinement(tester, 'quiz-reviewed-answers');
        await tester.tap(find.widgetWithText(ChoiceChip, 'Skipped (1)'));
        await tester.pumpAndSettle();
        expect(find.text('2. Select a source'), findsOneWidget);
        expect(find.text('No answer submitted.'), findsOneWidget);
        expect(find.textContaining('Match research terms'), findsNothing);
        await tester.tap(find.widgetWithText(ChoiceChip, 'All (5)'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('4. Match research terms'),
          460,
        );
        expect(find.byIcon(Icons.arrow_forward), findsWidgets);
        await tester.scrollUntilVisible(
          find.text('5. Order the study steps'),
          380,
        );
        expect(find.text('3. Analyse'), findsWidgets);
        expect(server.reviewReads, 1);
      },
    );

    testWidgets(
      'restricted review still shows submitted answers and skipped state',
      (tester) async {
        await openHistory(tester, reveal: false);
        await tester.tap(find.text('Review answers'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Correct answers and explanations are hidden for this attempt.',
          ),
          findsOneWidget,
        );
        expect(find.text('Correct answer'), findsNothing);
        expect(find.text('No teacher explanation was supplied.'), findsNothing);
        expect(find.text('No answer submitted.'), findsOneWidget);
        await captureRefinement(tester, 'quiz-review-restricted');
      },
    );

    testWidgets('active and empty history do not offer review actions', (
      tester,
    ) async {
      final server = await openHistory(tester, active: true);
      expect(find.text('Review answers'), findsNothing);
      expect(find.textContaining('Finish the active attempt'), findsOneWidget);
      expect(server.reviewReads, 0);
    });

    testWidgets('empty history has an explicit empty state', (tester) async {
      await openHistory(tester, empty: true);
      expect(
        find.text('Your completed attempts will appear here.'),
        findsOneWidget,
      );
      expect(find.text('Review answers'), findsNothing);
    });

    testWidgets('a late review is discarded when the learner signs out', (
      tester,
    ) async {
      final server = await openHistory(tester);
      final reply = Completer<JsonResponse>();
      server.reviewReply = reply.future;
      await tester.tap(find.text('Review answers'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.bySemanticsLabel('Loading quiz records'), findsOneWidget);
      await server.session.signOut();
      reply.complete(_ok(_reviewFixture(reveal: true)));
      await tester.pumpAndSettle();
      expect(
        find.text('Sign in with an account that has access to this quiz.'),
        findsOneWidget,
      );
      expect(find.text('Correct answer'), findsNothing);
    });

    testWidgets('server denial renders a readable unavailable state', (
      tester,
    ) async {
      final server = await openHistory(tester);
      server.reviewReply = Future.value(_error(403, 'REVIEW_HIDDEN'));
      await tester.tap(find.text('Review answers'));
      await tester.pumpAndSettle();
      expect(
        find.text('You cannot view the requested quiz records.'),
        findsOneWidget,
      );
    });

    test('review decoder enforces the selected quiz and course', () {
      final payload = _reviewFixture(reveal: false)
        ..['course_id'] = 26602
        ..['quiz_id'] = 26605;
      final review = QuizReview.parse(payload, courseId: 26602, quizId: 26605);
      expect(review.canReveal, isFalse);
      expect(
        () => QuizReview.parse(payload, courseId: 26607, quizId: 26605),
        throwsFormatException,
      );
    });

    test(
      'contract fails closed and forbids unapproved review transport',
      () async {
        final payload = _reviewFixture(reveal: false);
        final questions = payload['questions'] as List<Map<String, Object?>>;
        questions.first['correct_answer'] = ['Unexpected key'];
        expect(() => QuizReview.parse(payload), throwsFormatException);
        final server = _Server(enabled: true);
        addTearDown(server.dispose);
        await server.login();
        expect(await server.repository.review(68), isNull);
        expect(server.reviewReads, 0);
        bool allows(
          String path, {
          String method = 'GET',
          String? query,
          bool bearer = true,
        }) => LocalQuizRepository.allowsReviewRoute((
          path: path,
          method: method,
          query: query,
          bearer: bearer,
          body: method != 'GET',
        ));
        expect(allows('$_attempts/68/review'), true);
        expect(allows('$_attempts/68/review', method: 'POST'), false);
        expect(allows('$_attempts/history', query: 'x=1'), false);
        expect(allows('$_attempts/history', bearer: false), false);
        expect(allows('$_attempts/00068/review'), false);
      },
    );
  });
  testWidgets(
    'authorized quiz discovery fills the reading-only listing and curriculum gaps',
    (tester) async {
      final server = _Server()..readingScopeOmitsQuiz = true;
      addTearDown(server.dispose);
      await server.login();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LocalQuizLearningCard(repository: server.repository),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('JMC V2 Quiz Test Course'), findsOneWidget);
      await tester.tap(find.text('View Quiz Curriculum'));
      await tester.pumpAndSettle();
      expect(find.text('Media Research Quiz'), findsOneWidget);
      expect(server.startCalls, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  test(
    'expiry annex persists its UUID in the fixture-only development path',
    () async {
      final server = _Server(devExpiry: true);
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      addTearDown(flow.dispose);
      await flow.initialize();
      await flow.start();
      await flow.expireForDevelopment();
      expect(server.expireCalls, 0);
      server.expired = true;
      await flow.refreshAttempt();
      expect(flow.current, isA<ExpiredQuizAttempt>());
      await flow.expireForDevelopment();
      expect(server.expireCalls, 1);
      expect((flow.current! as QuizResult).outcome, isNull);
      expect(server.draft.saved, isNull);
    },
  );

  test(
    'server session revocation removes active content and its saved draft',
    () async {
      final server = _Server();
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      addTearDown(flow.dispose);
      await flow.initialize();
      await flow.start();
      flow.answer((flow.current! as ActiveQuizAttempt).questions.first, [
        _id(6),
      ]);
      server.revoked = true;
      await flow.refreshAttempt();
      expect(flow.current, isNull);
      expect(flow.authorized, isFalse);
      expect(server.draft.saved, isNull);
    },
  );
  test('attempt transport is exact and expiry is separately gated', () {
    bool accepted(
      String path,
      String method, {
      String? query,
      bool allowExpiry = false,
    }) => LocalQuizRepository.allowsAttemptRoute((
      path: path,
      method: method,
      query: query,
      bearer: true,
      body: method == 'POST',
    ), allowExpiry: allowExpiry);
    expect(accepted(_attempts, 'GET'), isTrue);
    expect(accepted(_attempts, 'POST'), isTrue);
    expect(accepted('$_attempt/submit', 'POST'), isTrue);
    expect(accepted('$_attempt/submit', 'GET'), isFalse);
    expect(accepted('$_attempt/result', 'GET'), isTrue);
    expect(accepted('$_attempt/result', 'POST'), isFalse);
    expect(accepted('$_attempt/expire', 'POST'), isFalse);
    expect(accepted('$_attempt/expire', 'POST', allowExpiry: true), isTrue);
    expect(accepted('$_attempts/0', 'GET'), isFalse);
    expect(accepted(_attempt.replaceFirst('26553', '26554'), 'GET'), isFalse);
    expect(accepted(_attempts, 'GET', query: 'x=1'), isFalse);
  });

  test(
    'history controls authorization independently of read-only discovery',
    () async {
      final server = _Server();
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      addTearDown(flow.dispose);
      final overview = await server.repository.overview();
      expect(overview, isA<AccountsSuccess<Object?>>());
      await flow.initialize();
      expect(flow.history!.entries.map((entry) => entry.id), [68, 69]);
      expect(flow.history!.remaining, 1);
      expect(flow.canStart, isTrue);
      server.ended = true;
      await flow.initialize();
      expect(flow.history!.remaining, 0);
      expect(flow.canStart, isFalse);
      server.reveal = true;
      await flow.initialize();
      expect(flow.history, isNull);
      expect(flow.canStart, isFalse);
      expect(server.startCalls, 0);
    },
  );

  test(
    'all question kinds serialize native IDs, partial matches stay local, and null is explicit',
    () async {
      final server = _Server();
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      addTearDown(flow.dispose);
      await flow.initialize();
      await flow.start();
      final attempt = flow.current! as ActiveQuizAttempt;
      expect(attempt.questions.first.options.map((item) => item.id), [
        _id(8),
        _id(6),
        _id(7),
      ]);
      final [single, multiple, matching, ordering, skipped] = attempt.questions;
      flow.answer(single, [_id(6)]);
      flow.answer(multiple, [_id(11), _id(13)]);
      flow.answer(matching, {_id(27): _id(33)});
      flow.answer(ordering, [_id(19), _id(16), _id(17), _id(18)]);
      await flow.submit();
      expect(server.submitCalls, 0);
      flow.answer(matching, {
        _id(27): _id(33),
        _id(25): _id(34),
        _id(26): _id(35),
      });
      expect(quizAnswerState(ordering, [_id(19)]), QuizAnswerState.partial);
      expect(
        quizAnswerState(multiple, [_id(11), _id(11)]),
        QuizAnswerState.invalid,
      );
      expect(
        quizAnswerState(matching, {_id(27): _id(33), _id(25): _id(33)}),
        QuizAnswerState.invalid,
      );
      await flow.submit();
      expect(server.submitted, [
        {
          'question_id': single.id,
          'answer': [_id(6)],
        },
        {
          'question_id': multiple.id,
          'answer': [_id(11), _id(13)],
        },
        {
          'question_id': matching.id,
          'answer': [
            {'left_id': _id(27), 'right_id': _id(33)},
            {'left_id': _id(25), 'right_id': _id(34)},
            {'left_id': _id(26), 'right_id': _id(35)},
          ],
        },
        {
          'question_id': ordering.id,
          'answer': [_id(19), _id(16), _id(17), _id(18)],
        },
        {'question_id': skipped.id, 'answer': null},
      ]);
      expect((flow.current! as QuizResult).outcome, 'pass');
      expect(server.invalidations, 1);
      expect(server.draft.saved, isNull);
    },
  );

  test(
    'duplicate taps and ambiguous start reconcile by reading the owned attempt',
    () async {
      final server = _Server()
        ..ambiguousStart = true
        ..holdStart = Completer<void>();
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      addTearDown(flow.dispose);
      await flow.initialize();
      final start = flow.start();
      await Future<void>.delayed(Duration.zero);
      await flow.start();
      expect(server.startCalls, 1);
      expect(
        QuizJournal.decode(server.draft.saved).pending!.key,
        server.startKey,
      );
      server.holdStart!.complete();
      await start;
      expect(flow.current, isA<ActiveQuizAttempt>());
      expect(server.attemptReads, 1);
      expect(flow.needsReconciliation, isFalse);
    },
  );

  test(
    'uncertain restart keeps the original start key and never starts a replacement',
    () async {
      final server = _Server()..unknownStart = true;
      addTearDown(server.dispose);
      await server.login();
      final first = server.flow();
      await first.initialize();
      await first.start();
      first.dispose();
      final restored = server.flow();
      addTearDown(restored.dispose);
      await restored.initialize();
      expect(restored.journal.pending!.key, server.startKey);
      expect(restored.canStart, isFalse);
      await restored.start();
      expect(server.startCalls, 1);
      server.active = true;
      await restored.initialize();
      expect(restored.current, isA<ActiveQuizAttempt>());
      expect(restored.needsReconciliation, isFalse);
      expect(server.startCalls, 1);
    },
  );

  test(
    'draft validates opaque IDs on restoration and is cleared on account change',
    () async {
      final server = _Server();
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      await flow.initialize();
      await flow.start();
      final attempt = flow.current! as ActiveQuizAttempt;
      flow.answer(attempt.questions.first, [_id(6)]);
      flow.markForReview(attempt.questions.first.id);
      await Future<void>.delayed(Duration.zero);
      flow.dispose();
      final saved = QuizJournal.decode(server.draft.saved);
      saved.answers[8208] = [_id(999)];
      await server.draft.write(saved.encode());
      final restored = server.flow();
      addTearDown(restored.dispose);
      await restored.initialize();
      await restored.open(123);
      expect(restored.journal.answers, {
        8207: [_id(6)],
      });
      expect(restored.journal.review, {8207});
      await server.session.signOut();
      await server.login('jmc_test_progress_02');
      expect(restored.authorized, isFalse);
      expect(restored.current, isNull);
      expect(server.draft.saved, isNull);
      expect(await server.repository.history(), isNull);
    },
  );

  test(
    'ambiguous submit reconciles native result without resubmitting',
    () async {
      final server = _Server()
        ..ambiguousSubmit = true
        ..holdSubmit = Completer<void>();
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      addTearDown(flow.dispose);
      await flow.initialize();
      await flow.start();
      final submit = flow.submit();
      await Future<void>.delayed(Duration.zero);
      await flow.submit();
      expect(server.submitCalls, 1);
      expect(
        QuizJournal.decode(server.draft.saved).pending!.key,
        server.submitKey,
      );
      server.holdSubmit!.complete();
      await submit;
      expect(server.resultReads, 1);
      expect(server.submitCalls, 1);
      expect(flow.current, isA<QuizResult>());
      expect(server.invalidations, 1);
    },
  );

  test(
    'unconfirmed submit preserves the draft and does not retry the POST',
    () async {
      final server = _Server()..unknownSubmit = true;
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      addTearDown(flow.dispose);
      await flow.initialize();
      await flow.start();
      flow.answer((flow.current! as ActiveQuizAttempt).questions.first, [
        _id(6),
      ]);
      await flow.submit();
      expect(flow.needsReconciliation, isTrue);
      expect(flow.journal.pending!.key, server.submitKey);
      expect(flow.journal.answers, {
        8207: [_id(6)],
      });
      await flow.refreshAttempt();
      expect(server.submitCalls, 1);
      server.blocked = true;
      await flow.refreshAttempt();
      expect(flow.journal.requiresSupport, isTrue);
      expect(flow.canEdit, isFalse);
    },
  );

  test(
    'definitive validation allows correction while failed secure persistence prevents posting',
    () async {
      final server = _Server()..invalidAnswers = true;
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      addTearDown(flow.dispose);
      await flow.initialize();
      await flow.start();
      await flow.submit();
      expect(flow.canEdit, isTrue);
      expect(flow.journal.pending, isNull);
      server.draft.rejectWrites = true;
      await flow.submit();
      expect(server.submitCalls, 1);
      expect(flow.canEdit, isFalse);
    },
  );

  test(
    'monotonic countdown cannot extend on resync and expired pending disables submission',
    () async {
      final server = _Server();
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      addTearDown(flow.dispose);
      await flow.initialize();
      await flow.start();
      expect(flow.remainingSeconds, 300);
      server.elapsed = const Duration(seconds: 42);
      expect(flow.remainingSeconds, 258);
      server.serverElapsed = 35;
      await flow.refreshAttempt();
      expect(flow.remainingSeconds, 258);
      server.elapsed = const Duration(seconds: 300);
      await flow.submit();
      expect(server.submitCalls, 0);
      server.expired = true;
      await flow.refreshAttempt();
      expect(flow.current, isA<ExpiredQuizAttempt>());
      expect(flow.remainingSeconds, 0);
      await flow.expireForDevelopment();
      expect(flow.journal.pending, isNull);
    },
  );

  test(
    'disabled capability, entitlement denial and revocation fail closed',
    () async {
      final disabled = _Server(enabled: false);
      addTearDown(disabled.dispose);
      await disabled.login();
      expect(await disabled.repository.history(), isNull);
      expect(disabled.historyReads, 0);

      final server = _Server();
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      addTearDown(flow.dispose);
      await flow.initialize();
      await flow.start();
      flow.answer((flow.current! as ActiveQuizAttempt).questions.first, [
        _id(6),
      ]);
      server.denied = 403;
      await flow.initialize();
      expect(flow.current, isNull);
      expect(server.draft.saved, isNull);
      expect(flow.canStart, isFalse);
      expect(flow.notice, 'This quiz is locked.');
      server.session.suspendAuthorization();
      expect(flow.authorized, isFalse);
    },
  );

  test(
    'terminal quiz conflicts reconcile without replaying submissions',
    () async {
      for (final code in ['ATTEMPT_EXPIRED', 'ATTEMPT_FINALIZED']) {
        final server = _Server(devExpiry: true)..submitFailure = code;
        addTearDown(server.dispose);
        await server.login();
        final flow = server.flow();
        addTearDown(flow.dispose);
        await flow.initialize();
        await flow.start();
        final attempt = flow.current! as ActiveQuizAttempt;
        flow.answer(attempt.questions.first, [_id(6)]);
        await flow.submit();
        expect(server.submitCalls, 1);
        expect((server.submitted!.last! as Map)['answer'], isNull);
        if (code == 'ATTEMPT_EXPIRED') {
          expect(flow.current, isA<ExpiredQuizAttempt>());
          expect(flow.remainingSeconds, 0);
          await flow.expireForDevelopment();
          final timeout = flow.current! as QuizResult;
          expect(timeout.outcome, isNull);
          expect(timeout.duration, 375);
        } else {
          expect(flow.current, isA<QuizResult>());
          expect(server.resultReads, 1);
        }
        expect(flow.journal.pending, isNull);
        expect(server.invalidations, 1);
        await flow.submit();
        expect(server.submitCalls, 1);
      }
    },
  );

  test(
    'native grade boundaries and attempt limit remain server authoritative',
    () async {
      for (final (percent, outcome, answered) in [
        (60, 'pass', 3),
        (40, 'fail', 2),
      ]) {
        final parsed = QuizResult.parse({
          ..._result(123),
          'result': outcome,
          'earned_marks': answered,
          'percent': percent,
          'answered': answered,
        });
        expect(parsed.outcome, outcome);
        expect(parsed.answered, answered);
      }
      final server = _Server()..startLimit = true;
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      addTearDown(flow.dispose);
      await flow.initialize();
      final reads = server.historyReads;
      await flow.start();
      expect(server.historyReads, greaterThan(reads));
      expect(flow.canStart, isFalse);
      expect(flow.journal.pending, isNull);
      expect(server.startCalls, 1);
    },
  );

  testWidgets(
    'native topics preserve more than three lessons, locks and quiz navigation',
    (tester) async {
      final server = _Server()
        ..mixedCurriculum = true
        ..nextQuiz = true;
      addTearDown(server.dispose);
      await server.login();
      await tester.binding.setSurfaceSize(const Size(460, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final theme = await refinementTheme(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          builder: (_, child) => refinementCapture(child!),
          home: LocalQuizCurriculumPage(repository: server.repository),
        ),
      );
      await tester.pumpAndSettle();
      final topic = find.byType(ExpansionTile).first;
      final locked = find.widgetWithText(InkWell, 'Lesson 4');
      expect(locked, findsOneWidget);
      expect(tester.widget<InkWell>(locked).onTap, isNull);
      expect(find.text('Complete Lesson 3 first.'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Lesson 3')).dy,
        lessThan(tester.getTopLeft(find.text('Lesson 4')).dy),
      );
      await captureRefinement(
        tester,
        'stakeholder-complete-curriculum-fixture',
      );
      await tester.tap(
        find.descendant(of: topic, matching: find.byType(ListTile)).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Lesson 4'), findsNothing);
      expect(find.byIcon(Icons.quiz_outlined), findsOneWidget);
      await captureRefinement(tester, 'stakeholder-native-topics-fixture');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('jmc/secure_session'),
        (_) async => null,
      );
      await tester.tap(find.text('Continue Learning'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      expect(find.text('Quiz overview'), findsOneWidget);
      expect(find.text('Start Quiz'), findsOneWidget);
      expect(server.startCalls, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('quiz results render timeout and the native grade boundaries', (
    tester,
  ) async {
    final server = _Server();
    addTearDown(server.dispose);
    await server.login();
    final quiz =
        (await server.repository.overview() as AccountsSuccess<QuizOverview>)
            .data;
    for (final (status, outcome, percent, marks, duration, label) in [
      ('attempt_timeout', null, 0, 0, 375, 'Time expired'),
      ('attempt_ended', 'pass', 60, 3, 240, 'Passed'),
      ('attempt_ended', 'fail', 40, 2, 240, 'Did not pass'),
    ]) {
      final result = QuizResult.parse({
        ..._result(123),
        'status': status,
        'result': outcome,
        'earned_marks': marks,
        'answered': marks,
        'percent': percent,
        'duration_seconds': duration,
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: QuizResultPanel(
                quiz: quiz,
                result: result,
                history: null,
                onReturn: () {},
              ),
            ),
          ),
        ),
      );
      expect(find.text(label), findsOneWidget);
      expect(find.text('$marks / 5'), findsNWidgets(2));
      expect(find.text('Review answers'), findsNothing);
      if (outcome == null) {
        expect(find.text('06:15'), findsOneWidget);
        expect(find.text('Did not pass'), findsNothing);
      }
    }
  });

  testWidgets('native curriculum never prepends a quiz omitted by Accounts', (
    tester,
  ) async {
    final server = _Server()
      ..mixedCurriculum = true
      ..lessonsOnly = true;
    addTearDown(server.dispose);
    await server.login();
    await tester.pumpWidget(
      MaterialApp(home: LocalQuizCurriculumPage(repository: server.repository)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Lesson 1'), findsOneWidget);
    expect(find.text('Media Research Quiz'), findsNothing);
    expect(server.startCalls, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('quiz curriculum only opens the verified accessible quiz row', (
    tester,
  ) async {
    final server = _Server()..lockedCurriculum = true;
    addTearDown(server.dispose);
    await server.login();
    Future<void> show() async {
      await tester.pumpWidget(
        MaterialApp(
          home: LocalQuizCurriculumPage(repository: server.repository),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show();
    final row = find.widgetWithText(ListTile, 'Media Research Quiz');
    expect(tester.widget<ListTile>(row).onTap, isNull);
    expect(find.text('Complete the previous activity.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    server.lockedCurriculum = false;
    await show();
    expect(tester.widget<ListTile>(row).onTap, isNotNull);
    expect(server.startCalls, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'interactive confirmation, navigator, foreground refresh and native results',
    (tester) async {
      final server = _Server();
      addTearDown(server.dispose);
      await server.login();
      final theme = await refinementTheme(tester);
      if (captureUiRefinements)
        Directory('build/ui-refinement').createSync(recursive: true);
      await tester.binding.setSurfaceSize(
        captureUiRefinements ? const Size(390, 820) : const Size(390, 1000),
      );
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme,
          builder: (_, child) => refinementCapture(child!),
          home: Scaffold(
            appBar: AppBar(title: const Text('Tests')),
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                LocalQuizOverview(
                  repository: server.repository,
                  drafts: server.draft,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final start = find.widgetWithText(FilledButton, 'Start Quiz');
      expect(start, findsOneWidget);
      await captureRefinement(tester, 'quiz-interactive-overview-fixture');
      await tester.tap(start);
      await tester.pumpAndSettle();
      expect(server.startCalls, 0);
      await tester.tap(
        find.descendant(of: find.byType(AlertDialog), matching: start),
      );
      await tester.pumpAndSettle();
      expect(find.text('Question 1 of 5'), findsOneWidget);
      await tester.tap(find.text('Survey'));
      await tester.pumpAndSettle();
      await captureRefinement(tester, 'quiz-interactive-question-fixture');
      await tester.tap(find.text('Mark for review'));
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel('Question 1, answered, marked for review'),
        findsOneWidget,
      );
      final nextButton = find.widgetWithText(FilledButton, 'Next');
      await tester.ensureVisible(nextButton);
      await tester.pumpAndSettle();
      await tester.tap(nextButton);
      await tester.pumpAndSettle();
      expect(find.text('Question 2 of 5'), findsOneWidget);
      final reads = server.attemptReads;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(find.text('Question 2 of 5'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Submit Quiz'),
            )
            .onPressed,
        isNull,
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      server.serverElapsed = 42;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(server.attemptReads, reads + 1);
      expect(find.text('Question 2 of 5'), findsOneWidget);
      await captureRefinement(tester, 'quiz-interactive-navigator-fixture');
      final submit = find.widgetWithText(FilledButton, 'Submit Quiz');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Unanswered questions: 2, 3, 4, 5.'),
        findsOneWidget,
      );
      await captureRefinement(tester, 'quiz-interactive-submission-fixture');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await tester.pageBack();
      await tester.pumpAndSettle();
      final resume = find.widgetWithText(FilledButton, 'Resume Quiz');
      await tester.ensureVisible(resume);
      await tester.tap(resume);
      await tester.pumpAndSettle();
      expect(server.startCalls, 1);
      expect(find.text('1 answered'), findsOneWidget);
      expect(find.text('Question 2 of 5'), findsOneWidget);

      Future<void> next() async {
        final button = find.widgetWithText(FilledButton, 'Next');
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text('Field notes'));
      await tester.pump();
      await tester.tap(find.text('Interview transcript'));
      await tester.pumpAndSettle();
      await next();
      for (final (index, label) in [
        (0, 'Conversation'),
        (1, 'Questionnaire'),
        (2, 'Field work'),
      ]) {
        final dropdown = find.byType(DropdownButtonFormField<String>).at(index);
        await tester.ensureVisible(dropdown);
        await tester.tap(dropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
      }
      await captureRefinement(tester, 'quiz-interactive-matching-fixture');
      await next();
      await tester.tap(find.byTooltip('Move Define the question up'));
      await tester.pumpAndSettle();
      await next();
      await tester.tap(find.text('Selected participants'));
      await tester.pumpAndSettle();
      expect(find.text('5 answered'), findsOneWidget);
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('All questions are answered.'),
        findsOneWidget,
      );
      await tester.tap(
        find.descendant(of: find.byType(AlertDialog), matching: submit),
      );
      await tester.pumpAndSettle();
      expect(find.text('Quiz completed'), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
      expect(find.text('Review answers'), findsNothing);
      expect(find.text('Survey'), findsNothing);
      await captureRefinement(tester, 'quiz-interactive-result-fixture');
      await tester.tap(find.text('Return to Quiz Overview'));
      await tester.pumpAndSettle();
      expect(
        find.text('You have used all available attempts.'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

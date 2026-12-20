import 'dart:async';
import 'dart:convert';
import 'dart:developer';

import 'package:flutter/services.dart';

import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_contract/accounts_requests.dart';
import '../accounts_contract/accounts_responses.dart';
import '../accounts_local/controlled_accounts_repository.dart';
import '../accounts_session/fixture_session_controller.dart';
import '../courses_contract/course_responses.dart';
import '../courses_contract/quiz_attempt.dart';
import '../courses_contract/quiz_overview.dart';
import '../courses_repository/local_quiz_repository.dart';
import 'quiz_draft.dart';

/// Debug-only local diagnostics. No live attempt or completion mutation is callable.
void registerLocalQuizReadiness(LocalQuizRepository quiz) {
  registerExtension('ext.jmc.localQuizReadiness', (_, _) async {
    if (!quiz.isApprovedStudent || quiz.session.authorizationContext == null) {
      return ServiceExtensionResponse.result(
        jsonEncode({'approvedSession': false}),
      );
    }
    final identity = await quiz.session.currentUser();
    if (identity is! AccountsSuccess<CurrentUserResponse> ||
        identity.data.user.id != localQuizStudentId) {
      return ServiceExtensionResponse.result(
        jsonEncode({'approvedSession': false}),
      );
    }
    final authorization = quiz.session.authorizationContext;
    final learning = await quiz.learning();
    final courseTitle = await quiz.enrolledCourseTitle();
    final curriculum = await quiz.curriculum();
    final overview = await quiz.overview();
    final history = await quiz.history();
    final report = <String, Object?>{
      'approvedSession': true,
      'student': localQuizStudentId,
      'learning': _summary(
        learning,
        (LearningResponse data) => {
          'courseListed': data.items.any(
            (item) => item.id == localQuizCourseId,
          ),
        },
      ),
      'verifiedCourseCard': courseTitle != null,
      'curriculum': _summary(
        curriculum,
        (LocalCurriculumResponse data) => {
          'quizRowPresent': data.topics.any(
            (topic) =>
                topic.id == localQuizTopicId &&
                topic.items.any((item) => item.id == localQuizId),
          ),
        },
      ),
      'overview': _summary(
        overview,
        (QuizOverview data) => {
          'course': data.courseId,
          'quiz': data.id,
          'title': data.title,
          'questions': data.questionCount,
          'marks': data.totalMarks,
          'seconds': data.timeLimitSeconds,
          'passingGrade': data.passingGrade,
        },
      ),
      'history': _summary(
        history,
        (QuizHistory data) => {
          'used': data.used,
          'remaining': data.remaining,
          'active': data.activeId != null,
          'reconciliationRequired': data.reconciliationRequired,
          'canStart': data.canStart,
          'history': data.entries.map((entry) => entry.id).toList(),
        },
      ),
      for (final id in [68, 69])
        if (history is AccountsSuccess<QuizHistory> &&
            history.data.entries.any(
              (entry) => entry.id == id && entry.terminal,
            ))
          'result$id': _summary(
            await quiz.result(id),
            (QuizResult data) => {
              'status': data.outcome,
              'earned': data.earned,
              'total': data.total,
              'percentage': data.percent,
              'answered': data.answered,
              'questions': data.questionCount,
              'durationSeconds': data.duration,
              'answerReviewAvailable': false,
            },
          ),
    };
    return ServiceExtensionResponse.result(
      jsonEncode(
        authorization != null &&
                authorization == quiz.session.authorizationContext
            ? report
            : {'sessionChanged': true},
      ),
    );
  });

  registerExtension('ext.jmc.quizStorageFixture', (_, args) async {
    try {
      final data = switch (args['phase']) {
        'seed' => await _seed(),
        'restore' => await _restoreAndRevoke(),
        _ => {'completed': false},
      };
      return ServiceExtensionResponse.result(jsonEncode(data));
    } on Exception {
      return ServiceExtensionResponse.result(jsonEncode({'completed': false}));
    }
  });
}

Map<String, Object?> _summary<T>(
  AccountsResult<T>? result,
  Map<String, Object?> Function(T) projection,
) => {
  'http': result?.status,
  'parsed': result is AccountsSuccess<T>,
  if (result is AccountsSuccess<T>) ...projection(result.data),
  if (result is AccountsApiFailure<T> &&
      RegExp(r'^[A-Z_]{3,64}$').hasMatch(result.wireCode))
    'code': result.wireCode,
};

const _store = AndroidQuizDraftStore(readinessFixture: true);
const _attemptId = 900001;
const _optionId =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _requestId = '14dc00b9-999a-4e90-89ab-31810bbf0419';
final _deadline = DateTime.utc(2099, 1, 1);

Future<Map<String, bool>> _seed() async {
  final draft = QuizJournal()
    ..attemptId = _attemptId
    ..deadline = _deadline
    ..answers[1] = [_optionId]
    ..pending = (
      kind: QuizOperationKind.submit,
      key: _requestId,
      attemptId: _attemptId,
    );
  await _store.write(draft.encode());
  return {'seeded': await _store.read() != null};
}

Future<Map<String, bool>> _restoreAndRevoke() async {
  final draft = QuizJournal.decode(await _store.read());
  ActiveQuizAttempt attempt(int id) =>
      QuizAttempt.parse({
            'attempt_id': id,
            'status': 'attempt_started',
            'server_now': '2098-12-31T23:55:00Z',
            'deadline': _deadline.toIso8601String(),
            'remaining_seconds': 300,
            'answer_reveal': false,
            'can_submit': true,
            'can_expire': false,
            'questions': [
              for (var i = 1; i <= 5; i++)
                {
                  'question_id': i,
                  'type': 'single_choice',
                  'title': 'Storage fixture',
                  'description': '',
                  'required': false,
                  'instruction': '',
                  'options': [
                    {'id': _optionId, 'text': 'First'},
                    {'id': 'b' * 64, 'text': 'Second'},
                  ],
                },
            ],
          })
          as ActiveQuizAttempt;
  draft.validate(attempt(_attemptId));
  final result = {
    'opaqueSelectionRestored':
        (draft.answers[1] as List<String>?)?.single == _optionId,
    'pendingUuidRestored':
        draft.pending?.key == _requestId &&
        quizRequestIdPattern.hasMatch(_requestId),
  };
  draft.validate(attempt(_attemptId + 1));
  result['differentAttemptClearsSelections'] = draft.answers.isEmpty;
  try {
    await const MethodChannel('jmc/secure_session').invokeMethod<String>(
      'quizRead',
      {'student': 900002, 'quiz': localQuizId, 'readinessFixture': true},
    );
    result['foreignAccountDenied'] = false;
  } on PlatformException {
    result['foreignAccountDenied'] = true;
  }

  final accounts = ControlledAccountsRepository(
    (method, uri, {bearer, body, onResponse}) async => (
      status: 200,
      payload: {
        'success': true,
        'meta': {'request_id': 'isolated-storage-fixture'},
        'data': {
          'user': {'id': localQuizStudentId, 'display_name': 'Storage fixture'},
          'access_token': 'a' * 64,
          'refresh_token': 'b' * 64,
          'expires_in': 900,
          'session_expires_at': '2099-01-01T00:00:00+00:00',
          'token_type': 'Bearer',
        },
      },
    ),
  );
  final session = FixtureSessionController(
    repository: accounts,
    clock: DateTime.now,
  );
  final cleared = Completer<void>();
  final repository = LocalQuizRepository(
    session: session,
    request: (method, uri, {bearer, body, onResponse}) =>
        throw StateError('No quiz transport'),
    clearDraft: () async {
      await _store.clear();
      cleared.complete();
    },
  );
  try {
    await session.login(
      LoginRequest(identifier: 'jmc_test_quiz_01', password: 'fixture only'),
    );
    if (repository.isApprovedStudent) {
      await session.readWithSession<Object?>(
        (_) async => const AccountsApiFailure<Object?>(
          401,
          null,
          envelope: AccountsErrorEnvelope.jmc,
          code: AccountsErrorCode.sessionRevoked,
          wireCode: 'SESSION_REVOKED',
          message: 'Fixture revoked',
        ),
      );
      await cleared.future.timeout(const Duration(seconds: 3));
    }
    result['revocationClearedDraft'] =
        !repository.isApprovedStudent && await _store.read() == null;
  } finally {
    repository.dispose();
    session.dispose();
    await _store.clear();
  }
  return result;
}

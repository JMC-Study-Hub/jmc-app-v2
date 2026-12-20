import 'dart:convert';
import 'dart:developer';

import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_contract/accounts_requests.dart';
import '../accounts_contract/accounts_responses.dart';
import '../accounts_local/controlled_accounts_repository.dart';
import '../accounts_session/fixture_session_controller.dart';
import '../../shared/json_client.dart';
import 'mock_draft_storage.dart';
import 'mock_examination.dart';
import 'mock_test_models.dart';
import 'mock_test_repository.dart';

void registerMockTestReadiness(MockTestRepository repository) {
  registerExtension('ext.jmc.mockTestReadiness', (_, _) async {
    final identity = await repository.session.currentUser();
    final id = identity is AccountsSuccess<CurrentUserResponse>
        ? identity.data.user.id
        : null;
    if (!mockTestStudents.contains(id))
      return _report({'approvedSession': false});
    final scope = repository.session.accountScope;
    final report = <String, Object?>{
      'student': id,
      'catalogue': await _read(
        repository.catalogue,
        (tests) => {'ids': tests.map((test) => test.id).toList()},
      ),
      'test4Overview': await _read(
        () => repository.overview(localMockWriteScope.test),
        (test) => {
          'id': test.id,
          'title': test.title,
          'minutes': test.minutes,
          'marks': test.marks,
          'sections': test.sectionCount,
          'languages': test.languages,
          'used': test.used,
          'maximumAttempts': test.maxAttempts,
          'remaining': test.remaining,
          'active': test.active,
          'serverCanStart': test.canStart,
          'startDenialCode': test.denial,
          'operations': test.operations,
          'startAvailable':
              test.operations &&
              test.canStart &&
              !test.active &&
              repository.canWriteTest(test.id),
        },
      ),
      if (id == localMockWriteScope.student) ...{
        'history': await _read(
          repository.history,
          (entries) => {
            'test3Attempts': [
              for (final entry in entries)
                if (entry.testId == 3)
                  {'id': entry.id, 'released': entry.released},
            ],
            'test4Attempts': entries
                .where((entry) => entry.testId == localMockWriteScope.test)
                .length,
          },
        ),
        'test4Draft': await _draftStatus(),
        'test3ReleasedResult': await _read(
          () => repository.result(7),
          (result) => {
            'testId': result.testId,
            'score': result.summary.score,
            'maximum': result.summary.maximum,
            'sections': result.sections.length,
          },
        ),
      },
    };
    return _report(
      scope == repository.session.accountScope
          ? report
          : {'sessionChanged': true},
    );
  });

  registerExtension('ext.jmc.mockTestStorageFixture', (_, args) async {
    try {
      return _report(switch (args['phase']) {
        'seed' => await _seed(),
        'restore' => await _restore(),
        _ => {'completed': false},
      });
    } on Exception {
      return _report({'completed': false});
    }
  });
}

Future<Json> _draftStatus() async {
  try {
    final raw = await AndroidMockDraftStorage(
      localMockWriteScope.student,
      localMockWriteScope.test,
    ).read();
    if (raw == null) return {'readable': true, 'empty': true};
    final journal = object(jsonDecode(raw));
    return {
      'readable': true,
      'empty': false,
      'pending': journal['pending'] != null || journal['begin'] != null,
    };
  } on Exception {
    return {'readable': false};
  }
}

Future<Json> _read<T>(
  Future<T> Function() read,
  Json Function(T) project,
) async {
  try {
    return {'http': 200, ...project(await read())};
  } on MockFailure catch (failure) {
    return {'http': failure.status, 'code': failure.code};
  }
}

ServiceExtensionResponse _report(Json data) =>
    ServiceExtensionResponse.result(jsonEncode(data));

const _fixtureTest = 4;
const _store = AndroidMockDraftStorage(
  8990,
  _fixtureTest,
  readinessFixture: true,
);
const _other = AndroidMockDraftStorage(
  8991,
  _fixtureTest,
  readinessFixture: true,
);
const _attempt = 90123;
const _section = 44;
const _body =
    '{ "sequence": 1, "section_id":44,"current_question_id":55,"items":[{"test_question_id":55,"text":"42"}]}';

Future<Json> _seed() async {
  await _other.clear();
  await _store.write(
    encodeMockDraft(8990, _fixtureTest, {
      'attempt': _attempt,
      'section': _section,
      'numerical': {'55': '42'},
      'pending': {
        'kind': 'save',
        'attempt': _attempt,
        'section': _section,
        'sequence': 1,
        'bytes': _body,
      },
    }),
  );
  return {'seeded': await _store.read() != null};
}

JsonResponse _ok(Json data) => (
  status: 200,
  payload: {
    'success': true,
    'meta': {'request_id': 'isolated-mtp-fixture'},
    'data': data,
  },
);

Future<Json> _restore() async {
  final stored = object(jsonDecode((await _store.read())!));
  final exact = object(stored['pending'])['bytes'] == _body;
  final isolated = await _other.read() == null;
  var foreignAttempt = true;
  var allowSave = false;
  String? replay;
  final accounts = ControlledAccountsRepository(
    (method, uri, {bearer, body, onResponse}) async => _ok({
      'user': {'id': 8990, 'display_name': 'Isolated MTP fixture'},
      'access_token': 'a' * 64,
      'refresh_token': 'b' * 64,
      'expires_in': 900,
      'session_expires_at': '2099-01-01T00:00:00+00:00',
      'token_type': 'Bearer',
    }),
  );
  final session = FixtureSessionController(
    repository: accounts,
    clock: DateTime.now,
  );
  final repository = MockTestRepository(
    session,
    (method, uri, bearer, bytes) async {
      if (method == 'POST') {
        replay = bytes;
        return _ok({'attempt_id': _attempt, 'sequence': 1, 'replayed': true});
      }
      return _ok({
        'attempt_id': foreignAttempt ? _attempt + 1 : _attempt,
        'test_id': _fixtureTest,
        'attempt_number': 1,
        'status': 'in_progress',
        'server_time_utc': '2098-12-31T23:55:00Z',
        'finished': false,
        'refresh_required': false,
        'save_enabled': allowSave,
        'next_section_enabled': false,
        'submit_enabled': true,
        'remaining': 60,
        'section_remaining': 60,
        'current_section_id': _section,
        'next_save_sequence': 2,
        'current_question_id': 55,
        'sections': [
          {
            'id': _section,
            'name': 'Isolated section',
            'questions': [
              {
                'id': 55,
                'type': 'numerical',
                'positive': 1,
                'negative': 0,
                'passage_id': 0,
                'passage_order': 0,
                'passage': '',
                'texts': {'en': 'Isolated item'},
                'options': <Object?>[],
              },
            ],
          },
        ],
        'responses': <String, Object?>{},
      });
    },
    mutationsEnabled: true,
    writeScope: localMockWriteScope,
  );
  await session.login(
    LoginRequest(
      identifier: 'jmc_mtp_lab_enrolled_20261215',
      password: 'fixture only',
    ),
  );
  final test = MockTest({
    'id': _fixtureTest,
    'title': 'Isolated fixture',
    'type': 'mock',
    'duration_minutes': 1,
    'total_marks': 1,
    'section_count': 1,
    'languages': ['en'],
    'availability': {
      'state': 'open',
      'opens_at_utc': null,
      'closes_at_utc': null,
    },
    'attempts_used': 1,
    'max_attempts': 3,
    'attempts_remaining': 2,
    'active_attempt_present': true,
    'can_start_new': false,
    'start_denial_code': null,
    'results_open': true,
    'result_release_at_utc': null,
    'mobile_attempt_operations_enabled': true,
  });
  final flow = MockExamination(repository, test, _store);
  try {
    await flow.open(resume: true);
    final attemptIsolated = replay == null && flow.awaitingReconciliation;
    foreignAttempt = false;
    await flow.refresh();
    final held =
        replay == null &&
        flow.awaitingReconciliation &&
        object(
              object(jsonDecode((await _store.read())!))['pending'],
            )['bytes'] ==
            _body;
    allowSave = true;
    await flow.refresh();
    final recovered = replay == _body && flow.acknowledgedSaveSequence == 1;
    await _seed();
    await session.readWithSession<Object?>(
      (_) async => const AccountsApiFailure<Object?>(
        401,
        null,
        envelope: AccountsErrorEnvelope.jmc,
        code: AccountsErrorCode.sessionRevoked,
        wireCode: 'SESSION_REVOKED',
        message: 'Isolated fixture revoked',
      ),
    );
    return {
      'pendingExactAfterRestart': exact,
      'accountIsolated': isolated,
      'foreignAttemptBlocked': attemptIsolated,
      'writeDisabledHeldExactBytes': held,
      'identicalReplayAcknowledged': recovered,
      'revocationCleared': !flow.authorized && await _store.read() == null,
    };
  } finally {
    flow.dispose();
    repository.dispose();
    session.dispose();
    await _store.clear();
    await _other.clear();
  }
}

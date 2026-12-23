import 'dart:async';
import 'dart:convert';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_responses.dart';
import 'package:jmc_app_v2/features/accounts_local/controlled_accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/android_secure_session_storage.dart';
import 'package:jmc_app_v2/features/accounts_session/fixture_session_controller.dart';
import 'package:jmc_app_v2/features/mock_tests/mock_draft_storage.dart';
import 'package:jmc_app_v2/features/mock_tests/mock_examination.dart';
import 'package:jmc_app_v2/features/mock_tests/mock_test_models.dart';
import 'package:jmc_app_v2/features/mock_tests/mock_test_pages.dart';
import 'package:jmc_app_v2/features/mock_tests/mock_test_repository.dart';
import 'package:jmc_app_v2/shared/debug_local_https_transport.dart';
import 'package:jmc_app_v2/shared/json_client.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;
import 'fixtures/ui_refinement_capture.dart';

const _name = 'jmc_mtp_lab_enrolled_20261215';
const _title = 'Mock examination fixture';
const _root = '/wp-json/jmc-mobile/v1/mock-tests';

JsonResponse ok(Json data) =>
    (status: 200, payload: jsonDecode(fixture.success(data)));
JsonResponse failure(int status, String code) => (
  status: status,
  payload: {
    'code': code,
    'message': 'Fixture status',
    'data': {'status': status},
  },
);

Json testData({int id = 3, bool active = false}) => {
  'id': id,
  'title': id == 3 ? _title : 'Read-only fixture',
  'type': 'mock',
  'duration_minutes': 30,
  'total_marks': 12,
  'section_count': 2,
  'languages': ['en'],
  'availability': {
    'state': 'available',
    'opens_at_utc': null,
    'closes_at_utc': null,
  },
  'attempts_used': active ? 3 : 2,
  'max_attempts': 3,
  'attempts_remaining': active ? 0 : 1,
  'active_attempt_present': active,
  'can_start_new': !active,
  'start_denial_code': null,
  'results_open': true,
  'result_release_at_utc': null,
  'mobile_attempt_operations_enabled': id == 3,
};

Json question(int id, String kind) => {
  'id': id,
  'type': kind,
  'positive': 2,
  'negative': -0.5,
  'passage_id': 0,
  'passage_order': 0,
  'passage': '',
  'texts': {
    'en': 'Fixture $kind',
    'hi':
        'à¤¯à¤¹ à¤²à¤‚à¤¬à¤¾ à¤ªà¥à¤°à¤¶à¥à¤¨ à¤›à¥‹à¤Ÿà¥‡ à¤¸à¥à¤•à¥à¤°à¥€à¤¨ à¤ªà¤° à¤­à¥€ à¤ªà¤¢à¤¼à¤¨à¥‡ à¤”à¤° à¤‰à¤¤à¥à¤¤à¤° à¤šà¥à¤¨à¤¨à¥‡ à¤•à¥‡ à¤²à¤¿à¤ à¤¹à¥ˆà¥¤',
  },
  'options': [
    for (final option in [91, 87, 88])
      {
        'id': option,
        'texts': {'en': 'Option $option'},
      },
  ],
  if (kind == 'match_following')
    'choices': [
      for (final key in ['word-2', 'word-1', 'word-3'])
        {
          'key': key,
          'texts': {'en': 'Match $key'},
        },
    ],
};

const kinds = [
  'mcq',
  'multiple_select',
  'assertion_reason',
  'match_following',
  'sequence',
  'numerical',
];
const _summary = {
  'score': 9.5,
  'max_score': 12,
  'correct': 5,
  'incorrect': 1,
  'unanswered': 0,
};

class MemoryDraft implements MockDraftStorage {
  String? data;
  @override
  Future<String?> read() async => data;
  @override
  Future<void> write(String value) async => data = value;
  @override
  Future<void> clear() async => data = null;
}

class _LoopbackHttpOverrides extends HttpOverrides {}

class MockServer {
  MockServer({this.dynamicLocalDemo = false, this.production = false});
  final bool dynamicLocalDemo;
  final bool production;
  Completer<void>? saveGate, stateReadGate;
  int section = 41, sequence = 1, current = 0;
  String activeLanguage = 'en';
  bool active = false, ended = false, expired = false, deniedRelease = false;
  bool saveAllowed = true, transitionAllowed = true, submitAllowed = true;
  String? saveError;
  int failedStateReads = 0;
  bool loseStartReply = false;
  ({int total, int section})? clockSample;
  bool ambiguousTransition = false, ambiguousSubmit = false;
  var responses = <String, Object?>{};
  Duration elapsed = Duration.zero;
  final ledger = <int, String>{};
  final calls = <(String, String, String?)>[];
  final draft = MemoryDraft();
  late final session = FixtureSessionController(
    clock: () => fixture.fixtureClock,
    repository: ControlledAccountsRepository((
      method,
      uri, {
      body,
      bearer,
      onResponse,
    }) async {
      if (uri.path == AccountsEndpoints.logout.route)
        return ok({'revoked': true});
      return ok({
        ...fixture.session(),
        'user': {
          'id': approvedLocalStudents[body!['identifier']],
          'display_name': 'Fixture learner',
        },
      });
    }),
  );
  late final repository = MockTestRepository(
    session,
    request,
    mutationsEnabled: true,
    dynamicLocalDemo: dynamicLocalDemo,
    production: production,
  );
  Future<void> login([String user = _name]) => session.login(
    LoginRequest(identifier: user, password: fixture.fixturePassword),
  );
  MockExamination flow() => MockExamination(
    repository,
    MockTest(testData()),
    draft,
    elapsed: () => elapsed,
  );
  void dispose() {
    repository.dispose();
    session.dispose();
  }

  Json state() => {
    'attempt_id': 70,
    'test_id': 3,
    'attempt_number': 3,
    'status': ended ? 'completed' : 'in_progress',
    'server_time_utc': '2026-12-17T08:00:00Z',
    'finished': ended,
    'refresh_required': !ended && expired,
    'save_enabled': !ended && !expired && saveAllowed,
    'next_section_enabled':
        !ended && !expired && transitionAllowed && section == 41,
    'submit_enabled': !ended && !expired && submitAllowed && section == 85,
    if (!ended) ...{
      'remaining': expired
          ? 900
          : clockSample?.total ?? (section == 41 ? 1800 : 900),
      'section_remaining': expired ? 0 : clockSample?.section ?? 900,
      'current_section_id': section,
    },
    if (!ended && !expired) ...{
      'language': activeLanguage,
      'languages': ['en', 'hi'],
      'timed': true,
      'current_question_id': current,
      'next_save_sequence': sequence,
    },
    'sections': ended || expired
        ? []
        : [
            {
              'id': section,
              'name': section == 41 ? 'First section' : 'Final section',
              'questions': [
                for (
                  var i = section == 41 ? 0 : 3;
                  i < (section == 41 ? 3 : 6);
                  i++
                )
                  question(100 + i, kinds[i]),
              ],
            },
          ],
    'responses': ended || expired ? <String, Object?>{} : responses,
  };

  Future<JsonResponse> request(
    String method,
    Uri uri,
    String bearer,
    String? bytes,
  ) async {
    expectSync(
      uri.origin,
      production ? 'https://jmcstudyhub.com' : 'https://jmc-dev.local',
    );
    expectSync(uri.hasQuery, false);
    expectSync((method == 'GET'), bytes == null);
    final path = uri.path.substring(_root.length);
    calls.add((method, path, bytes));
    final actorDenied = session.presentation.identity?.id == 8991;
    if (path == '')
      return ok({
        'tests': actorDenied
            ? []
            : [testData(id: 1), testData(id: 2), testData(active: active)],
      });
    if (path == '/history')
      return ok({
        'attempts': actorDenied
            ? []
            : [
                {
                  'attempt_id': 70,
                  'test_id': 3,
                  'attempt_number': 3,
                  'title': _title,
                  'status': 'completed',
                  'finished': true,
                  'result_available': true,
                  'summary': _summary,
                },
              ],
      });
    if (actorDenied) return failure(404, 'RESOURCE_NOT_FOUND');
    if (path == '/3') return ok({'test': testData(active: active)});
    if (path == '/3/start') {
      final data = object(jsonDecode(bytes!));
      expectSync(data, {
        'intent': active ? 'resume' : 'start',
        'language': 'en',
        'expected_attempts_used': active ? 3 : 2,
      });
      active = true;
      if (loseStartReply) return failure(503, 'MUTATION_OUTCOME_UNKNOWN');
      return ok(state());
    }
    if (path == '/attempts/70') {
      await stateReadGate?.future;
      if (failedStateReads > 0) {
        failedStateReads--;
        return failure(503, 'DEPENDENCY_UNAVAILABLE');
      }
      return ok(state());
    }
    if (path.endsWith('/save')) {
      await saveGate?.future;
      if (saveError == 'MTP_WRITE_DISABLED') {
        return failure(403, 'MTP_WRITE_DISABLED');
      }
      final data = object(jsonDecode(bytes!));
      final number = data['sequence']! as int;
      if (ledger.containsKey(number)) {
        return ledger[number] == bytes
            ? ok({'attempt_id': 70, 'sequence': number, 'replayed': true})
            : failure(409, 'SAVE_CONFLICT');
      }
      if (number != sequence) return failure(409, 'SAVE_SEQUENCE_CHANGED');
      if (saveError != 'SAVE_CONFLICT' &&
          saveError != 'SAVE_SEQUENCE_CHANGED') {
        ledger[number] = bytes;
        sequence++;
        current = data['current_question_id']! as int;
        for (final raw in data['items']! as List) {
          final item = object(raw);
          responses['${item['test_question_id']}'] = {
            'selected': item['selected'] ?? [],
            'text': item['text'] ?? '',
            'visited': 1,
            'marked': item['marked'] == true ? 1 : 0,
            'time': item['time_delta'] ?? 0,
          };
        }
      }
      if (saveError case final error?) {
        saveError = null;
        return failure(error.endsWith('UNKNOWN') ? 503 : 409, error);
      }
      return ok({'attempt_id': 70, 'sequence': number, 'replayed': false});
    }
    if (path.endsWith('/next-section') || path.endsWith('/submit')) {
      expectSync(jsonDecode(bytes!), {
        'expected_section_id': section,
        'last_save_sequence': sequence - 1,
      });
      if (path.endsWith('/submit')) {
        ended = true;
        if (ambiguousSubmit) return failure(503, 'MUTATION_OUTCOME_UNKNOWN');
      } else {
        section = 85;
        current = 0;
        responses = {};
        if (ambiguousTransition)
          return failure(503, 'MUTATION_OUTCOME_UNKNOWN');
      }
      return ok(state());
    }
    if (path.endsWith('/result')) {
      if (deniedRelease) return failure(403, 'RESULT_NOT_RELEASED');
      return ok({
        'attempt_id': 70,
        'test_id': 3,
        'status': 'completed',
        ..._summary,
        'sections': [
          {
            'id': 85,
            'name': 'Final section',
            'score': 6,
            'correct': 3,
            'incorrect': 0,
            'attempted': 3,
            'total_questions': 3,
            'questions': [
              {
                ...question(105, 'numerical'),
                'solutions': {'en': 'Released fixture solution'},
                'response': {
                  'selected': <int>[],
                  'text': '42',
                  'correct': true,
                  'marks': 2,
                  'time': 3,
                  'marked': false,
                },
              },
            ],
          },
        ],
      });
    }
    throw StateError('Unexpected mock test route');
  }
}

void main() {
  test(
    'production requests use the canonical origin and server-owned entitlement',
    () async {
      final server = MockServer(production: true);
      addTearDown(server.dispose);
      await server.login();
      final first = server.repository.catalogue();
      final second = server.repository.catalogue();
      expect(
        (await first).where((test) => test.operations).map((test) => test.id),
        [3],
      );
      expect((await second).length, 3);
      expect(server.repository.debugRequestCounts, {'GET ': 1});
      await server.session.signOut();
      await server.login(
        approvedLocalStudents.entries
            .singleWhere((entry) => entry.value == 8991)
            .key,
      );
      expect(await server.repository.catalogue(), isEmpty);
      await expectLater(
        server.repository.overview(3),
        throwsA(isA<MockFailure>()),
      );
      expect(server.calls.where((call) => call.$1 == 'POST'), isEmpty);
    },
  );

  testWidgets(
    'rapid selection and routine navigation use two requests instead of eight',
    (tester) async {
      final baseline = MockServer();
      final candidate = MockServer(dynamicLocalDemo: true);
      addTearDown(baseline.dispose);
      addTearDown(candidate.dispose);
      await baseline.login();
      await candidate.login();
      final old = baseline.flow();
      final flow = candidate.flow();
      addTearDown(old.dispose);
      addTearDown(flow.dispose);
      await old.open(resume: false);
      await flow.open(resume: false);
      baseline.calls.clear();
      candidate.calls.clear();
      for (final selection in [
        [91],
        [91, 88],
        [88],
      ]) {
        await old.save(101, [
          {'test_question_id': 101, 'selected': selection},
        ]);
        flow.queueEdit(101, {'selected': selection});
      }
      await old.save(102, [
        {'test_question_id': 102, 'visited': true},
      ]);
      flow.selectQuestion(102);
      expect(flow.selectedQuestion, 102);
      expect(flow.presentationResponse(101)?.selected, [88]);
      expect(candidate.calls, isEmpty);
      await tester.pump(MockExamination.saveDebounce);
      await flow.settled;
      expect(baseline.calls.map((call) => call.$1), [
        'POST',
        'GET',
        'POST',
        'GET',
        'POST',
        'GET',
        'POST',
        'GET',
      ]);
      expect(candidate.calls.map((call) => call.$1), ['POST', 'GET']);
      expect(candidate.ledger.keys, [1]);
      expect(flow.state?.responses[101]?.selected, [88]);
      flow.queueEdit(101, {
        'selected': [88],
      });
      flow.selectQuestion(100);
      candidate.elapsed += const Duration(seconds: 20);
      expect(flow.overall, 1780);
      await tester.pump(const Duration(seconds: 2));
      expect(candidate.calls.length, 2);
    },
  );

  testWidgets(
    'new answers survive a delayed save and the transition waits for both sequences',
    (tester) async {
      final server = MockServer(dynamicLocalDemo: true);
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      await flow.open(resume: false);
      final gate = server.saveGate = Completer<void>();
      flow.queueEdit(101, {
        'selected': [91],
      });
      await tester.pump(MockExamination.saveDebounce);
      final first = server.calls.last.$3;
      expect(first, isNotNull);
      flow.queueEdit(101, {
        'selected': [88],
      });
      expect(flow.presentationResponse(101)?.selected, [88]);
      await tester.pump();
      final journal = object(jsonDecode(server.draft.data!));
      expect(object(journal['pending'])['bytes'], first);
      expect(object(object(journal['drafts'])['101'])['selected'], [88]);
      final finish = flow.finish(submit: false);
      final duplicate = flow.finish(submit: false);
      expect(server.section, 41);
      gate.complete();
      await Future.wait([finish, duplicate]);
      expect(server.ledger.keys, [1, 2]);
      expect(server.ledger[1], first);
      expect(server.section, 85);
      expect(
        server.calls.where((call) => call.$2.endsWith('/next-section')).length,
        1,
      );
      flow.dispose();
    },
  );

  testWidgets(
    'production autosave keeps the numerical editor mounted through POST and GET',
    (tester) async {
      final server = MockServer(production: true)..section = 85;
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      addTearDown(flow.dispose);
      await flow.open(resume: false);
      flow.selectQuestion(105);

      await tester.pumpWidget(MaterialApp(home: MockExamPage(flow: flow)));
      await tester.pump();
      final field = find.byType(TextField);
      await tester.ensureVisible(field);
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.enterText(field, '42');
      await tester.pump();
      final editor = find.byType(EditableText);
      final editorState = tester.state<EditableTextState>(editor);
      final controller = tester.widget<EditableText>(editor).controller;
      controller.selection = const TextSelection.collapsed(offset: 1);
      await tester.pump();
      final scroll = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      final initialScroll = scroll.position.pixels;
      final questionTop = tester.getTopLeft(field);

      void expectStableEditor() {
        expect(find.byType(EditableText), findsOneWidget);
        expect(tester.state<EditableTextState>(editor), same(editorState));
        expect(tester.widget<EditableText>(editor).focusNode.hasFocus, isTrue);
        expect(tester.getTopLeft(field), questionTop);
        expect(scroll.position.pixels, initialScroll);
        expect(flow.selectedQuestion, 105);
        expect(flow.editing, isTrue);
        expect(find.text('Check status').hitTestable(), findsNothing);
      }

      final post = server.saveGate = Completer<void>();
      final get = server.stateReadGate = Completer<void>();
      final editingAtStart = <bool>[];
      flow.addListener(() {
        if (flow.syncingAnswers) editingAtStart.add(flow.editing);
      });

      await tester.pump(MockExamination.saveDebounce);
      expect(flow.syncingAnswers, isTrue);
      expect(server.calls.last.$2, '/attempts/70/save');
      final firstBody = server.calls.last.$3;
      expectStableEditor();
      expect(controller.selection.baseOffset, 1);

      post.complete();
      await tester.pump();
      expect(server.calls.last.$2, '/attempts/70');
      expect(flow.hasVerifiedState, isFalse);
      // A session notification is a real source of intermediate rebuilds.
      server.session.recheckClockExpiry();
      server.elapsed = const Duration(seconds: 4);
      await tester.pump(const Duration(seconds: 1));
      expectStableEditor();
      expect(flow.overall, 896);
      expect(flow.section, 896);
      expect(controller.selection.baseOffset, 1);

      // Edit while the authoritative GET is delayed; the assigned bytes
      // cannot be changed by the newer local draft.
      await tester.enterText(field, '43');
      await tester.pump();
      expect(flow.presentationResponse(105)?.text, '43');
      expect(
        object(object(jsonDecode(server.draft.data!))['pending'])['bytes'],
        firstBody,
      );
      expectStableEditor();
      get.complete();
      await tester.pump();
      await flow.settled;
      await tester.pump();
      expectStableEditor();
      expect(controller.text, '43');
      expect(editingAtStart, isNotEmpty);
      expect(editingAtStart, everyElement(isTrue));
      expect(flow.debugSyncCounts['background_started'], 1);
      expect(server.ledger[1], firstBody);
      expect(server.ledger.keys, [1]);
      expect(flow.presentationResponse(105)?.text, '43');

      await flow.finish(submit: true);
      await tester.pump();
      expect(server.ledger.keys, [1, 2]);
      final secondItems =
          object(jsonDecode(server.ledger[2]!))['items'] as List<Object?>;
      expect(object(secondItems.single)['text'], '43');
      expect(server.ended, isTrue);
      expect(
        server.calls.where((call) => call.$2.endsWith('/submit')),
        hasLength(1),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'production autosave retains its exact journal when the follow-up read fails',
    (tester) async {
      final server = MockServer(production: true)..failedStateReads = 2;
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      await flow.open(resume: false);
      flow.queueEdit(100, {
        'selected': [91],
      });
      await tester.pump(MockExamination.saveDebounce);
      await flow.settled;
      expect(flow.syncingAnswers, isFalse);
      expect(flow.editing, isFalse);
      expect(flow.canPresentActiveState, isFalse);
      expect(flow.awaitingReconciliation, isTrue);
      final exact = server.ledger[1];
      expect(
        object(object(jsonDecode(server.draft.data!))['pending'])['bytes'],
        exact,
      );
      await tester.pump(const Duration(seconds: 2));
      expect(
        server.calls.where((call) => call.$2.endsWith('/save')),
        hasLength(1),
      );
      flow.dispose();
      final restored = server.flow();
      addTearDown(restored.dispose);
      await restored.open(resume: true);
      expect(restored.awaitingReconciliation, isTrue);
      expect(
        server.calls.where((call) => call.$2.endsWith('/save')),
        hasLength(1),
      );
      await restored.refresh();
      expect(restored.awaitingReconciliation, isFalse);
      expect(server.ledger.keys, [1]);
      expect(
        server.calls
            .where((call) => call.$2.endsWith('/save'))
            .map((call) => call.$3),
        [exact, exact],
      );
    },
  );

  testWidgets(
    'production autosave preserves navigation and palette across a stale save sample',
    (tester) async {
      final server = MockServer(production: true);
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      addTearDown(flow.dispose);
      await flow.open(resume: false);
      await tester.pumpWidget(MaterialApp(home: MockExamPage(flow: flow)));
      final get = server.stateReadGate = Completer<void>();
      flow.queueEdit(100, {
        'selected': [91],
      });
      await tester.pump(MockExamination.saveDebounce);
      expect(server.calls.last.$2, '/attempts/70');
      final paletteTwo = find.widgetWithText(OutlinedButton, '2');
      await tester.ensureVisible(paletteTwo);
      await tester.pump();
      await tester.tap(paletteTwo);
      await tester.pump();
      expect(flow.selectedQuestion, 101);
      final option = find.widgetWithText(CheckboxListTile, 'Option 88');
      await tester.ensureVisible(option);
      await tester.pump();
      await tester.tap(option);
      await tester.pump();
      expect(flow.presentationResponse(101)?.selected, [88]);
      expect(tester.widget<CheckboxListTile>(option).value, isTrue);

      get.complete();
      await tester.pump();
      await flow.settled;
      await tester.pump();
      expect(flow.state?.currentQuestion, 100);
      expect(flow.selectedQuestion, 101);
      expect(tester.widget<CheckboxListTile>(option).value, isTrue);
      final currentPalette = tester.widget<OutlinedButton>(paletteTwo);
      expect(currentPalette.onPressed, isNotNull);
      expect(
        currentPalette.style?.backgroundColor?.resolve(<WidgetState>{}),
        Theme.of(tester.element(paletteTwo)).colorScheme.secondaryContainer,
      );

      await flow.finish(submit: false);
      await tester.pump();
      expect(server.ledger.keys, [1, 2]);
      expect(server.section, 85);
      expect(
        server.calls.where((call) => call.$2.endsWith('/next-section')),
        hasLength(1),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'production autosave cannot restore content after account revocation',
    (tester) async {
      final server = MockServer(production: true);
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      addTearDown(flow.dispose);
      await flow.open(resume: false);
      await tester.pumpWidget(MaterialApp(home: MockExamPage(flow: flow)));
      final get = server.stateReadGate = Completer<void>();
      flow.queueEdit(100, {
        'selected': [91],
      });
      await tester.pump(MockExamination.saveDebounce);
      expect(flow.syncingAnswers, isTrue);
      expect(server.calls.last.$2, '/attempts/70');
      await server.session.signOut();
      await tester.pump();
      expect(flow.authorized, isFalse);
      expect(flow.editing, isFalse);
      expect(find.byType(RadioListTile<int>), findsNothing);
      final journal = server.draft.data;
      get.complete();
      await tester.pump();
      await flow.settled;
      await tester.pump();
      expect(flow.state, isNull);
      expect(flow.result, isNull);
      expect(server.draft.data, journal);
      expect(find.byType(RadioListTile<int>), findsNothing);
      expect(
        server.calls.where((call) => call.$2.endsWith('/save')),
        hasLength(1),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'dynamic demo keeps ambiguous saves until explicit reconciliation',
    () async {
      final server = MockServer(dynamicLocalDemo: true)
        ..saveError = 'SAVE_OUTCOME_UNKNOWN';
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      addTearDown(flow.dispose);
      await flow.open(resume: false);
      await flow.save(100, [
        {
          'test_question_id': 100,
          'selected': [91],
        },
      ]);
      final pending = object(object(jsonDecode(server.draft.data!))['pending']);
      final exact = pending['bytes'];
      server.saveError = null;
      await flow.refresh(allowSaveReplay: false);
      expect(flow.awaitingReconciliation, isTrue);
      expect(
        server.calls.where((call) => call.$2.endsWith('/save')),
        hasLength(1),
      );
      await flow.refresh();
      expect(flow.awaitingReconciliation, isFalse);
      expect(
        server.calls
            .where((call) => call.$2.endsWith('/save'))
            .map((call) => call.$3),
        [exact, exact],
      );
    },
  );
  test('MTP lab routing accepts only the five canonical auth requests', () {
    bool tagged(
      String method,
      String route, {
      bool bearer = false,
      bool body = false,
      String? query,
    }) => isLocalMtpAuthRoute((
      method: method,
      path: '/wp-json/jmc-mobile/v1$route',
      bearer: bearer,
      body: body,
      query: query,
    ));
    expect(tagged('GET', '/auth/login/options'), isTrue);
    expect(tagged('POST', '/auth/login', body: true), isTrue);
    expect(tagged('GET', '/auth/me', bearer: true), isTrue);
    expect(tagged('POST', '/auth/refresh', body: true), isTrue);
    expect(tagged('POST', '/auth/logout', bearer: true), isTrue);
    expect(tagged('GET', '/auth/me'), isFalse);
    expect(tagged('GET', '/auth/login/options', query: ''), isFalse);
    expect(tagged('POST', '/auth/logout-all', bearer: true), isFalse);
    expect(tagged('GET', '/courses/11/curriculum/full', bearer: true), isFalse);
    expect(tagged('GET', '/mock-tests', bearer: true), isFalse);
  });

  testWidgets(
    'local MTP realm restores, rotates and removes its own token slot',
    (tester) async {
      const channel = MethodChannel('jmc/secure_session');
      final stored = <String, String>{};
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        final args = Map<String, Object?>.from(call.arguments as Map);
        final key = '${args['environment']}|${args['origin']}';
        if (call.method == 'read') return stored[key];
        if (call.method == 'write') stored[key] = args['payload'] as String;
        if (call.method == 'remove') stored.remove(key);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final origin = Uri.https('jmc-dev.local');
      const academic = AndroidSecureSessionStorage(
        SecureSessionEnvironment.controlledLocal,
      );
      const mtp = AndroidSecureSessionStorage(
        SecureSessionEnvironment.localMtp,
      );
      final expiry = DateTime.utc(2030);
      final first = SessionPair(
        accessToken: 'a' * 64,
        refreshToken: 'b' * 64,
        tokenType: SessionTokenType.bearer,
        expiresIn: 900,
        sessionExpiresAt: expiry,
        user: const AccountIdentity(id: 101, displayName: 'Fixture'),
      );
      await academic.write(origin, first, expiry);
      expect(await mtp.read(origin), isNull);
      await mtp.write(origin, first, expiry);
      await mtp.writeRefreshPending(origin, (
        session: first,
        accessExpiresAt: expiry,
      ));
      expect((await mtp.readRefreshState(origin)).refreshPending, isTrue);
      expect((await academic.readRefreshState(origin)).refreshPending, isFalse);
      final rotated = SessionPair(
        accessToken: 'c' * 64,
        refreshToken: 'd' * 64,
        tokenType: SessionTokenType.bearer,
        expiresIn: 900,
        sessionExpiresAt: expiry,
        user: first.user,
      );
      await mtp.write(origin, rotated, expiry);
      final restored = await mtp.readRefreshState(origin);
      expect(restored.refreshPending, isFalse);
      expect(restored.stored?.session.accessToken, rotated.accessToken);
      expect(restored.stored?.session.refreshToken, rotated.refreshToken);
      await mtp.remove(origin);
      expect(await mtp.read(origin), isNull);
      expect(
        (await academic.read(origin))?.session.accessToken,
        first.accessToken,
      );
    },
  );

  test(
    'overall state exposes all questions and terminal state may omit them',
    () {
      final server = MockServer();
      addTearDown(server.dispose);
      final full = MockAttempt(
        server.state()
          ..remove('section_remaining')
          ..['next_section_enabled'] = false
          ..['sections'] = [
            ...rows(server.state(), 'sections', (data) => data),
            {
              'id': 85,
              'name': 'Final section',
              'questions': [question(103, 'numerical')],
            },
          ],
      );
      expect(full.questions.map((question) => question.id), [
        100,
        101,
        102,
        103,
      ]);
      expect(full.sectionRemaining, isNull);
      final terminal = MockAttempt(
        (server..ended = true).state()
          ..remove('sections')
          ..remove('responses'),
      );
      expect(terminal.finished, isTrue);
      expect(terminal.questions, isEmpty);
      expect(terminal.responses, isEmpty);
    },
  );
  test(
    'lost start reply recovers the owned attempt without another start',
    () async {
      final server = MockServer()..loseStartReply = true;
      addTearDown(server.dispose);
      await server.login();
      final first = server.flow();
      await first.open(resume: false);
      expect(first.awaitingReconciliation, isTrue);
      expect(
        object(jsonDecode(server.draft.data!))['begin_bytes'],
        server.calls.last.$3,
      );
      first.dispose();
      final reopened = server.flow();
      addTearDown(reopened.dispose);
      await reopened.open(resume: true);
      expect(reopened.state?.id, 70);
      expect(reopened.awaitingReconciliation, isFalse);
      expect(server.calls.where((call) => call.$1 == 'POST'), hasLength(1));
    },
  );

  test(
    'an acknowledged save retains its bytes until the next sequence is verified',
    () async {
      final server = MockServer();
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      addTearDown(flow.dispose);
      await flow.open(resume: false);
      server.failedStateReads = 2;
      await flow.save(100, [
        {
          'test_question_id': 100,
          'selected': [91],
        },
      ]);
      expect(flow.editing, isFalse);
      expect(flow.awaitingReconciliation, isTrue);
      final exact = server.ledger[1];
      expect(
        object(object(jsonDecode(server.draft.data!))['pending'])['bytes'],
        exact,
      );
      await flow.refresh();
      expect(flow.acknowledgedSaveSequence, 1);
      expect(flow.state?.nextSequence, 2);
      expect(
        server.calls
            .where((call) => call.$2.endsWith('/save'))
            .map((call) => call.$3),
        [exact, exact],
      );
    },
  );

  test(
    'variable section timing follows the server and preserves the overall cap',
    () async {
      final server = MockServer()..clockSample = (total: 720, section: 120);
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      addTearDown(flow.dispose);
      await flow.open(resume: false);
      expect((flow.overall, flow.section), (720, 120));
      server.elapsed = const Duration(seconds: 30);
      server.clockSample = (total: 600, section: 240);
      await flow.finish(submit: false);
      expect((flow.overall, flow.section), (600, 240));
      server.elapsed = const Duration(seconds: 40);
      await flow.refresh();
      expect((flow.overall, flow.section), (590, 230));
    },
  );

  test(
    '0.6.1 write denial preserves the session and suppresses mutation replay',
    () async {
      final server = MockServer()..saveError = 'MTP_WRITE_DISABLED';
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      addTearDown(flow.dispose);
      await flow.open(resume: false);
      await flow.save(100, [
        {
          'test_question_id': 100,
          'selected': [91],
        },
      ]);
      expect(flow.authorized, isTrue);
      expect(flow.issue, 'MTP_WRITE_DISABLED');
      final journal = server.draft.data;
      await flow.refresh();
      await flow.finish(submit: false);
      expect(flow.awaitingReconciliation, isTrue);
      expect(server.draft.data, journal);
      expect(
        server.calls.where((call) => call.$2.endsWith('/save')),
        hasLength(1),
      );
      expect(
        server.calls.where((call) => call.$2.endsWith('/next-section')),
        isEmpty,
      );
      expect(server.ledger, isEmpty);
    },
  );
  test(
    'effective server capabilities close each write path without hiding reads',
    () async {
      final server = MockServer()
        ..saveAllowed = false
        ..transitionAllowed = false;
      addTearDown(server.dispose);
      await server.login();
      final repository = server.repository;
      final noStart = MockTest(
        testData()..remove('mobile_attempt_operations_enabled'),
      );
      expect(noStart.operations, isFalse);
      final denied = throwsA(
        isA<MockFailure>().having(
          (failure) => failure.code,
          'code',
          'ACCESS_DENIED',
        ),
      );
      expect(
        () => repository.begin(noStart, resume: false, language: 'en'),
        denied,
      );
      final attempt = await repository.attempt(70);
      expect(attempt.saveEnabled, isFalse);
      expect(attempt.nextEnabled, isFalse);
      await expectLater(repository.save(70, '{}', 1), denied);
      await expectLater(
        repository.finish(70, submit: false, exactBody: '{}'),
        denied,
      );
      server.section = 85;
      server.submitAllowed = false;
      expect((await repository.attempt(70)).submitEnabled, isFalse);
      await expectLater(
        repository.finish(70, submit: true, exactBody: '{}'),
        denied,
      );
      expect(
        MockAttempt(server.state()..remove('save_enabled')).saveEnabled,
        isFalse,
      );
      expect(server.calls.where((call) => call.$1 == 'POST'), isEmpty);
    },
  );

  test(
    'reconciliation retains exact pending bytes while server autosave is disabled',
    () async {
      final server = MockServer()..saveError = 'SAVE_OUTCOME_UNKNOWN';
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      addTearDown(flow.dispose);
      await flow.open(resume: false);
      await flow.save(100, [
        {
          'test_question_id': 100,
          'selected': [91],
        },
      ]);
      final pending = object(jsonDecode(server.draft.data!))['pending'];
      server.saveAllowed = false;
      await flow.refresh();
      expect(flow.editing, isFalse);
      expect(flow.awaitingReconciliation, isTrue);
      expect(flow.issue, 'WRITE_CAPABILITY_UNAVAILABLE');
      expect(object(jsonDecode(server.draft.data!))['pending'], pending);
      final saves = server.calls.where((call) => call.$2.endsWith('/save'));
      expect(saves, hasLength(1));
      server.saveAllowed = true;
      await flow.refresh();
      expect(saves.map((call) => call.$3), [
        server.ledger[1],
        server.ledger[1],
      ]);
      expect(flow.awaitingReconciliation, isFalse);
    },
  );

  test(
    'writable LocalWP routes and dispatch are limited to the approved Test 4 scope',
    () async {
      final server = MockServer();
      addTearDown(server.dispose);
      await server.login();
      final calls = <(String, String, String?)>[];
      final repository = MockTestRepository(
        server.session,
        (method, uri, bearer, bytes) async {
          calls.add((method, uri.path, bytes));
          if (uri.path.endsWith('/save')) {
            return ok({'attempt_id': 70, 'sequence': 1, 'replayed': true});
          }
          final id = uri.path.endsWith('/71') ? 71 : 70;
          return ok({
            ...server.state(),
            'attempt_id': id,
            'test_id': id == 70 ? 4 : 3,
          });
        },
        mutationsEnabled: true,
        writeScope: localMockWriteScope,
      );
      addTearDown(repository.dispose);
      const blocked = 'ACCESS_DENIED';
      final denied = throwsA(
        isA<MockFailure>().having((failure) => failure.code, 'code', blocked),
      );
      const bytes =
          '{ "sequence": 1, "section_id": 41, "current_question_id": 100, "items": [] }';
      expect(repository.canWriteTest(3), isFalse);
      expect(repository.canWriteTest(4), isTrue);
      await expectLater(repository.save(70, bytes, 1), denied);
      await repository.attempt(71);
      await expectLater(repository.save(71, bytes, 1), denied);
      final test = MockTest({
        ...testData(id: 4),
        'attempts_used': 0,
        'attempts_remaining': 3,
        'mobile_attempt_operations_enabled': true,
      });
      await repository.begin(test, resume: false, language: 'en');
      expect((await repository.save(70, bytes, 1)).replayed, isTrue);
      expect(calls.last.$3, bytes);
      expect(
        jsonDecode(
          calls.where((call) => call.$2.endsWith('/4/start')).single.$3!,
        ),
        {'intent': 'start', 'language': 'en', 'expected_attempts_used': 0},
      );
      await server.login('jmc_mtp_lab_denied_20261215');
      final count = calls.length;
      expect(repository.canWriteTest(4), isFalse);
      await expectLater(repository.save(70, bytes, 1), denied);
      expect(
        () => repository.begin(test, resume: false, language: 'en'),
        denied,
      );
      expect(calls, hasLength(count));

      bool allowed(String path, {String? query, bool bearer = true}) =>
          mockTestWriteRoute((
            path: '$_root$path',
            method: 'POST',
            query: query,
            bearer: bearer,
            body: true,
          ));
      for (final operation in ['save', 'next-section', 'submit']) {
        expect(allowed('/attempts/70/$operation'), isTrue);
      }
      expect(allowed('/4/start'), isTrue);
      expect(allowed('/3/start'), isFalse);
      expect(allowed('/attempts/070/save'), isFalse);
      expect(allowed('/attempts/70/result'), isFalse);
      expect(allowed('/4/start', query: ''), isFalse);
      expect(allowed('/4/start', bearer: false), isFalse);
    },
  );

  test('exact JSON HTTP writes preserve original UTF-8 bytes', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    const original = '{ "text": "à¤ªà¤°à¥€à¤•à¥à¤·à¤¾", "sequence":1 }\n';
    final bytes = utf8.encode(original);
    final request = server.first;
    final response = HttpOverrides.runWithHttpOverrides(
      () => const JsonClient().postExactJsonResponse(
        Uri.http('127.0.0.1:${server.port}', '/fixture'),
        bytes: bytes,
        bearer: 'a' * 64,
      ),
      _LoopbackHttpOverrides(),
    );
    final received = await request;
    try {
      expect(received.method, 'POST');
      expect(received.headers.contentType?.mimeType, 'application/json');
      expect(received.contentLength, bytes.length);
      expect(await received.expand((chunk) => chunk).toList(), bytes);
      received.response.write('{"ok":true}');
    } finally {
      await received.response.close();
    }
    expect((await response).status, 200);
  });

  test(
    'resume uses the server attempt count without issuing a start intent',
    () async {
      final server = MockServer()
        ..active = true
        ..current = 102;
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      addTearDown(flow.dispose);
      await flow.open(resume: true);
      expect(flow.selectedQuestion, 102);
      final calls = server.calls.where((call) => call.$1 == 'POST').toList();
      expect(calls, hasLength(1));
      expect(jsonDecode(calls.single.$3!), {
        'intent': 'resume',
        'language': 'en',
        'expected_attempts_used': 3,
      });
    },
  );

  test(
    'a conflicting sequence never overwrites the existing ledger payload',
    () async {
      final server = MockServer();
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      addTearDown(flow.dispose);
      await flow.open(resume: false);
      const other =
          '{"sequence":1,"section_id":41,"current_question_id":100,"items":[]}';
      server.ledger[1] = other;
      server.sequence = 2;
      await flow.save(100, [
        {
          'test_question_id': 100,
          'selected': [87],
        },
      ]);
      expect(flow.issue, 'SAVE_CONFLICT');
      await flow.refresh();
      expect(flow.issue, 'SAVE_CONFLICT');
      expect(flow.awaitingReconciliation, true);
      expect(server.ledger[1], other);
      final sent = server.calls
          .where((call) => call.$2.endsWith('/save'))
          .map((call) => call.$3)
          .toList();
      expect(sent, hasLength(2));
      expect(sent.first, sent.last);
    },
  );
  test('catalogue, overview, history and released or denied results', () async {
    final server = MockServer();
    addTearDown(server.dispose);
    await server.login();
    final catalogue = await server.repository.catalogue();
    expect(catalogue.map((test) => test.operations), [false, false, true]);
    expect((await server.repository.overview(3)).used, 2);
    expect((await server.repository.history()).single.id, 70);
    final result = await server.repository.result(70);
    expect(result.summary.percent, closeTo(79.1667, 0.001));
    expect(result.sections.single.questions.single.solutions, isNotNull);
    server.deniedRelease = true;
    await expectLater(
      server.repository.result(70),
      throwsA(
        isA<MockFailure>().having(
          (error) => error.code,
          'code',
          'RESULT_NOT_RELEASED',
        ),
      ),
    );
    await server.login('jmc_mtp_lab_denied_20261215');
    expect(await server.repository.catalogue(), isEmpty);
    expect(await server.repository.history(), isEmpty);
    await expectLater(
      server.repository.overview(3),
      throwsA(isA<MockFailure>()),
    );
    final readOnly = MockTestRepository(server.session, server.request);
    addTearDown(readOnly.dispose);
    await expectLater(
      readOnly.begin(MockTest(testData()), resume: false, language: 'en'),
      throwsA(isA<MockFailure>()),
    );
    expect(server.calls.where((call) => call.$1 == 'POST'), isEmpty);
  });

  test('six stable answer encodings and exact save schema', () {
    final values = [
      {
        'selected': [87],
      },
      {
        'selected': [88, 91],
      },
      {
        'selected': [91],
      },
      {'text': '{"91":"word-2"}'},
      {'text': '[88,91,87]'},
      {'text': '-4.2'},
    ];
    for (final (i, kind) in kinds.indexed) {
      final section = MockSection({
        'id': 85,
        'name': 'Fixture',
        'questions': [question(100 + i, kind)],
      });
      final item = {
        'test_question_id': 100 + i,
        ...values[i],
        'visited': true,
        'time_delta': 3,
      };
      final body = MockExamination.buildSave(section, 7, 100 + i, [item]);
      expect(jsonDecode(body), {
        'sequence': 7,
        'section_id': 85,
        'current_question_id': 100 + i,
        'items': [item],
      });
    }
    expect(
      MockQuestion(question(1, 'sequence')).accepts({'text': '[91]'}),
      false,
    );
    expect(
      MockQuestion(
        question(1, 'match_following'),
      ).accepts({'text': '{"91":"word-2","87":"word-2"}'}),
      false,
    );
    expect(
      MockQuestion(question(1, 'numerical')).accepts({'text': 'Infinity'}),
      false,
    );
    expect(
      MockQuestion(question(1, 'mcq')).accepts({
        'selected': [91],
        'text': '',
      }),
      false,
    );
  });

  test(
    'exact bytes survive restart and a replay advances the save sequence once',
    () async {
      final server = MockServer()..saveError = 'SAVE_OUTCOME_UNKNOWN';
      addTearDown(server.dispose);
      await server.login();
      final first = server.flow();
      await first.open(resume: false);
      await first.save(101, [
        {
          'test_question_id': 101,
          'selected': [91, 88],
          'time_delta': 3,
        },
      ]);
      expect(first.awaitingReconciliation, true);
      final exact = server.ledger[1];
      expect(object(jsonDecode(server.draft.data!))['pending'], isNotNull);
      first.dispose();
      final second = server.flow();
      addTearDown(second.dispose);
      await second.open(resume: true);
      expect(second.awaitingReconciliation, false);
      expect(second.state!.nextSequence, 2);
      expect(second.state!.responses[101]!.seconds, 3);
      expect(
        server.calls
            .where((call) => call.$2.endsWith('/save'))
            .map((call) => call.$3),
        [exact, exact],
      );
      await server.session.signOut();
      expect(second.authorized, false);
      expect(server.draft.data, isNull);
    },
  );

  test(
    'sequence conflict retains pending bytes and transition and submit reconcile through GET',
    () async {
      final server = MockServer()
        ..saveError = 'SAVE_SEQUENCE_CHANGED'
        ..ambiguousTransition = true
        ..ambiguousSubmit = true;
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      addTearDown(flow.dispose);
      await flow.open(resume: false);
      await flow.save(100, [
        {
          'test_question_id': 100,
          'selected': [91],
        },
      ]);
      await flow.finish(submit: false);
      expect(server.section, 41);
      await flow.refresh();
      expect(flow.state!.nextSequence, 2);
      await flow.finish(submit: false);
      expect(flow.awaitingReconciliation, true);
      await flow.refresh();
      expect(flow.state!.sectionId, 85);
      expect(flow.awaitingReconciliation, false);
      await flow.finish(submit: true);
      await flow.refresh();
      expect(flow.state!.finished, true);
      expect(flow.result!.summary.score, 9.5);
      expect(
        server.calls.where((call) => call.$2.endsWith('/submit')).length,
        1,
      );
      expect(
        server.calls.where((call) => call.$2.endsWith('/next-section')).length,
        1,
      );
    },
  );

  test(
    'countdown anchors to elapsed time and expires without fresh writes',
    () async {
      final server = MockServer();
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      addTearDown(flow.dispose);
      await flow.open(resume: false);
      server.elapsed = const Duration(seconds: 100);
      await flow.refresh();
      expect(flow.overall, 1700);
      expect(flow.section, 800);
      server.elapsed = const Duration(seconds: 900);
      await flow.save(100, [
        {
          'test_question_id': 100,
          'selected': [91],
        },
      ]);
      expect(server.ledger, isEmpty);
      server.expired = true;
      await flow.refresh(reconcileExpiry: false);
      expect(flow.state!.refreshRequired, true);
      expect(flow.state!.sections, isEmpty);
      server.expired = false;
      server.section = 85;
      await flow.refresh();
      expect(flow.section, 900);
      expect(flow.overall, 900);
    },
  );

  test(
    'numerical draft survives controller restart and blocks navigation and finish',
    () async {
      final server = MockServer()..section = 85;
      addTearDown(server.dispose);
      await server.login();
      final first = server.flow();
      await first.open(resume: false);
      first.stageNumerical(105, '-');
      await first.save(104, [
        {'test_question_id': 104, 'visited': true},
      ]);
      await first.finish(submit: true);
      expect(server.ledger, isEmpty);
      expect(server.ended, false);
      first.dispose();

      final restored = server.flow();
      addTearDown(restored.dispose);
      await restored.open(resume: true);
      expect(restored.numericalDraft(105), '-');
      restored.stageNumerical(105, '42');
      await restored.save(105, [
        {'test_question_id': 105, 'text': '42'},
      ]);
      expect(restored.numericalDraft(105), isNull);
      expect(restored.acknowledgedSaveSequence, 1);
      expect(restored.state!.responses[105]!.text, '42');
    },
  );

  testWidgets(
    'narrow Hindi examination keeps both timers and controls usable',
    (tester) async {
      final server = MockServer()
        ..activeLanguage = 'hi'
        ..section = 85;
      addTearDown(server.dispose);
      await server.login();
      final flow = server.flow();
      addTearDown(flow.dispose);
      await flow.open(resume: false);
      await tester.binding.setSurfaceSize(const Size(320, 650));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: MockExamPage(flow: flow),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Overall time'), findsOneWidget);
      expect(find.text('Section time'), findsOneWidget);
      expect(
        find.textContaining('à¤¯à¤¹ à¤²à¤‚à¤¬à¤¾ à¤ªà¥à¤°à¤¶à¥à¤¨'),
        findsOneWidget,
      );
      final questionThree = find.widgetWithText(OutlinedButton, '3');
      await tester.drag(find.byType(ListView), const Offset(0, -1500));
      await tester.pumpAndSettle();
      await tester.tap(questionThree);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'capture catalogue, overview, history, exam, transition and results',
    (tester) async {
      final server = MockServer();
      addTearDown(server.dispose);
      await server.login();
      await tester.binding.setSurfaceSize(const Size(420, 850));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final theme = await refinementTheme(tester);
      if (captureUiRefinements)
        Directory('build/ui-refinement').createSync(recursive: true);
      Future<void> show(Widget page) async {
        await tester.pumpWidget(
          refinementCapture(
            MaterialApp(
              theme: theme,
              debugShowCheckedModeBanner: false,
              home: page,
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await show(
        Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [MockTestCatalogue(repository: server.repository)],
          ),
        ),
      );
      await captureRefinement(tester, 'mtp-catalogue-fixture');
      await tester.tap(find.text(_title));
      await tester.pumpAndSettle();
      await captureRefinement(tester, 'mtp-overview-fixture');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Attempt history'));
      await tester.pumpAndSettle();
      await captureRefinement(tester, 'mtp-history-fixture');
      await tester.tap(find.text(_title));
      await tester.pumpAndSettle();
      await captureRefinement(tester, 'mtp-results-fixture');
      await tester.pumpWidget(const SizedBox.shrink());
      final flow = server.flow();
      await flow.open(resume: false);
      await show(MockExamPage(flow: flow));
      expect(find.byType(RadioListTile<int>), findsNWidgets(3));
      final timerTop = tester.getTopLeft(find.text('Overall time'));
      await tester.tap(find.widgetWithText(OutlinedButton, 'Next'));
      await tester.pumpAndSettle();
      expect(find.byType(CheckboxListTile), findsNWidgets(3));
      expect(tester.getTopLeft(find.text('Overall time')), timerTop);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Next'));
      await tester.pumpAndSettle();
      expect(find.byType(RadioListTile<int>), findsNWidgets(3));
      await captureRefinement(tester, 'mtp-examination-fixture');
      await tester.ensureVisible(find.text('Next section'));
      await tester.tap(find.text('Next section'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('0 answered and 3 unanswered'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Unused section time may be lost'),
        findsOneWidget,
      );
      await captureRefinement(tester, 'mtp-transition-fixture');
      await tester.tap(find.widgetWithText(FilledButton, 'Next section').last);
      await tester.pumpAndSettle();
      expect(find.text('Fixture match_following'), findsOneWidget);
      await captureRefinement(tester, 'mtp-matching-fixture');
      await tester.ensureVisible(find.widgetWithText(OutlinedButton, '3'));
      await tester.tap(find.widgetWithText(OutlinedButton, '3'));
      await tester.pumpAndSettle();
      await captureRefinement(tester, 'mtp-numerical-fixture');
      await tester.enterText(find.byType(TextField), '42');
      await tester.pump();
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Previous'),
            )
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Submit examination'),
            )
            .onPressed,
        isNotNull,
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(flow.state!.responses[105]?.text, '42');
      expect(find.text('Autosave acknowledged'), findsOneWidget);
      await tester.ensureVisible(find.text('Submit examination'));
      await tester.tap(find.text('Submit examination'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('1 answered and 2 unanswered'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Counts from earlier sections are unavailable'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      flow.dispose();
    },
  );
}

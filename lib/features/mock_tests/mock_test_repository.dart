import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';

import '../../shared/debug_local_https_transport.dart';
import '../../shared/json_client.dart';
import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_session/fixture_session_controller.dart';
import 'mock_test_models.dart';

const mockTestStudents = {8990, 8991};
const localMockWriteScope = (student: 8990, test: 4);
typedef MockTransport =
    Future<JsonResponse> Function(
      String method,
      Uri uri,
      String bearer,
      String? exactBody,
    );

const _root = '/wp-json/jmc-mobile/v1/mock-tests';
final _testPath = RegExp(r'^/[1-9][0-9]{0,9}$');
final _startPath = RegExp(r'^/[1-9][0-9]{0,9}/start$');
final _attemptPath = RegExp(r'^/attempts/[1-9][0-9]{0,9}(?:/result)?$');
final _attemptWritePath = RegExp(
  r'^/attempts/[1-9][0-9]{0,9}/(?:save|next-section|submit)$',
);

bool mockTestReadRoute(
  DebugLocalRoute route, {
  bool anonymousCatalogue = false,
}) {
  if (route.method != 'GET' ||
      (!route.bearer && !(anonymousCatalogue && route.path == _root)) ||
      route.body ||
      route.query != null ||
      !route.path.startsWith(_root))
    return false;
  final path = route.path.substring(_root.length);
  return path.isEmpty ||
      path == '/history' ||
      _testPath.hasMatch(path) ||
      _attemptPath.hasMatch(path);
}

bool mockTestWriteRoute(
  DebugLocalRoute route, {
  bool dynamicLocalDemo = false,
}) {
  if (route.method != 'POST' ||
      !route.bearer ||
      !route.body ||
      route.query != null ||
      !route.path.startsWith(_root))
    return false;
  final path = route.path.substring(_root.length);
  return (dynamicLocalDemo
          ? _startPath.hasMatch(path)
          : path == '/${localMockWriteScope.test}/start') ||
      _attemptWritePath.hasMatch(path);
}

final class MockFailure implements Exception {
  const MockFailure(this.status, this.code);
  final int status;
  final String code;
}

String mockBeginBody(MockTest test, {required bool resume}) => jsonEncode({
  'intent': resume ? 'resume' : 'start',
  'language': 'en',
  'expected_attempts_used': test.used,
});

final class MockTestRepository {
  MockTestRepository(
    this.session,
    this.transport, {
    this.mutationsEnabled = false,
    this.writeScope,
    this.clearDraft,
    this.clearTestDraft,
    this.dynamicLocalDemo = false,
    this.production = false,
  }) : _actor = session.presentation.identity?.id,
       _scope = session.accountScope {
    session.addListener(_sessionChanged);
  }
  final FixtureSessionController session;
  final MockTransport transport;
  final bool mutationsEnabled;
  final ({int student, int test})? writeScope;
  final Future<void> Function(int student)? clearDraft;
  final Future<void> Function(int student, int test)? clearTestDraft;
  final bool dynamicLocalDemo;
  final bool production;
  bool get serverScoped => dynamicLocalDemo || production;
  String get origin =>
      production ? 'https://jmcstudyhub.com' : 'https://$localCoursesHost';
  final _writableAttempts = <int, MockAttempt>{};
  final _reads = <String, Future<Object?>>{};
  final _mutations = <String>{};
  final _examinations = <(int, int)>{};
  bool claimExamination(int actor, int test) =>
      _examinations.add((actor, test));
  void releaseExamination(int actor, int test) =>
      _examinations.remove((actor, test));
  final _requestCounts = <String, int>{};
  Map<String, int> get debugRequestCounts => Map.unmodifiable(_requestCounts);
  final _openedTests = <int>{};
  int? _actor, _scope;
  bool get available => serverScoped
      ? session.presentation.identity != null
      : mockTestStudents.contains(session.presentation.identity?.id);

  bool canWriteTest(int test) =>
      mutationsEnabled &&
      available &&
      session.authorizationContext != null &&
      (writeScope == null ||
          (writeScope!.test == test &&
              writeScope!.student == session.presentation.identity?.id));

  void _sessionChanged() {
    final previous = _actor;
    if (_scope != session.accountScope) {
      _writableAttempts.clear();
      _reads.clear();
      if (previous != null && !serverScoped) {
        if (mockTestStudents.contains(previous))
          clearDraft?.call(previous).ignore();
        for (final test in _openedTests) {
          clearTestDraft?.call(previous, test).ignore();
        }
      }
      _openedTests.clear();
    }
    _actor = session.presentation.identity?.id;
    _scope = session.accountScope;
  }

  void dispose() => session.removeListener(_sessionChanged);

  Future<List<MockTest>> catalogue() =>
      _send('', (data) => rows(data, 'tests', MockTest.new));
  Future<MockTest> overview(int id) => _send('/${_id(id)}', (data) {
    final test = MockTest(object(data['test']));
    if (test.id != id) throw const FormatException('Wrong test');
    return test;
  });
  Future<List<MockHistory>> history() =>
      _send('/history', (data) => rows(data, 'attempts', MockHistory.new));
  Future<MockAttempt> attempt(int id) => _trackAttempt(
    () => _send('/attempts/${_id(id)}', (data) => _owned(data, id)),
  );
  Future<MockResult> result(int id) =>
      _send('/attempts/${_id(id)}/result', (data) {
        final result = MockResult(data);
        if (result.id != id) throw const FormatException('Wrong result');
        return result;
      });

  Future<MockAttempt> begin(
    MockTest test, {
    required bool resume,
    required String language,
  }) async {
    if (!canWriteTest(test.id) ||
        !test.operations ||
        test.used < 0 ||
        language != 'en' ||
        !test.languages.contains(language) ||
        (resume ? !test.active : test.active || !test.canStart)) {
      throw const MockFailure(403, 'ACCESS_DENIED');
    }
    return _trackAttempt(
      () => _send('/${_id(test.id)}/start', (data) {
        final attempt = MockAttempt(data);
        if (attempt.testId != test.id)
          throw const FormatException('Wrong test');
        return attempt;
      }, body: mockBeginBody(test, resume: resume)),
    );
  }

  Future<MockAttempt> _trackAttempt(Future<MockAttempt> Function() read) async {
    final scope = session.accountScope;
    final attempt = await read();
    if (scope == session.accountScope && canWriteTest(attempt.testId)) {
      _writableAttempts[attempt.id] = attempt;
      _openedTests.add(attempt.testId);
    }
    return attempt;
  }

  Future<MockAck> save(int id, String exactBody, int sequence) => _send(
    '/attempts/${_id(id)}/save',
    (data) {
      final acknowledged = positive(data, 'sequence');
      if (data['attempt_id'] != id || acknowledged != sequence) {
        throw const FormatException('Wrong acknowledgement');
      }
      return (
        attemptId: id,
        sequence: acknowledged,
        replayed: field<bool>(data, 'replayed'),
      );
    },
    body: exactBody,
    attemptAllowsWrite: _writableAttempts[id]?.saveEnabled == true,
  );

  Future<MockAttempt> finish(
    int id, {
    required bool submit,
    required String exactBody,
  }) => _trackAttempt(
    () => _send(
      '/attempts/${_id(id)}/${submit ? 'submit' : 'next-section'}',
      (data) => _owned(data, id),
      body: exactBody,
      attemptAllowsWrite: submit
          ? _writableAttempts[id]?.submitEnabled == true
          : _writableAttempts[id]?.nextEnabled == true,
    ),
  );

  static String transitionBody(int section, int lastSequence) {
    if (lastSequence < 0 || lastSequence > 10000) {
      throw const FormatException('Invalid sequence');
    }
    return jsonEncode({
      'expected_section_id': _id(section),
      'last_save_sequence': lastSequence,
    });
  }

  static MockAttempt _owned(Json data, int id) {
    final attempt = MockAttempt(data);
    if (attempt.id != id) throw const FormatException('Wrong attempt');
    return attempt;
  }

  static int _id(int id) {
    if (id < 1 || id > 2147483647)
      throw const FormatException('Invalid identifier');
    return id;
  }

  Future<T> _send<T>(
    String path,
    T Function(Json) parse, {
    String? body,
    bool attemptAllowsWrite = true,
  }) async {
    final scope = session.accountScope;
    if (body == null) {
      final key = '$scope:$path';
      final existing = _reads[key];
      if (existing != null) return (await existing) as T;
      final read = _request(path, parse);
      _reads[key] = read;
      try {
        return await read;
      } finally {
        if (identical(_reads[key], read)) _reads.remove(key);
      }
    }
    final key = '$scope:${path.substring(0, path.lastIndexOf('/'))}';
    if (!_mutations.add(key)) throw const MockFailure(409, 'MUTATION_BUSY');
    try {
      return await _request(
        path,
        parse,
        body: body,
        attemptAllowsWrite: attemptAllowsWrite,
      );
    } finally {
      _mutations.remove(key);
    }
  }

  Future<T> _request<T>(
    String path,
    T Function(Json) parse, {
    String? body,
    bool attemptAllowsWrite = true,
  }) async {
    final scope = session.accountScope;
    if (scope == null ||
        !available ||
        session.authorizationContext == null ||
        (body != null && (!mutationsEnabled || !attemptAllowsWrite))) {
      throw const MockFailure(403, 'ACCESS_DENIED');
    }
    if (body != null && (body.isEmpty || utf8.encode(body).length > 65536)) {
      throw const MockFailure(400, 'INVALID_REQUEST');
    }
    Future<AccountsResult<T>> request(String bearer) async {
      try {
        if (kDebugMode) {
          final endpoint =
              '${body == null ? 'GET' : 'POST'} ${path.replaceAll(RegExp(r'/[0-9]+'), '/:id')}';
          _requestCounts.update(
            endpoint,
            (count) => count + 1,
            ifAbsent: () => 1,
          );
        }
        final reply = await transport(
          body == null ? 'GET' : 'POST',
          Uri.parse('$origin$_root$path'),
          bearer,
          body,
        );
        return parseAccountsEnvelope(reply.status, reply.payload, parse);
      } on IOException {
        return const InvalidAccountsResponse(
          0,
          null,
          InvalidAccountsResponseKind.nonJson,
        );
      } on TimeoutException {
        return const InvalidAccountsResponse(
          0,
          null,
          InvalidAccountsResponseKind.nonJson,
        );
      } on FormatException {
        return const InvalidAccountsResponse(
          0,
          null,
          InvalidAccountsResponseKind.malformed,
        );
      } on ArgumentError {
        return const InvalidAccountsResponse(
          0,
          null,
          InvalidAccountsResponseKind.malformed,
        );
      } on TypeError {
        return const InvalidAccountsResponse(
          0,
          null,
          InvalidAccountsResponseKind.malformed,
        );
      }
    }

    final result = await (body == null
        ? session.readWithSession(request, reportDependencyFailure: false)
        : session.writeWithSession(request, reportDependencyFailure: false));
    if (session.accountScope != scope || session.authorizationContext == null) {
      throw const MockFailure(401, 'SESSION_REVOKED');
    }
    return switch (result) {
      AccountsSuccess<T>(:final data) => data,
      AccountsApiFailure<T>(:final status, :final wireCode) =>
        throw MockFailure(status, wireCode),
      _ => throw MockFailure(result?.status ?? 0, 'UNVERIFIED_RESPONSE'),
    };
  }
}

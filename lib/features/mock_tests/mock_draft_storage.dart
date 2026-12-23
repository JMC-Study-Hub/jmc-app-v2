import 'dart:convert';
import 'package:flutter/services.dart';

abstract interface class MockDraftStorage {
  Future<String?> read();
  Future<void> write(String data);
  Future<void> clear();
}

final class AndroidMockDraftStorage implements MockDraftStorage {
  const AndroidMockDraftStorage(
    this.student,
    this.test, {
    this.readinessFixture = false,
    this.production = false,
  });
  final int student, test;
  final bool readinessFixture;
  final bool production;
  static const _channel = MethodChannel('jmc/secure_session');
  Map<String, Object> get _scope => {
    'student': student,
    'test': test,
    if (production) 'environment': 'productionMtp',
    if (readinessFixture) 'readinessFixture': true,
  };

  @override
  Future<String?> read() => _channel.invokeMethod('mtpRead', _scope);

  Future<({String status, int? attempt})> inspectLocalRecovery() async {
    if (production || readinessFixture)
      return (status: 'Unavailable', attempt: null);
    final raw = await _channel.invokeMethod<String>('mtpInspect', _scope);
    if (raw == null)
      return (status: 'No journal on this device', attempt: null);
    final data = jsonDecode(raw);
    if (data is! Map<String, dynamic> ||
        data['origin'] != 'https://jmc-dev.local' ||
        data['student'] != student ||
        data['test'] != test) {
      throw const FormatException('Wrong examination journal scope');
    }
    final pending = data['pending'];
    final begin = data['begin'];
    if (pending != null) {
      if (pending is! Map<String, dynamic> ||
          !const {'save', 'next', 'submit'}.contains(pending['kind']) ||
          pending['attempt'] is! int ||
          (pending['attempt'] as int) <= 0) {
        throw const FormatException('Unverified examination journal');
      }
      return (
        status: 'Unresolved ${pending['kind']} operation',
        attempt: pending['attempt'] as int,
      );
    }
    final attempt = data['attempt'];
    return (
      status: begin != null || data['begin_bytes'] != null
          ? 'Unresolved examination entry'
          : 'No unresolved save, transition or submission',
      attempt: attempt is int ? attempt : null,
    );
  }

  @override
  Future<void> write(String data) =>
      _channel.invokeMethod('mtpWrite', {..._scope, 'payload': data});
  @override
  Future<void> clear() => _channel.invokeMethod('mtpRemove', _scope);
}

String encodeMockDraft(
  int actor,
  int test,
  Map<String, Object?> journal, {
  String origin = 'https://jmc-dev.local',
}) =>
    jsonEncode({'origin': origin, 'student': actor, 'test': test, ...journal});

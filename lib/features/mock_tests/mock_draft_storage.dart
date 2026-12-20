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
  });
  final int student, test;
  final bool readinessFixture;
  static const _channel = MethodChannel('jmc/secure_session');
  Map<String, Object> get _scope => {
    'student': student,
    'test': test,
    if (readinessFixture) 'readinessFixture': true,
  };

  @override
  Future<String?> read() => _channel.invokeMethod('mtpRead', _scope);
  @override
  Future<void> write(String data) =>
      _channel.invokeMethod('mtpWrite', {..._scope, 'payload': data});
  @override
  Future<void> clear() => _channel.invokeMethod('mtpRemove', _scope);
}

String encodeMockDraft(int actor, int test, Map<String, Object?> journal) =>
    jsonEncode({
      'origin': 'https://jmc-dev.local',
      'student': actor,
      'test': test,
      ...journal,
    });

import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/courses_contract/academic_write_authorization.dart';

Map<String, Object?> policy({
  bool open = true,
  int actor = academicPhysicalActorId,
  String? expiry = '2026-12-18T12:00:10Z',
}) => {
  'contract_version': 'academic.6.1',
  'actor_id': actor,
  'server_now': '2026-12-18T12:00:00Z',
  'window_open': open,
  'window_expires_at': expiry,
  'quiz_write_ids': open ? [26605] : <int>[],
  'lesson_completion_ids': open ? [26604] : <int>[],
  'course_completion': false,
};

void main() {
  test('closed and elapsed windows grant no operation', () {
    final closed = AcademicWriteAuthorization.parse(policy(open: false));
    final open = AcademicWriteAuthorization.parse(policy());
    expect(
      closed.permits(resourceId: 26605, lesson: false, elapsed: Duration.zero),
      isFalse,
    );
    expect(
      open.permits(
        resourceId: 26605,
        lesson: false,
        elapsed: const Duration(seconds: 10),
      ),
      isFalse,
    );
  });

  test('only the resource in the requested operation scope is authorized', () {
    final open = AcademicWriteAuthorization.parse(policy());
    expect(
      open.permits(resourceId: 26605, lesson: false, elapsed: Duration.zero),
      isTrue,
    );
    expect(
      open.permits(resourceId: 26604, lesson: true, elapsed: Duration.zero),
      isTrue,
    );
    expect(
      open.permits(resourceId: 26604, lesson: false, elapsed: Duration.zero),
      isFalse,
    );
    expect(
      open.permits(resourceId: 26610, lesson: false, elapsed: Duration.zero),
      isFalse,
    );
  });

  test(
    'actor mismatch, expired open snapshots and malformed fields fail closed',
    () {
      for (final invalid in [
        policy(actor: 8988),
        policy(expiry: null),
        policy(expiry: '2026-12-18T11:59:59Z'),
        policy()..remove('window_open'),
        policy()..['quiz_write_ids'] = [26605, 26605],
        policy()..['course_completion'] = true,
        policy()..['contract_version'] = 'academic.6',
      ]) {
        expect(
          () => AcademicWriteAuthorization.parse(invalid),
          throwsFormatException,
        );
      }
    },
  );
}

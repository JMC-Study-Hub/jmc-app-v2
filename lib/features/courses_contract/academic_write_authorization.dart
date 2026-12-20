import '../../shared/debug_local_https_transport.dart';

const academicPhysicalActorId = 8997;

const DebugLocalRoute academicWriteAuthorizationRoute = (
  path: '/wp-json/jmc-mobile/v1/academic/write-authorization',
  method: 'GET',
  query: null,
  bearer: true,
  body: false,
);

final class AcademicWriteAuthorization {
  AcademicWriteAuthorization._(
    this.serverNow,
    this.expiresAt,
    this.quizIds,
    this.lessonIds,
  );

  final DateTime serverNow;
  final DateTime? expiresAt;
  final Set<int> quizIds;
  final Set<int> lessonIds;

  bool permits({
    required int resourceId,
    required bool lesson,
    required Duration elapsed,
  }) {
    final expiry = expiresAt;
    return expiry != null &&
        !elapsed.isNegative &&
        serverNow.add(elapsed).isBefore(expiry) &&
        (lesson ? lessonIds : quizIds).contains(resourceId);
  }

  static AcademicWriteAuthorization parse(Map<String, Object?> data) {
    if (data['contract_version'] != 'academic.6.1' ||
        data['actor_id'] is! int ||
        data['actor_id'] != academicPhysicalActorId ||
        data['window_open'] is! bool ||
        data['course_completion'] != false ||
        !data.containsKey('window_expires_at')) {
      throw const FormatException('Invalid academic authorization');
    }
    final now = _timestamp(data['server_now']);
    final rawExpiry = data['window_expires_at'];
    final expiry = rawExpiry == null ? null : _timestamp(rawExpiry);
    final quizzes = _ids(data['quiz_write_ids']);
    final lessons = _ids(data['lesson_completion_ids']);
    final open = data['window_open'] == true;
    if ((open && (expiry == null || !expiry.isAfter(now))) ||
        (!open && (quizzes.isNotEmpty || lessons.isNotEmpty))) {
      throw const FormatException('Inconsistent academic authorization');
    }
    return AcademicWriteAuthorization._(
      now,
      open ? expiry : null,
      quizzes,
      lessons,
    );
  }

  static DateTime _timestamp(Object? value) {
    if (value is! String ||
        !RegExp(
          r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:\d{2})$',
        ).hasMatch(value)) {
      throw const FormatException('Invalid academic authorization timestamp');
    }
    final parsed = DateTime.tryParse(value);
    if (parsed == null) throw const FormatException('Invalid timestamp');
    return parsed;
  }

  static Set<int> _ids(Object? value) {
    if (value is! List<Object?>)
      throw const FormatException('Invalid resource IDs');
    final ids = <int>{};
    for (final id in value) {
      if (id is! int || id <= 0 || !ids.add(id)) {
        throw const FormatException('Invalid resource ID');
      }
    }
    return Set.unmodifiable(ids);
  }
}

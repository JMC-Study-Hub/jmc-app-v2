import '../../shared/plain_fixture_text.dart';

enum NativeCoursePriceType { free, paid }

/// Optional details prepared for display, independent of the catalogue API.
class CourseDetailsMetadata {
  CourseDetailsMetadata({
    this.priceType,
    String? duration,
    String? level,
    Iterable<String> benefits = const [],
    Iterable<String> requirements = const [],
    Iterable<String> targetAudience = const [],
    Iterable<String> materials = const [],
  }) : duration = _label(duration),
       level = _label(level),
       benefits = _labels(benefits),
       requirements = _labels(requirements),
       targetAudience = _labels(targetAudience),
       materials = _labels(materials);

  final String? duration;
  final NativeCoursePriceType? priceType;
  final String? level;
  final List<String> benefits;
  final List<String> requirements;
  final List<String> targetAudience;
  final List<String> materials;

  /// Native Tutor returns single-valued post metadata in WordPress lists.
  static CourseDetailsMetadata? fromTutorJson(Object? value) {
    if (value is! Map<String, Object?> ||
        value['code'] != 'tutor_read_course' ||
        value['data'] is! Map<String, Object?>) {
      return null;
    }
    final data = value['data']! as Map<String, Object?>;
    return CourseDetailsMetadata(
      priceType: switch (_singleMeta(data['course_price_type'])) {
        'free' => NativeCoursePriceType.free,
        'paid' => NativeCoursePriceType.paid,
        _ => null,
      },
      duration: _tutorDuration(_singleMeta(data['course_duration'])),
      level: switch (_singleMeta(data['course_level'])) {
        'all_levels' => 'All levels',
        'beginner' => 'Beginner',
        'intermediate' => 'Intermediate',
        'expert' => 'Expert',
        _ => null,
      },
      benefits: _tutorText(data['course_benefits']),
      requirements: _tutorText(data['course_requirements']),
      targetAudience: _tutorText(data['course_target_audience']),
      materials: _tutorText(data['course_material_includes']),
    );
  }

  static Object? _singleMeta(Object? value) =>
      value is List<Object?> && value.length == 1 ? value.single : null;

  static Iterable<String> _tutorText(Object? value) {
    final entry = _singleMeta(value);
    if (entry is! String) return const [];
    return entry
        .split(RegExp(r'\r\n|\r|\n'))
        .expand(
          (line) => plainFixtureText(line)?.split('\n') ?? const <String>[],
        );
  }

  static String? _tutorDuration(Object? value) {
    if (value is! Map<String, Object?>) return null;
    final parts = <String>[];
    for (final (key, unit) in const [
      ('hours', 'hr'),
      ('minutes', 'min'),
      ('seconds', 'sec'),
    ]) {
      final raw = value[key];
      if (raw == null || raw == '') continue;
      final count = switch (raw) {
        int number => number,
        String text => int.tryParse(text),
        _ => null,
      };
      if (count == null || count < 0) return null;
      if (count > 0) parts.add('$count $unit');
    }
    return parts.isEmpty ? null : parts.join(' ');
  }

  static String? _label(String? value) {
    final label = value?.trim();
    return label == null || label.isEmpty ? null : label;
  }

  static List<String> _labels(Iterable<String> values) =>
      List.unmodifiable(values.map(_label).whereType<String>().toSet());
}

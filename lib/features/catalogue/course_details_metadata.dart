/// Optional details prepared for display, independent of the catalogue API.
class CourseDetailsMetadata {
  CourseDetailsMetadata({
    String? duration,
    String? level,
    Iterable<String> benefits = const [],
    Iterable<String> requirements = const [],
    Iterable<String> targetAudience = const [],
  }) : duration = _label(duration),
       level = _label(level),
       benefits = _labels(benefits),
       requirements = _labels(requirements),
       targetAudience = _labels(targetAudience);

  final String? duration;
  final String? level;
  final List<String> benefits;
  final List<String> requirements;
  final List<String> targetAudience;

  static String? _label(String? value) {
    final label = value?.trim();
    return label == null || label.isEmpty ? null : label;
  }

  static List<String> _labels(Iterable<String> values) =>
      List.unmodifiable(values.map(_label).whereType<String>().toSet());
}

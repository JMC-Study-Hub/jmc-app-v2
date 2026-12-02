import 'package:html/parser.dart' as html;

String _decodeLabel(String value) =>
    html.parseFragment(value, container: 'title').text ?? '';

T _required<T>(Object? value, String field) {
  if (value is T) return value;
  throw FormatException('Invalid catalogue field: $field');
}

Map<String, Object?> _optionalObject(Object? value, String field) =>
    value == null || value == false
    ? const {}
    : Map.unmodifiable(_required<Map<String, Object?>>(value, field));

num? _number(Object? value) {
  final number = switch (value) {
    num value => value,
    String value => num.tryParse(value.trim()),
    _ => null,
  };
  return number != null && number.isFinite ? number : null;
}

class CourseTerm {
  CourseTerm.fromJson(Map<String, Object?> json)
    : id = _required<int>(json['term_id'], 'term_id'),
      name = _decodeLabel(_required<String>(json['name'], 'name')),
      slug = _required<String>(json['slug'], 'slug');

  final int id;
  final String name;
  final String slug;
}

class Course {
  Course.fromJson(Map<String, Object?> json, {bool allowMissingSlug = false})
    : id = _required<int>(json['ID'], 'ID'),
      title = _decodeLabel(_required<String>(json['post_title'], 'post_title')),
      slug = allowMissingSlug && !json.containsKey('post_name')
          ? ''
          : _required<String>(json['post_name'], 'post_name'),
      thumbnailUrl = _thumbnail(json['thumbnail_url']),
      price = _number(json['price']),
      salePrice = _number(json['sale_price']),
      categories = _terms(json['course_category'], 'course_category'),
      tags = _terms(json['course_tag'], 'course_tag'),
      ratings = _optionalObject(json['ratings'], 'ratings'),
      author = _optionalObject(json['post_author'], 'post_author');

  final int id;
  final String title;
  final String slug;
  final Uri? thumbnailUrl;
  final num? price;
  final num? salePrice;
  final List<CourseTerm> categories;
  final List<CourseTerm> tags;
  final Map<String, Object?> ratings;
  final Map<String, Object?> author;

  static List<CourseTerm> _terms(Object? value, String field) {
    if (value == null || value == false) return const [];
    return List.unmodifiable(
      _required<List<Object?>>(value, field).map(
        (term) =>
            CourseTerm.fromJson(_required<Map<String, Object?>>(term, field)),
      ),
    );
  }

  static Uri? _thumbnail(Object? value) {
    if (value is! String) return null;
    final uri = Uri.tryParse(value.trim());
    return uri != null &&
            uri.scheme == 'https' &&
            uri.host.isNotEmpty &&
            uri.userInfo.isEmpty
        ? uri
        : null;
  }
}

class CourseCatalogue {
  CourseCatalogue.fromJson(Object? json, {bool allowMissingSlug = false}) {
    if (json is! Map<String, Object?> || json['code'] != 'tutor_read_course') {
      throw const FormatException('Unexpected catalogue response');
    }
    final data = _required<Map<String, Object?>>(json['data'], 'data');
    courses = List.unmodifiable(
      _required<List<Object?>>(data['posts'], 'data.posts').map(
        (post) => Course.fromJson(
          _required<Map<String, Object?>>(post, 'data.posts entry'),
          allowMissingSlug: allowMissingSlug,
        ),
      ),
    );
    totalCourses = _count(data, 'total_course');
    totalPages = _count(data, 'total_page');
  }

  late final List<Course> courses;
  late final int totalCourses;
  late final int totalPages;

  bool get isPartial => totalPages > 1 || totalCourses > courses.length;

  List<String> get categoryNames => {
    for (final course in courses)
      for (final term in course.categories) term.name,
  }.toList()..sort();

  static int _count(Map<String, Object?> data, String field) {
    final count = _required<int>(data[field], 'data.$field');
    if (count < 0)
      throw FormatException('Invalid catalogue field: data.$field');
    return count;
  }
}

List<Course> filterCourses(
  Iterable<Course> courses, {
  required String query,
  String? category,
}) {
  final search = query.trim().toLowerCase();
  return courses.where((course) {
    return course.title.toLowerCase().contains(search) &&
        (category == null ||
            course.categories.any((term) => term.name == category));
  }).toList();
}

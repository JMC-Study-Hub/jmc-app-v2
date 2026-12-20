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
      name = _decodeLabel(_required<String>(json['name'], 'name')).trim(),
      slug = _required<String>(json['slug'], 'slug');

  final int id;
  final String name;
  final String slug;
}

typedef CourseTaxonomyFilter = ({int id, String name, bool isTag});

// Qualify only colliding labels. Selection always uses the native ID.
List<CourseTaxonomyFilter> taxonomyChoices(
  Iterable<CourseTerm> terms, {
  required bool isTag,
}) {
  final byId = <int, CourseTerm>{};
  final counts = <String, int>{};
  for (final term in terms) {
    if (byId.containsKey(term.id)) continue;
    byId[term.id] = term;
    counts.update(term.name.toLowerCase(), (n) => n + 1, ifAbsent: () => 1);
  }
  return [
    for (final term in byId.values)
      (
        id: term.id,
        name: counts[term.name.toLowerCase()]! > 1
            ? '${term.name} (#${term.id})'
            : term.name,
        isTag: isTag,
      ),
  ];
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

  ({num average, int count})? get rating {
    final average = _number(ratings['rating_avg']);
    final count = _number(ratings['rating_count']);
    if (average == null ||
        average < 1 ||
        average > 5 ||
        count == null ||
        count <= 0 ||
        count != count.truncate()) {
      return null;
    }
    return (average: average, count: count.toInt());
  }

  static List<CourseTerm> _terms(Object? value, String field) {
    if (value == null || value == false) return const [];
    final seen = <int>{};
    return List.unmodifiable(
      _required<List<Object?>>(value, field)
          .map(
            (term) => CourseTerm.fromJson(
              _required<Map<String, Object?>>(term, field),
            ),
          )
          .where((term) => term.name.isNotEmpty && seen.add(term.id)),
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

/// Keeps reviewed same-site raster upload URLs as metadata for offline use.
Uri? verifiedCatalogueThumbnail(Object? value) {
  final uri = Course._thumbnail(value);
  if (uri == null ||
      uri.host != 'jmcstudyhub.com' ||
      uri.authority.contains('@') ||
      uri.port != 443 ||
      uri.hasQuery ||
      uri.hasFragment ||
      !uri.path.startsWith('/wp-content/uploads/') ||
      !uri.pathSegments
          .skip(2)
          .every(
            (segment) =>
                segment.isNotEmpty &&
                segment != '.' &&
                segment != '..' &&
                !segment.contains('/') &&
                !segment.contains(r'\'),
          ) ||
      !RegExp(
        r'\.(?:webp|png|jpe?g|gif|avif)$',
        caseSensitive: false,
      ).hasMatch(uri.path)) {
    return null;
  }
  return uri;
}

Map<String, Object?>? publicCatalogueRatings(Object? value) {
  if (value is! Map<String, Object?>) return null;
  final average = _number(value['rating_avg']);
  final count = _number(value['rating_count']);
  if (average == null ||
      average < 0 ||
      average > 5 ||
      count == null ||
      count < 0 ||
      count != count.truncate()) {
    return null;
  }
  return {'rating_avg': average, 'rating_count': count.toInt()};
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

  List<CourseTaxonomyFilter> get categoryFilters => taxonomyChoices(
    courses.expand((course) => course.categories),
    isTag: false,
  )..sort((a, b) => a.name.compareTo(b.name));

  List<String> get categoryNames => categoryFilters.map((c) => c.name).toList();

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
  CourseTaxonomyFilter? taxonomy,
}) {
  final search = query.trim().toLowerCase();
  return courses.where((course) {
    final matchesSearch =
        course.title.toLowerCase().contains(search) ||
        course.categories.any(
          (term) => term.name.toLowerCase().contains(search),
        ) ||
        course.tags.any((term) => term.name.toLowerCase().contains(search));
    return matchesSearch &&
        (taxonomy != null
            ? (taxonomy.isTag ? course.tags : course.categories).any(
                (term) => term.id == taxonomy.id,
              )
            : category == null ||
                  course.categories.any((term) => term.name == category));
  }).toList();
}

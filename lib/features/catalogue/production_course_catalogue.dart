import '../../shared/json_client.dart';
import '../courses_contract/course_responses.dart' show LearningPagination;
import 'course.dart';

typedef CataloguePageResult = ({
  List<Course> courses,
  LearningPagination pagination,
});

typedef _Terms = ({Map<int, CourseTerm> categories, Map<int, CourseTerm> tags});

/// Public WordPress catalogue. Course details and enrollment use their
/// existing repositories and validate their own responses.
final class ProductionCourseCatalogue {
  ProductionCourseCatalogue({
    Future<({Object? payload, int? totalPages, int? totalItems})> Function(Uri)?
    get,
    Map<String, Object?>? Function(int id)? ratings,
  }) : _get = get ?? const JsonClient().getWordPressCollection,
       _ratings = ratings;

  final Future<({Object? payload, int? totalPages, int? totalItems})> Function(
    Uri,
  )
  _get;
  final Map<String, Object?>? Function(int id)? _ratings;
  final _issued = Expando<bool>();
  Future<_Terms>? _taxonomy;

  bool contains(Course course) => _issued[course] == true;

  void invalidateTaxonomy() => _taxonomy = null;

  Future<_Terms> taxonomy() {
    if (_taxonomy case final pending?) return pending;
    late final Future<_Terms> request;
    request = () async {
      try {
        return await _loadTaxonomy();
      } catch (_) {
        if (identical(_taxonomy, request)) _taxonomy = null;
        rethrow;
      }
    }();
    return _taxonomy = request;
  }

  Future<_Terms> _loadTaxonomy() async {
    final (categories, tags) = await (
      _readTerms('course-category'),
      _readTerms('course-tag'),
    ).wait;
    return (categories: categories, tags: tags);
  }

  Future<Map<int, CourseTerm>> _readTerms(String name) async {
    final terms = <int, CourseTerm>{};
    for (var page = 1; ; page++) {
      final response = await _page(name, page, 100, {
        'hide_empty': 'true',
        '_fields': 'id,name,slug',
      });
      for (final row in response.rows) {
        final term = CourseTerm.fromJson({
          'term_id': row['id'],
          'name': row['name'],
          'slug': row['slug'],
        });
        if (term.id <= 0 || term.name.isEmpty || term.slug.isEmpty) {
          throw const FormatException('Invalid public course term');
        }
        terms[term.id] = term;
      }
      if (page >= response.pagination.totalPages) return terms;
    }
  }

  Future<CataloguePageResult> courses(
    int page, {
    required String search,
    int? category,
    int? tag,
  }) async {
    final (response, terms) = await (
      _page('courses', page, 20, {
        'status': 'publish',
        'orderby': 'id',
        'order': 'asc',
        if (search.isNotEmpty) 'search': search,
        if (category != null) 'course-category': '$category',
        if (tag != null) 'course-tag': '$tag',
        '_embed': 'wp:featuredmedia',
        '_fields':
            'id,status,slug,title,course-category,course-tag,_links,_embedded',
      }),
      taxonomy(),
    ).wait;
    final courses = response.rows
        .map((row) {
          final id = row['id'];
          final title = row['title'];
          if (id is! int ||
              id <= 0 ||
              row['status'] != 'publish' ||
              title is! Map<String, Object?> ||
              row['slug'] is! String ||
              (row['slug'] as String).isEmpty) {
            throw const FormatException('Invalid public course');
          }
          final course = Course.fromJson({
            'ID': id,
            'post_title': title['rendered'],
            'post_name': row['slug'],
            'thumbnail_url': _thumbnail(row),
            'ratings': _ratings?.call(id),
            'course_category': _courseTerms(
              row['course-category'],
              terms.categories,
            ),
            'course_tag': _courseTerms(row['course-tag'], terms.tags),
          });
          _issued[course] = true;
          return course;
        })
        .toList(growable: false);
    return (courses: courses, pagination: response.pagination);
  }

  String? _thumbnail(Map<String, Object?> row) {
    final embedded = row['_embedded'];
    final media = embedded is Map ? embedded['wp:featuredmedia'] : null;
    final image = media is List ? media.firstOrNull : null;
    return verifiedCatalogueThumbnail(
      image is Map ? image['source_url'] : null,
    )?.toString();
  }

  List<Map<String, Object?>> _courseTerms(
    Object? raw,
    Map<int, CourseTerm> terms,
  ) {
    if (raw is! List || raw.any((id) => id is! int || id <= 0)) {
      throw const FormatException('Invalid course taxonomy');
    }
    return [
      for (final id in raw)
        if (terms[id] case final term?)
          {'term_id': term.id, 'name': term.name, 'slug': term.slug},
    ];
  }

  Future<({List<Map<String, Object?>> rows, LearningPagination pagination})>
  _page(String route, int page, int perPage, Map<String, String> query) async {
    final response = await _get(
      Uri.https('jmcstudyhub.com', '/wp-json/wp/v2/$route', {
        'page': '$page',
        'per_page': '$perPage',
        ...query,
      }),
    );
    final payload = response.payload;
    final total = response.totalItems;
    final pages = response.totalPages;
    if (payload is! List ||
        payload.length > perPage ||
        total == null ||
        pages == null ||
        total < payload.length ||
        pages != (total + perPage - 1) ~/ perPage ||
        (total > 0 && (page > pages || payload.isEmpty)) ||
        (total == 0 && page != 1) ||
        payload.any((row) => row is! Map<String, Object?>)) {
      throw const FormatException('Invalid catalogue pagination');
    }
    return (
      rows: payload.cast<Map<String, Object?>>(),
      pagination: (
        page: page,
        perPage: perPage,
        totalItems: total,
        totalPages: pages,
        countsAreCandidates: false,
      ),
    );
  }
}

import '../../app_config.dart';
import '../../shared/json_client.dart';
import 'course.dart';
import 'course_details_metadata.dart';

abstract interface class CourseRepository {
  Future<CourseCatalogue> fetch();
}

/// Optional native detail metadata from an injected reader.
final class NativeCourseDetailsRepository {
  const NativeCourseDetailsRepository(this._read);

  final Future<Object?> Function(int courseId) _read;

  Future<CourseDetailsMetadata?> fetch(int courseId) async =>
      CourseDetailsMetadata.fromTutorJson(await _read(courseId));
}

class ControlledCatalogueRepository implements CourseRepository {
  ControlledCatalogueRepository(this._request);

  factory ControlledCatalogueRepository.production(
    JsonClient client, {
    required void Function(int status, Duration elapsed) onResponse,
    required void Function(CourseCatalogue catalogue) onParsed,
  }) => ControlledCatalogueRepository(() async {
    final raw = await client.get(
      AppConfig.productionCatalogueUri,
      onResponse: onResponse,
    );
    final catalogue = parseControlledCatalogue(raw);
    onParsed(catalogue);
    return catalogue;
  });

  final Future<CourseCatalogue> Function() _request;
  Future<CourseCatalogue>? _execution;

  @override
  Future<CourseCatalogue> fetch() => _execution ??= Future.microtask(_request);
}

CourseCatalogue parseControlledCatalogue(
  Object? raw, {
  bool allowMissingSlug = false,
}) {
  final envelope = _reviewedObject(raw, const {'code', 'message', 'data'});
  _reviewedScalar(envelope['message']);
  final data = _reviewedObject(envelope['data'], const {
    'posts',
    'total_course',
    'total_page',
  });
  final catalogue = CourseCatalogue.fromJson(
    raw,
    allowMissingSlug: allowMissingSlug,
  );
  for (final rawPost in data['posts'] as List<Object?>) {
    final post = _reviewedObject(rawPost, const {
      'ID',
      'post_title',
      'post_name',
      'thumbnail_url',
      'price',
      'sale_price',
      'post_author',
      'ratings',
      'course_category',
      'course_tag',
    });
    final thumbnail = post['thumbnail_url'];
    if (thumbnail != null && thumbnail != false && thumbnail is! String) {
      throw const FormatException('Unexpected catalogue thumbnail type');
    }
    for (final field in ['price', 'sale_price']) {
      _reviewedScalar(post[field]);
    }
    for (final (field, keys) in [
      ('post_author', const {'ID', 'display_name'}),
      ('ratings', const {'rating_count', 'rating_avg'}),
    ]) {
      final value = post[field];
      if (value == null || value == false) continue;
      final object = _reviewedObject(value, keys);
      if (field == 'post_author' &&
          ((object.containsKey('ID') && object['ID'] is! int) ||
              (object.containsKey('display_name') &&
                  object['display_name'] is! String))) {
        throw const FormatException('Unexpected catalogue author type');
      }
      if (object.values.any((value) => value is! String && value is! num)) {
        throw const FormatException('Unexpected catalogue metadata');
      }
    }
    for (final field in ['course_category', 'course_tag']) {
      final terms = post[field];
      if (terms is List<Object?>) {
        for (final term in terms) {
          _reviewedObject(term, const {'term_id', 'name', 'slug'});
        }
      }
    }
  }
  return catalogue;
}

void _reviewedScalar(Object? value) {
  if (value != null && value != false && value is! String && value is! num) {
    throw const FormatException('Unexpected catalogue field value');
  }
}

Map<String, Object?> _reviewedObject(Object? value, Set<String> keys) {
  if (value is! Map<String, Object?> || !value.keys.every(keys.contains)) {
    throw const FormatException('Unexpected catalogue fields');
  }
  return value;
}

class FixtureCourseRepository implements CourseRepository {
  // Explicit fixture classification. Catalogue price fields do not determine it.
  static bool isPaidCourse(Course course) =>
      course.id == 2 && course.slug == 'intro-to-biology';

  const FixtureCourseRepository();

  @override
  Future<CourseCatalogue> fetch() async => snapshot;

  static final snapshot = CourseCatalogue.fromJson({
    'code': 'tutor_read_course',
    'data': {
      'total_course': 2,
      'total_page': 1,
      'posts': [
        {
          'ID': 1,
          'post_title': 'Algebra &amp; Functions',
          'post_name': 'algebra-and-functions',
          'thumbnail_url': false,
          'price': 0,
          'sale_price': 0,
          'course_category': [
            {'term_id': 1, 'name': 'Mathematics', 'slug': 'mathematics'},
          ],
          'course_tag': <Object?>[],
          'ratings': <String, Object?>{},
          'post_author': <String, Object?>{},
        },
        {
          'ID': 2,
          'post_title': 'Introduction to Biology',
          'post_name': 'intro-to-biology',
          'price': 0,
          'sale_price': 0,
          'course_category': [
            {'term_id': 2, 'name': 'Science', 'slug': 'science'},
          ],
          'course_tag': <Object?>[],
          'ratings': <String, Object?>{},
          'post_author': <String, Object?>{},
        },
      ],
    },
  });
}

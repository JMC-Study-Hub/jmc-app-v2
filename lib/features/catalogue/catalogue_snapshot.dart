import 'dart:convert';

import 'course.dart';
import 'repository.dart';

(CourseCatalogue, DateTime) decodeStoredCatalogue(String raw) {
  final cache = _object(jsonDecode(raw));
  final milliseconds = cache['saved_at'];
  if (milliseconds is! int ||
      milliseconds < 0 ||
      milliseconds > 8640000000000000) {
    throw const FormatException('Invalid catalogue timestamp');
  }
  return (
    parsePublicCatalogueSnapshot(cache['response']),
    DateTime.fromMillisecondsSinceEpoch(milliseconds, isUtc: true),
  );
}

CourseCatalogue parsePublicCatalogueSnapshot(Object? raw) {
  validateCatalogueRecords(
    parseControlledCatalogue(raw, allowMissingSlug: true),
  );
  return parseControlledCatalogue(
    publicCatalogueResponse(_object(raw)),
    allowMissingSlug: true,
  );
}

void validateCatalogueRecords(CourseCatalogue catalogue) {
  final ids = catalogue.courses.map((course) => course.id).toSet();
  final count = catalogue.courses.length;
  if (ids.any((id) => id <= 0) ||
      ids.length != count ||
      catalogue.totalCourses < count ||
      (count == 0 &&
          (catalogue.totalCourses != 0 || catalogue.totalPages > 1)) ||
      (count > 0 && catalogue.totalPages == 0)) {
    throw const FormatException('Inconsistent catalogue records');
  }
}

/// Retain only the public fields used by Home, filtering and Course Details.
Map<String, Object?> publicCatalogueResponse(Map<String, Object?> raw) {
  final data = _object(raw['data']);
  return {
    'code': raw['code'],
    'data': {
      'total_course': data['total_course'],
      'total_page': data['total_page'],
      'posts': [
        for (final post in (data['posts'] as List).map(_object))
          {
            for (final key in const [
              'ID',
              'post_title',
              'post_name',
              'course_category',
              'course_tag',
            ])
              if (post.containsKey(key)) key: post[key],
            if (verifiedCatalogueThumbnail(post['thumbnail_url'])
                case final url?)
              'thumbnail_url': url.toString(),
            if (publicCatalogueRatings(post['ratings']) case final ratings?)
              'ratings': ratings,
          },
      ],
    },
  };
}

Map<String, Object?> _object(Object? value) {
  if (value is Map<String, Object?>) return value;
  throw const FormatException('Invalid catalogue storage object');
}

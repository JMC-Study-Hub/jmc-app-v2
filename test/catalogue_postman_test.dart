import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/catalogue/catalogue_snapshot.dart';
import 'package:jmc_app_v2/features/catalogue/course.dart';

void main() {
  test(
    'public cache keeps valid rating data and withholds unsafe image URLs',
    () {
      final saved = decodeStoredCatalogue(
        jsonEncode({
          'saved_at': 0,
          'response': {
            'code': 'tutor_read_course',
            'data': {
              'total_course': 1,
              'total_page': 1,
              'posts': [
                {
                  'ID': 1,
                  'post_title': 'Fixture course',
                  'thumbnail_url':
                      'https://jmcstudyhub.com/wp-content/uploads/image.webp?token=fixture',
                  'ratings': {'rating_count': '3', 'rating_avg': '4.75'},
                },
              ],
            },
          },
        }),
      ).$1.courses.single;
      expect(saved.thumbnailUrl, isNull);
      expect(saved.rating, (average: 4.75, count: 3));
    },
  );

  test('parses the complete Backend Engineering Postman response offline', () {
    final fixture = File('test/fixtures/CATALOGUE_POSTMAN_2026-12-01.json');
    final response =
        jsonDecode(fixture.readAsStringSync()) as Map<String, Object?>;
    final data = response['data'] as Map<String, Object?>;
    final posts = (data['posts'] as List<Object?>).cast<Map<String, Object?>>();
    final catalogue = CourseCatalogue.fromJson(response);
    final bundled = jsonDecode(
      File('assets/catalogue/jmc_catalogue_snapshot.json').readAsStringSync(),
    );
    expect(bundled, publicCatalogueResponse(response));
    final saved = parsePublicCatalogueSnapshot(bundled);
    expect(saved.courses, hasLength(12));
    expect(saved.categoryNames, hasLength(4));
    expect(
      saved.courses.every(
        (course) =>
            course.price == null &&
            course.salePrice == null &&
            course.author.isEmpty,
      ),
      isTrue,
    );

    expect(response['code'], 'tutor_read_course');
    expect(posts, hasLength(12));
    expect(catalogue.totalCourses, 12);
    expect(catalogue.totalPages, 1);
    expect(catalogue.courses.map((course) => course.id), [
      173275,
      183055,
      183924,
      178430,
      184929,
      184360,
      183786,
      177660,
      174438,
      185500,
      186259,
      185351,
    ]);
    expect(catalogue.courses.last.price, 0);
    expect(catalogue.courses.last.salePrice, 0);

    for (final (index, course) in catalogue.courses.indexed) {
      final post = posts[index];
      final reason = 'course ${course.id}';
      final bundledCourse = saved.courses[index];
      expect(bundledCourse.thumbnailUrl?.toString(), post['thumbnail_url']);
      expect(bundledCourse.ratings, post['ratings']);
      expect(bundledCourse.rating, isNull);
      expect(course.id, post['ID'], reason: reason);
      expect(course.title, post['post_title'], reason: reason);
      expect(course.slug, post['post_name'], reason: reason);
      expect(course.thumbnailUrl?.scheme, 'https', reason: reason);
      expect(
        course.thumbnailUrl?.toString(),
        post['thumbnail_url'],
        reason: reason,
      );
      expect(post['price'], isA<int>(), reason: reason);
      expect(post['sale_price'], isA<int>(), reason: reason);
      expect(course.price, post['price'], reason: reason);
      expect(course.salePrice, post['sale_price'], reason: reason);
      _expectTerms(course.categories, post['course_category'], reason);
      _expectTerms(course.tags, post['course_tag'], reason);
    }

    expect(
      filterCourses(
        catalogue.courses,
        query: '',
        category: 'AI & Creativity',
      ).map((course) => course.id),
      [177660, 185351],
    );
    final search = filterCourses(
      saved.courses,
      query: 'Graduates & PG Aspirants',
    );
    expect(search.map((course) => course.id), contains(185500));
  });
}

void _expectTerms(List<CourseTerm> terms, Object? source, String reason) {
  final entries = (source as List<Object?>).cast<Map<String, Object?>>();
  expect(
    terms.map((term) => (term.id, term.name, term.slug)),
    entries.map(
      (entry) => (
        entry['term_id'],
        (entry['name'] as String).replaceAll('&amp;', '&'),
        entry['slug'],
      ),
    ),
    reason: reason,
  );
}

import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/catalogue/course.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';

Map<String, Object?> response(List<Map<String, Object?>> posts) => {
  'code': 'tutor_read_course',
  'data': {
    'posts': posts,
    'total_course': posts.length,
    'total_page': posts.isEmpty ? 0 : 1,
  },
};

Map<String, Object?> post() => {
  'ID': 81,
  'post_title': 'Math &amp; Physics &#x2013; Basics &copy;',
  'post_name': 'basics',
  'thumbnail_url': 'https://example.test/course.png',
  'price': 79,
  'sale_price': ' 19.5 ',
  'course_category': [
    {'term_id': 3, 'name': 'Math &amp; Science', 'slug': 'science'},
  ],
  'course_tag': [
    {'term_id': 4, 'name': 'Beginner', 'slug': 'beginner'},
  ],
  'ratings': {'count': 2},
  'post_author': {'id': 7},
};

void main() {
  test('parses the documented envelope and decodes display labels', () {
    final catalogue = CourseCatalogue.fromJson(response([post()]));
    expect(catalogue.totalCourses, 1);
    expect(catalogue.totalPages, 1);
    final course = catalogue.courses.single;
    expect(course.id, 81);
    expect(course.title, 'Math & Physics \u2013 Basics \u00a9');
    expect(course.slug, 'basics');
    expect(course.thumbnailUrl, Uri.parse('https://example.test/course.png'));
    expect(course.categories.single.name, 'Math & Science');
    expect(course.categories.single.id, 3);
    expect(course.categories.single.slug, 'science');
    expect(course.tags.single.name, 'Beginner');
    expect(course.ratings['count'], 2);
    expect(course.author['id'], 7);
  });

  test('accepts absent, false and malformed thumbnails', () {
    expect(
      Course.fromJson(post()..remove('thumbnail_url')).thumbnailUrl,
      isNull,
    );
    for (final value in [null, false, '', 'invalid']) {
      expect(
        Course.fromJson({...post(), 'thumbnail_url': value}).thumbnailUrl,
        isNull,
      );
    }
  });

  test('accepts numeric amounts and rejects invalid or nonfinite values', () {
    final course = Course.fromJson(post());
    expect(course.price, 79);
    expect(course.salePrice, 19.5);
    for (final value in [false, '', 'invalid', 'NaN', double.infinity, null]) {
      expect(Course.fromJson({...post(), 'price': value}).price, isNull);
    }
  });

  test('supports an empty catalogue', () {
    expect(CourseCatalogue.fromJson(response([])).courses, isEmpty);
  });

  test('preserves server totals separately from the downloaded page', () {
    final catalogue = CourseCatalogue.fromJson({
      'code': 'tutor_read_course',
      'data': {
        'posts': [post()],
        'total_course': 27,
        'total_page': 3,
      },
    });
    expect(catalogue.totalCourses, 27);
    expect(catalogue.totalPages, 3);
    expect(catalogue.courses, hasLength(1));
    expect(filterCourses(catalogue.courses, query: 'other page'), isEmpty);
  });

  test('accepts omitted, null and false optional metadata', () {
    final requiredFields = {
      'ID': 81,
      'post_title': 'Math',
      'post_name': 'math',
    };
    for (final fields in [
      requiredFields,
      {...requiredFields, 'course_category': null, 'ratings': false},
      {...requiredFields, 'course_tag': false, 'post_author': null},
    ]) {
      final course = Course.fromJson(fields);
      expect(course.categories, isEmpty);
      expect(course.tags, isEmpty);
      expect(course.ratings, isEmpty);
      expect(course.author, isEmpty);
      expect(course.price, isNull);
    }
  });

  test('rejects malformed required structure with a format error', () {
    for (final data in <Object?>[
      null,
      {'posts': false, 'total_course': 0, 'total_page': 0},
      {
        'posts': [false],
        'total_course': 1,
        'total_page': 1,
      },
      {
        'posts': [post()..remove('post_title')],
        'total_course': 1,
        'total_page': 1,
      },
      {'posts': <Object?>[], 'total_course': '0', 'total_page': 0},
      {'posts': <Object?>[], 'total_course': 0, 'total_page': -1},
    ]) {
      expect(
        () => CourseCatalogue.fromJson({
          'code': 'tutor_read_course',
          'data': data,
        }),
        throwsFormatException,
      );
    }
  });

  test('rejects an API error envelope', () {
    expect(
      () => CourseCatalogue.fromJson({'code': 'rest_forbidden'}),
      throwsFormatException,
    );
  });

  test('searches fetched titles and intersects with the category', () async {
    final catalogue = await const FixtureCourseRepository().fetch();
    final courses = catalogue.courses;
    expect(filterCourses(courses, query: ' ALGEBRA ').single.id, 1);
    expect(filterCourses(courses, query: '', category: 'Science').single.id, 2);
    expect(
      filterCourses(courses, query: 'algebra', category: 'Science'),
      isEmpty,
    );
  });
}

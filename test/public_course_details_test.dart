import 'dart:async';
import 'dart:convert';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/catalogue/cached_catalogue_repository.dart';
import 'package:jmc_app_v2/features/catalogue/course.dart';
import 'package:jmc_app_v2/features/catalogue/course_details_metadata.dart';
import 'package:jmc_app_v2/features/catalogue/course_details_page.dart';
import 'package:jmc_app_v2/features/catalogue/public_course_details_repository.dart';
import 'package:jmc_app_v2/features/catalogue/wordpress_course_description.dart';
import 'package:jmc_app_v2/shared/json_client.dart';

const _id = 185351;
const _nativePayload = {
  'code': 'tutor_read_course',
  'data': {
    'course_price_type': ['paid'],
    'course_duration': [
      {'hours': '10', 'minutes': '15'},
    ],
    'course_level': ['intermediate'],
    'course_benefits': ['First line\r\n    \r\nSecond line'],
    'course_requirements': ['Install the design app'],
    'course_target_audience': ['Design students'],
    'course_material_includes': ['Reference sheets'],
    'video': ['video is ignored'],
  },
};

Map<String, Object?> _description({
  int id = _id,
  bool protected = false,
  bool excerptProtected = true,
}) => {
  'id': id,
  'slug': 'canva-course',
  'link': 'https://jmcstudyhub.com/courses/canva-course/',
  'title': {'rendered': 'Design &amp; creativity'},
  'content': {
    'protected': protected,
    'rendered':
        '<h2>Public course outline</h2><p><strong>Practise</strong> <em>design</em>.</p>'
        '<ul><li>Typography</li></ul><ol><li>Layouts</li></ol>'
        '<script>script payload</script><form>form payload</form>'
        '<iframe src="https://example.test/frame">frame payload</iframe>'
        '<img src="https://example.test/image"><a href="https://example.test/buy">Read more</a>'
        '[access]hidden access text[/access][gallery ids="1"]',
  },
  'excerpt': {
    'protected': excerptProtected,
    'rendered': '<p>Public summary</p>',
  },
  'featured_media': 8,
};

void main() {
  test(
    'WordPress keeps inert public formatting and rejects protected or mismatched data',
    () {
      final page = WordPressCourseDescription.fromJson(_description(), _id)!;
      expect(page.title, 'Design & creativity');
      expect(page.slug, 'canva-course');
      expect(page.link.host, 'jmcstudyhub.com');
      expect(page.featuredMedia, 8);
      expect(page.publicHtml, contains('<strong>Practise</strong>'));
      expect(page.publicHtml, contains('<h2>Public course outline</h2>'));
      expect(page.publicHtml, contains('<ol><li>Layouts</li></ol>'));
      expect(page.publicHtml, contains('Read more'));
      for (final blocked in [
        'script payload',
        'form payload',
        'example.test',
        'hidden access text',
        'gallery',
      ]) {
        expect(page.publicHtml, isNot(contains(blocked)));
      }
      expect(
        WordPressCourseDescription.fromJson(_description(id: 1), _id),
        isNull,
      );
      final locked = WordPressCourseDescription.fromJson(
        _description(protected: true),
        _id,
      )!;
      expect(locked.publicHtml, isNull);
      expect(
        jsonEncode(locked.toCacheJson()),
        isNot(contains('Public course outline')),
      );
      expect(
        WordPressCourseDescription.fromJson(
          _description(protected: true, excerptProtected: false),
          _id,
        )?.publicHtml,
        '<p>Public summary</p>',
      );
    },
  );

  test(
    'course reads deduplicate, reject foreign objects and retain independent offline caches',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'jmc-public-details-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final catalogue = CachedCatalogueRepository(
        readCache: () async => null,
        readBundledSnapshot: () =>
            File('assets/catalogue/jmc_catalogue_snapshot.json').readAsString(),
      );
      final course = (await catalogue.fetch()).courses.singleWhere(
        (course) => course.id == _id,
      );
      final requested = <Uri>[];
      var time = DateTime.utc(2026, 12, 9);
      final native = Completer<Object?>();
      final wordpress = Completer<Object?>();
      PublicCourseDetailsRepository repository(
        Future<Object?> Function(Uri) get,
      ) => PublicCourseDetailsRepository(
        catalogue: catalogue,
        directory: () async => directory,
        clock: () => time,
        get: (uri) {
          requested.add(uri);
          return get(uri);
        },
      );
      final service = repository(
        (uri) => uri.path == '/wp-json/tutor/v1/courses/$_id'
            ? native.future
            : wordpress.future,
      );
      final foreign = service.open(
        Course.fromJson({
          'ID': _id,
          'post_title': 'Different object',
          'post_name': 'canva-course',
        }),
      );
      expect(await foreign.native, isNull);
      expect(await foreign.description, isNull);
      expect(requested, isEmpty);
      final opened = service.open(course);
      final duplicate = service.open(course);
      native.complete(_nativePayload);
      wordpress.complete(_description());
      final details = await opened.native;
      expect(details?.priceType, NativeCoursePriceType.paid);
      expect(details?.duration, '10 hr 15 min');
      expect(details?.benefits, ['First line', 'Second line']);
      expect((await opened.description)?.id, _id);
      expect(await duplicate.native, same(details));
      expect((await duplicate.description)?.id, _id);
      expect(requested, hasLength(2));
      expect(
        requested
            .singleWhere((uri) => uri.path.contains('/wp/v2/'))
            .queryParameters,
        {'_fields': 'id,slug,link,title,content,excerpt,featured_media'},
      );
      final revisionLog = File(
        '${directory.path}/public-course-details/requests.jsonl',
      );
      expect(await revisionLog.readAsLines(), hasLength(2));
      expect(
        await File(
          '${directory.path}/public-course-details/native-$_id.json',
        ).readAsString(),
        isNot(contains('video is ignored')),
      );

      time = time.add(const Duration(hours: 1));
      final offline = repository((uri) async {
        if (uri.path.contains('/wp/v2/'))
          throw JsonHttpException(403, uri: uri);
        throw const SocketException('Fixture offline');
      }).open(course);
      expect((await offline.native)?.level, 'Intermediate');
      expect(await offline.description, isNull);
      expect(
        await File(
          '${directory.path}/public-course-details/wordpress-$_id.json',
        ).exists(),
        isFalse,
      );
    },
  );

  testWidgets(
    'existing details screen shows formatted description and access information',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1100));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: CourseDetailsPage(
            guestDemo: true,
            course: Course.fromJson({
              'ID': _id,
              'post_title': 'Design course',
              'post_name': 'design',
            }),
            nativeMetadata: Future.value(
              CourseDetailsMetadata.fromTutorJson(_nativePayload),
            ),
            wordpressDescription: Future.value(
              WordPressCourseDescription.fromJson(_description(), _id),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Course description'), findsOneWidget);
      expect(find.textContaining('• Typography'), findsOneWidget);
      expect(find.textContaining('1. Layouts'), findsOneWidget);
      expect(find.text('What you will learn'), findsOneWidget);
      expect(find.text('Course access information'), findsOneWidget);
      expect(
        find.text('You can purchase this course on our website.'),
        findsOneWidget,
      );
      expect(find.text('Curriculum'), findsNothing);
      expect(find.textContaining('video is ignored'), findsNothing);
    },
  );
}

import 'dart:async';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/features/catalogue/catalogue_page.dart';
import 'package:jmc_app_v2/features/catalogue/catalogue_storage.dart';
import 'package:jmc_app_v2/features/catalogue/connected_guest_catalogue_repository.dart';
import 'package:jmc_app_v2/features/catalogue/course.dart';
import 'package:jmc_app_v2/features/catalogue/course_discovery_tile.dart';
import 'package:jmc_app_v2/features/catalogue/production_course_catalogue.dart';
import 'package:jmc_app_v2/features/catalogue/public_course_details_repository.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';

typedef _Response = ({Object? payload, int? totalItems, int? totalPages});

const _category = 917004;

Map<String, Object?> _course(int id, {String status = 'publish'}) => {
  'id': id,
  'status': status,
  'slug': 'course-$id',
  'title': {'rendered': 'Course $id'},
  'course-category': [_category],
  'course-tag': <int>[],
};

_Response _page(List<int> ids, int total) => (
  payload: ids.map(_course).toList(),
  totalItems: total,
  totalPages: (total + 19) ~/ 20,
);

class _Storage implements CatalogueStorage {
  @override
  Future<String?> read(CatalogueStorageEntry entry) async => null;

  @override
  Future<void> write(CatalogueStorageEntry entry, String value) async {}

  @override
  Future<T> withRequestLock<T>(Future<T> Function() operation) => operation();
}

void main() {
  test(
    'course projection rejects unpublished rows and invalid page metadata',
    () async {
      Future<_Response> get(Uri uri) async {
        if (!uri.path.endsWith('/courses')) return _page([], 0);
        return (
          payload: [_course(918820, status: 'private')],
          totalItems: 1,
          totalPages: 1,
        );
      }

      final catalogue = ProductionCourseCatalogue(get: get);
      await expectLater(
        catalogue.courses(1, search: ''),
        throwsFormatException,
      );
      final badCount = ProductionCourseCatalogue(
        get: (_) async =>
            (payload: <Object?>[], totalItems: null, totalPages: 0),
      );
      await expectLater(badCount.taxonomy(), throwsA(isA<ParallelWaitError>()));
    },
  );

  test(
    'later-page details require the exact public card issued by discovery',
    () async {
      final discovery = ProductionCourseCatalogue(
        get: (uri) async =>
            uri.path.endsWith('/courses') ? _page([918821], 21) : _page([], 0),
      );
      final repository = ConnectedGuestCatalogueRepository(
        storage: _Storage(),
        offlineCatalogue: const FixtureCourseRepository(),
        get: (_) async => throw const FormatException('Offline snapshot'),
        productionDiscovery: discovery,
      );
      addTearDown(repository.dispose);
      final directory = await Directory.systemTemp.createTemp(
        'jmc-discovery-details',
      );
      addTearDown(() => directory.delete(recursive: true));
      final calls = <Uri>[];
      final details = PublicCourseDetailsRepository(
        catalogue: repository,
        directory: () async => directory,
        get: (uri) async {
          calls.add(uri);
          return null;
        },
      );
      final page = await discovery.courses(2, search: '');
      final opened = details.open(page.courses.single);
      await Future.wait([opened.native, opened.description]);
      expect(
        calls.map((uri) => uri.path),
        unorderedEquals([
          '/wp-json/tutor/v1/courses/918821',
          '/wp-json/wp/v2/courses/918821',
        ]),
      );
      calls.clear();
      final forged = details.open(
        Course.fromJson({
          'ID': 918821,
          'post_title': 'Course 918821',
          'post_name': 'course-918821',
        }),
      );
      await Future.wait([forged.native, forged.description]);
      expect(calls, isEmpty);
    },
  );

  testWidgets(
    'production discovery pages, retries, filters, refreshes and opens results',
    (tester) async {
      final requests = <(Uri, Completer<_Response>)>[];
      var taxonomyRequests = 0;
      var categoryName = 'New category';
      final discovery = ProductionCourseCatalogue(
        get: (uri) {
          expect(uri.origin, 'https://jmcstudyhub.com');
          if (uri.path.endsWith('/course-category')) {
            taxonomyRequests++;
            expect(uri.queryParameters['hide_empty'], 'true');
            return Future.value((
              payload: [
                {'id': _category, 'name': categoryName, 'slug': 'new-category'},
              ],
              totalItems: 1,
              totalPages: 1,
            ));
          }
          if (uri.path.endsWith('/course-tag'))
            return Future.value(_page([], 0));
          expect(uri.path, '/wp-json/wp/v2/courses');
          expect(uri.queryParameters, containsPair('status', 'publish'));
          expect(uri.queryParameters, containsPair('per_page', '20'));
          final pending = Completer<_Response>();
          requests.add((uri, pending));
          return pending.future;
        },
      );
      final repository = ConnectedGuestCatalogueRepository(
        storage: _Storage(),
        offlineCatalogue: const FixtureCourseRepository(),
        productionDiscovery: discovery,
      );
      addTearDown(repository.dispose);
      await tester.binding.setSurfaceSize(const Size(500, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: CataloguePage(
            repository: repository,
            source: CatalogueSource.cached,
            guestDemo: true,
          ),
        ),
      );
      expect(requests.single.$1.queryParameters['page'], '1');
      requests.last.$2.complete(_page([918820], 22));
      await tester.pumpAndSettle();
      expect(find.text('1 of 22 courses shown'), findsOneWidget);
      expect(find.text('Course 918821'), findsNothing);
      await tester.tap(find.text('Load more courses'));
      expect(requests.last.$1.queryParameters['page'], '2');
      requests.last.$2.completeError(const FormatException('Unavailable'));
      await tester.pumpAndSettle();
      expect(find.text('Could not load more courses.'), findsOneWidget);
      expect(find.text('Course 918820'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      expect(requests.last.$1.queryParameters['page'], '2');
      requests.last.$2.complete(_page([918820, 918821], 22));
      await tester.pumpAndSettle();
      expect(find.byType(CourseDiscoveryTile), findsNWidgets(2));
      expect(find.text('2 of 22 courses shown'), findsOneWidget);
      expect(find.text('Load more courses'), findsNothing);
      final tile = tester.widget<CourseDiscoveryTile>(
        find.byType(CourseDiscoveryTile).last,
      );
      expect(discovery.contains(tile.course), isTrue);
      expect(
        discovery.contains(
          Course.fromJson({
            'ID': 918821,
            'post_title': 'Course 918821',
            'post_name': 'course-918821',
          }),
        ),
        isFalse,
      );
      await tester.ensureVisible(find.text('Course 918821'));
      await tester.tap(find.text('Course 918821'));
      await tester.pumpAndSettle();
      expect(find.text('Course details'), findsOneWidget);
      expect(find.text('Buy now'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();

      final search = find.widgetWithText(TextField, 'Search courses');
      await tester.enterText(search, 'old query');
      await tester.pump(const Duration(milliseconds: 349));
      expect(requests, hasLength(3));
      await tester.pump(const Duration(milliseconds: 2));
      final stale = requests.last.$2;
      await tester.enterText(search, 'new query');
      await tester.pump(const Duration(milliseconds: 351));
      expect(requests.last.$1.queryParameters['search'], 'new query');
      requests.last.$2.complete(_page([918822], 1));
      stale.complete(_page([918823], 1));
      await tester.pumpAndSettle();
      expect(find.text('Course 918822'), findsOneWidget);
      expect(find.text('Course 918823'), findsNothing);

      await tester.tap(find.widgetWithText(ActionChip, 'Category'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'New category'));
      await tester.pump();
      expect(
        requests.last.$1.queryParameters,
        containsPair('course-category', '$_category'),
      );
      expect(
        requests.last.$1.queryParameters,
        containsPair('search', 'new query'),
      );
      requests.last.$2.complete(_page([], 0));
      await tester.pumpAndSettle();
      expect(
        find.text('No courses match your search and filters.'),
        findsOneWidget,
      );
      expect(taxonomyRequests, 1);

      categoryName = 'Updated category';
      final refresh = tester.widget<RefreshIndicator>(
        find.byType(RefreshIndicator),
      );
      final refreshing = refresh.onRefresh();
      await tester.pump();
      expect(requests.last.$1.queryParameters, containsPair('page', '1'));
      expect(
        requests.last.$1.queryParameters,
        containsPair('course-category', '$_category'),
      );
      requests.last.$2.complete(_page([918824], 1));
      await refreshing;
      await tester.pumpAndSettle();
      expect(taxonomyRequests, 2);
      expect(find.text('Course 918824'), findsOneWidget);
      expect(find.text('Category: Updated category'), findsOneWidget);
    },
  );
}

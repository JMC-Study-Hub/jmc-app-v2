import 'dart:async';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/features/catalogue/local_public_catalogue_page.dart';
import 'package:jmc_app_v2/features/catalogue/local_course_client.dart';
import 'package:jmc_app_v2/features/accounts_repository/fixture_accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/connected_learner.dart';
import 'package:jmc_app_v2/features/accounts_session/fixture_session_controller.dart';
import 'package:jmc_app_v2/features/catalogue/cached_catalogue_repository.dart';
import 'package:jmc_app_v2/features/catalogue/catalogue_page.dart';
import 'package:jmc_app_v2/features/catalogue/course_discovery_tile.dart';
import 'fixtures/ui_refinement_capture.dart';

Map<String, Object?> _page(int page, int total, List<int> ids) => {
  'success': true,
  'meta': {'request_id': 'fixture'},
  'data': {
    'items': [
      for (final id in ids)
        {
          'id': id,
          'title': 'Course $id',
          'slug': 'course-$id',
          'thumbnail_url': null,
          'categories': [
            {'id': 4, 'name': 'Research', 'slug': 'research'},
          ],
          'tags': [
            {'id': 8, 'name': 'Media', 'slug': 'media'},
          ],
          'price_type': 'free',
          'pricing': null,
        },
    ],
    'pagination': {
      'page': page,
      'per_page': 20,
      'total_items': total,
      'total_pages': (total + 19) ~/ 20,
      'counts_are_candidates': false,
    },
  },
};

Future<void> _mount(
  WidgetTester tester,
  LocalCourseGet get, {
  bool filters = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: LocalPublicCataloguePage(
        get: get,
        onSyntheticCourse: () {},
        filtersEnabled: filters,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'branded Courses debounces live search, rejects stale pages and retains filters',
    (tester) async {
      final requests = <(Uri, Completer<Object?>)>[];
      final accounts = FixtureAccountsRepository();
      final learner = ConnectedLearner(
        accounts: accounts,
        session: FixtureSessionController(
          repository: accounts,
          clock: DateTime.now,
        ),
        bootstrap: () async => null,
        localServerCatalogue: (uri, {onResponse}) {
          final response = Completer<Object?>();
          requests.add((uri, response));
          return response.future;
        },
      );
      addTearDown(learner.dispose);
      await tester.binding.setSurfaceSize(const Size(390, 840));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final theme = await refinementTheme(tester);
      if (captureUiRefinements)
        Directory('build/ui-refinement').createSync(recursive: true);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme,
          builder: (_, child) => refinementCapture(child!),
          home: CataloguePage(
            repository: CachedCatalogueRepository.bundled(),
            source: CatalogueSource.cached,
            learner: learner,
          ),
        ),
      );
      requests.single.$2.complete(_page(1, 22, [31]));
      await tester.pumpAndSettle();
      final search = find.widgetWithText(TextField, 'Search courses');
      expect(find.text('Search full catalogue'), findsNothing);
      await captureRefinement(tester, 'optimized-courses-live');
      await tester.enterText(search, 'me');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.enterText(search, 'media');
      await tester.pump(const Duration(milliseconds: 351));
      expect(requests.length, 2);
      expect(requests.last.$1.queryParameters['search'], 'media');
      final stale = requests.last.$2;
      await tester.enterText(search, 'research');
      await tester.pump(const Duration(milliseconds: 351));
      requests.last.$2.complete(_page(1, 1, [45]));
      await tester.pumpAndSettle();
      stale.complete(_page(1, 1, [46]));
      await tester.pumpAndSettle();
      expect(find.text('Course 46'), findsNothing);
      expect(find.text('1 of 1 courses shown'), findsOneWidget);
      await tester.tap(find.widgetWithText(ActionChip, 'Category'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Research'));
      await tester.pump();
      expect(
        requests.last.$1.queryParameters,
        containsPair('category_id', '4'),
      );
      expect(
        requests.last.$1.queryParameters,
        containsPair('search', 'research'),
      );
      requests.last.$2.complete(_page(1, 1, [45]));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Course 45'));
      await tester.pumpAndSettle();
      expect(find.text('Course details'), findsOneWidget);
      expect(find.byIcon(Icons.school_outlined), findsOneWidget);
      await captureRefinement(tester, 'optimized-course-details');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ActionChip, 'Tag'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Media'));
      await tester.pump();
      expect(
        requests.last.$1.queryParameters,
        containsPair('category_id', '4'),
      );
      expect(requests.last.$1.queryParameters, containsPair('tag_id', '8'));
      requests.last.$2.complete(_page(1, 0, []));
      await tester.pumpAndSettle();
      expect(
        find.text('No courses match your search and filters.'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(ActionChip, 'Category: Research'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'All categories'));
      await tester.pump();
      expect(requests.last.$1.queryParameters, {
        'page': '1',
        'per_page': '20',
        'search': 'research',
        'tag_id': '8',
      });
      requests.last.$2.completeError(const FormatException('fixture outage'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Showing the saved JMC Study Hub'),
        findsOneWidget,
      );
      expect(find.text('Course 45'), findsNothing);
      await tester.tap(find.byType(CourseDiscoveryTile).first);
      await tester.pumpAndSettle();
      expect(
        find.text('Saved course information. Check My Learning for access.'),
        findsOneWidget,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pump();
      expect(requests.last.$1.queryParameters['search'], isNull);
      requests.last.$2.complete(_page(1, 22, [31]));
      await tester.pumpAndSettle();
      expect(find.text('1 of 22 courses shown'), findsOneWidget);
      await tester.ensureVisible(find.text('Load more courses'));
      await tester.tap(find.text('Load more courses'));
      await tester.pump();
      expect(requests.last.$1.queryParameters, containsPair('page', '2'));
      requests.last.$2.complete(_page(2, 22, [32]));
      await tester.pumpAndSettle();
      expect(find.text('Course 32'), findsOneWidget);
    },
  );
  testWidgets(
    'server filters combine and clearing category retains the search and tag',
    (tester) async {
      final seen = <Map<String, String>>[];
      await _mount(tester, (uri, {onResponse}) async {
        seen.add(uri.queryParameters);
        return _page(1, 1, [31]);
      }, filters: true);
      await tester.enterText(find.byType(TextField), 'media studies');
      Future<void> select(int index, String option) async {
        await tester.tap(find.byType(DropdownButton<int>).at(index));
        await tester.pumpAndSettle();
        await tester.tap(find.text(option).last);
        await tester.pumpAndSettle();
      }

      await select(0, 'Research');
      await select(1, 'Media');
      expect(seen.last, {
        'page': '1',
        'per_page': '20',
        'search': 'media studies',
        'category_id': '4',
        'tag_id': '8',
      });
      await select(0, 'All category filters');
      expect(seen.last, {
        'page': '1',
        'per_page': '20',
        'search': 'media studies',
        'tag_id': '8',
      });
    },
  );
  test('only documented public catalogue paging is routed', () {
    expect(
      LocalPublicCataloguePage.routeFor(1),
      LocalPublicCataloguePage.route,
    );
    final last = LocalPublicCataloguePage.routeFor(500);
    expect(last.query, 'page=500&per_page=20');
    expect(last.method, 'GET');
    expect(last.bearer, isFalse);
    expect(() => LocalPublicCataloguePage.routeFor(501), throwsArgumentError);
  });

  testWidgets('appends in server order and removes repeated IDs', (
    tester,
  ) async {
    final requests = <String>[];
    await _mount(tester, (uri, {onResponse}) async {
      requests.add(uri.query);
      return switch (uri.queryParameters['page']) {
        '1' => _page(1, 22, [32, 31]),
        _ => _page(2, 22, [31, 17]),
      };
    });
    await tester.tap(find.text('Load more courses'));
    await tester.pumpAndSettle();
    expect(requests, ['page=1&per_page=20', 'page=2&per_page=20']);
    expect(find.text('Course 31'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Course 31')).dy,
      lessThan(tester.getTopLeft(find.text('Course 17')).dy),
    );
    expect(find.text('Load more courses'), findsNothing);
  });

  testWidgets('refresh drops a stale page and retains cards while loading', (
    tester,
  ) async {
    final pageTwo = Completer<Object?>();
    var refresh = false;
    await _mount(tester, (uri, {onResponse}) async {
      if (uri.queryParameters['page'] == '2') return pageTwo.future;
      if (refresh) return _page(1, 1, [41]);
      refresh = true;
      return _page(1, 21, [32]);
    });
    await tester.tap(find.text('Load more courses'));
    await tester.pump();
    expect(find.text('Course 32'), findsOneWidget);
    await tester.tap(find.text('Refresh catalogue'));
    await tester.pumpAndSettle();
    pageTwo.complete(_page(2, 21, [17]));
    await tester.pumpAndSettle();
    expect(find.text('Course 41'), findsOneWidget);
    expect(find.text('Course 17'), findsNothing);
  });

  testWidgets(
    'offers retry for a failed page and handles an empty first page',
    (tester) async {
      var first = true;
      await _mount(tester, (uri, {onResponse}) async {
        if (first) {
          first = false;
          throw const FormatException();
        }
        return _page(1, 0, []);
      });
      expect(
        find.text('The catalogue page could not be loaded.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('No courses are available.'), findsOneWidget);
    },
  );
}

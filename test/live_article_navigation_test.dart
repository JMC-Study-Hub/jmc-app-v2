import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/features/student_resources/article_repository.dart';
import 'package:jmc_app_v2/main.dart';

void main() {
  testWidgets(
    'Home article preview shares the text feed and retains article navigation',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final requests = <Uri>[];
      var offline = false;
      final repository = ArticleRepository(
        directory: () async =>
            throw const FileSystemException('Memory-only test'),
        get: (uri) async {
          requests.add(uri);
          if (offline) throw const SocketException('offline');
          final route = uri.pathSegments.last;
          if (route == 'categories') {
            return (
              totalPages: 1,
              payload: [
                {'id': 25, 'name': 'Media studies', 'parent': 0, 'count': 2},
                {'id': 2972, 'name': 'MCQ', 'parent': 0, 'count': 1},
                {
                  'id': 26,
                  'name': 'Excluded child',
                  'parent': 2972,
                  'count': 1,
                },
              ],
            );
          }
          final page = uri.queryParameters['page'];
          final id = page == '2' ? 2 : 1;
          final article = {
            'id': id,
            'title': {'rendered': 'Public report $id'},
            'excerpt': {'rendered': 'Article summary', 'protected': false},
            'categories': [25],
            'tags': [4],
            'date': '2024-04-24T00:22:08',
            'author': 10,
            '_embedded': {
              'author': [
                {'id': 10, 'name': 'Public byline'},
              ],
            },
            if (route == '1') ...{
              '_embedded': {
                'author': [
                  {'id': 10, 'name': 'Public byline'},
                ],
                'wp:term': [
                  [
                    {'id': 4, 'name': 'क़िताब समीक्षा', 'taxonomy': 'post_tag'},
                  ],
                ],
              },
              'content': {
                'protected': false,
                'rendered': List.generate(
                  100,
                  (i) => '<p>Reading paragraph $i.</p>',
                ).join(),
              },
            },
          };
          if (uri.queryParameters['tags'] == '4') {
            return (
              totalPages: 1,
              payload: [
                article,
                {
                  ...article,
                  'id': 99,
                  'categories': [25, 26],
                  'title': {'rendered': 'Excluded tagged post'},
                },
              ],
            );
          }
          return route == 'posts'
              ? (totalPages: 2, payload: [article])
              : (totalPages: null, payload: article);
        },
      );
      await tester.pumpWidget(
        JmcApp.guestDemo(
          repository: const FixtureCourseRepository(),
          articles: repository,
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Public report 1'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Public report 1'), findsOneWidget);
      expect(find.textContaining('Public byline'), findsOneWidget);
      expect(find.textContaining('Apr 24'), findsOneWidget);
      expect(
        requests.any((uri) => uri.pathSegments.contains('media')),
        isFalse,
      );
      await _tap(tester, find.byKey(const ValueKey('home-view-all-articles')));
      expect(
        requests.where((uri) => uri.pathSegments.last == 'posts'),
        hasLength(1),
      );

      final search = find.byType(TextField);
      await tester.enterText(search, 'report');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await _tap(tester, find.text('All categories'));
      await _tap(tester, find.text('Media studies').last);
      await _tap(tester, find.text('Load more articles'));
      expect(find.text('Public report 2'), findsOneWidget);
      await _tap(tester, find.text('Public report 1'));
      expect(find.text('Reading paragraph 0.'), findsOneWidget);
      expect(find.text('Public byline'), findsOneWidget);
      expect(find.textContaining('Apr 24'), findsOneWidget);
      await _tap(tester, find.widgetWithText(ActionChip, 'Media studies'));
      expect(
        tester
            .widget<DropdownButton<int>>(find.byType(DropdownButton<int>))
            .value,
        25,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      await _tap(tester, find.widgetWithText(ActionChip, 'क़िताब समीक्षा'));
      expect(find.text('Articles tagged क़िताब समीक्षा'), findsOneWidget);
      expect(find.text('Public report 1'), findsOneWidget);
      expect(find.text('Excluded tagged post'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      final bodyScroll = find.descendant(
        of: find.byType(SelectionArea),
        matching: find.byType(Scrollable),
      );
      await tester.drag(bodyScroll, const Offset(0, -650));
      await tester.pumpAndSettle();
      final offset = tester.state<ScrollableState>(bodyScroll).position.pixels;
      expect(offset, greaterThan(0));
      await tester.pageBack();
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Public report 1'));
      expect(
        tester.state<ScrollableState>(bodyScroll).position.pixels,
        closeTo(offset, 1),
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await _tap(tester, find.widgetWithText(NavigationDestination, 'Account'));
      await _tap(tester, find.widgetWithText(NavigationDestination, 'Home'));
      await _tap(tester, find.byKey(const ValueKey('home-view-all-articles')));
      expect(tester.widget<TextField>(search).controller!.text, 'report');
      expect(
        tester
            .widget<DropdownButton<int>>(find.byType(DropdownButton<int>))
            .value,
        25,
      );
      expect(find.text('Public report 2'), findsOneWidget);
      expect(
        requests.where((uri) => uri.pathSegments.last == '1'),
        hasLength(1),
      );
      offline = true;
      final refresh = tester
          .state<RefreshIndicatorState>(find.byType(RefreshIndicator))
          .show();
      await tester.pumpAndSettle();
      await refresh;
      expect(find.text('Public report 2'), findsOneWidget);
    },
  );
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

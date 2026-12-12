import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/features/student_resources/article_repository.dart';
import 'package:jmc_app_v2/main.dart';

void main() {
  testWidgets(
    'Guest articles retain query, selection, pages and reading position across routes and tabs',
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
            if (route == '1')
              'content': {
                'protected': false,
                'rendered': List.generate(
                  100,
                  (i) => '<p>Reading paragraph $i.</p>',
                ).join(),
              },
          };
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
      await _tap(tester, find.text('Articles'));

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
      await _tap(tester, find.text('Articles'));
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

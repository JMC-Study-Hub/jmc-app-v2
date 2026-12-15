import 'dart:async';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/features/auth/auth_presentation.dart';
import 'package:jmc_app_v2/features/catalogue/cached_catalogue_repository.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/features/learner/learner_presentation.dart';
import 'package:jmc_app_v2/features/notifications/notification_page.dart';
import 'package:jmc_app_v2/features/student_resources/articles_page.dart';
import 'package:jmc_app_v2/main.dart';

import 'fixtures/tab_header_finder.dart';

const _app = JmcApp(
  repository: FixtureCourseRepository(),
  source: CatalogueSource.fixture,
  authFixtureScenario: AuthFixtureScenario.demo,
);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Finder _tab(String label) => find.widgetWithText(NavigationDestination, label);

void main() {
  testWidgets('normal mode keeps actual courses and suppresses fixture resources', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1150));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final snapshot = File(
      'assets/catalogue/jmc_catalogue_snapshot.json',
    ).readAsStringSync();
    await tester.pumpWidget(
      JmcApp(
        repository: CachedCatalogueRepository(
          readCache: () async => null,
          readBundledSnapshot: () async => snapshot,
        ),
        source: CatalogueSource.cached,
        notificationPresentation: NotificationPresentation.populated,
        learnerPresentation: LearnerPresentation.enrolled,
        authFixtureScenario: AuthFixtureScenario.demo,
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'UGC NET Mass Communication & Journalism Full Course (English Version)',
      ),
      findsOneWidget,
    );
    expect(find.text('My Enrolled Courses'), findsNothing);
    expect(find.text('Synthetic promotion'), findsNothing);

    await _tap(tester, find.byKey(const ValueKey('home-view-all-articles')));
    expect(find.text('Articles are currently unavailable.'), findsOneWidget);
    expect(find.text('Build a weekly revision plan'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await _tap(tester, find.byTooltip('Notifications'));
    expect(
      find.text('Notifications are currently unavailable.'),
      findsOneWidget,
    );
    expect(find.text('Sample notification'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await _tap(tester, _tab('My Learning'));
    expect(
      find.textContaining('Sign in to view your enrolled courses'),
      findsOneWidget,
    );
    expect(find.text('Certificates'), findsNothing);
    expect(find.textContaining('Sample progress'), findsNothing);
    await _tap(tester, _tab('Account'));
    expect(find.text('Order History'), findsNothing);
    expect(find.textContaining('Sample Student'), findsNothing);
    await _tap(tester, find.text('Live class schedule'));
    expect(
      find.text(
        'Your upcoming live classes will appear here when scheduling becomes available.',
      ),
      findsOneWidget,
    );
    expect(find.text('No live classes scheduled'), findsNothing);
    expect(find.byType(Card), findsNothing);
  });

  testWidgets(
    'Home articles combine local filters and retain them after reading',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_app);
      await _tap(tester, find.byKey(const ValueKey('home-view-all-articles')));
      expect(find.text('Sample articles'), findsOneWidget);

      await _tap(tester, find.widgetWithText(ChoiceChip, 'Mathematics'));
      final search = find.byType(TextField);
      await tester.enterText(search, ' WEEKLY ');
      await tester.pumpAndSettle();
      expect(find.text('No matching articles.'), findsOneWidget);
      await _tap(tester, find.text('Clear filters'));
      expect(find.text('Build a weekly revision plan'), findsOneWidget);

      await tester.enterText(search, ' GRAPH ');
      await tester.pumpAndSettle();
      expect(find.text('Build a weekly revision plan'), findsNothing);
      await _tap(tester, find.text('Read a graph one axis at a time'));
      expect(find.text('Sample article'), findsOneWidget);
      expect(find.textContaining('Read the labels and units'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(search).controller?.text, ' GRAPH ');
    },
  );

  testWidgets(
    'Article listing distinguishes loading and a truly empty fixture',
    (tester) async {
      final response = Completer<List<ArticleFixture>>();
      await tester.pumpWidget(
        MaterialApp(home: ArticlesPage(loadArticles: () => response.future)),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      response.complete(const []);
      await tester.pumpAndSettle();
      expect(find.text('No articles available.'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    },
  );

  testWidgets('Account opens the fixture schedule with inert class entries', (
    tester,
  ) async {
    await tester.pumpWidget(_app);
    await _tap(tester, _tab('Account'));
    await _tap(tester, find.text('Live class schedule'));
    expect(find.text('Sample schedule'), findsOneWidget);
    for (final status in ['Upcoming', 'Completed', 'Unavailable']) {
      expect(find.textContaining(status), findsOneWidget);
    }
    for (final tile in tester.widgetList<ListTile>(find.byType(ListTile))) {
      expect(tile.onTap, isNull);
    }
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(findTabHeader('Account'), findsOneWidget);
  });

  testWidgets(
    'Certificate fixture access requires the eligible sample account',
    (tester) async {
      await tester.pumpWidget(_app);
      await _tap(tester, _tab('My Learning'));
      expect(find.text('Certificates'), findsNothing);
      await _tap(tester, find.text('Sign in'));
      await _tap(tester, find.text('Terms and conditions'));
      await _tap(tester, find.text('Sign in'));
      await _tap(tester, find.text('Continue to app'));
      expect(find.text('No courses in this fixture.'), findsOneWidget);

      await _tap(tester, find.text('Certificates'));
      expect(find.text('Sample certificates'), findsOneWidget);
      expect(
        find.text('Eligible. Certificate availability is pending.'),
        findsOneWidget,
      );
      expect(find.text('Available in this sample.'), findsOneWidget);
      expect(
        find.text('Certificate availability could not be confirmed.'),
        findsOneWidget,
      );
      for (final tile in tester.widgetList<ListTile>(find.byType(ListTile))) {
        expect(tile.onTap, isNull);
      }

      await tester.pageBack();
      await tester.pumpAndSettle();
      await _tap(tester, _tab('Account'));
      await _tap(tester, find.text('Sign out'));
      await _tap(tester, _tab('My Learning'));
      expect(find.text('Certificates'), findsNothing);
    },
  );
}

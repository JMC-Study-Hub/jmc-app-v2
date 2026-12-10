// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/features/catalogue/cached_catalogue_repository.dart';
import 'package:jmc_app_v2/features/catalogue/catalogue_page.dart';
import 'package:jmc_app_v2/main.dart';

void main() {
  test(
    'saved catalogue shares the on-device snapshot without loading the bundle',
    () async {
      var cacheReads = 0;
      var bundledReads = 0;
      final repository = CachedCatalogueRepository(
        readCache: () async {
          cacheReads++;
          return '{"saved_at":0,"response":{"code":"tutor_read_course","data":'
              '{"posts":[],"total_course":0,"total_page":0}}}';
        },
        readBundledSnapshot: () async {
          bundledReads++;
          throw StateError('Unexpected bundled read');
        },
      );
      final first = repository.fetch();
      expect(repository.fetch(), same(first));
      expect((await first).courses, isEmpty);
      expect(cacheReads, 1);
      expect(bundledReads, 0);
    },
  );

  testWidgets(
    'missing or invalid saved data stays unavailable in Home and Courses',
    (tester) async {
      final repository = CachedCatalogueRepository(
        readCache: () async => null,
        readBundledSnapshot: () async => '{invalid json}',
      );
      await tester.pumpWidget(
        JmcApp(repository: repository, source: CatalogueSource.cached),
      );
      await tester.pumpAndSettle();
      expect(find.text(savedCatalogueUnavailableMessage), findsOneWidget);
      expect(find.text('Algebra & Functions'), findsNothing);

      await tester.tap(find.widgetWithText(NavigationDestination, 'Courses'));
      await tester.pumpAndSettle();
      expect(find.text(savedCatalogueUnavailableMessage), findsOneWidget);
      expect(find.byType(TextFormField), findsNothing);
      expect(find.text('Send one catalogue request'), findsNothing);
    },
  );
}

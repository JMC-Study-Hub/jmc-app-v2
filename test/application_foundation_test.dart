// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/main.dart' as app;

void main() {
  testWidgets(
    'startup recovers locally after synchronous initialization fails',
    (tester) async {
      var attempts = 0;
      await tester.pumpWidget(
        app.ApplicationStartup(
          initialize: () {
            attempts++;
            throw StateError('Fixture startup error');
          },
        ),
      );
      expect(find.text('Starting JMC Study Hub'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('JMC Study Hub could not start.'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      await tester.tap(find.text('Open offline catalogue'));
      await tester.pumpAndSettle();
      expect(find.text('Welcome. Explore as a guest.'), findsOneWidget);
      expect(attempts, 2);
    },
  );

  testWidgets('paid discovery notice is inert on Home, Courses and Details', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const app.JmcApp(
        repository: FixtureCourseRepository(),
        source: CatalogueSource.fixture,
      ),
    );
    await tester.pumpAndSettle();

    const copy = 'You can purchase this course on our website.';
    final notice = find.text(copy);
    expect(notice, findsOneWidget);
    await tester.tap(notice);
    await tester.pumpAndSettle();
    expect(find.text('Discover New Courses'), findsOneWidget);

    await tester.tap(find.text('Browse courses'));
    await tester.pumpAndSettle();
    expect(notice, findsOneWidget);
    await tester.tap(notice);
    await tester.pumpAndSettle();
    expect(find.text('Course catalogue'), findsOneWidget);

    await tester.tap(find.text('Introduction to Biology'));
    await tester.pumpAndSettle();
    expect(find.text('Course details'), findsOneWidget);
    expect(notice, findsOneWidget);
    expect(find.text('Simulate free enrolment'), findsNothing);
  });
}

import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/main.dart' as app;
import 'package:jmc_app_v2/shared/jmc_logo.dart';
import 'package:jmc_app_v2/shared/jmc_theme.dart';

import 'fixtures/tab_header_finder.dart';

void _useWidgetStartup() {
  debugDefaultTargetPlatformOverride = TargetPlatform.linux;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
}

Future<void> _decodeLogo(WidgetTester tester) => tester.runAsync(() async {
  await precacheImage(
    const AssetImage(jmcLogoAsset),
    tester.element(find.byType(Image)),
  );
});

void main() {
  testWidgets(
    'startup recovers locally after synchronous initialization fails',
    (tester) async {
      _useWidgetStartup();
      var attempts = 0;
      await tester.pumpWidget(
        app.ApplicationStartup(
          initialize: () {
            attempts++;
            throw StateError('Fixture startup error');
          },
        ),
      );
      expect(find.text('लक्ष्य आपका साथ हमारा'), findsOneWidget);
      await _decodeLogo(tester);
      await tester.pumpAndSettle();
      expect(find.text('JMC Study Hub could not start.'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      await tester.tap(find.text('Open offline catalogue'));
      await tester.pumpAndSettle();
      expect(find.text('Welcome to JMC Study Hub'), findsOneWidget);
      expect(attempts, 2);
    },
  );

  testWidgets('branded startup follows initialization without a timed delay', (
    tester,
  ) async {
    _useWidgetStartup();
    await tester.binding.setSurfaceSize(const Size(320, 420));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final initialized = Completer<app.JmcApp>();
    await tester.pumpWidget(
      app.ApplicationStartup(initialize: () => initialized.future),
    );
    expect(find.text('लक्ष्य आपका साथ हमारा'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('Getting things ready…'), findsOneWidget);
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      JmcColors.navy,
    );
    await _decodeLogo(tester);
    initialized.complete(
      const app.JmcApp.guestDemo(repository: FixtureCourseRepository()),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('लक्ष्य आपका साथ हमारा'), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets(
    'compact navigation keeps five accessible targets and tab selection',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 660));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            textScaler: TextScaler.linear(1.3),
            padding: EdgeInsets.only(bottom: 24),
          ),
          child: const app.JmcApp.guestDemo(
            repository: FixtureCourseRepository(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final tabs = find.byType(NavigationDestination);
      final bar = find.byType(NavigationBar);
      expect(tabs, findsNWidgets(5));
      expect(
        tester.widgetList<NavigationDestination>(tabs).map((tab) => tab.label),
        ['Home', 'Courses', 'Tests', 'My Learning', 'Account'],
      );
      final theme = Theme.of(tester.element(bar));
      expect(theme.navigationBarTheme.indicatorColor, JmcColors.yellow);
      expect(
        theme.navigationBarTheme.iconTheme?.resolve({
          WidgetState.selected,
        })?.color,
        JmcColors.navy,
      );
      expect(
        theme.navigationBarTheme.iconTheme?.resolve({})?.color,
        JmcColors.muted,
      );
      for (final index in [2, 3, 4, 1, 0]) {
        final tab = tabs.at(index);
        expect(tester.getSize(tab).width, greaterThanOrEqualTo(48));
        expect(tester.getSize(tab).height, greaterThanOrEqualTo(48));
        await tester.tap(tab);
        await tester.pumpAndSettle();
        expect(tester.widget<NavigationBar>(bar).selectedIndex, index);
        final header = findTabHeader(
          tester.widget<NavigationDestination>(tab).label,
        );
        expect(header, findsOneWidget);
        expect(
          find.descendant(of: header, matching: find.byType(Image)),
          findsOneWidget,
        );
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Home uses responsive course cards and View All opens Courses', (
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
    expect(find.text('Discover New Courses'), findsOneWidget);
    final algebra = find.text('Algebra & Functions');
    final biology = find.text('Introduction to Biology');
    expect(
      tester.getTopLeft(algebra).dx,
      lessThan(tester.getTopLeft(biology).dx),
    );
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(algebra).dx, tester.getTopLeft(biology).dx);
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('home-view-all-courses')));
    await tester.pumpAndSettle();
    expect(notice, findsOneWidget);
    expect(findTabHeader('Courses'), findsOneWidget);

    await tester.tap(find.text('Introduction to Biology'));
    await tester.pumpAndSettle();
    expect(find.text('Course details'), findsOneWidget);
    expect(notice, findsOneWidget);
    expect(find.text('Simulate free enrolment'), findsNothing);
  });
}

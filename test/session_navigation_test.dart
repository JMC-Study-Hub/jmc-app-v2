// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_repository/fixture_accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/fixture_session_controller.dart';
import 'package:jmc_app_v2/features/auth/auth_presentation.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/features/learner/account_support_page.dart';
import 'package:jmc_app_v2/features/learner/learner_presentation.dart';
import 'package:jmc_app_v2/features/learner/order_history_page.dart';
import 'package:jmc_app_v2/main.dart';

import 'fixtures/tab_header_finder.dart';

Future<void> _select(WidgetTester tester, String tab) async {
  await tester.tap(find.widgetWithText(NavigationDestination, tab));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String label) async {
  final target = find.text(label);
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      target,
      100,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .last,
    );
  }
  await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
  await tester.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target.hitTestable());
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

Future<void> _login(WidgetTester tester, {bool updatedPassword = false}) async {
  await _tap(tester, 'Sign in');
  if (updatedPassword) await _tap(tester, 'Use updated sample password');
  await _tap(tester, 'Terms and conditions');
  await _tap(tester, 'Sign in');
  expect(find.textContaining('Simulated sign-in complete'), findsOneWidget);
  await _tap(tester, 'Continue to app');
  expect(find.byType(NavigationBar), findsOneWidget);
}

Widget _app({
  AuthFixtureScenario? scenario = AuthFixtureScenario.demo,
  LearnerPresentation learning = LearnerPresentation.guest,
  OrderHistoryPresentation orders = OrderHistoryPresentation.populated,
}) => JmcApp(
  repository: const FixtureCourseRepository(),
  source: CatalogueSource.fixture,
  learnerPresentation: learning,
  authFixtureScenario: scenario,
  orderHistoryPresentation: orders,
);

void main() {
  testWidgets(
    'compact sign-in keeps the continue action reachable with keyboard insets',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.view.viewInsets = const FakeViewPadding(bottom: 220);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();
      await _select(tester, 'Account');
      await _login(tester);
      expect(find.text('Student Profile'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('signed-in sample account can inspect read-only order details', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await _select(tester, 'Account');
    expect(find.text('Order History'), findsNothing);
    await _login(tester);
    await _tap(tester, 'Order History');
    for (final (course, status) in [
      ('Study Planning Fundamentals', 'Confirmed'),
      ('Working with Number Patterns', 'Pending'),
      ('Reading Charts and Tables', 'Failed'),
      ('Introduction to Revision', 'Refunded'),
    ]) {
      expect(find.textContaining(status), findsOneWidget);
      await _tap(tester, course);
      expect(find.widgetWithText(AppBar, 'Order Details'), findsOneWidget);
      expect(find.text(status), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
      expect(find.byType(OutlinedButton), findsNothing);
      await _back(tester);
    }
  });

  for (final (orders, message) in [
    (OrderHistoryPresentation.empty, 'No orders in this fixture.'),
    (
      OrderHistoryPresentation.unavailable,
      'Order history is unavailable in this fixture.',
    ),
  ]) {
    testWidgets('order history presents the ${orders.name} fixture', (
      tester,
    ) async {
      await tester.pumpWidget(_app(orders: orders));
      await _select(tester, 'Account');
      await _login(tester);
      await _tap(tester, 'Order History');
      expect(find.text(message), findsOneWidget);
      expect(find.byType(Card), findsNothing);
    });
  }

  testWidgets('Default and opted-in cold starts both remain guest', (
    tester,
  ) async {
    for (final scenario in [null, AuthFixtureScenario.demo]) {
      await tester.pumpWidget(_app(scenario: scenario));
      expect(find.text('Welcome to JMC Study Hub'), findsOneWidget);
      await _select(tester, 'Account');
      expect(find.text('Student Profile'), findsNothing);
      expect(find.text('Account Settings'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets(
    'Login returns to the initiating tab and identity follows tab switches without entitlement',
    (tester) async {
      await tester.pumpWidget(_app());
      await _select(tester, 'My Learning');
      await _login(tester);
      expect(findTabHeader('My Learning'), findsOneWidget);
      expect(find.text('No courses in this fixture.'), findsOneWidget);
      expect(find.text('Continue Learning'), findsNothing);
      expect(
        find.text('Curriculum preview (development fixture)'),
        findsNothing,
      );
      await _select(tester, 'Home');
      expect(find.text('Welcome back, Sample Student.'), findsOneWidget);
      expect(find.text('Search courses'), findsOneWidget);
      expect(find.byTooltip('Notifications'), findsOneWidget);
      expect(find.text('Continue Learning'), findsNothing);
      await _select(tester, 'Account');
      expect(find.text('Simulated account: Sample Student'), findsOneWidget);
      await _tap(tester, 'Student Profile');
      expect(find.text('sample_student'), findsOneWidget);
      expect(find.text('student@example.invalid'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await _tap(tester, 'Edit profile');
      await _tap(tester, 'Use alternate sample names');
      await _tap(tester, 'Save sample names');
      expect(find.text('Taylor Student'), findsOneWidget);
      expect(find.text('student@example.invalid'), findsOneWidget);
      await _back(tester);
      expect(find.text('Simulated account: Taylor Student'), findsOneWidget);
      await _select(tester, 'Home');
      expect(find.text('Welcome back, Taylor Student.'), findsOneWidget);
    },
  );

  testWidgets(
    'Settings logout-all confirms revocation and exposes guest UI immediately',
    (tester) async {
      await tester.pumpWidget(_app());
      await _select(tester, 'Account');
      await _login(tester);
      await _tap(tester, 'Account Settings');
      expect(find.text('Signed in for this app session.'), findsOneWidget);
      expect(
        find.text('Off in device accessibility settings.'),
        findsOneWidget,
      );
      expect(find.text('Notification delivery'), findsOneWidget);
      final delete = find.widgetWithText(OutlinedButton, 'Delete account');
      expect(tester.widget<OutlinedButton>(delete).onPressed, isNull);
      await _tap(tester, 'Sign out all sample sessions');
      expect(findTabHeader('Account'), findsOneWidget);
      expect(find.text('Student Profile'), findsNothing);
      expect(
        find.text(
          'Signed out locally. Fixture revocation confirmed for all sessions.',
        ),
        findsOneWidget,
      );
      await _select(tester, 'Home');
      expect(find.text('Welcome to JMC Study Hub'), findsOneWidget);
    },
  );

  testWidgets('An unavailable remote logout still clears the local account', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(scenario: AuthFixtureScenario.logoutUnavailable),
    );
    await _select(tester, 'Account');
    await _login(tester);
    await _tap(tester, 'Sign out');
    expect(
      find.text(
        'Signed out locally. Fixture revocation could not be confirmed.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Simulated account:'), findsNothing);
    expect(find.text('Account Settings'), findsNothing);
    await _select(tester, 'My Learning');
    expect(find.text('Sign in'), findsOneWidget);
  });

  testWidgets(
    'A revoked profile session returns to Account with a recovery action',
    (tester) async {
      await tester.pumpWidget(
        _app(scenario: AuthFixtureScenario.sessionRevoked),
      );
      await _select(tester, 'Account');
      await _login(tester);
      await _tap(tester, 'Student Profile');
      const revoked = 'Your sample session was revoked. Sign in again.';
      expect(find.text(revoked), findsOneWidget);
      expect(find.text('student@example.invalid'), findsNothing);
      await _back(tester);
      expect(find.text(revoked), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('Student Profile'), findsNothing);
    },
  );

  testWidgets(
    'Password change requests reauthentication with the updated sample password',
    (tester) async {
      await tester.pumpWidget(_app());
      await _select(tester, 'Account');
      await _login(tester);
      await _tap(tester, 'Account Settings');
      expect(find.byType(TextField), findsNothing);
      await _tap(tester, 'Use incorrect sample password');
      await _tap(tester, 'Simulate password change');
      expect(find.text('The sample password was rejected.'), findsOneWidget);
      await _tap(tester, 'Use incorrect sample password');
      await _tap(tester, 'Simulate password change');
      expect(
        find.text('Sign in again to continue the simulation.'),
        findsOneWidget,
      );
      await _back(tester);
      expect(find.text('Student Profile'), findsNothing);
      await _login(tester, updatedPassword: true);
      expect(find.text('Simulated account: Sample Student'), findsOneWidget);
    },
  );

  testWidgets('Recreating the application discards the simulated session', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await _select(tester, 'Account');
    await _login(tester);
    expect(find.text('Student Profile'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(_app());
    expect(find.text('Welcome to JMC Study Hub'), findsOneWidget);
    await _select(tester, 'Account');
    expect(find.text('Student Profile'), findsNothing);
    expect(find.text('Sign in'), findsOneWidget);
  });

  testWidgets(
    'Separately injected enrolled previews remain independent and rows stay inactive',
    (tester) async {
      await tester.pumpWidget(_app(learning: LearnerPresentation.enrolled));
      await _select(tester, 'My Learning');
      expect(find.text('Sample learning course A'), findsOneWidget);
      await _tap(tester, 'Sample learning course A');
      expect(findTabHeader('My Learning'), findsOneWidget);
      final preview = find
          .text('Curriculum preview (development fixture)')
          .first;
      await tester.ensureVisible(preview);
      await tester.tap(preview);
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(AppBar, 'Enrolled curriculum'),
        findsOneWidget,
      );
      await _tap(tester, 'Sample core lesson');
      await _tap(tester, 'Sample practice quiz');
      expect(
        find.widgetWithText(AppBar, 'Enrolled curriculum'),
        findsOneWidget,
      );
      await _back(tester);
      await _select(tester, 'Account');
      expect(find.text('Student Profile'), findsNothing);
      await _login(tester);
      await _tap(tester, 'Sign out');
      await _select(tester, 'My Learning');
      expect(find.text('Sample learning course A'), findsOneWidget);
    },
  );

  testWidgets(
    'An expired profile page stays locked after signing in again with the same sample identity',
    (tester) async {
      var now = DateTime.utc(2026, 12, 3);
      final session = FixtureSessionController(
        repository: FixtureAccountsRepository(clock: () => now),
        clock: () => now,
      );
      addTearDown(session.dispose);
      final request = LoginRequest(
        identifier: 'student@example.invalid',
        password: 'fixture-only-password',
      );
      await session.login(request);
      final scope = session.accountScope;
      await tester.pumpWidget(
        MaterialApp(
          home: AccountSupportPage(
            destination: AccountDestination.profile,
            session: session,
            accountScope: scope,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('student@example.invalid'), findsOneWidget);
      now = now.add(const Duration(days: 30));
      await session.loadProfile();
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Your sample session expired.'),
        findsOneWidget,
      );
      expect(find.text('student@example.invalid'), findsNothing);
      await session.login(request);
      await tester.pumpAndSettle();
      expect(
        find.text('This page belongs to a previous sample session.'),
        findsOneWidget,
      );
      expect(find.text('student@example.invalid'), findsNothing);
      expect(find.text('Edit profile'), findsNothing);
    },
  );
}

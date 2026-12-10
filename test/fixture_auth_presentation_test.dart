import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_repository/accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_repository/fixture_accounts_repository.dart';
import 'package:jmc_app_v2/features/auth/auth_presentation.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/main.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;

Future<void> _tap(WidgetTester tester, String label) async {
  final target = find.text(label);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _launch(
  WidgetTester tester, [
  AuthFixtureScenario? scenario,
]) async {
  await tester.pumpWidget(
    JmcApp(
      source: CatalogueSource.fixture,
      repository: const FixtureCourseRepository(),
      authFixtureScenario: scenario,
    ),
  );
  expect(find.widgetWithText(NavigationDestination, 'Home'), findsOneWidget);
  expect(find.byType(TextField), findsNothing);
  await tester.tap(find.widgetWithText(NavigationDestination, 'Account'));
  await tester.pumpAndSettle();
}

Future<void> _openLogin(
  WidgetTester tester,
  AuthFixtureScenario scenario,
) async {
  await _launch(tester, scenario);
  await _tap(tester, 'Sign in');
  expect(
    find.text('Development simulation. Use sample values only.'),
    findsOneWidget,
  );
  expect(find.byType(TextField), findsNothing);
}

Future<void> _consent(WidgetTester tester) =>
    _tap(tester, 'Terms and conditions');

Future<void> _prepareRegistration(
  WidgetTester tester,
  AuthFixtureScenario scenario,
) async {
  await _launch(tester, scenario);
  await _tap(tester, 'Register');
  expect(find.byType(TextField), findsNothing);
}

Future<void> _registrationChoices(WidgetTester tester) async {
  await _tap(tester, 'Use matching sample password confirmation');
  await _consent(tester);
}

final class _LoginProbe implements AccountsRepository {
  _LoginProbe({this.staleOptions = false});

  final bool staleOptions;
  final _fixture = FixtureAccountsRepository(
    loginConsentVersion: 'fixture-current-version',
  );
  final resultGate = Completer<void>();
  int sentLogins = 0;
  int optionLoads = 0;

  @override
  Future<AccountsResult<Response>>
  send<Request extends AccountsRequest, Response>(
    AccountsEndpoint<Request, Response> endpoint,
    Request request, {
    String? accessToken,
  }) async {
    if (endpoint == AccountsEndpoints.loginOptions &&
        ++optionLoads == 1 &&
        staleOptions) {
      return endpoint.parse(
        status: 200,
        json: fixture.success({
          ...fixture.loginOptions,
          'consent_version': 'fixture-stale-version',
        }),
      );
    }
    if (endpoint == AccountsEndpoints.login) {
      sentLogins++;
      if (!staleOptions) await resultGate.future;
    }
    return _fixture.send(endpoint, request, accessToken: accessToken);
  }
}

void main() {
  testWidgets(
    'sample account selector remains labelled and Back closes its menu',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 560));
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(() => tester.binding.setSurfaceSize(null));
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final semantics = tester.ensureSemantics();
      try {
        await _openLogin(tester, AuthFixtureScenario.demo);
        expect(
          find.bySemanticsLabel(RegExp('Sample account identifier')),
          findsOneWidget,
        );
      } finally {
        semantics.dispose();
      }
      await _tap(tester, 'Sample student');
      expect(find.text('Unmatched sample identifier'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Login'), findsOneWidget);
      expect(tester.testTextInput.isVisible, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Ordinary guest entry keeps authentication inert without opt-in',
    (tester) async {
      await _launch(tester);
      await _tap(tester, 'Sign in');
      expect(find.text('Sign-in is currently unavailable.'), findsOneWidget);
      expect(
        find.text('Development simulation. Use sample values only.'),
        findsNothing,
      );
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Sign in'))
            .onPressed,
        isNull,
      );
      expect(find.byType(TextField), findsNothing);
    },
  );

  testWidgets(
    'Simulation requires explicit consent and sign-in grants no learning access',
    (tester) async {
      await _openLogin(tester, AuthFixtureScenario.demo);
      expect(
        tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        isFalse,
      );
      await _tap(tester, 'Sign in');
      expect(
        find.text('Accept the required terms to continue.'),
        findsOneWidget,
      );
      await _consent(tester);
      await _tap(tester, 'Sign in');
      expect(
        find.textContaining('Simulated sign-in complete for Sample Student'),
        findsOneWidget,
      );
      expect(find.byType(TextField), findsNothing);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Login'), findsNothing);
      await tester.tap(
        find.widgetWithText(NavigationDestination, 'My Learning'),
      );
      await tester.pumpAndSettle();
      expect(find.text('No courses in this fixture.'), findsOneWidget);
      expect(find.text('Continue Learning'), findsNothing);
    },
  );

  testWidgets('Unmatched synthetic account shows generic rejection', (
    tester,
  ) async {
    await _openLogin(tester, AuthFixtureScenario.demo);
    await _tap(tester, 'Sample student');
    await _tap(tester, 'Unmatched sample identifier');
    await _consent(tester);
    await _tap(tester, 'Sign in');
    expect(
      find.text('The sample sign-in details were rejected.'),
      findsOneWidget,
    );
    expect(find.textContaining('Simulated sign-in complete'), findsNothing);
  });

  testWidgets(
    'Changed consent resets the checkbox without retrying credentials',
    (tester) async {
      final probe = _LoginProbe(staleOptions: true);
      final fixtureFlow = FixtureAuthFlow.withRepository(
        probe,
        clock: () => fixture.fixtureClock,
      );
      addTearDown(fixtureFlow.dispose);
      await tester.pumpWidget(
        MaterialApp(home: LoginPage(fixture: fixtureFlow)),
      );
      await tester.pumpAndSettle();
      await _consent(tester);
      await _tap(tester, 'Sign in');
      expect(
        find.text('Review the current terms and accept them again.'),
        findsOneWidget,
      );
      expect(
        tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        isFalse,
      );
      expect(probe.sentLogins, 1);
      expect(probe.optionLoads, 2);
      await _consent(tester);
      await _tap(tester, 'Sign in');
      expect(probe.sentLogins, 2);
      expect(find.textContaining('Simulated sign-in complete'), findsOneWidget);
    },
  );

  testWidgets(
    'In-flight login disables duplicates and Back abandons the completion',
    (tester) async {
      final probe = _LoginProbe();
      final flow = FixtureAuthFlow.withRepository(
        probe,
        clock: () => fixture.fixtureClock,
      );
      addTearDown(flow.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => LoginPage(fixture: flow),
                  ),
                ),
                child: const Text('Open login'),
              ),
            ),
          ),
        ),
      );
      await _tap(tester, 'Open login');
      await _consent(tester);
      final submit = find.widgetWithText(FilledButton, 'Sign in');
      await tester.tap(submit);
      // A second tap before rebuild also reaches the handler guard.
      await tester.tap(submit);
      await tester.pump();
      expect(probe.sentLogins, 1);
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      probe.resultGate.complete();
      await tester.pumpAndSettle();
      await _tap(tester, 'Open login');
      expect(find.textContaining('Simulated sign-in complete'), findsNothing);
    },
  );

  testWidgets(
    'Native registration checks confirmation and consent, then allows simulated resend',
    (tester) async {
      await _prepareRegistration(tester, AuthFixtureScenario.demo);
      await _tap(tester, 'Create account');
      expect(find.text('The sample passwords must match.'), findsOneWidget);
      await _tap(tester, 'Use matching sample password confirmation');
      await _tap(tester, 'Create account');
      expect(
        find.text('Accept the required terms to continue.'),
        findsOneWidget,
      );
      await _consent(tester);
      await _tap(tester, 'Create account');
      expect(
        find.text('Verification required in this simulation.'),
        findsOneWidget,
      );
      expect(find.text('Account verification'), findsOneWidget);
      expect(
        find.text('Sample email: pending@example.invalid'),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'Actual verification uses the link in the website email.',
        ),
        findsOneWidget,
      );
      await _tap(tester, 'Simulate verification resend');
      expect(
        find.text('Simulated resend accepted. No email was sent.'),
        findsOneWidget,
      );
      await _tap(tester, 'Back to Login');
      expect(find.widgetWithText(AppBar, 'Login'), findsOneWidget);
      expect(find.textContaining('Simulated sign-in complete'), findsNothing);
    },
  );

  testWidgets(
    'Website registration fallback has no submission or active link',
    (tester) async {
      await _prepareRegistration(
        tester,
        AuthFixtureScenario.websiteRegistration,
      );
      expect(
        find.textContaining('Registration uses the JMC Study Hub website.'),
        findsOneWidget,
      );
      expect(find.text('Create account'), findsNothing);
      expect(find.text('Simulate verification resend'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Registration'), findsNothing);
    },
  );

  testWidgets(
    'Registration shows existing account, validation and delivery uncertainty',
    (tester) async {
      await _prepareRegistration(tester, AuthFixtureScenario.demo);
      await _registrationChoices(tester);
      await _tap(tester, 'New sample account');
      await _tap(tester, 'Existing sample account');
      await _tap(tester, 'Create account');
      expect(find.text('The sample account already exists.'), findsOneWidget);
      await _tap(tester, 'Existing sample account');
      await _tap(tester, 'Invalid sample email');
      await _tap(tester, 'Create account');
      expect(
        find.text('Review the sample values and try again.'),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await _prepareRegistration(tester, AuthFixtureScenario.deliveryUncertain);
      await _registrationChoices(tester);
      await _tap(tester, 'Create account');
      expect(
        find.textContaining('The simulated registration outcome is uncertain.'),
        findsOneWidget,
      );
      expect(find.text('Create account'), findsNothing);
      expect(
        find.text('Verification required in this simulation.'),
        findsNothing,
      );
      await _tap(tester, 'Simulate verification resend');
      expect(
        find.text('Simulated resend accepted. No email was sent.'),
        findsOneWidget,
      );
      expect(find.text('Create account'), findsNothing);
    },
  );

  testWidgets('Unavailable verification resend preserves return to login', (
    tester,
  ) async {
    final flow = FixtureAuthFlow.withRepository(
      FixtureAccountsRepository(
        nativeRegistration: true,
        faults: {
          AccountsEndpoints.verificationResend:
              const AccountsFixtureFault.offline(),
        },
      ),
      clock: () => fixture.fixtureClock,
    );
    addTearDown(flow.dispose);
    await tester.pumpWidget(MaterialApp(home: LoginPage(fixture: flow)));
    await tester.pumpAndSettle();
    await _tap(tester, 'Register');
    await _tap(tester, 'Use matching sample password confirmation');
    await _tap(tester, 'Create account');
    await _tap(tester, 'Simulate verification resend');
    expect(
      find.text(
        'Verification resend is unavailable in this simulation. Try again later.',
      ),
      findsOneWidget,
    );
    expect(flow.session.presentation.identity, isNull);
    await _tap(tester, 'Back to Login');
    expect(find.widgetWithText(AppBar, 'Login'), findsOneWidget);
  });

  for (final (scenario, message) in [
    (
      AuthFixtureScenario.demo,
      'Simulated recovery request accepted. No email was sent.',
    ),
    (
      AuthFixtureScenario.recoveryWebsite,
      'Recovery uses the JMC Study Hub website. The website link is inactive here.',
    ),
    (
      AuthFixtureScenario.rateLimited,
      'Too many simulated attempts. Try again later.',
    ),
    (
      AuthFixtureScenario.dependencyUnavailable,
      'This simulation is temporarily unavailable.',
    ),
  ]) {
    testWidgets('Recovery outcome for ${scenario.name} stays in the fixture', (
      tester,
    ) async {
      await _openLogin(tester, scenario);
      await _tap(tester, 'Forgot password?');
      expect(find.byType(TextField), findsNothing);
      await _tap(tester, 'Sample student');
      await _tap(tester, 'Unmatched sample identifier');
      await _tap(tester, 'Recover password');
      expect(find.text(message), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Login'), findsOneWidget);
    });
  }

  for (final (scenario, message) in [
    (AuthFixtureScenario.demo, 'Simulated sign-in complete for Sample Student'),
    (
      AuthFixtureScenario.googleLinkRequired,
      'This sample Google account needs to be linked from an existing account.',
    ),
    (
      AuthFixtureScenario.googleEmailMismatch,
      'The sample Google and account emails do not match.',
    ),
    (
      AuthFixtureScenario.googleInvalidProof,
      'The simulated Google proof was rejected.',
    ),
    (
      AuthFixtureScenario.dependencyUnavailable,
      'This simulation is temporarily unavailable.',
    ),
  ]) {
    testWidgets('Google outcome for ${scenario.name} uses a synthetic proof', (
      tester,
    ) async {
      await _openLogin(tester, scenario);
      await _consent(tester);
      await _tap(tester, 'Sign in with Google');
      expect(find.textContaining(message), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    });
  }

  testWidgets(
    'Google link conflict follows a separate explicit linking action',
    (tester) async {
      await _openLogin(tester, AuthFixtureScenario.googleLinkConflict);
      await _consent(tester);
      await _tap(tester, 'Sign in');
      await _tap(tester, 'Simulate Google linking');
      expect(
        find.text('The sample Google account is already linked elsewhere.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Simulated sign-in complete for Sample Student'),
        findsOneWidget,
      );
    },
  );

  for (final (scenario, message) in [
    (
      AuthFixtureScenario.rateLimited,
      'Too many simulated attempts. Try again later.',
    ),
    (
      AuthFixtureScenario.dependencyUnavailable,
      'This simulation is temporarily unavailable.',
    ),
    (
      AuthFixtureScenario.malformedResponse,
      'The simulated response is unavailable or could not be verified.',
    ),
    (
      AuthFixtureScenario.offline,
      'The simulated response is unavailable or could not be verified.',
    ),
  ]) {
    testWidgets('Login shows a safe message for ${scenario.name}', (
      tester,
    ) async {
      await _openLogin(tester, scenario);
      await _consent(tester);
      await _tap(tester, 'Sign in');
      expect(find.text(message), findsOneWidget);
      expect(find.textContaining('Simulated sign-in complete'), findsNothing);
    });
  }
}

import 'dart:convert';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_local/controlled_accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/connected_learner.dart';
import 'package:jmc_app_v2/features/accounts_session/fixture_session_controller.dart';
import 'package:jmc_app_v2/features/catalogue/cached_catalogue_repository.dart';
import 'package:jmc_app_v2/features/catalogue/catalogue_page.dart';
import 'package:jmc_app_v2/features/catalogue/course.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/features/courses_repository/local_learning_repository.dart';
import 'package:jmc_app_v2/features/courses_repository/session_courses_repository.dart';
import 'package:jmc_app_v2/features/remote_demo/remote_demo_backend.dart';
import 'package:jmc_app_v2/main.dart';
import 'package:jmc_app_v2/navigation_shell.dart';
import 'package:jmc_app_v2/shared/json_client.dart';
import 'package:jmc_app_v2/shared/jmc_logo.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;
import 'fixtures/ui_refinement_capture.dart';

const _base = 'https://review.example.com/wp-json/jmc-mobile/v1';

JsonResponse _ok(Map<String, Object?> fields) =>
    (status: 200, payload: jsonDecode(fixture.success(fields)));

ConnectedLearner _learner(RemoteDemoBackend backend) => ConnectedLearner(
  accounts: backend,
  session: backend.session,
  courses: backend.courses,
  bootstrap: () async {
    await backend.check();
    return backend.verifiedBootstrap;
  },
);

JmcApp _app(ConnectedLearner learner) => JmcApp.guestDemo(
  repository: CachedCatalogueRepository(
    readCache: () async => null,
    readBundledSnapshot: () async =>
        File('assets/catalogue/jmc_catalogue_snapshot.json').readAsStringSync(),
  ),
  connectedLearner: learner,
);

Future<void> _tab(WidgetTester tester, String label) async {
  await tester.tap(find.widgetWithText(NavigationDestination, label));
  await tester.pumpAndSettle();
}

class _PublicCatalogue implements CourseRepository {
  int reads = 0;

  @override
  Future<CourseCatalogue> fetch() async {
    reads++;
    return CourseCatalogue.fromJson({
      'code': 'tutor_read_course',
      'data': {
        'total_course': 1,
        'total_page': 1,
        'posts': [
          {
            'ID': 26539,
            'post_title': 'Public course with an overlapping ID',
            'post_name': 'public-course',
          },
        ],
      },
    });
  }
}

void main() {
  testWidgets(
    'shared profile menu routes guests and clears enrolled learning on sign out',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final theme = await refinementTheme(tester);
      if (captureUiRefinements)
        Directory('build/ui-refinement').createSync(recursive: true);

      var signOuts = 0;
      final backend = RemoteDemoBackend(
        suppliedBase: _base,
        approvedBase: _base,
        request: (method, uri, {bearer, body, onResponse}) async {
          switch (uri.path.split('/').last) {
            case 'bootstrap':
              return _ok(fixture.bootstrap);
            case 'options':
              return _ok({
                'consent_version': 'fixture-consent-version',
                'fields': <Object?>[],
              });
            case 'login':
              return _ok({
                ...fixture.session(),
                'session_expires_at': '2099-01-01T00:00:00+00:00',
              });
            case 'learning':
              expect(bearer, fixture.session()['access_token']);
              return _ok({
                'items': [
                  {
                    'id': 507,
                    'title': 'Fixture enrolled course',
                    'slug': 'fixture-course',
                    'thumbnail_url': null,
                    'categories': <Object?>[],
                    'tags': <Object?>[],
                    'pricing': null,
                  },
                ],
                'pagination': {
                  'page': 1,
                  'per_page': 20,
                  'total_items': 1,
                  'total_pages': 1,
                  'counts_are_candidates': true,
                },
              });
            case 'me':
              return _ok({'user': fixture.identity});
            case 'profile':
              return _ok(fixture.profile);
            case 'logout':
              expect(bearer, fixture.session()['access_token']);
              signOuts++;
              return _ok({'revoked': true});
            default:
              throw StateError('Unexpected fixture route ${uri.path}');
          }
        },
      );
      final learner = _learner(backend);
      final menu = find.byTooltip('Profile menu');
      Finder action(String label) =>
          find.widgetWithText(PopupMenuItem<VoidCallback>, label);
      Future<void> openMenu() async {
        await tester.tap(menu);
        await tester.pumpAndSettle();
      }

      final catalogue = CachedCatalogueRepository.bundled();
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          debugShowCheckedModeBanner: false,
          builder: (context, child) => refinementCapture(child!),
          home: NavigationShell(
            connectedLearner: learner,
            savedCatalogue: catalogue,
            buildCatalogue: (key, _, _, onTaxonomy) => CataloguePage(
              key: key,
              onTaxonomy: onTaxonomy,
              repository: catalogue,
              source: CatalogueSource.cached,
              guestDemo: true,
              learner: learner,
              showAppBar: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => precacheImage(
          const AssetImage(jmcLogoAsset),
          tester.element(find.byType(JmcTabHeader)),
        ),
      );
      await tester.pumpAndSettle();
      for (final label in [
        'Home',
        'Courses',
        'Tests',
        'Account',
        'My Learning',
      ]) {
        await _tab(tester, label);
        final header = find.byWidgetPredicate(
          (widget) => widget is JmcTabHeader && widget.destination == label,
        );
        expect(header, findsOneWidget);
        expect(
          find.descendant(of: header, matching: find.byType(Image)),
          findsOneWidget,
        );
        expect(find.descendant(of: header, matching: menu), findsOneWidget);
        expect(tester.getSize(menu).shortestSide, greaterThanOrEqualTo(48));
      }
      expect(find.textContaining('view your enrolled courses'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
      expect(find.text('Create account'), findsNothing);
      await captureRefinement(tester, 'guest-my-learning');

      await openMenu();
      expect(action('Sign in'), findsOneWidget);
      expect(action('Help and Support'), findsOneWidget);
      for (final label in [
        'Sign up',
        'Open Profile',
        'Account Settings',
        'Sign out',
      ]) {
        expect(action(label), findsNothing);
      }
      await captureRefinement(tester, 'guest-profile-menu');
      await tester.tap(action('Sign in'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Login'), findsOneWidget);
      await tester.enterText(
        find.byType(TextField).first,
        'reviewer@example.com',
      );
      await tester.enterText(find.byType(TextField).last, 'fixture only');
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pumpAndSettle();
      expect(find.text('Fixture enrolled course'), findsOneWidget);

      await openMenu();
      for (final label in ['Open Profile', 'Account Settings', 'Sign out']) {
        expect(action(label), findsOneWidget);
      }
      expect(action('Sign in'), findsNothing);
      expect(action('Sign up'), findsNothing);
      await captureRefinement(tester, 'signed-in-profile-menu');
      await tester.tap(action('Open Profile'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Student Profile'), findsOneWidget);
      expect(
        find.text(fixture.identity['display_name']! as String),
        findsOneWidget,
      );
      expect(find.text('Edit profile'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await openMenu();
      await tester.tap(action('Account Settings'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Account Settings'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await openMenu();
      await tester.tap(action('Sign out'));
      await tester.pumpAndSettle();
      expect(signOuts, 1);
      expect(learner.session.authorizationContext, isNull);
      expect(
        find.text('Fixture enrolled course', skipOffstage: false),
        findsNothing,
      );
      expect(find.textContaining('view your enrolled courses'), findsOneWidget);
      await openMenu();
      expect(action('Sign in'), findsOneWidget);
      expect(action('Open Profile'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'LocalWP learning renders the server card and isolates an overlapping public ID',
    (tester) async {
      var learningReads = 0;
      final accounts = ControlledAccountsRepository((
        _,
        uri, {
        bearer,
        body,
        onResponse,
      }) async {
        expect(uri.path, AccountsEndpoints.login.route);
        return _ok({
          ...fixture.session(),
          'user': {'id': 8983, 'display_name': 'Local test student'},
        });
      });
      final session = FixtureSessionController(
        repository: accounts,
        clock: () => fixture.fixtureClock,
      );
      await session.login(
        LoginRequest(
          identifier: 'jmc_test_student_01',
          password: fixture.fixturePassword,
        ),
      );
      final courses = SessionCoursesRepository(
        session: session,
        origin: Uri.parse('https://jmc-dev.local'),
        request: (method, uri, {bearer, body, onResponse}) async {
          expect(method, 'GET');
          expect(uri.host, 'jmc-dev.local');
          expect(bearer, fixture.session()['access_token']);
          if (uri.path.endsWith('/learning')) {
            learningReads++;
            expect(uri.query, 'page=1&per_page=20');
            return _ok({
              'items': [
                {
                  'id': 26539,
                  'title': 'LocalWP enrolled course',
                  'slug': 'jmc-v2-test-course',
                  'thumbnail_url': null,
                  'categories': [
                    {'id': 25, 'name': 'Local class', 'slug': 'local-class'},
                  ],
                  'tags': <Object?>[],
                  'price_type': 'free',
                  'pricing': null,
                },
              ],
              'pagination': {
                'page': 1,
                'per_page': 20,
                'total_items': 1,
                'total_pages': 1,
                'counts_are_candidates': true,
              },
            });
          }
          if (uri.path.endsWith('/entitlement')) {
            return _ok({'course_id': 26539, 'entitled': true, 'reason': null});
          }
          final progress = {
            'completed_items': 0,
            'total_items': 1,
            'percent': 0,
          };
          if (uri.path.endsWith('/curriculum')) {
            return _ok({
              'course_id': 26539,
              'access_mode': 'enrolled',
              'topics': [
                {
                  'id': 26540,
                  'title': 'Local topic',
                  'items': [
                    {
                      'id': 26541,
                      'title': 'Reading lesson',
                      'type': 'lesson',
                      'access': 'available',
                      'completed': false,
                      'lesson_type': 'reading',
                    },
                  ],
                },
              ],
              'progress': progress,
              'next_item_id': 26541,
            });
          }
          if (uri.path.endsWith('/completion')) {
            return _ok({
              'course_id': 26539,
              'completed': false,
              'can_complete': false,
              'progress': progress,
            });
          }
          throw StateError('Unexpected local route: ${uri.path}');
        },
      );
      final catalogue = _PublicCatalogue();
      final learner = ConnectedLearner(
        accounts: accounts,
        session: session,
        courses: courses,
        localLearning: LocalLearningRepository(
          courses,
          completionEnabled: false,
        ),
        bootstrap: () async => null,
      );
      await tester.pumpWidget(
        JmcApp.guestDemo(repository: catalogue, connectedLearner: learner),
      );
      await tester.pumpAndSettle();
      await _tab(tester, 'My Learning');
      expect(find.text('LocalWP enrolled course'), findsOneWidget);
      expect(find.text('Local class'), findsOneWidget);
      expect(find.text('Public course with an overlapping ID'), findsNothing);
      final initialReads = learningReads;
      await _tab(tester, 'Account');
      await tester.tap(
        find.widgetWithText(NavigationDestination, 'My Learning'),
      );
      await tester.pump();
      expect(find.text('LocalWP enrolled course'), findsOneWidget);
      expect(find.bySemanticsLabel('Loading My Learning'), findsNothing);
      await tester.pumpAndSettle();
      expect(learningReads, initialReads);
      final publicReads = catalogue.reads;
      await tester.tap(find.text('LocalWP enrolled course'));
      await tester.pumpAndSettle();
      expect(find.text('Course details'), findsOneWidget);
      expect(find.text('LocalWP enrolled course'), findsOneWidget);
      expect(find.text('Open curriculum'), findsOneWidget);
      expect(catalogue.reads, publicReads);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await _tab(tester, 'Courses');
      expect(find.text('LocalWP enrolled course'), findsNothing);
      await tester.tap(find.text('Public course with an overlapping ID'));
      await tester.pumpAndSettle();
      expect(
        find.text('Learning access is unavailable for this course in LocalWP.'),
        findsOneWidget,
      );
      expect(find.text('Open curriculum'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'unconfigured authentication leaves genuine guest browsing available',
    (tester) async {
      final backend = RemoteDemoBackend(
        suppliedBase: _base,
        approvedBase: '',
        request: (_, _, {bearer, body, onResponse}) async =>
            throw StateError('Unexpected request'),
      );
      await tester.pumpWidget(_app(_learner(backend)));
      await tester.pumpAndSettle();
      expect(find.text('Saved JMC Study Hub catalogue'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Sign in'));
      await tester.pumpAndSettle();
      expect(
        find.text('Sign-in is unavailable in this environment.'),
        findsOneWidget,
      );
      expect(find.byType(TextField), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await _tab(tester, 'Courses');
      final title = find.text(
        'UGC NET Mass Communication & Journalism Full Course in (Hindi)',
      );
      await tester.tap(title);
      await tester.pumpAndSettle();
      expect(find.text('Course details'), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'connected login shows real identity, learner records, profile and logout-all',
    (tester) async {
      final routes = <String>[];
      final backend = RemoteDemoBackend(
        suppliedBase: _base,
        approvedBase: _base,
        request: (method, uri, {bearer, body, onResponse}) async {
          expect(uri.origin, 'https://review.example.com');
          routes.add(uri.path);
          switch (uri.path.split('/').last) {
            case 'bootstrap':
              expect(bearer, isNull);
              return _ok(fixture.bootstrap);
            case 'options':
              expect(bearer, isNull);
              return _ok({
                'consent_version': 'fixture-consent-version',
                'fields': <Object?>[],
              });
            case 'login':
              expect(body?['identifier'], 'reviewer@example.com');
              expect(bearer, isNull);
              return _ok({
                ...fixture.session(),
                'session_expires_at': '2099-01-01T00:00:00+00:00',
              });
            case 'learning':
              expect(bearer, fixture.session()['access_token']);
              return _ok({
                'items': [
                  {
                    'id': 507,
                    'title': 'Backend course',
                    'slug': 'verified-course',
                    'thumbnail_url': null,
                    'categories': <Object?>[],
                    'tags': <Object?>[],
                    'pricing': null,
                  },
                ],
                'pagination': {
                  'page': 1,
                  'per_page': 20,
                  'total_items': 1,
                  'total_pages': 1,
                  'counts_are_candidates': true,
                },
              });
            case 'me':
              return _ok({'user': fixture.identity});
            case 'profile':
              expect(method, 'GET');
              return _ok(fixture.profile);
            case 'logout-all':
              expect(bearer, fixture.session()['access_token']);
              return _ok({'revoked': true});
            default:
              throw StateError('Unexpected route ${uri.path}');
          }
        },
      );
      await tester.pumpWidget(_app(_learner(backend)));
      await tester.pumpAndSettle();
      await _tab(tester, 'My Learning');
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).first,
        'reviewer@example.com',
      );
      await tester.enterText(find.byType(TextField).last, 'fixture only');
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pumpAndSettle();
      expect(find.text('Backend course'), findsOneWidget);
      expect(find.textContaining('Synthetic learning'), findsNothing);
      await _tab(tester, 'Home');
      expect(
        find.textContaining(
          'Welcome back, ${fixture.identity['display_name']}',
        ),
        findsOneWidget,
      );
      await _tab(tester, 'Account');
      expect(
        find.text(fixture.identity['display_name']! as String),
        findsOneWidget,
      );
      expect(find.text('Switch account'), findsOneWidget);
      await tester.tap(find.text('Student Profile'));
      await tester.pumpAndSettle();
      expect(find.text('Username'), findsOneWidget);
      expect(find.text('Edit profile'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Account Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign out all sessions'));
      await tester.pumpAndSettle();
      expect(find.text('Signed out from all sessions.'), findsOneWidget);
      await _tab(tester, 'My Learning');
      expect(find.text('Backend course'), findsNothing);
      expect(
        routes.where((route) => route.endsWith('/logout-all')),
        hasLength(1),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

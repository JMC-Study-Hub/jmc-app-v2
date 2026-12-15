import 'dart:async';
import 'dart:convert';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_repository/accounts_repository.dart';
import 'package:jmc_app_v2/features/catalogue/cached_catalogue_repository.dart';
import 'package:jmc_app_v2/features/courses_access/free_enrollment_preparation.dart';
import 'package:jmc_app_v2/features/courses_contract/course_fixture_adapter.dart';
import 'package:jmc_app_v2/features/courses_contract/course_responses.dart';
import 'package:jmc_app_v2/features/remote_demo/remote_demo_backend.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/features/learner/authenticated_my_learning.dart';
import 'package:jmc_app_v2/main.dart';
import 'package:jmc_app_v2/shared/json_client.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;

const _fixtureBase = 'https://review.example.com/wp-json/jmc-mobile/v1';
const _bootstrapPath = '/wp-json/jmc-mobile/v1/app/bootstrap';
const _learningPath = '/wp-json/jmc-mobile/v1/learning';
const _loginPath = '/wp-json/jmc-mobile/v1/auth/login';
const _refreshPath = '/wp-json/jmc-mobile/v1/auth/refresh';

final _login = LoginRequest(identifier: 'reviewer', password: 'only a fixture');

JsonResponse _success(Map<String, Object?> data) =>
    (status: 200, payload: jsonDecode(fixture.success(data)));

JsonResponse _session({bool rotated = false, int id = 8983}) => _success({
  ...fixture.session(rotated: rotated),
  'session_expires_at': '2099-01-01T00:00:00+00:00',
  'user': {'id': id, 'display_name': 'Reviewer $id'},
});

Map<String, Object?> _bootstrap({bool email = true}) => {
  ...fixture.bootstrap,
  'features': {
    ...fixture.bootstrap['features']! as Map<String, Object?>,
    'email_login': email,
    'free_enrollment': true,
  },
  'registration_url': 'https://review.example.com/register',
};

JsonResponse _learning({int page = 1, String? title}) => _success({
  'items': [
    if (title != null)
      {
        'id': 26539,
        'title': title,
        'slug': 'course-fixture',
        'thumbnail_url': null,
        'categories': <Object?>[],
        'tags': <Object?>[],
        'pricing': null,
      },
  ],
  'pagination': {
    'page': page,
    'per_page': 20,
    'total_items': 21,
    'total_pages': 2,
    'counts_are_candidates': true,
  },
});

RemoteDemoBackend _demo(JsonRequest request) => RemoteDemoBackend(
  suppliedBase: _fixtureBase,
  approvedBase: _fixtureBase,
  request: request,
);

void main() {
  test(
    'remote destination is exact, HTTPS and separately authorized',
    () async {
      expect(authorizedStagingBase('$_fixtureBase/', _fixtureBase), isNotNull);
      for (final value in [
        _fixtureBase.replaceFirst('https:', 'http:'),
        _fixtureBase.replaceFirst('review.example.com', 'jmcstudyhub.com'),
        _fixtureBase.replaceFirst('review.example.com', 'www.jmcstudyhub.com'),
        _fixtureBase.replaceFirst('review.example.com', 'jmc-dev.local'),
        _fixtureBase.replaceFirst('review.example.com', '127.0.0.1'),
        _fixtureBase.replaceFirst('review.example.com', 'a@review.example.com'),
        _fixtureBase.replaceFirst(
          'review.example.com',
          'review.example.com:65536',
        ),
        '$_fixtureBase?x=1',
        '$_fixtureBase#',
        '$_fixtureBase/../v1',
        '$_fixtureBase\n',
      ]) {
        expect(authorizedStagingBase(value, value), isNull, reason: value);
      }
      final demo = RemoteDemoBackend(
        suppliedBase: _fixtureBase,
        approvedBase: _fixtureBase.replaceFirst('review', 'other'),
        request: (_, _, {body, bearer, onResponse}) async =>
            throw StateError('Unexpected network request'),
      );
      addTearDown(demo.session.dispose);
      await demo.check();
      await demo.session.login(_login);
      expect(demo.status, RemoteDemoStatus.unauthorized);
      expect(demo.session.accountScope, isNull);
    },
  );

  test(
    'bootstrap blocks credentials until trusted and honors feature flags',
    () async {
      var calls = 0;
      var enabled = false;
      final demo = _demo((method, uri, {body, bearer, onResponse}) async {
        calls++;
        expect(
          (method, uri.path, body, bearer),
          ('GET', _bootstrapPath, null, null),
        );
        return _success(_bootstrap(email: enabled));
      });
      addTearDown(demo.session.dispose);
      await demo.session.login(_login);
      expect(calls, 0);
      await demo.check();
      await demo.session.login(_login);
      expect(demo.status, RemoteDemoStatus.signInDisabled);
      expect(calls, 1);
      enabled = true;
      await demo.check();
      expect(demo.status, RemoteDemoStatus.ready);
      await expectLater(
        demo.send(AccountsEndpoints.googleChallenge, const NoAccountsBody()),
        throwsA(isA<AccountsFixtureOffline>()),
      );
      expect(calls, 2);
    },
  );

  test(
    'My Learning bearer read refreshes once and rejects a superseded account response',
    () async {
      final retired = fixture.session()['access_token'];
      final rotated = fixture.session(rotated: true)['access_token'];
      final pending = Completer<JsonResponse>();
      var loginCount = 0;
      var learningCalls = 0;
      final demo = _demo((method, uri, {body, bearer, onResponse}) async {
        expect(uri.origin, 'https://review.example.com');
        switch (uri.path) {
          case _bootstrapPath:
            return _success(_bootstrap());
          case _loginPath:
            return _session(id: ++loginCount == 1 ? 8983 : 8984);
          case _refreshPath:
            expect(body, {'refresh_token': fixture.session()['refresh_token']});
            return _session(rotated: true);
          case _learningPath:
            expect((method, body), ('GET', null));
            learningCalls++;
            if (learningCalls == 1) {
              expect(uri.query, 'page=1&per_page=20');
              expect(bearer, retired);
              return (
                status: 401,
                payload: jsonDecode(fixture.jmcError('TOKEN_EXPIRED')),
              );
            }
            expect(bearer, rotated);
            if (learningCalls == 2) return _learning();
            expect(uri.query, 'page=2&per_page=20');
            return pending.future;
          default:
            throw StateError('Unexpected route');
        }
      });
      addTearDown(demo.session.dispose);
      await demo.check();
      await demo.session.login(_login);
      final first =
          (await demo.courses!.learning()) as AccountsSuccess<LearningResponse>;
      expect(first.data.items, isEmpty);
      expect(first.data.pagination.totalPages, 2);
      final stale = demo.courses!.learning(page: 2);
      await demo.session.login(_login);
      expect(demo.session.presentation.identity?.id, 8984);
      pending.complete(_learning(page: 2, title: 'Previous account course'));
      expect(await stale, isNull);
      expect(learningCalls, 3);
    },
  );

  testWidgets('guest demo shows the archive and has no account actions', (
    tester,
  ) async {
    await tester.pumpWidget(
      JmcApp.guestDemo(repository: CachedCatalogueRepository.bundled()),
    );
    await tester.pumpAndSettle();
    expect(find.text('Saved JMC Study Hub catalogue'), findsOneWidget);
    await tester.tap(find.widgetWithText(NavigationDestination, 'My Learning'));
    await tester.pumpAndSettle();
    expect(find.text('Sign-in is currently unavailable.'), findsOneWidget);
    expect(find.text('Sign in'), findsNothing);
    await tester.tap(find.widgetWithText(NavigationDestination, 'Account'));
    await tester.pumpAndSettle();
    expect(
      find.text('Account actions are unavailable in Guest Mode.'),
      findsOneWidget,
    );
    expect(find.text('Register'), findsNothing);
    expect(find.text('Sign in'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.byTooltip('Profile menu'));
    await tester.pumpAndSettle();
    expect(find.text('Help and Support'), findsWidgets);
    expect(find.text('Sign in'), findsNothing);
    expect(find.text('Sign up'), findsNothing);
  });

  testWidgets('guest demo shows archived course details', (tester) async {
    await tester.pumpWidget(
      JmcApp.guestDemo(repository: CachedCatalogueRepository.bundled()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(NavigationDestination, 'Courses'));
    await tester.pumpAndSettle();
    const title =
        'UGC NET Mass Communication & Journalism Full Course in (Hindi)';
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
    expect(find.text(title), findsOneWidget);
    expect(find.byIcon(Icons.image_not_supported_outlined), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Categories'), 220);
    await tester.pumpAndSettle();
    expect(find.text('Exam Preparation'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Tags'), 220);
    await tester.pumpAndSettle();
    expect(find.text('Journalism'), findsOneWidget);
    expect(find.text('Curriculum'), findsNothing);
    expect(find.textContaining('Description is unavailable'), findsNothing);
    expect(find.text('Advertised previews'), findsNothing);
    expect(find.textContaining('/ 5'), findsNothing);
  });

  testWidgets(
    'native details accept optional metadata from a supplied offline reader',
    (tester) async {
      final reads = <int>[];
      final details = NativeCourseDetailsRepository((courseId) async {
        reads.add(courseId);
        return {
          'code': 'tutor_read_course',
          'data': {
            'course_duration': [
              {'hours': '2', 'minutes': 15},
            ],
            'course_level': ['beginner'],
            'course_benefits': [
              '<p>Verified details supplied by the reader.</p>',
            ],
            'course_requirements': [
              '<img src="https://example.test/unsafe.png">',
            ],
            'course_target_audience': <Object?>[],
            'course_material_includes': ['Reference notes'],
            'video': ['private video metadata'],
            'course_settings': ['private settings'],
          },
        };
      });
      await tester.pumpWidget(
        JmcApp.guestDemo(
          repository: CachedCatalogueRepository(
            readCache: () async => null,
            readBundledSnapshot: () async => File(
              'assets/catalogue/jmc_catalogue_snapshot.json',
            ).readAsStringSync(),
          ),
          nativeDetails: details,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(NavigationDestination, 'Courses'));
      await tester.pumpAndSettle();
      expect(reads, isEmpty);
      await tester.tap(
        find.text(
          'UGC NET Mass Communication & Journalism Full Course in (Hindi)',
        ),
      );
      await tester.pumpAndSettle();
      expect(reads, [173275]);
      expect(find.text('2 hr 15 min'), findsOneWidget);
      expect(find.text('Beginner'), findsOneWidget);
      expect(
        find.text('Verified details supplied by the reader.'),
        findsOneWidget,
      );
      expect(find.text('Reference notes'), findsOneWidget);
      expect(find.text('Requirements'), findsNothing);
      expect(find.textContaining('private'), findsNothing);
    },
  );

  testWidgets(
    'authenticated My Learning still pages past empty candidate pages',
    (tester) async {
      final demo = _demo((method, uri, {body, bearer, onResponse}) async {
        switch (uri.path) {
          case _bootstrapPath:
            return _success(_bootstrap());
          case _loginPath:
            return _session();
          case _learningPath:
            expect(bearer, fixture.session()['access_token']);
            return uri.queryParameters['page'] == '1'
                ? _learning()
                : _learning(page: 2, title: 'Authoritative course card');
          default:
            throw StateError('Unexpected route');
        }
      });
      addTearDown(demo.session.dispose);
      await demo.check();
      await demo.session.login(_login);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AuthenticatedMyLearning(
              repository: demo.courses!,
              active: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('No courses were returned on this page.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Next page'));
      await tester.pumpAndSettle();
      expect(find.text('Authoritative course card'), findsOneWidget);
      expect(find.text('Candidate page 2 of 2'), findsOneWidget);
    },
  );

  test(
    'fixture enrolment prevents duplicates and runs both reads independently',
    () async {
      final demo = _demo(
        (_, uri, {body, bearer, onResponse}) async =>
            uri.path == _bootstrapPath ? _success(_bootstrap()) : _session(),
      );
      addTearDown(demo.session.dispose);
      await demo.check();
      await demo.session.login(_login);
      final confirmation = Completer<CoursesFixtureResponse>();
      final entitlement = Completer<void>();
      final learningStarted = Completer<void>();
      var submits = 0;
      final enrollment = FreeEnrollmentPreparation.fixtures(
        session: demo.session,
        freeEnrollmentEnabled: true,
        submitFixture: (request, token) {
          submits++;
          expect(request.method, 'POST');
          expect(request.path, '/courses/26539/enroll');
          expect(request.body, isNull);
          expect(request.query, isEmpty);
          expect(token, fixture.session()['access_token']);
          return confirmation.future;
        },
        refreshEntitlement: (_) async {
          await entitlement.future;
          throw const FormatException('Fixture entitlement unavailable');
        },
        refreshLearning: () async {
          learningStarted.complete();
          return null;
        },
      );
      final first = enrollment.enroll(26539);
      expect(
        (await enrollment.enroll(26539)).outcome,
        FreeEnrollmentOutcome.inProgress,
      );
      confirmation.complete(
        CoursesFixtureResponse.success({
          'course_id': 26539,
          'enrollment_status': 'enrolled',
        }),
      );
      await learningStarted.future;
      entitlement.complete();
      final result = await first;
      expect(result.outcome, FreeEnrollmentOutcome.confirmed);
      expect(result.entitlement, isNull);
      expect(
        (await enrollment.enroll(26539)).outcome,
        FreeEnrollmentOutcome.confirmed,
      );
      expect(submits, 1);
    },
  );

  for (final (status, code, expected) in [
    (401, 'TOKEN_EXPIRED', FreeEnrollmentOutcome.signInRequired),
    (403, 'ACCESS_DENIED', FreeEnrollmentOutcome.denied),
    (409, 'ENROLLMENT_PENDING', FreeEnrollmentOutcome.conflict),
    (503, 'DEPENDENCY_UNAVAILABLE', FreeEnrollmentOutcome.serviceUnavailable),
    (200, '', FreeEnrollmentOutcome.uncertain),
  ]) {
    test(
      'fixture enrolment $status yields $expected without replay or granting access',
      () async {
        var refreshes = 0;
        final demo = _demo((_, uri, {body, bearer, onResponse}) async {
          if (uri.path == _refreshPath) {
            refreshes++;
            return _session(rotated: true);
          }
          return uri.path == _bootstrapPath
              ? _success(_bootstrap())
              : _session();
        });
        addTearDown(demo.session.dispose);
        await demo.check();
        await demo.session.login(_login);
        var submits = 0;
        final enrollment = FreeEnrollmentPreparation.fixtures(
          session: demo.session,
          freeEnrollmentEnabled: true,
          submitFixture: (_, _) async {
            submits++;
            return status == 200
                ? const CoursesFixtureResponse(200, 'malformed')
                : CoursesFixtureResponse.failure(status, code);
          },
          refreshEntitlement: (_) =>
              throw StateError('Unexpected entitlement refresh'),
          refreshLearning: () =>
              throw StateError('Unexpected My Learning refresh'),
        );
        final result = await enrollment.enroll(26539);
        expect(result.outcome, expected);
        expect(result.entitlement, isNull);
        expect(submits, 1);
        expect(refreshes, status == 401 ? 1 : 0);
        if (status == 200 || status == 409 || status == 503) {
          expect((await enrollment.enroll(26539)).outcome, expected);
          expect(submits, 1);
        }
      },
    );
  }
}

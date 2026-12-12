import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_responses.dart';
import 'package:jmc_app_v2/features/accounts_repository/accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/connected_learner.dart';
import 'package:jmc_app_v2/features/auth/auth_presentation.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/features/courses_access/local_learning_controller.dart';
import 'package:jmc_app_v2/features/courses_repository/protected_learning_repository.dart';
import 'package:jmc_app_v2/features/remote_demo/remote_demo_backend.dart';
import 'package:jmc_app_v2/main.dart';
import 'package:jmc_app_v2/shared/json_client.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;

const _origin = 'https://preview.example.org';
const _designatedOrigin = 'https://jmcstudyhub.com';
const _pilot = 'jmc_pilot_01';
const _course = 74628;
const _lesson = 64213;
const _flagNames = RemoteLearningFlags(
  listing: 'fixture_learning',
  reading: 'fixture_reading',
  progress: 'fixture_learning_progress',
  lessonCompletion: 'fixture_lesson_complete',
  courseCompletion: 'fixture_course_complete',
);
final _login = LoginRequest(
  identifier: fixture.fixtureIdentifier,
  password: fixture.fixturePassword,
);

JsonResponse _ok(Map<String, Object?> data) =>
    (status: 200, payload: jsonDecode(fixture.success(data)));

class _Store implements SecureSessionStorage {
  final sessions = <Uri, StoredSession>{};
  @override
  Future<StoredSession?> read(Uri apiOrigin) async => sessions[apiOrigin];
  @override
  Future<void> remove(Uri apiOrigin) async => sessions.remove(apiOrigin);
  @override
  Future<void> write(
    Uri apiOrigin,
    SessionPair session,
    DateTime accessExpiresAt,
  ) async {
    sessions[apiOrigin] = (session: session, accessExpiresAt: accessExpiresAt);
  }
}

class _PreviewBackend {
  _PreviewBackend({
    this.origin = _origin,
    this.designatedPreview = false,
    this.course = _course,
    this.lesson = _lesson,
    this.pilotId = 8993,
    this.pilotIdentifier = _pilot,
  });

  final int course;
  final int lesson;
  final int pilotId;
  final String pilotIdentifier;

  final String origin;
  final bool designatedPreview;
  bool reading = true;
  bool listing = true;
  bool progressRead = true;
  bool lessonWrite = true;
  bool courseWrite = true;
  bool lessonCompleted = false;
  bool courseCompleted = false;
  bool? courseEligibility;
  bool curriculumUnavailable = false;
  bool consentChanged = false;
  int consentRevision = 1;
  final calls = <(String, String)>[];
  final _store = _Store();

  RemoteDemoBackend create({
    RemoteLearningFlags flags = _flagNames,
    bool rich = false,
    ProtectedReadingRequest? richRequest,
  }) => RemoteDemoBackend(
    suppliedBase: '$origin/wp-json/jmc-mobile/v1',
    approvedBase: '$origin/wp-json/jmc-mobile/v1',
    designatedPreview: designatedPreview,
    request: request,
    enableProductionRichReading: rich,
    richRequest: richRequest,
    learningFlags: flags,
    sessionStorage: _store,
  );

  ConnectedLearner learner(RemoteDemoBackend api) => ConnectedLearner(
    accounts: api,
    session: api.session,
    courses: api.courses,
    remoteLearning: api.learningFor,
    remoteMyLearningAvailable: () => api.myLearningAvailable,
    capabilityChanges: api,
    bootstrap: () async {
      await api.check();
      return api.verifiedBootstrap;
    },
  );

  Future<JsonResponse> request(
    String method,
    Uri uri, {
    Map<String, Object?>? body,
    String? bearer,
    void Function(int status, Duration elapsed)? onResponse,
  }) async {
    expect(uri.origin, origin);
    final path = uri.pathSegments.skip(3).join('/');
    calls.add((method, path));
    if (path == 'app/bootstrap') {
      expect((method, bearer, body), ('GET', null, null));
      return _ok({
        ...fixture.bootstrap,
        'features': {
          ...fixture.bootstrap['features']! as Map<String, Object?>,
          'fixture_learning': listing,
          'fixture_reading': reading,
          'fixture_learning_progress': progressRead,
          'fixture_lesson_complete': lessonWrite,
          'fixture_course_complete': courseWrite,
        },
      });
    }
    if (path == 'auth/login') {
      expect((method, bearer), ('POST', null));
      expect(
        body?['identifier'],
        designatedPreview ? pilotIdentifier : fixture.fixtureIdentifier,
      );
      if (designatedPreview) {
        expect(body?['consent_version'], 'fixture-consent-$consentRevision');
        expect(body?['consents'], {'terms_conditions': true});
        if (consentChanged) {
          consentChanged = false;
          consentRevision++;
          return (
            status: 422,
            payload: jsonDecode(fixture.jmcError('CONSENT_REQUIRED')),
          );
        }
      }
      return _ok({
        ...fixture.session(),
        'session_expires_at': '2099-01-02T09:00:00+00:00',
        if (designatedPreview)
          'user': {'id': pilotId, 'display_name': 'Pilot One'},
      });
    }
    if (path == 'auth/login/options') {
      expect((method, bearer, body), ('GET', null, null));
      return _ok({
        ...fixture.loginOptions,
        'consent_version': 'fixture-consent-$consentRevision',
        'fields': [
          {
            'name': 'terms_conditions',
            'title': 'Terms and conditions',
            'required': true,
            'text_only': false,
            'version': 'legacy',
            'html':
                '<a href="https://jmcstudyhub.com/terms-of-service/">Terms and conditions</a>',
          },
        ],
      });
    }
    if (curriculumUnavailable && path == 'courses/$course/curriculum') {
      return (
        status: 503,
        payload: jsonDecode(fixture.jmcError('DEPENDENCY_UNAVAILABLE')),
      );
    }
    expect(bearer, fixture.session()['access_token']);
    expect(body, isNull);
    return switch ((method, path)) {
      ('GET', 'auth/me') => _ok(
        designatedPreview
            ? {
                'user': {'id': pilotId, 'display_name': 'Pilot One'},
              }
            : fixture.currentUser,
      ),
      ('POST', 'auth/logout') => _ok(fixture.revoked),
      ('GET', 'learning') => _learning(uri),
      ('GET', final resource) when resource == 'courses/$course/entitlement' =>
        _ok({'course_id': course, 'entitled': true, 'reason': null}),
      ('GET', final resource) when resource == 'courses/$course/curriculum' =>
        _ok({
          'course_id': course,
          'access_mode': 'enrolled',
          'topics': [
            {
              'id': 713,
              'title': 'Verified curriculum',
              'items': [_item()],
            },
          ],
          'next_item_id': lessonCompleted ? null : lesson,
          'progress': _progress(),
        }),
      ('GET', final resource) when resource == 'lessons/$lesson' => _ok({
        ..._item(),
        'course_id': course,
        'content_html': '<p>Authoritative remote reading.</p>',
      }),
      ('GET', final resource) when resource == 'courses/$course/completion' =>
        _completion(),
      ('POST', final resource) when resource == 'lessons/$lesson/complete' =>
        _completeLesson(),
      ('POST', final resource) when resource == 'courses/$course/complete' =>
        _completeCourse(),
      _ => throw StateError('Unexpected fixture route'),
    };
  }

  JsonResponse _learning(Uri uri) {
    expect(uri.query, 'page=1&per_page=20');
    return _ok({
      'items': [
        {
          'id': course,
          'title': 'Verified remote enrolment',
          'slug': 'remote-enrolment',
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
        'counts_are_candidates': !designatedPreview,
      },
    });
  }

  Map<String, Object?> _item() => {
    'id': lesson,
    'title': 'Verified remote lesson',
    'type': 'lesson',
    'lesson_type': 'reading',
    'access': 'available',
    'completed': lessonCompleted,
  };

  Map<String, Object?> _progress() => {
    'completed_items': lessonCompleted ? 1 : 0,
    'total_items': 1,
    'percent': lessonCompleted ? 100 : 0,
  };

  JsonResponse _completion() => _ok({
    'course_id': course,
    'completed': courseCompleted,
    'can_complete': (courseEligibility ?? lessonCompleted) && !courseCompleted,
    'progress': _progress(),
  });

  JsonResponse _completeLesson() {
    lessonCompleted = true;
    return _ok({'course_id': course, 'lesson_id': lesson, 'completed': true});
  }

  JsonResponse _completeCourse() {
    expect(lessonCompleted, isTrue);
    courseCompleted = true;
    return _completion();
  }
}

Future<void> _loginPilot(
  RemoteDemoBackend api, {
  String identifier = _pilot,
}) async {
  final result = await api.send(
    AccountsEndpoints.loginOptions,
    const NoAccountsBody(),
  );
  final options = (result as AccountsSuccess<LoginOptions>).data;
  await api.session.login(
    LoginRequest(
      identifier: identifier,
      password: fixture.fixturePassword,
      consent: ConsentSubmission(
        options: options,
        choices: {'terms_conditions': true},
      ),
    ),
  );
}

void main() {
  for (final (pilot, identity, course, lesson, otherCourse, otherLesson) in [
    ('jmc_pilot_01', 8993, 178430, 178432, 173275, 173375),
    ('jmc_pilot_02', 8994, 173275, 173375, 178430, 178432),
  ]) {
    test(
      'production rich reading is scoped to approved pilot $identity',
      () async {
        final fixtureBackend = _PreviewBackend(
          origin: _designatedOrigin,
          designatedPreview: true,
          pilotId: identity,
          pilotIdentifier: pilot,
          course: course,
          lesson: lesson,
        );
        var status = 200;
        var richReads = 0;
        var imageReads = 0;
        var malformed = false;
        const imageKey = 'approvedImage';
        const png =
            'iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAIAAAB7QOjdAAAAD0lEQVR4nGP4z8DA8J8BAAf/Af8Bf4mnAAAAAElFTkSuQmCC';
        final api = fixtureBackend.create(
          rich: true,
          flags: const RemoteLearningFlags(),
          richRequest: (uri, {required bearer, imageKey, onResponse}) async {
            expect(
              uri,
              Uri.parse(
                '$_designatedOrigin/wp-json/jmc-mobile/v1/lessons/$lesson',
              ),
            );
            expect(bearer, fixture.session()['access_token']);
            if (imageKey != null) {
              imageReads++;
              expect(imageKey, 'approvedImage');
              return _ok({
                'lesson_id': lesson,
                'image': {
                  'key': imageKey,
                  'mime_type': 'image/png',
                  'width': 2,
                  'height': 1,
                  'content_base64': png,
                },
              });
            }
            richReads++;
            if (status != 200)
              return (
                status: status,
                payload: jsonDecode(
                  fixture.jmcError(
                    status == 403 ? 'CONTENT_LOCKED' : 'UNSUPPORTED_FORMAT',
                  ),
                ),
              );
            return _ok({
              ...fixtureBackend._item(),
              'course_id': malformed ? otherCourse : course,
              'content_format': 'rich_html_v1',
              'content_html':
                  '<p>समाचार और English</p><img src="jmc-image:approvedImage">',
              'images': [
                {
                  'key': 'approvedImage',
                  'mime_type': 'image/png',
                  'width': 2,
                  'height': 1,
                },
              ],
            });
          },
        );
        final learner = fixtureBackend.learner(api);
        addTearDown(learner.dispose);
        await api.check();
        await _loginPilot(api, identifier: pilot);
        expect(api.learningFor(course), isNull);
        await api.courses!.learning();
        expect(api.learningFor(otherCourse), isNull);
        final repository = api.learningFor(course)! as RichLearningRepository;
        final controller = LocalLearningController(repository);
        addTearDown(controller.dispose);
        await controller.openLesson(lesson);
        final reading = controller.lesson!;
        expect(reading.richContent?.images.keys, [imageKey]);
        expect(await repository.lesson(otherLesson), isNull);
        expect(await controller.loadReadingImage('unissued'), isNull);
        final data = await Future.wait([
          controller.loadReadingImage(imageKey),
          controller.loadReadingImage(imageKey),
        ]);
        expect(data[0], base64Decode(png));
        expect(data[1], base64Decode(png));
        expect(imageReads, 1);
        expect(await repository.completeLesson(lesson), isNull);
        expect(await repository.completeCourse(), isNull);

        status = 403;
        await controller.openLesson(lesson);
        expect(controller.lesson, isNull);
        expect(await repository.image(reading, imageKey), isNull);
        expect(
          fixtureBackend.calls.where((call) => call.$2 == 'lessons/$lesson'),
          isEmpty,
        );

        status = 200;
        malformed = true;
        await controller.openLesson(lesson);
        expect(controller.lesson, isNull);
        expect(
          fixtureBackend.calls.where((call) => call.$2 == 'lessons/$lesson'),
          isEmpty,
        );

        status = 406;
        await controller.openLesson(lesson);
        expect(controller.lesson?.richContent, isNull);
        expect(
          controller.lesson?.contentHtml,
          contains('Authoritative remote reading.'),
        );
        expect(richReads, 4);
        expect(
          fixtureBackend.calls.where((call) => call.$2 == 'lessons/$lesson'),
          hasLength(1),
        );

        await api.session.signOut();
        expect(controller.lesson, isNull);
        expect(await repository.image(reading, imageKey), isNull);
        expect(
          fixtureBackend.calls
              .where((call) => call.$1 == 'POST')
              .map((call) => call.$2),
          ['auth/login', 'auth/logout'],
        );
      },
    );
  }

  test(
    'designated pilot restores via Accounts and logout removes its secure slot',
    () async {
      final server = _PreviewBackend(
        origin: _designatedOrigin,
        designatedPreview: true,
      );
      final first = server.create();
      await first.check();
      await _loginPilot(first);
      expect(first.session.presentation.identity?.id, 8993);
      first.session.dispose();
      final second = server.create();
      final learner = server.learner(second);
      addTearDown(learner.dispose);
      await learner.restoreSession();
      expect(second.session.presentation.identity?.id, 8993);
      expect(server.calls.last, ('GET', 'auth/me'));
      expect(second.learningFor(_course), isNull);
      await second.session.signOut();
      expect(server.calls.last, ('POST', 'auth/logout'));
      expect(server._store.sessions, isEmpty);
    },
  );

  testWidgets(
    'consent rejection reloads an unchecked schema without retrying login',
    (tester) async {
      final server = _PreviewBackend(
        origin: _designatedOrigin,
        designatedPreview: true,
      )..consentChanged = true;
      final api = server.create();
      addTearDown(api.session.dispose);
      await api.check();
      await tester.pumpWidget(
        MaterialApp(
          home: LoginPage.session(
            form: SessionLoginForm(
              repository: api,
              session: api.session,
              openPreviewTerms: () async => true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final checkbox = find.byType(CheckboxListTile);
      expect(tester.widget<CheckboxListTile>(checkbox).value, isFalse);
      expect(
        find.widgetWithText(TextButton, 'Terms and conditions'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField).first, _pilot);
      await tester.enterText(
        find.byType(TextField).last,
        fixture.fixturePassword,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pumpAndSettle();
      expect(server.calls.where((call) => call.$1 == 'POST'), isEmpty);
      await tester.tap(checkbox);
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(checkbox).value, isFalse);
      expect(
        server.calls.where((call) => call == ('GET', 'auth/login/options')),
        hasLength(2),
      );
      expect(server.calls.where((call) => call.$1 == 'POST'), [
        ('POST', 'auth/login'),
      ]);
    },
  );

  test('designated preview authorization accepts only the exact HTTPS API', () {
    const base = '$_designatedOrigin/wp-json/jmc-mobile/v1';
    expect(authorizedStagingBase(base, base), isNull);
    expect(
      authorizedStagingBase(base, base, designatedPreview: true),
      Uri.parse(base),
    );
    for (final value in [
      '$_designatedOrigin:8443/wp-json/jmc-mobile/v1',
      'https://www.jmcstudyhub.com/wp-json/jmc-mobile/v1',
      'https://jmcstudyhub.com.preview.example.org/wp-json/jmc-mobile/v1',
      '$_designatedOrigin/wp-json/wp/v2',
      '$base?alternate=1',
    ]) {
      expect(
        authorizedStagingBase(value, value, designatedPreview: true),
        isNull,
      );
      expect(
        authorizedStagingBase(value, base, designatedPreview: true),
        isNull,
      );
    }
  });

  test('designated preview never sends completion writes', () async {
    final server = _PreviewBackend(
      origin: _designatedOrigin,
      designatedPreview: true,
    );
    final api = server.create();
    addTearDown(api.session.dispose);
    await api.check();
    await _loginPilot(api);
    expect(api.learningFor(_course), isNull);
    await api.courses!.learning();
    final repository = api.learningFor(_course)!;
    final controller = LocalLearningController(repository);
    addTearDown(controller.dispose);
    await controller.refresh();
    await controller.openLesson(_lesson);
    expect(controller.lesson?.id, _lesson);
    expect(controller.canCompleteLesson, isFalse);
    expect(await repository.completeLesson(_lesson), isNull);
    server.lessonCompleted = true;
    await controller.refresh();
    expect(controller.progress?.percent, 100);
    expect(controller.completion?.canComplete, isTrue);
    expect(controller.canCompleteCourse, isFalse);
    expect(await repository.completeCourse(), isNull);
    expect(server.calls.where((call) => call.$1 == 'POST'), [
      ('POST', 'auth/login'),
    ]);
    expect(server._store.sessions.keys, [Uri.parse(_designatedOrigin)]);
  });

  test(
    'production read policy supports progress with all learning and write flags false',
    () async {
      final server =
          _PreviewBackend(origin: _designatedOrigin, designatedPreview: true)
            ..listing = false
            ..reading = false
            ..progressRead = false
            ..lessonWrite = false
            ..courseWrite = false;
      final api = server.create();
      addTearDown(api.session.dispose);
      await api.check();
      await api.session.login(
        LoginRequest(identifier: _pilot, password: fixture.fixturePassword),
      );
      expect(api.session.presentation.identity, isNull);
      await _loginPilot(api);
      expect(api.session.presentation.identity?.id, 8993);
      expect(api.myLearningAvailable, isTrue);
      expect(api.learningFor(_course), isNull);
      await api.courses!.learning();
      final controller = LocalLearningController(api.learningFor(_course)!);
      addTearDown(controller.dispose);
      await controller.refresh();
      expect(controller.progress?.percent, 0);
      await controller.openLesson(_lesson, resume: true);
      expect(controller.lesson?.id, _lesson);
      server.curriculumUnavailable = true;
      await controller.openLesson(_lesson);
      expect(controller.lesson, isNull);
      expect(controller.progress, isNull);
      expect(api.learningFor(_course + 1), isNull);
      expect(
        server.calls,
        isNot(contains(('GET', 'courses/$_course/entitlement'))),
      );
    },
  );

  test(
    'unbound release flags keep protected requests disabled after login',
    () async {
      final server = _PreviewBackend();
      final api = server.create(flags: const RemoteLearningFlags());
      addTearDown(api.session.dispose);
      await api.check();
      await api.session.login(_login);
      expect(api.session.presentation.identity?.id, 101);
      expect(api.myLearningAvailable, isFalse);
      expect(api.learningFor(_course), isNull);
      await api.courses!.learning();
      expect(server.calls, [('GET', 'app/bootstrap'), ('POST', 'auth/login')]);
    },
  );

  test(
    'remote enrolled progress and completion use the native controller and empty bodies',
    () async {
      final fixture = _PreviewBackend();
      final api = fixture.create();
      addTearDown(api.session.dispose);
      await api.check();
      await api.session.login(_login);
      final repository = api.learningFor(_course)!;
      expect(await repository.lesson(_lesson), isNull);
      expect(await repository.curriculum(), isNull);
      final controller = LocalLearningController(repository);
      addTearDown(controller.dispose);
      await controller.refresh();
      expect(controller.nextLessonId, _lesson);
      expect(controller.progress?.percent, 0);
      expect(await repository.completeLesson(_lesson), isNull);
      expect(await repository.completeCourse(), isNull);
      await controller.openLesson(_lesson, resume: true);
      expect(controller.lesson?.id, _lesson);
      await controller.completeLesson();
      expect(controller.progress?.percent, 100);
      expect(controller.completion?.completed, isFalse);
      expect(controller.canCompleteCourse, isTrue);
      await controller.completeCourse();
      expect(controller.completion?.completed, isTrue);
      expect(fixture.calls.where((call) => call.$1 == 'POST'), [
        ('POST', 'auth/login'),
        ('POST', 'lessons/$_lesson/complete'),
        ('POST', 'courses/$_course/complete'),
      ]);
    },
  );

  test(
    'lesson completion remains independent of progress and course completion',
    () async {
      final server = _PreviewBackend()
        ..progressRead = false
        ..courseWrite = false;
      final api = server.create();
      addTearDown(api.session.dispose);
      await api.check();
      await api.session.login(_login);
      final controller = LocalLearningController(api.learningFor(_course)!);
      addTearDown(controller.dispose);
      await controller.refresh();
      expect(controller.progress, isNull);
      expect(controller.nextLessonId, _lesson);
      await controller.openLesson(_lesson);
      expect(controller.canCompleteLesson, isTrue);
      await controller.completeLesson();
      expect(controller.lesson?.completed, isTrue);
      expect(controller.progress, isNull);
      expect(controller.canCompleteCourse, isFalse);
      expect(
        server.calls,
        isNot(contains(('GET', 'courses/$_course/completion'))),
      );
      expect(server.calls.where((call) => call.$1 == 'POST'), [
        ('POST', 'auth/login'),
        ('POST', 'lessons/$_lesson/complete'),
      ]);
    },
  );

  test(
    'formal completion requires server eligibility even at 100 percent',
    () async {
      final server = _PreviewBackend()
        ..progressRead = false
        ..lessonWrite = false
        ..lessonCompleted = true
        ..courseEligibility = false;
      final api = server.create();
      addTearDown(api.session.dispose);
      await api.check();
      await api.session.login(_login);
      final repository = api.learningFor(_course)!;
      final controller = LocalLearningController(repository);
      addTearDown(controller.dispose);
      await controller.refresh();
      expect(controller.curriculum?.progress.percent, 100);
      expect(controller.progress, isNull);
      expect(controller.canCompleteCourse, isFalse);
      expect(await repository.completeCourse(), isNull);
      await controller.completeCourse();
      expect(
        server.calls,
        isNot(contains(('POST', 'courses/$_course/complete'))),
      );

      server.courseEligibility = true;
      await controller.refresh();
      expect(controller.canCompleteCourse, isTrue);
      await controller.completeCourse();
      expect(controller.completion?.completed, isTrue);
      expect(controller.progress, isNull);
      expect(server.calls.where((call) => call.$1 == 'POST'), [
        ('POST', 'auth/login'),
        ('POST', 'courses/$_course/complete'),
      ]);
    },
  );

  test(
    'capability updates gate listing, reading, completion and excluded Account actions',
    () async {
      final fixture = _PreviewBackend()..lessonWrite = false;
      final api = fixture.create();
      addTearDown(api.session.dispose);
      expect(api.learningFor(_course), isNull);
      await api.check();
      await api.session.login(_login);
      final learning = api.learningFor(_course)!;
      await learning.entitlement();
      await learning.curriculum();
      expect(await learning.completeLesson(_lesson), isNull);
      expect(await learning.lesson(999999), isNull);
      fixture.reading = false;
      fixture.listing = false;
      await api.check();
      expect(await learning.lesson(_lesson), isNull);
      expect(
        await api.courses!.learning(),
        isNot(isA<AccountsSuccess<Object?>>()),
      );
      await expectLater(
        api.send(
          AccountsEndpoints.profile,
          const NoAccountsBody(),
          accessToken:
              fixture._store.sessions[Uri.parse(_origin)]!.session.accessToken,
        ),
        throwsA(isA<AccountsFixtureOffline>()),
      );
      expect(fixture.calls, [
        ('GET', 'app/bootstrap'),
        ('POST', 'auth/login'),
        ('GET', 'courses/$_course/entitlement'),
        ('GET', 'courses/$_course/curriculum'),
        ('GET', 'app/bootstrap'),
      ]);
    },
  );

  test(
    'remote saved session verifies against the authorized origin and logout clears it',
    () async {
      final fixture = _PreviewBackend();
      final first = fixture.create();
      await first.check();
      await first.session.login(_login);
      first.session.dispose();
      final second = fixture.create();
      final learner = fixture.learner(second);
      addTearDown(learner.dispose);
      await learner.restoreSession();
      expect(second.session.presentation.identity?.id, 101);
      expect(fixture.calls.last, ('GET', 'auth/me'));
      expect(fixture._store.sessions.keys, [Uri.parse(_origin)]);
      await second.session.signOut();
      expect(fixture._store.sessions, isEmpty);
    },
  );

  testWidgets(
    'read-only remote My Learning shows reading and progress with both mutations disabled',
    (tester) async {
      final fixture = _PreviewBackend()
        ..lessonWrite = false
        ..courseWrite = false;
      final api = fixture.create();
      final learner = fixture.learner(api);
      await api.check();
      await api.session.login(_login);
      await tester.pumpWidget(
        JmcApp.guestDemo(
          repository: const FixtureCourseRepository(),
          connectedLearner: learner,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Notifications'), findsNothing);
      await tester.tap(
        find.widgetWithText(NavigationDestination, 'My Learning'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Verified remote enrolment'), findsOneWidget);
      await tester.tap(find.text('Open curriculum'));
      await tester.pumpAndSettle();
      expect(find.text('Verified curriculum'), findsOneWidget);
      expect(
        find.text('Progress: 0% (0 of 1 items completed)'),
        findsOneWidget,
      );
      await tester.tap(find.text('Continue Learning'));
      await tester.pumpAndSettle();
      expect(find.text('Authoritative remote reading.'), findsOneWidget);
      expect(find.textContaining('Synthetic reading lesson'), findsNothing);
      expect(find.text('Mark Complete'), findsNothing);
      fixture.lessonCompleted = true;
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Learning progress'));
      await tester.pumpAndSettle();
      expect(
        find.text('Progress: 100% (1 of 1 items completed)'),
        findsOneWidget,
      );
      expect(
        find.text('Course completion is unavailable in this preview.'),
        findsOneWidget,
      );
      expect(find.text('Complete Course'), findsNothing);
      expect(fixture.calls, contains(('GET', 'courses/$_course/completion')));
      expect(fixture.calls.where((call) => call.$1 == 'POST'), [
        ('POST', 'auth/login'),
      ]);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

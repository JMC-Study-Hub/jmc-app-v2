import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_responses.dart';
import 'package:jmc_app_v2/features/accounts_repository/accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/connected_learner.dart';
import 'package:jmc_app_v2/features/auth/auth_presentation.dart';
import 'package:jmc_app_v2/features/catalogue/repository.dart';
import 'package:jmc_app_v2/features/catalogue/course_details_page.dart';
import 'package:jmc_app_v2/features/catalogue/course_thumbnail.dart';
import 'package:jmc_app_v2/features/catalogue/guest_thumbnail_cache.dart';
import 'package:jmc_app_v2/features/courses_access/local_learning_controller.dart';
import 'package:jmc_app_v2/features/courses_contract/course_fixture_adapter.dart';
import 'package:jmc_app_v2/features/courses_contract/course_responses.dart';
import 'package:jmc_app_v2/features/courses_contract/course_requests.dart';
import 'package:jmc_app_v2/features/courses_contract/video_grant.dart';
import 'package:jmc_app_v2/features/courses_contract/protected_rich_reading.dart';
import 'package:jmc_app_v2/features/courses_repository/protected_learning_repository.dart';
import 'package:jmc_app_v2/features/courses_repository/session_courses_repository.dart';
import 'package:jmc_app_v2/features/learner/authenticated_my_learning.dart';
import 'package:jmc_app_v2/features/home/home_page.dart';
import 'package:jmc_app_v2/features/learner/learner_presentation.dart';
import 'package:jmc_app_v2/features/learner/protected_vimeo_view.dart';
import 'package:jmc_app_v2/features/learner/reading_lesson_preview.dart';
import 'package:jmc_app_v2/features/learner/enrolled_curriculum_page.dart';
import 'package:jmc_app_v2/features/learner/curriculum_lesson_card.dart';
import 'package:jmc_app_v2/features/remote_demo/remote_demo_backend.dart';
import 'package:jmc_app_v2/main.dart';
import 'package:jmc_app_v2/shared/json_client.dart';
import 'package:jmc_app_v2/shared/jmc_theme.dart';
import 'package:jmc_app_v2/shared/jmc_logo.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;
import 'fixtures/ui_refinement_capture.dart';
import 'fixtures/stage_a_rc1.dart';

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

Map<String, Object?> _videoEligibility({
  bool hasVideo = true,
  bool eligible = true,
  String service = 'available',
  String? reason,
}) => {
  'has_video': hasVideo,
  'has_supported_video': hasVideo,
  'eligible': eligible,
  'service_available': service == 'available',
  'service_status': service,
  'lesson_access': 'available',
  'content_drip_locked': false,
  'can_play': eligible && service == 'available',
  'reason_code': reason,
};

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
  bool lessonUnavailable = false;
  String? videoGrantFailure;
  bool distinctVideoGrants = false;
  bool accountRevoked = false;
  String? videoReadingFailure;
  Object? videoEligibility = _videoEligibility();
  bool learningDenied = false;
  bool learningUnavailable = false;
  Completer<void>? holdMe;
  Completer<void>? holdRefresh;
  bool rotated = false;
  Completer<void>? holdLearning;
  Map<String, Object?> learningCardFields = const {};
  Map<String, Object?>? stageACurriculumOverride;
  bool generalAcademic = false;
  bool completionHold = false;
  bool completionDenied = false;
  bool lockedLesson = false;
  String? failCompletionWrite;
  bool commitBeforeFailure = false;
  bool replyAlreadyCompleted = false;
  int? replacementActor;
  Completer<void>? holdCompletionWrite;
  Completer<void>? completionDispatched;
  Completer<void>? holdCompletionRead;
  List<int> extraLearningCourses = const [];
  ({Completer<void> entered, Completer<JsonResponse> response})? holdCurriculum;
  int progressTotal = 1;
  bool consentChanged = false;
  int consentRevision = 1;
  final calls = <(String, String)>[];
  final _store = _Store();

  RemoteDemoBackend create({
    RemoteLearningFlags flags = _flagNames,
    bool rich = false,
    bool video = false,
    bool productionAccounts = false,
    bool stageA = false,
    ProtectedReadingRequest? richRequest,
    DateTime Function()? clock,
  }) => RemoteDemoBackend(
    suppliedBase: '$origin/wp-json/jmc-mobile/v1',
    approvedBase: '$origin/wp-json/jmc-mobile/v1',
    designatedPreview: designatedPreview,
    productionAccounts: productionAccounts,
    enableStageARead: stageA,
    enableGeneralAcademic: generalAcademic,
    request: request,
    enableProductionRichReading: rich,
    enableProductionVideoPilot: video,
    richRequest:
        richRequest ??
        (uri, {required bearer, imageKey, onResponse}) =>
            request('GET', uri, bearer: bearer),
    learningFlags: flags,
    sessionStorage: _store,
    clock: clock,
  );

  ConnectedLearner learner(RemoteDemoBackend api) => ConnectedLearner(
    accounts: api,
    session: api.session,
    courses: api.courses,
    remoteLearning: api.learningFor,
    remoteMyLearningAvailable: () => api.myLearningAvailable,
    capabilityChanges: api,
    productionAccounts: api.productionAccounts,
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
    expectSync(uri.origin, origin);
    final path = uri.pathSegments.skip(3).join('/');
    calls.add((method, path));
    if (path == 'app/bootstrap') {
      expectSync((method, bearer, body), ('GET', null, null));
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
    if (holdMe case final hold? when path == 'auth/me') {
      holdMe = null;
      await hold.future;
    }
    if (holdLearning case final hold? when path == 'learning') {
      holdLearning = null;
      await hold.future;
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
      rotated = false;
      return _ok({
        ...fixture.session(),
        'session_expires_at': '2099-01-02T09:00:00+00:00',
        if (designatedPreview)
          'user': {
            'id': replacementActor ?? pilotId,
            'display_name': 'Pilot One',
          },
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
    if (path == 'auth/refresh') {
      expectSync((method, bearer), ('POST', null));
      expectSync(body, {'refresh_token': fixture.session()['refresh_token']});
      expectSync(rotated, isFalse);
      if (holdRefresh case final hold?) {
        holdRefresh = null;
        await hold.future;
      }
      rotated = true;
      return _ok({
        ...fixture.session(rotated: true),
        'session_expires_at': '2099-01-02T09:00:00+00:00',
        if (designatedPreview)
          'user': {'id': pilotId, 'display_name': 'Pilot One'},
      });
    }
    if (curriculumUnavailable && path == 'courses/$course/curriculum') {
      return (
        status: 503,
        payload: jsonDecode(fixture.jmcError('DEPENDENCY_UNAVAILABLE')),
      );
    }
    if (lessonUnavailable && path == 'lessons/$lesson') {
      return (
        status: 503,
        payload: jsonDecode(fixture.jmcError('DEPENDENCY_UNAVAILABLE')),
      );
    }
    if (videoReadingFailure case final failure?
        when path == 'lessons/$lesson') {
      return (status: 403, payload: jsonDecode(fixture.jmcError(failure)));
    }
    expectSync(bearer, fixture.session(rotated: rotated)['access_token']);
    expectSync(body, isNull);
    if (generalAcademic && path.endsWith('/completion')) {
      expectSync(
        (method, uri.hasQuery, uri.hasFragment),
        ('GET', false, false),
      );
      if (completionDenied)
        return (
          status: 403,
          payload: jsonDecode(fixture.jmcError('ACCESS_DENIED')),
        );
      final snapshot = _completion();
      if (holdCompletionRead case final pending?) {
        holdCompletionRead = null;
        await pending.future;
      }
      return snapshot;
    }
    if (generalAcademic && path.endsWith('/complete')) {
      expectSync(
        (method, uri.hasQuery, uri.hasFragment),
        ('POST', false, false),
      );
      return _nativeWrite(formal: path.startsWith('courses/'));
    }
    if (holdCurriculum case final pending?
        when path == 'courses/$course/curriculum/full') {
      holdCurriculum = null;
      pending.entered.complete();
      return pending.response.future;
    }
    if (path == 'learning' && learningDenied) {
      return (
        status: 403,
        payload: jsonDecode(fixture.jmcError('ACCESS_DENIED')),
      );
    }
    if (path == 'learning' && learningUnavailable) {
      return (
        status: 503,
        payload: jsonDecode(fixture.jmcError('DEPENDENCY_UNAVAILABLE')),
      );
    }
    if (videoGrantFailure case final failure?
        when path == 'lessons/$lesson/video/grant') {
      return (
        status: failure == 'SESSION_REVOKED'
            ? 401
            : failure == 'ACCESS_DENIED'
            ? 403
            : 503,
        payload: jsonDecode(fixture.jmcError(failure)),
      );
    }
    if (accountRevoked && path == 'auth/me') {
      return (
        status: 401,
        payload: jsonDecode(fixture.jmcError('SESSION_REVOKED')),
      );
    }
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
      ('GET', final resource)
          when generalAcademic &&
              resource == 'courses/$course/curriculum/full' =>
        _ok({
          'course_id': course,
          'access_mode': 'enrolled',
          'drip_mode': 'off',
          'topics': [
            {
              'id': 713,
              'title': 'Verified curriculum',
              'items': [_nativeItem()],
            },
          ],
          'next_item_id': _nativeNext,
          'progress': _progress(),
        }),
      ('GET', final resource)
          when resource == 'courses/$course/curriculum/full' &&
              stageACurriculumOverride != null =>
        _ok(stageACurriculumOverride!),
      ('GET', 'courses/26580/curriculum/full') => _ok(stageACurriculum),
      ('GET', 'quizzes/26583') => _ok(stageAQuiz),
      ('GET', 'quizzes/26583/attempts') => (
        status: 404,
        payload: {'code': 'rest_no_route'},
      ),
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
        if (designatedPreview && videoEligibility != null)
          'video_playback': videoEligibility,
      }),
      ('GET', final resource) when resource == 'courses/$course/completion' =>
        _completion(),
      ('POST', final resource) when resource == 'lessons/$lesson/video/grant' =>
        _ok({
          'grant': distinctVideoGrants
              ? calls
                    .where((call) => call == ('POST', resource))
                    .length
                    .toRadixString(16)
                    .padLeft(64, '0')
              : 'a' * 64,
          'expires_in': 45,
          'player_url':
              '$origin/wp-json/jmc-mobile/v1/lessons/$lesson/video/player',
          'method': 'POST',
          'content_type': 'application/x-www-form-urlencoded',
        }),
      ('POST', final resource) when resource == 'lessons/$lesson/complete' =>
        _completeLesson(),
      ('POST', final resource) when resource == 'courses/$course/complete' =>
        _completeCourse(),
      _ => throw StateError('Unexpected fixture route'),
    };
  }

  JsonResponse _learning(Uri uri) {
    expectSync(uri.query, 'page=1&per_page=20');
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
          ...learningCardFields,
        },
        for (final id in extraLearningCourses)
          {
            'id': id,
            'title': 'Additional verified enrolment',
            'slug': 'additional-enrolment-$id',
            'thumbnail_url': null,
            'categories': <Object?>[],
            'tags': <Object?>[],
            'pricing': null,
          },
      ],
      'pagination': {
        'page': 1,
        'per_page': 20,
        'total_items': 1 + extraLearningCourses.length,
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
    'total_items': progressTotal,
    'percent': lessonCompleted ? 100 : 0,
  };

  JsonResponse _completion() => _ok({
    'course_id': course,
    'completed': courseCompleted,
    'can_complete':
        (courseEligibility ?? lessonCompleted) &&
        !courseCompleted &&
        !completionHold,
    'progress': _progress(),
    'reconciliation_required': completionHold,
    'next_item_id': _nativeNext,
    'lessons': [
      {
        'lesson_id': lesson,
        'completed': lessonCompleted,
        'can_complete':
            lessonWrite &&
            !lessonCompleted &&
            !courseCompleted &&
            !completionHold &&
            !lockedLesson,
      },
    ],
  });

  int? get _nativeNext => lessonCompleted || lockedLesson ? null : lesson;

  Map<String, Object?> _nativeItem() => {
    ..._item(),
    'native_type': 'lesson',
    'access': lockedLesson ? 'locked' : 'available',
    'mobile_available': !lockedLesson,
    'lesson_type': lockedLesson ? null : 'reading',
    'lock_reason': lockedLesson ? 'CONTENT_LOCKED' : null,
    'unlock_message': lockedLesson ? 'Available after the prerequisite.' : null,
    'quiz_progress': null,
  };

  Future<JsonResponse> _nativeWrite({required bool formal}) async {
    completionDispatched?.complete();
    await holdCompletionWrite?.future;
    if (failCompletionWrite == null || commitBeforeFailure) {
      if (formal) {
        courseCompleted = true;
      } else {
        lessonCompleted = true;
      }
    }
    if (failCompletionWrite case final failure?) {
      return (
        status: failure == 'VIDEO_OR_NATIVE_VALIDATION_DENIED' ? 403 : 503,
        payload: jsonDecode(fixture.jmcError(failure)),
      );
    }
    return _ok({
      'already_completed': replyAlreadyCompleted,
      'state': {
        'course_id': course,
        'items': [_nativeItem()],
        'progress': _progress(),
        'next_item_id': _nativeNext,
        'formal_id': courseCompleted ? 391 : 0,
        'can_complete': lessonCompleted && !courseCompleted,
      },
    });
  }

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

Map<String, Object?> _dynamicOutline(_PreviewBackend server, {int? next}) => {
  'course_id': server.course,
  'access_mode': 'enrolled',
  'drip_mode': 'off',
  'topics': [
    {
      'id': 713,
      'title': 'Verified curriculum',
      'items': [
        {
          ...server._item(),
          'native_type': 'lesson',
          'lock_reason': null,
          'unlock_message': null,
          'mobile_available': true,
          'quiz_progress': null,
        },
        for (final locked in [true, false])
          {
            ...server._item(),
            'id': server.lesson + (locked ? 1 : 2),
            'native_type': 'lesson',
            'access': locked ? 'locked' : 'available',
            'lock_reason': locked ? 'CONTENT_LOCKED' : null,
            'lesson_type': null,
            'unlock_message': null,
            'mobile_available': false,
            'quiz_progress': null,
          },
      ],
    },
  ],
  'next_item_id': next,
  'progress': {'completed_items': 0, 'total_items': 3, 'percent': 0},
};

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

class _CompletionLoopbackOverrides extends HttpOverrides {}

void main() {
  test(
    'Build 20 general academic sends byte-empty completion POSTs over HTTP',
    () async {
      final listener = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => listener.close(force: true));
      final seen = <String>[];
      listener.listen((incoming) async {
        expect(incoming.method, 'POST');
        expect(incoming.uri.hasQuery, false);
        expect(incoming.headers.value('authorization'), 'Bearer ${'a' * 64}');
        for (final header in [
          'cookie',
          'content-type',
          'x-wp-nonce',
          'x-jmc-reading-format',
          'x-jmc-reading-image',
          'x-http-method-override',
        ]) {
          expect(incoming.headers.value(header), isNull);
        }
        expect(incoming.contentLength, 0);
        expect(
          await incoming.fold<int>(0, (size, bytes) => size + bytes.length),
          0,
        );
        seen.add(incoming.uri.path);
        incoming.response.headers.contentType = ContentType.json;
        incoming.response.write('{}');
        await incoming.response.close();
      });
      for (final lesson in [71022, null]) {
        final request = CoursesRequests.nativeCompletion(
          71021,
          lessonId: lesson,
        );
        final uri = Uri.http(
          '127.0.0.1:${listener.port}',
          request.route,
          request.query.isEmpty ? null : request.query,
        );
        final reply = await HttpOverrides.runWithHttpOverrides(
          () => const JsonClient().requestResponse(
            request.method,
            uri,
            bearer: 'a' * 64,
            body: request.body,
          ),
          _CompletionLoopbackOverrides(),
        );
        expect(reply.status, 200);
      }
      expect(seen, [
        '/wp-json/jmc-mobile/v1/lessons/71022/complete',
        '/wp-json/jmc-mobile/v1/courses/71021/complete',
      ]);
    },
  );

  group('Build 20 general academic', () {
    late _PreviewBackend server;
    late RemoteDemoBackend api;
    late ProtectedLearningRepository repository;
    late LocalLearningController controller;
    bool controllerDisposed = false;
    Iterable<(String, String)> posts() => server.calls.where(
      (call) => call.$1 == 'POST' && call.$2.endsWith('/complete'),
    );

    setUp(() async {
      controllerDisposed = false;
      server = _PreviewBackend(
        origin: _designatedOrigin,
        designatedPreview: true,
        pilotId: 70123,
        pilotIdentifier: 'ordinary-student',
        course: 71021,
        lesson: 71022,
      )..generalAcademic = true;
      api = server.create(stageA: true, productionAccounts: true, video: true);
      addTearDown(api.session.dispose);
      await api.check();
      await _loginPilot(api, identifier: server.pilotIdentifier);
      expect(api.session.presentation.identity?.id, 70123);
      expect(api.learningFor(server.course), isNull);
      await api.courses!.learning();
      repository = api.learningFor(server.course)!;
      controller = LocalLearningController(
        repository,
        requiresListedEnrollment: true,
      );
      addTearDown(() {
        if (!controllerDisposed) controller.dispose();
      });
    });

    test(
      'native lesson success updates shared curriculum, keeps reading and makes formal eligibility separate',
      () async {
        await controller.openLesson(server.lesson);
        expect(controller.canCompleteLesson, true);
        expect(
          await api.courses!.submitCompletion(
            CoursesRequests.nativeCompletion(
              server.course,
              lessonId: server.lesson,
            ),
          ),
          isNull,
        );
        expect(
          (repository as NativeCompletionLearning)
              .completionNeedsReconciliation(),
          false,
        );
        expect(controller.canCompleteCourse, false);
        expect(controller.progress?.percent, 0);
        expect(controller.nextItemId, server.lesson);
        final reading = controller.lesson!;
        final outlineReads = server.calls
            .where((call) => call.$2.endsWith('/curriculum/full'))
            .length;
        final readingReads = server.calls
            .where((call) => call == ('GET', 'lessons/${server.lesson}'))
            .length;
        final gate = server.holdCompletionWrite = Completer<void>();
        final entered = server.completionDispatched = Completer<void>();
        final first = controller.completeLesson();
        await entered.future;
        await controller.completeLesson();
        expect(controller.submittingLesson, true);
        expect(controller.lesson?.id, reading.id);
        gate.complete();
        await first;
        expect(posts(), [('POST', 'lessons/${server.lesson}/complete')]);
        expect(controller.lesson?.contentHtml, reading.contentHtml);
        expect(controller.lesson?.videoPlayback, reading.videoPlayback);
        expect(controller.lesson?.completed, true);
        expect(controller.progress?.percent, 100);
        expect(controller.nextItemId, isNull);
        expect(controller.completion?.completed, false);
        expect(
          api.courses!
              .cachedNativeCurriculum(server.course)
              ?.curriculum
              .items
              .single
              .completed,
          true,
        );
        expect(
          server.calls
              .where((call) => call.$2.endsWith('/curriculum/full'))
              .length,
          outlineReads,
        );
        expect(
          server.calls
              .where((call) => call == ('GET', 'lessons/${server.lesson}'))
              .length,
          readingReads,
        );
        expect(controller.canCompleteCourse, false);
        server.courseEligibility = false;
        await controller.refreshProgress();
        expect(controller.canCompleteCourse, false);
        server.courseEligibility = true;
        await controller.refreshProgress();
        expect(controller.canCompleteCourse, true);
        server.completionDispatched = null;
        await controller.completeCourse();
        expect(controller.completion?.completed, true);
        expect(controller.canCompleteCourse, false);
        expect(posts(), [
          ('POST', 'lessons/${server.lesson}/complete'),
          ('POST', 'courses/${server.course}/complete'),
        ]);
        final reopened = LocalLearningController(repository);
        addTearDown(reopened.dispose);
        await reopened.openLesson(server.lesson);
        expect(reopened.lesson?.completed, true);
        expect(reopened.canCompleteLesson, false);
      },
    );

    test(
      'unknown commit reads once and holds all course writes until a positive recovery read',
      () async {
        await controller.openLesson(server.lesson);
        server.failCompletionWrite = 'COMMIT_UNKNOWN';
        server.completionHold = false;
        final start = server.calls.length;
        await controller.completeLesson();
        expect(server.calls.skip(start), [
          ('GET', 'courses/${server.course}/completion'),
          ('POST', 'lessons/${server.lesson}/complete'),
          ('GET', 'courses/${server.course}/completion'),
        ]);
        expect(controller.lesson?.completed, false);
        final native = repository as NativeCompletionLearning;
        expect(native.completionNeedsReconciliation(), true);
        expect(
          await native.submitNativeCompletion(lessonId: server.lesson),
          isA<AccountsMutationNotDispatched>(),
        );
        expect(
          await native.submitNativeCompletion(),
          isA<AccountsMutationNotDispatched>(),
        );
        server.lessonCompleted = true;
        server.completionHold = true;
        await controller.checkLessonCompletion();
        expect(native.completionNeedsReconciliation(), true);
        server.completionHold = false;
        await controller.refreshProgress();
        expect(native.completionNeedsReconciliation(), false);
        expect(posts(), hasLength(1));
      },
    );

    test(
      'already-completed and lost committed responses apply native state without replay',
      () async {
        await controller.openLesson(server.lesson);
        server.replyAlreadyCompleted = true;
        await controller.completeLesson();
        expect(controller.lesson?.completed, true);
        expect(controller.notice, isNull);
        await controller.refreshProgress();
        expect(controller.canCompleteCourse, true);
        server.failCompletionWrite = 'COMMIT_UNKNOWN';
        server.commitBeforeFailure = true;
        await controller.completeCourse();
        expect(controller.completion?.completed, true);
        expect(controller.canCompleteCourse, false);
        expect(
          (repository as NativeCompletionLearning)
              .completionNeedsReconciliation(),
          false,
        );
        expect(posts(), hasLength(2));
      },
    );

    test(
      'locked and revoked access fail closed while quiz admission stays independent',
      () async {
        server.lockedLesson = true;
        await controller.openLesson(server.lesson);
        expect(controller.lesson, isNull);
        expect(controller.canCompleteLesson, false);
        expect(
          (repository as NativeQuizDiscovery).nativeQuiz(server.lesson),
          isNull,
        );
        server.lockedLesson = false;
        await controller.openLesson(server.lesson, forceCurriculum: true);
        expect(controller.canCompleteLesson, true);
        server.completionDenied = true;
        await controller.completeLesson();
        expect(controller.lesson, isNull);
        expect(api.courses!.cachedNativeCurriculum(server.course), isNull);
        expect(posts(), isEmpty);
      },
    );

    testWidgets(
      'completion leaves the mounted video and study material in place',
      (tester) async {
        controller.dispose();
        controllerDisposed = true;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: LocalLearningActions(
                courseTitle: 'Fixture course',
                repository: repository,
                requiresListedEnrollment: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Continue Learning'));
        await tester.pumpAndSettle();
        final video = find.byType(ProtectedVimeoView);
        final action = find.text('Mark as Complete');
        expect(video, findsOneWidget);
        final player = tester.state(video);
        await tester.ensureVisible(action);
        await tester.tap(action);
        await tester.pumpAndSettle();
        expect(tester.state(video), same(player));
        expect(
          find.textContaining('Authoritative remote reading'),
          findsOneWidget,
        );
        expect(find.text('Completed'), findsOneWidget);
        expect(action, findsNothing);
        expect(posts(), hasLength(1));
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    test(
      'a status response started during the write cannot overwrite the newer mutation snapshot',
      () async {
        await controller.openLesson(server.lesson);
        final gate = server.holdCompletionWrite = Completer<void>();
        final entered = server.completionDispatched = Completer<void>();
        final writing = controller.completeLesson();
        await entered.future;
        final delayed = server.holdCompletionRead = Completer<void>();
        final old = repository.completion();
        await Future<void>.delayed(Duration.zero);
        gate.complete();
        await writing;
        delayed.complete();
        expect(await old, isNull);
        expect(controller.progress?.percent, 100);
        expect(controller.lesson?.completed, true);
      },
    );

    test('an in-flight result cannot reach a replacement account', () async {
      await controller.openLesson(server.lesson);
      final gate = server.holdCompletionWrite = Completer<void>();
      final entered = server.completionDispatched = Completer<void>();
      final writing = controller.completeLesson();
      await entered.future;
      await api.session.signOut();
      server.replacementActor = 70124;
      await _loginPilot(api, identifier: server.pilotIdentifier);
      expect(api.session.presentation.identity?.id, 70124);
      gate.complete();
      await writing;
      expect(controller.lesson, isNull);
      expect(controller.completion, isNull);
      expect(api.courses!.cachedNativeCurriculum(server.course), isNull);
      expect(api.learningFor(server.course), isNull);
      expect(posts(), hasLength(1));
    });
  });

  test(
    'Stage A authorizes new IDs through current enrolled curriculum and video eligibility',
    () async {
      final server = _PreviewBackend(
        origin: _designatedOrigin,
        designatedPreview: true,
        pilotId: 9017,
        pilotIdentifier: 'new-student',
        course: 7000000001,
        lesson: 7000000002,
      )..extraLearningCourses = [26580];
      server.stageACurriculumOverride = _dynamicOutline(
        server,
        next: server.lesson,
      );
      final api = server.create(
        rich: true,
        video: true,
        productionAccounts: true,
        stageA: true,
      );
      addTearDown(api.session.dispose);
      addTearDown(api.courses!.dispose);
      await api.check();
      await _loginPilot(api, identifier: server.pilotIdentifier);
      expect(api.session.presentation.identity?.id, server.pilotId);
      expect(api.learningFor(server.course), isNull);
      server.learningDenied = true;
      await api.courses!.learning();
      expect(api.learningFor(server.course), isNull);
      server.learningDenied = false;
      await api.courses!.learning();
      expect(api.learningFor(178430), isNull);
      final repository =
          api.learningFor(server.course) as VideoLearningRepository;
      final other = api.learningFor(26580)!;
      expect(
        await repository.entitlement(),
        isA<AccountsSuccess<EntitlementResponse>>(),
      );
      expect(
        await other.entitlement(),
        isA<AccountsSuccess<EntitlementResponse>>(),
      );
      final curriculum =
          await repository.curriculum()
              as AccountsSuccess<LocalCurriculumResponse>;
      expect(curriculum.data.curriculum.nextLessonId, server.lesson);
      expect(
        await repository.lesson(server.lesson),
        isA<AccountsSuccess<ProtectedLessonResponse>>(),
      );
      expect(repository.canPlayVideo(server.lesson), isTrue);
      expect(await repository.issueVideoGrant(server.lesson), isNull);
      for (final denied in [
        server.lesson + 1,
        server.lesson + 2,
        26582,
        178432,
      ]) {
        expect(repository.supportsLesson(denied), isFalse);
        expect(await repository.lesson(denied), isNull);
        expect(
          await repository.refreshVideoEligibility(denied, forGrant: true),
          isNull,
        );
        await api.courses!.readProtected(
          CoursesRequests.localReadingLesson(server.course, denied),
        );
        expect(server.calls, isNot(contains(('GET', 'lessons/$denied'))));
      }
      final count = server.calls.length;
      await api.courses!.readProtected(
        CoursesRequests.localReadingLesson(26580, server.lesson),
      );
      await api.courses!.readProtected(
        CoursesRequests.stageAQuizOverview(server.course, 26583),
      );
      expect(server.calls, hasLength(count));
      expect(await other.lesson(server.lesson), isNull);
      await repository.refreshVideoEligibility(server.lesson, forGrant: true);
      server.videoGrantFailure = 'ACCESS_DENIED';
      expect(
        await repository.issueVideoGrant(server.lesson),
        isNot(isA<AccountsSuccess<VideoGrant>>()),
      );
      expect(await repository.issueVideoGrant(server.lesson), isNull);
      server.videoGrantFailure = null;
      await repository.refreshVideoEligibility(server.lesson, forGrant: true);
      final grant =
          await repository.issueVideoGrant(server.lesson)
              as AccountsSuccess<VideoGrant>;
      expect(grant.data.playerPage, repository.videoPlayerPage(server.lesson));
      server.videoEligibility = _videoEligibility(
        eligible: false,
        reason: 'VIDEO_ACCESS_DENIED',
      );
      await repository.refreshVideoEligibility(server.lesson, forGrant: true);
      expect(repository.canPlayVideo(server.lesson), isFalse);
      expect(await repository.issueVideoGrant(server.lesson), isNull);
      expect(await repository.completeLesson(server.lesson), isNull);
      expect(await repository.completeCourse(), isNull);
      await api.courses!.submitCompletion(
        CoursesRequests.completeLesson(server.course, server.lesson),
      );
      await api.courses!.submitCompletion(
        CoursesRequests.localCompletion(server.course, submit: true),
      );
      expect(
        server.calls.where((call) => call.$2.endsWith('/complete')),
        isEmpty,
      );
      final entered = Completer<void>();
      final deniedCurriculum = Completer<JsonResponse>();
      server.holdCurriculum = (entered: entered, response: deniedCurriculum);
      final denied = repository.entitlement();
      await entered.future;
      deniedCurriculum.complete((
        status: 403,
        payload: jsonDecode(fixture.jmcError('ACCESS_DENIED')),
      ));
      expect((await denied)?.status, 403);
      expect(api.learningFor(server.course), isNull);
      expect(await repository.curriculum(), isNull);
      await api.courses!.learning();
      server.reading = false;
      await api.check();
      expect(api.learningFor(server.course), isNull);
      expect(repository.canPlayVideo(server.lesson), isFalse);
      await api.session.signOut();
      expect(await repository.lesson(server.lesson), isNull);
    },
  );

  for (final staleStatus in [200, 403]) {
    test(
      'stale Stage A curriculum $staleStatus cannot clear a newer authorization revision',
      () async {
        final server = _PreviewBackend(
          origin: _designatedOrigin,
          designatedPreview: true,
          course: 178430,
          lesson: 178432,
        );
        final oldOutline = _dynamicOutline(server);
        server.stageACurriculumOverride = _dynamicOutline(
          server,
          next: server.lesson,
        );
        final api = server.create(
          rich: true,
          video: true,
          productionAccounts: true,
          stageA: true,
        );
        addTearDown(api.session.dispose);
        addTearDown(api.courses!.dispose);
        await api.check();
        await _loginPilot(api);
        await api.courses!.learning();
        final repository =
            api.learningFor(server.course) as VideoLearningRepository;
        final entered = Completer<void>();
        final response = Completer<JsonResponse>();
        server.holdCurriculum = (entered: entered, response: response);
        final old = repository.entitlement();
        await entered.future;
        final previous = api.session.authorizationContext!;
        api.session.suspendAuthorization();
        await api.session.currentUser();
        expect(api.session.authorizationContext?.scope, previous.scope);
        expect(
          api.session.authorizationContext?.revision,
          isNot(previous.revision),
        );
        await api.courses!.learning();
        expect(api.learningFor(server.course), same(repository));
        expect(
          await repository.entitlement(),
          isA<AccountsSuccess<EntitlementResponse>>(),
        );
        final newest = await repository.curriculum();
        expect(newest, isA<AccountsSuccess<LocalCurriculumResponse>>());
        await repository.refreshVideoEligibility(server.lesson, forGrant: true);
        expect(repository.canPlayVideo(server.lesson), isTrue);
        response.complete(
          staleStatus == 200
              ? _ok(oldOutline)
              : (
                  status: staleStatus,
                  payload: jsonDecode(fixture.jmcError('ACCESS_DENIED')),
                ),
        );
        expect(await old, isNull);
        expect(await repository.curriculum(), same(newest));
        expect(repository.supportsLesson(server.lesson), isTrue);
        expect(repository.canPlayVideo(server.lesson), isTrue);
        expect(
          await repository.issueVideoGrant(server.lesson),
          isA<AccountsSuccess<VideoGrant>>(),
        );
      },
    );
  }
  testWidgets(
    'Stage A production reopens authorized completed reading without overriding locks or mobile availability',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(500, 1100));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final server = _PreviewBackend(
        origin: _designatedOrigin,
        designatedPreview: true,
        course: 178430,
        lesson: 178432,
      )..lessonCompleted = true;
      server.stageACurriculumOverride = {
        'course_id': server.course,
        'access_mode': 'enrolled',
        'drip_mode': 'off',
        'topics': [
          {
            'id': 713,
            'title': 'Revision topic',
            'items': [
              {
                ...server._item(),
                'native_type': 'lesson',
                'lock_reason': null,
                'unlock_message': null,
                'mobile_available': true,
                'quiz_progress': null,
              },
              {
                ...server._item(),
                'id': 178433,
                'title': 'Completed but locked',
                'native_type': 'lesson',
                'access': 'locked',
                'lock_reason': 'CONTENT_LOCKED',
                'lesson_type': null,
                'unlock_message': 'Content locked.',
                'mobile_available': false,
                'quiz_progress': null,
              },
              {
                ...server._item(),
                'id': 178434,
                'title': 'Completed website lesson',
                'native_type': 'lesson',
                'lock_reason': null,
                'lesson_type': null,
                'unlock_message': null,
                'mobile_available': false,
                'quiz_progress': null,
              },
            ],
          },
        ],
        'next_item_id': null,
        'progress': {'completed_items': 3, 'total_items': 4, 'percent': 75},
      };
      final api = server.create(
        rich: true,
        productionAccounts: true,
        stageA: true,
      );
      await api.check();
      await _loginPilot(api);
      await tester.pumpWidget(
        JmcApp.guestDemo(
          repository: const FixtureCourseRepository(),
          connectedLearner: server.learner(api),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(NavigationDestination, 'My Learning'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('View Curriculum'));
      await tester.pumpAndSettle();

      final locked = tester.widget<CurriculumLessonCard>(
        find.widgetWithText(CurriculumLessonCard, 'Completed but locked'),
      );
      expect(locked.locked, isTrue);
      expect(locked.onTap, isNull);
      final unavailable = tester.widget<CurriculumLessonCard>(
        find.widgetWithText(CurriculumLessonCard, 'Completed website lesson'),
      );
      expect(unavailable.lesson.completed, isTrue);
      expect(unavailable.lesson.mobileAvailable, isFalse);
      expect(unavailable.onTap, isNull);
      final revision = find.widgetWithText(
        CurriculumLessonCard,
        'Verified remote lesson',
      );
      for (var attempt = 0; attempt < 2; attempt++) {
        expect(
          tester.widget<CurriculumLessonCard>(revision).lesson.completed,
          isTrue,
        );
        expect(tester.widget<CurriculumLessonCard>(revision).onTap, isNotNull);
        await tester.ensureVisible(revision);
        await tester.tap(revision);
        await tester.pumpAndSettle();
        expect(find.text('Authoritative remote reading.'), findsOneWidget);
        expect(find.text('Mark as Complete'), findsNothing);
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      expect(
        server.calls.where((call) => call == ('GET', 'lessons/178432')),
        hasLength(2),
      );
      expect(server.calls.where((call) => call.$1 == 'POST'), [
        ('POST', 'auth/login'),
      ]);
      expect(
        server.calls.where(
          (call) => call.$2 == 'lessons/178433' || call.$2 == 'lessons/178434',
        ),
        isEmpty,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Stage A My Learning fetches full curriculum and owned read-only quiz overview',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(500, 1100));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final server = _PreviewBackend(
        origin: _designatedOrigin,
        designatedPreview: true,
        course: 26580,
      );
      final api = server.create(
        rich: true,
        productionAccounts: true,
        stageA: true,
      );
      await api.check();
      await _loginPilot(api);
      await tester.pumpWidget(
        JmcApp.guestDemo(
          repository: const FixtureCourseRepository(),
          connectedLearner: server.learner(api),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(NavigationDestination, 'My Learning'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('View Curriculum'));
      await tester.pumpAndSettle();
      expect(find.text('Research topic'), findsOneWidget);
      expect(find.textContaining('Attempt completed'), findsOneWidget);
      expect(find.text('Complete the preceding quiz.'), findsOneWidget);
      final locked = tester.widget<CurriculumLessonCard>(
        find.widgetWithText(CurriculumLessonCard, 'Locked reading'),
      );
      expect(locked.locked, isTrue);
      expect(locked.onTap, isNull);
      final beforeDeniedReads = server.calls.length;
      await api.courses!.readProtected(
        CoursesRequests.stageAFullCurriculum(26599),
      );
      await api.courses!.readProtected(
        CoursesRequests.stageAQuizOverview(26580, 26599),
      );
      expect(server.calls, hasLength(beforeDeniedReads));
      final quiz = find.widgetWithText(ListTile, 'Research methods quiz');
      await tester.ensureVisible(quiz);
      final beforeQuiz = server.calls.length;
      await tester.tap(quiz);
      await tester.pumpAndSettle();
      expect(server.calls.skip(beforeQuiz), [
        ('GET', 'quizzes/26583'),
        ('GET', 'quizzes/26583/attempts'),
      ]);
      expect(find.text('Attempt 77'), findsOneWidget);
      expect(find.text('10 / 10'), findsOneWidget);
      expect(find.textContaining('read-only'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
      expect(server.calls, contains(('GET', 'courses/26580/curriculum/full')));
      expect(
        server.calls
            .where((call) => call.$2.startsWith('courses/26580'))
            .every((call) => call == ('GET', 'courses/26580/curriculum/full')),
        isTrue,
      );
      await api.session.signOut();
      await tester.pumpAndSettle();
      expect(find.text('Attempt 77'), findsNothing);
      expect(
        find.textContaining('Quiz access is no longer available'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'standalone eligibility parses both reading formats and fails closed',
    () {
      final available = _videoEligibility();
      final disabled = _videoEligibility(
        service: 'disabled',
        reason: 'VIDEO_SERVICE_DISABLED',
      );
      final denied = _videoEligibility(
        eligible: false,
        reason: 'VIDEO_ACCESS_DENIED',
      );
      final readingOnly = _videoEligibility(
        hasVideo: false,
        eligible: false,
        reason: 'NO_VIDEO',
      );
      for (final rich in [false, true]) {
        for (final (wire, expected) in <(Object?, bool?)>[
          (available, true),
          (disabled, false),
          (denied, false),
          (readingOnly, false),
          (null, null),
          (true, null),
          ({...available, 'can_play': 'true'}, null),
          ({...available, 'service_status': 'unknown'}, null),
          ({...available, 'reason_code': 'UNKNOWN'}, null),
          ({...available, 'has_supported_video': null}, null),
          ({...available, 'content_drip_locked': true}, null),
          ({...disabled, 'can_play': true}, null),
        ]) {
          final adapter = CoursesFixtureAdapter(
            CoursesFixtureResponse.success({
              'id': 178432,
              'course_id': 178430,
              'title': 'Authorized reading',
              'content_html': '<p>Study text</p>',
              'completed': false,
              'type': 'lesson',
              'lesson_type': 'reading',
              'access': 'available',
              if (rich) ...{'content_format': 'rich_html_v1', 'images': []},
              if (wire != null) 'video_playback': wire,
            }),
          );
          final result =
              adapter.localReadingLesson(
                    courseId: 178430,
                    lessonId: 178432,
                    rich: rich,
                  )
                  as CoursesSuccess<ProtectedLessonResponse>;
          expect(result.data.videoPlayback?.canPlay, expected, reason: '$wire');
          expect(result.data.contentHtml, contains('Study text'));
          expect(result.data.richContent != null, rich);
        }
      }
    },
  );

  testWidgets(
    'standalone eligibility hides stale video and clears revoked reading',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final messenger = tester.binding.defaultBinaryMessenger;
      final players = <MethodChannel>[];
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
        call,
      ) async {
        if (call.method == 'create') {
          final channel = MethodChannel(
            'jmc/vimeo_player/${call.arguments['id']}',
          );
          players.add(channel);
          messenger.setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'prepare') return true;
            expect(call.method, 'close');
            return null;
          });
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
        for (final player in players) {
          messenger.setMockMethodCallHandler(player, null);
        }
      });
      final server = _PreviewBackend(
        origin: _designatedOrigin,
        designatedPreview: true,
        course: 178430,
        lesson: 178432,
      );
      final api = server.create(rich: true, video: true);
      await api.check();
      await _loginPilot(api);
      await tester.pumpWidget(
        JmcApp.guestDemo(
          repository: const FixtureCourseRepository(),
          connectedLearner: server.learner(api),
        ),
      );
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tester.pumpAndSettle();
      await tap(find.widgetWithText(NavigationDestination, 'My Learning'));
      await tap(find.text('View Curriculum'));
      final title = find.text('Verified remote lesson');
      final play = find.text('Play video');
      final reading = find.text('Authoritative remote reading.');
      final unavailable = find.text('Video is currently unavailable.');
      await tap(title);
      expect(play, findsOneWidget);
      final before = server.calls.length;
      server.videoEligibility = _videoEligibility(
        service: 'disabled',
        reason: 'VIDEO_SERVICE_DISABLED',
      );
      await tap(play);
      expect(server.calls.skip(before), [('GET', 'lessons/178432')]);
      expect(play, findsNothing);
      expect(reading, findsOneWidget);
      expect(unavailable, findsOneWidget);

      for (final (projection, showUnavailable) in [
        (
          _videoEligibility(eligible: false, reason: 'VIDEO_ACCESS_DENIED'),
          true,
        ),
        (
          _videoEligibility(
            hasVideo: false,
            eligible: false,
            reason: 'NO_VIDEO',
          ),
          false,
        ),
        ({..._videoEligibility(), 'can_play': 1}, true),
        (null, true),
      ]) {
        await tester.pageBack();
        await tester.pumpAndSettle();
        server.videoEligibility = projection;
        await tap(title);
        expect(play, findsNothing);
        expect(reading, findsOneWidget);
        expect(unavailable, showUnavailable ? findsOneWidget : findsNothing);
      }
      await tester.pageBack();
      await tester.pumpAndSettle();
      server.videoEligibility = _videoEligibility();
      await tap(title);
      server.lessonUnavailable = true;
      await tap(play);
      expect(play, findsNothing);
      expect(reading, findsOneWidget);
      expect(unavailable, findsNothing);
      expect(find.text('Retry video'), findsOneWidget);
      expect(
        find.text(
          'Video access could not be checked. Check your connection and try again.',
        ),
        findsOneWidget,
      );
      server.lessonUnavailable = false;

      await tester.pageBack();
      await tester.pumpAndSettle();
      server.videoEligibility = _videoEligibility();
      await tap(title);
      server.videoReadingFailure = 'CONTENT_LOCKED';
      await tap(play);
      expect(play, findsNothing);
      expect(reading, findsNothing);
      expect(
        server.calls.where((call) => call.$2.endsWith('/video/grant')),
        isEmpty,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Home shows authorized enrolment artwork and progress until logout',
    (tester) async {
      final server =
          _PreviewBackend(
              origin: _designatedOrigin,
              designatedPreview: true,
              course: 178430,
              lesson: 178432,
            )
            ..learningCardFields = {
              'title': 'Pilot course',
              'thumbnail_url':
                  'https://jmcstudyhub.com/wp-content/uploads/pilot.webp',
            };
      final api = server.create(rich: true);
      addTearDown(api.session.dispose);
      addTearDown(api.courses!.dispose);
      await api.check();
      await _loginPilot(api);
      await tester.binding.setSurfaceSize(const Size(500, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: HomePage(
            presentation: LearnerPresentation.registered,
            welcomeName: 'Student fixture',
            catalogue: null,
            onBrowse: () {},
            onSearch: () {},
            onCategory: (_) {},
            onLearning: () {},
            onTests: () {},
            onCourse: (_) {},
            authenticatedResume: AuthenticatedMyLearning(
              repository: api.courses!,
              active: true,
              resumeOnly: true,
              courseActions: (entry) => LocalLearningActions(
                courseTitle: entry.title,
                repository: api.learningFor(entry.id)!,
                requiresListedEnrollment: true,
                resumeOnly: true,
                enrolledCard: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Welcome back, Student fixture.'), findsOneWidget);
      expect(find.text('Pilot course'), findsOneWidget);
      expect(find.byType(CourseFeaturedImage), findsOneWidget);
      expect(find.textContaining('items completed'), findsOneWidget);
      final action = find.widgetWithText(FilledButton, 'Continue Learning');
      expect(tester.widget<FilledButton>(action).onPressed, isNotNull);
      expect(find.text('View Curriculum'), findsNothing);
      expect(
        server.calls.where((call) => call == ('GET', 'learning')),
        hasLength(1),
      );
      await api.session.signOut();
      await tester.pumpAndSettle();
      expect(find.text('Pilot course'), findsNothing);
      expect(action, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'refined My Learning card displays native progress and cached enrolled data',
    (tester) async {
      final snapshot =
          jsonDecode(
                File(
                  'assets/catalogue/jmc_catalogue_snapshot.json',
                ).readAsStringSync(),
              )
              as Map;
      final course = (snapshot['data']['posts'] as List)
          .cast<Map<String, Object?>>()
          .singleWhere((row) => row['ID'] == 173275);
      final server =
          _PreviewBackend(
              origin: _designatedOrigin,
              designatedPreview: true,
              pilotId: 8994,
              pilotIdentifier: 'jmc_pilot_02',
              course: 173275,
              lesson: 173375,
            )
            ..learningCardFields = {
              'title': course['post_title'],
              'slug': course['post_name'],
              'thumbnail_url': course['thumbnail_url'],
              'categories': [
                for (final term in course['course_category'] as List)
                  {
                    'id': term['term_id'],
                    'name': term['name'],
                    'slug': term['slug'],
                  },
              ],
            }
            ..progressTotal = 312;
      final api = server.create(rich: true);
      addTearDown(api.session.dispose);
      addTearDown(api.courses!.dispose);
      await api.check();
      await _loginPilot(api, identifier: server.pilotIdentifier);
      final theme = await refinementTheme(tester);
      final image = captureUiRefinements
          ? File('build/ui-refinement/fixtures/173275.webp').readAsBytesSync()
          : null;
      final images = GuestThumbnailCache(
        directory: () async =>
            throw const FileSystemException('Fixture memory only'),
        download: (_) async =>
            image ??
            (throw const FileSystemException('Fixture thumbnail omitted')),
      );
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(500, 810));
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          builder: (_, child) => refinementCapture(child!),
          home: CourseThumbnailScope(
            cache: images,
            child: Scaffold(
              appBar: const JmcTabHeader(destination: 'My Learning'),
              body: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  AuthenticatedMyLearning(
                    repository: api.courses!,
                    active: true,
                    courseActions: (entry) => LocalLearningActions(
                      courseTitle: entry.title,
                      repository: api.learningFor(entry.id)!,
                      requiresListedEnrollment: true,
                      enrolledCard: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (captureUiRefinements) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pumpAndSettle();
      }
      expect(find.text(course['post_title']! as String), findsOneWidget);
      expect(find.text('Exam Preparation'), findsOneWidget);
      expect(find.byType(CourseFeaturedImage), findsOneWidget);
      expect(find.text('0 of 312 items completed'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byWidgetPredicate(
                (widget) =>
                    widget is LinearProgressIndicator &&
                    widget.semanticsLabel == 'Course progress',
              ),
            )
            .value,
        0,
      );
      expect(find.text('Continue Learning'), findsOneWidget);
      expect(find.text('View Curriculum'), findsOneWidget);
      expect(
        server.calls.where((call) => call == ('GET', 'learning')),
        hasLength(1),
      );
      expect(
        server.calls.where(
          (call) => call == ('GET', 'courses/173275/curriculum'),
        ),
        hasLength(1),
      );
      await captureRefinement(tester, '06-my-learning');
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'production video keeps its player through foreground, scroll and fullscreen, and reconstructs with a fresh grant',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const title = 'Verified remote lesson';
      final server = _PreviewBackend(
        origin: _designatedOrigin,
        designatedPreview: true,
        course: 178430,
        lesson: 178432,
      )..distinctVideoGrants = true;
      final api = server.create(
        rich: true,
        video: true,
        productionAccounts: true,
        richRequest: (uri, {required bearer, imageKey, onResponse}) async {
          server.calls.add(('GET', 'lessons/178432'));
          return _ok({
            ...server._item(),
            'course_id': server.course,
            'content_format': 'rich_html_v1',
            'content_html': List.generate(
              25,
              (i) => '<p>Study paragraph ${i + 1}</p>',
            ).join(),
            'images': [],
            'video_playback': server.videoEligibility,
          });
        },
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      final players = <MethodChannel>[];
      final calls = <String>[];
      final redeemedForms = <String>[];
      final seekPositions = <double>[];
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
        call,
      ) async {
        if (call.method == 'create') {
          final player = MethodChannel(
            'jmc/vimeo_player/${call.arguments['id']}',
          );
          players.add(player);
          messenger.setMockMethodCallHandler(player, (call) async {
            calls.add(call.method);
            if (call.method == 'redeem') {
              redeemedForms.add(call.arguments['body'] as String);
            }
            if (call.method == 'seekPlayback') {
              seekPositions.add(call.arguments as double);
            }
            return true;
          });
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
        for (final player in players) {
          messenger.setMockMethodCallHandler(player, null);
        }
      });
      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> native(String method, Object? arguments) async {
        await messenger.handlePlatformMessage(
          players.last.name,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall(method, arguments),
          ),
          (_) {},
        );
        await tester.pump();
      }

      await tester.binding.setSurfaceSize(const Size(420, 800));
      await api.check();
      await _loginPilot(api);
      await tester.pumpWidget(
        JmcApp.guestDemo(
          repository: const FixtureCourseRepository(),
          connectedLearner: server.learner(api),
        ),
      );
      await tester.pumpAndSettle();
      await tap(find.widgetWithText(NavigationDestination, 'My Learning'));
      await tap(find.text('View Curriculum'));
      await tap(find.text(title));
      expect(find.text('Verified curriculum'), findsOneWidget);
      expect(find.text('Study Material'), findsOneWidget);
      expect(find.byType(AndroidView), findsNothing);
      expect(
        server.calls.where((call) => call.$2.endsWith('/video/grant')),
        isEmpty,
      );
      final reading = find.byType(ReadingLessonPreview);
      final scroll = find.descendant(
        of: reading,
        matching: find.byType(SingleChildScrollView),
      );
      expect(scroll, findsOneWidget);
      await tester.tap(find.text('Play video'));
      await tester.tap(find.text('Play video'));
      // Wait for the mocked platform view and grant, then deliver Vimeo readiness.
      await tester.pump();
      await tester.pump();
      expect(calls, ['prepare', 'redeem']);
      await native('events', [
        {'type': 'ready', 'at': 1},
      ]);
      expect(find.byType(AndroidView), findsOneWidget);
      await tester.drag(scroll, const Offset(0, -1000));
      await tester.pumpAndSettle();
      final readingOffset = tester
          .widget<SingleChildScrollView>(scroll)
          .controller!
          .offset;
      expect(readingOffset, greaterThan(650));
      expect(players, hasLength(1));
      final beforeFullscreen = server.calls.length;
      await native('fullscreen', true);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.binding.setSurfaceSize(const Size(800, 420));
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(calls.last, 'exitFullscreen');
      expect(reading, findsOneWidget);
      await native('fullscreen', false);
      await tester.binding.setSurfaceSize(const Size(420, 800));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SingleChildScrollView>(scroll).controller!.offset,
        readingOffset,
      );
      expect(server.calls, hasLength(beforeFullscreen));
      expect(players, hasLength(1));
      expect(calls.where((call) => call == 'redeem'), hasLength(1));
      final authorization = api.session.authorizationContext;
      for (final duration in [3000, 129869]) {
        await native('events', [
          {'type': 'playing', 'at': duration},
          {
            'type': 'timeupdate',
            'at': duration + 1,
            'seconds': 8.0,
            'duration': 60.0,
          },
        ]);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump(Duration(milliseconds: duration));
        expect(calls.last, 'pausePlayback');
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(calls.last, 'resumePlayback');
        expect(api.session.authorizationContext, authorization);
        expect(server.calls, hasLength(beforeFullscreen));
        expect(players, hasLength(1));
        expect(find.byType(AndroidView), findsOneWidget);
        expect(
          tester.widget<SingleChildScrollView>(scroll).controller!.offset,
          readingOffset,
        );
      }
      expect(calls.where((call) => call == 'pausePlayback'), hasLength(2));
      expect(calls.where((call) => call == 'resumePlayback'), hasLength(2));
      expect(calls.where((call) => call == 'close'), isEmpty);
      expect(redeemedForms, hasLength(1));
      // Renderer termination is deferred while Android is backgrounded.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      await native('rendererExited', null);
      await native('rendererExited', null);
      expect(server.calls, hasLength(beforeFullscreen));
      expect(players, hasLength(1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();
      expect(players, hasLength(2));
      expect(redeemedForms.toSet(), hasLength(2));
      await native('events', [
        {'type': 'ready', 'at': 1},
      ]);
      expect(seekPositions, [8.0]);
      expect(api.session.authorizationContext, authorization);
      expect(
        tester.widget<SingleChildScrollView>(scroll).controller!.offset,
        readingOffset,
      );
      // A second renderer exit cannot keep automatically reconstructing.
      await native('rendererExited', null);
      await tester.pumpAndSettle();
      expect(players, hasLength(2));
      final retry = find.text('Retry video');
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pump();
      await tester.pump();
      expect(players, hasLength(3));
      expect(redeemedForms.toSet(), hasLength(3));
      // The next grant has been consumed but the player is still loading.
      // Backgrounding it must discard it and require another manual start.
      final pendingInitializationCalls = server.calls.length;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(server.calls, hasLength(pendingInitializationCalls));
      expect(players, hasLength(3));
      expect(find.byType(AndroidView), findsNothing);
      final startAgain = find.text('Play video');
      await tester.ensureVisible(startAgain);
      await tester.tap(startAgain);
      await tester.pump();
      await tester.pump();
      expect(players, hasLength(4));
      expect(redeemedForms.toSet(), hasLength(4));
      await native('events', [
        {'type': 'ready', 'at': 1},
      ]);
      final afterReconstruction = server.calls.length;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await native('rendererExited', null);
      await tester.pageBack();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(calls.where((call) => call == 'close'), hasLength(4));
      expect(reading, findsNothing);
      expect(find.text(title), findsOneWidget);
      expect(server.calls, hasLength(afterReconstruction));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'unified lesson fixture renders combined, reading-only and video-only layouts',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      const capture = bool.fromEnvironment('JMC_CAPTURE_UNIFIED_LESSON');
      const boundary = ValueKey('unified lesson fixture capture');
      final server = _PreviewBackend(
        origin: _designatedOrigin,
        designatedPreview: true,
      );
      final api = server.create();
      addTearDown(api.session.dispose);
      await api.check();
      await _loginPilot(api);
      var theme = jmcTheme(reduceMotion: true);
      if (capture) {
        await tester.runAsync(() async {
          for (final (family, file) in [
            ('Roboto', 'Roboto-Regular.ttf'),
            ('Noto Sans Devanagari', 'NotoSansDevanagari-VF.ttf'),
            ('MaterialIcons', 'MaterialIcons-Regular.otf'),
          ]) {
            final bytes = File(
              'build/task94-final/fonts/$file',
            ).readAsBytesSync();
            final loader = FontLoader(family)
              ..addFont(Future.value(ByteData.sublistView(bytes)));
            await loader.load();
          }
        });
        theme = theme.copyWith(
          textTheme: theme.textTheme.apply(fontFamily: 'Roboto'),
        );
      }
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(410, 780));
      const material =
          '<h3>Introduction</h3>'
          '<p>Journalism gathers, verifies, and presents information to the public.</p>'
          '<h3>जनसंचार का अर्थ</h3>'
          '<p>जनसंचार बड़े और विविध समूहों तक जानकारी पहुँचाने की प्रक्रिया है।</p>'
          '<h3>Key concepts</h3><ul><li>Media channels</li><li>Audience feedback</li></ul>';
      final redemption = (
        page: api.courses!.videoPlayerPage(173375),
        issue: () async =>
            throw StateError('The fixture never starts playback'),
        authorized: () => api.session.authorizationContext != null,
        changes: api.session,
      );
      Future<void> show(
        String name, {
        required bool video,
        required bool reading,
      }) async {
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(name),
            theme: theme,
            initialRoute: '/lesson',
            routes: {
              '/': (_) => const Scaffold(),
              '/lesson': (_) => RepaintBoundary(
                key: boundary,
                child: ReadingLessonPreview.guarded(
                  key: ValueKey(name),
                  lesson: (
                    id: 173375,
                    courseId: 173275,
                    title: 'Concept of Journalism & Mass Communication',
                    contentHtml: reading ? material : '',
                    completed: false,
                    richContent: ProtectedRichContent([]),
                    videoPlayback: null,
                  ),
                  local: true,
                  topic: 'Unit 1 — Foundations · Design fixture',
                  inlineVideo: video
                      ? ProtectedVimeoView.redeem(
                          session: api.session,
                          redemption: redemption,
                          startManually: true,
                        )
                      : null,
                ),
              ),
            },
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Play video'), video ? findsOneWidget : findsNothing);
        expect(
          find.text('Introduction', findRichText: true),
          reading ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('Study Material'),
          reading ? findsOneWidget : findsNothing,
        );
        expect(find.byType(AndroidView), findsNothing);
        if (capture) {
          await tester.runAsync(() async {
            final surface = tester.renderObject<RenderRepaintBoundary>(
              find.byKey(boundary),
            );
            final image = await surface.toImage(pixelRatio: 2);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            File(
              'build/task97/$name-fixture.png',
            ).writeAsBytesSync(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
      }

      await show('combined-lesson', video: true, reading: true);
      await show('reading-only-lesson', video: false, reading: true);
      await show('video-only-lesson', video: true, reading: false);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'unified lesson exit releases its rich lease and preserves the scroll offset',
    () async {
      final server = _PreviewBackend(
        origin: _designatedOrigin,
        designatedPreview: true,
        course: 178430,
        lesson: 178432,
      );
      final api = server.create(
        rich: true,
        richRequest: (uri, {required bearer, imageKey, onResponse}) async =>
            _ok({
              ...server._item(),
              'course_id': server.course,
              'content_format': 'rich_html_v1',
              'content_html': '<p>Fixture reading.</p>',
              'images': [],
            }),
      );
      addTearDown(api.session.dispose);
      addTearDown(api.courses!.dispose);
      await api.check();
      await _loginPilot(api);
      await api.courses!.learning();
      final repository =
          api.learningFor(server.course) as RichLearningRepository;
      await repository.entitlement();
      await repository.curriculum();
      final first =
          (await repository.lesson(server.lesson)
                  as AccountsSuccess<ProtectedLessonResponse>)
              .data;
      expect(repository.hasReadingAccess(first), isTrue);
      repository.saveReadingOffset(first, 160);
      repository.releaseReading(first);
      expect(repository.hasReadingAccess(first), isFalse);
      final reopened =
          (await repository.lesson(server.lesson)
                  as AccountsSuccess<ProtectedLessonResponse>)
              .data;
      expect(repository.readingOffset(reopened), 160);
      repository.releaseReading(first);
      expect(repository.hasReadingAccess(reopened), isTrue);
    },
  );

  testWidgets(
    'pilot curriculum navigation reuses the outline and verifies dynamic state',
    (tester) async {
      final server = _PreviewBackend(
        origin: _designatedOrigin,
        designatedPreview: true,
        pilotId: 8994,
        pilotIdentifier: 'jmc_pilot_02',
        course: 173275,
        lesson: 173375,
      );
      var clock = DateTime.now();
      final api = server.create(
        rich: true,
        clock: () => clock,
        richRequest: (uri, {required bearer, imageKey, onResponse}) =>
            server.request('GET', uri, bearer: bearer),
      );
      int reads(String path) =>
          server.calls.where((call) => call == ('GET', path)).length;
      int outlines() => reads('courses/173275/curriculum');
      int progressReads() => reads('courses/173275/completion');
      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> back() async {
        await tester.pageBack();
        await tester.pumpAndSettle();
      }

      await api.check();
      await _loginPilot(api, identifier: server.pilotIdentifier);
      await tester.pumpWidget(
        JmcApp.guestDemo(
          repository: const FixtureCourseRepository(),
          connectedLearner: server.learner(api),
        ),
      );
      await tester.pumpAndSettle();
      await tap(find.widgetWithText(NavigationDestination, 'My Learning'));
      expect(outlines(), 1);
      await tap(find.text('View Curriculum'));
      expect(outlines(), 1);
      expect(progressReads(), 0);
      await tap(find.widgetWithText(OutlinedButton, 'Learning progress'));
      expect(progressReads(), 1);
      expect(outlines(), 1);
      await back();
      await tap(find.text('Verified remote lesson'));
      expect(reads('lessons/173375'), 1);
      expect(outlines(), 1);
      await back();
      await tap(find.byTooltip('Refresh curriculum access'));
      expect(outlines(), 2);
      await tap(find.text('Continue Learning'));
      expect(reads('lessons/173375'), 2);
      expect(outlines(), 3);
      await back();
      clock = clock.add(const Duration(seconds: 46));
      await tap(find.text('Verified remote lesson'));
      expect(outlines(), 4);
      expect(reads('lessons/173375'), 3);
      await back();
      server.lessonCompleted = true;
      await tap(find.text('Verified remote lesson'));
      expect(reads('lessons/173375'), 4);
      expect(outlines(), 5);
      await back();
      expect(find.text('Completed · Reading lesson'), findsOneWidget);
      await api.session.signOut();
      await tester.pumpAndSettle();
      expect(find.text('Verified remote lesson'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'standalone eligibility never derives playback from curriculum cards',
    (tester) async {
      for (final armed in [false, true]) {
        final server = _PreviewBackend(
          origin: _designatedOrigin,
          designatedPreview: true,
          pilotId: 8994,
          pilotIdentifier: 'jmc_pilot_02',
          course: 173275,
          lesson: 173375,
        );
        final api = server.create(rich: true, video: armed);
        await api.check();
        await _loginPilot(api, identifier: server.pilotIdentifier);
        await tester.pumpWidget(
          JmcApp.guestDemo(
            repository: const FixtureCourseRepository(),
            connectedLearner: server.learner(api),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(NavigationDestination, 'My Learning'),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('View Curriculum'));
        await tester.pumpAndSettle();
        expect(find.text('Lesson 01'), findsOneWidget);
        expect(find.text('Verified curriculum'), findsOneWidget);
        expect(find.text('Available · Reading lesson'), findsOneWidget);
        expect(
          server.calls.where((call) => call.$2.endsWith('/video/grant')),
          isEmpty,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
  );

  testWidgets(
    'unified lesson keeps reading after a failed video grant and clears it on revocation',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final server = _PreviewBackend(
        origin: _designatedOrigin,
        designatedPreview: true,
        course: 178430,
        lesson: 178432,
      )..videoGrantFailure = 'DEPENDENCY_UNAVAILABLE';
      final api = server.create(
        rich: true,
        video: true,
        richRequest: (uri, {required bearer, imageKey, onResponse}) =>
            server.request('GET', uri, bearer: bearer),
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      final players = <MethodChannel>[];
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
        call,
      ) async {
        if (call.method == 'create') {
          final player = MethodChannel(
            'jmc/vimeo_player/${call.arguments['id']}',
          );
          players.add(player);
          messenger.setMockMethodCallHandler(
            player,
            (call) async => call.method == 'prepare' ? true : null,
          );
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
        for (final player in players) {
          messenger.setMockMethodCallHandler(player, null);
        }
      });
      await api.check();
      await _loginPilot(api);
      await tester.pumpWidget(
        JmcApp.guestDemo(
          repository: const FixtureCourseRepository(),
          connectedLearner: server.learner(api),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(NavigationDestination, 'My Learning'),
      );
      await tester.pumpAndSettle();
      expect(
        server.calls.where(
          (call) => call == ('GET', 'courses/178430/curriculum'),
        ),
        hasLength(1),
      );
      await tester.tap(find.text('View Curriculum'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Verified remote lesson'));
      await tester.pumpAndSettle();
      final beforePlayback = server.calls.length;
      await tester.tap(find.text('Play video'));
      await tester.pumpAndSettle();
      expect(find.text("Video couldn't start"), findsOneWidget);
      expect(find.text('Retry video'), findsOneWidget);
      expect(find.text('Authoritative remote reading.'), findsOneWidget);
      expect(find.text('Study Material'), findsOneWidget);
      server.videoGrantFailure = null;
      // The mocked platform rejects redemption without triggering a new grant.
      await tester.tap(find.text('Retry video'));
      await tester.pumpAndSettle();
      expect(find.text('Retry video'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(Card, 'Verified remote lesson'),
        findsOneWidget,
      );
      expect(server.calls.skip(beforePlayback), [
        ('GET', 'lessons/178432'),
        ('POST', 'lessons/178432/video/grant'),
        ('GET', 'lessons/178432'),
        ('GET', 'lessons/178432'),
        ('POST', 'lessons/178432/video/grant'),
        ('GET', 'lessons/178432'),
      ]);
      server.lessonUnavailable = true;
      await tester.tap(find.text('Verified remote lesson'));
      await tester.pumpAndSettle();
      expect(find.text('Retry lesson'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(Card, 'Verified remote lesson'),
        findsOneWidget,
      );
      await tester.tap(find.text('Verified remote lesson'));
      await tester.pumpAndSettle();
      server.lessonUnavailable = false;
      await tester.tap(find.text('Retry lesson'));
      await tester.pumpAndSettle();
      expect(find.text('Authoritative remote reading.'), findsOneWidget);
      server.videoGrantFailure = 'SESSION_REVOKED';
      await tester.tap(find.text('Play video'));
      await tester.pumpAndSettle();
      expect(find.text('Authoritative remote reading.'), findsOneWidget);
      expect(api.session.authorizationContext, isNotNull);
      expect(
        server.calls.lastIndexOf(('GET', 'auth/me')),
        greaterThan(
          server.calls.lastIndexOf(('POST', 'lessons/178432/video/grant')),
        ),
      );
      server.accountRevoked = true;
      await tester.tap(find.text('Play video'));
      await tester.pumpAndSettle();
      expect(find.text('Retry video'), findsNothing);
      expect(find.text('Authoritative remote reading.'), findsNothing);
      expect(api.session.authorizationContext, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'explicit verification recovery reloads My Learning while an old response is pending',
    (tester) async {
      final server = _PreviewBackend(
        origin: _designatedOrigin,
        designatedPreview: true,
        course: 178430,
        lesson: 178432,
      );
      var now = fixture.fixtureClock;
      final api = server.create(
        rich: true,
        productionAccounts: true,
        clock: () => now,
      );
      final learner = server.learner(api);
      await api.check();
      await _loginPilot(api);
      final prior = Completer<void>();
      server.holdLearning = prior;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AuthenticatedMyLearning(
              repository: api.courses!,
              active: true,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(server.holdLearning, isNull);
      final generation = api.session.sessionGeneration;
      final resumed = learner.revalidateOnResume(explicit: true);
      final duplicate = learner.revalidateOnResume(explicit: true);
      await tester.pumpAndSettle();
      await Future.wait([resumed, duplicate]);
      expect(api.session.sessionGeneration, generation);
      expect(
        server.calls.where((call) => call == ('POST', 'auth/refresh')),
        isEmpty,
      );
      expect(
        server.calls.where((call) => call == ('GET', 'auth/me')),
        hasLength(1),
      );
      expect(api.courses!.hasRetainedEnrollment(178430), isTrue);
      prior.complete();
      await tester.pumpAndSettle();
      expect(api.courses!.hasRetainedEnrollment(178430), isTrue);
      expect(find.text('Verified remote enrolment'), findsOneWidget);
      final reader = api.learningFor(178430)!;
      final freshResumeStart = server.calls.length;
      final verification = Completer<void>();
      server.holdMe = verification;
      final freshResume = learner.revalidateOnResume(explicit: true);
      await tester.pump();
      expect(api.session.accessRecoveryMessage, 'Verifying your session…');
      expect(api.courses!.cachedLearning(1), isNull);
      expect(api.learningFor(178430), isNull);
      expect(find.text('Verifying your session…'), findsOneWidget);
      expect(find.text('Session expired'), findsNothing);
      expect(find.text('Verified remote enrolment'), findsNothing);
      verification.complete();
      await freshResume;
      await tester.pumpAndSettle();
      expect(find.text('Verified remote enrolment'), findsOneWidget);
      expect(find.text('Session expired'), findsNothing);
      expect(server.calls.skip(freshResumeStart), [
        ('GET', 'app/bootstrap'),
        ('GET', 'auth/me'),
      ]);
      expect(
        await reader.entitlement(),
        isA<AccountsSuccess<EntitlementResponse>>(),
      );
      now = now.add(SessionCoursesRepository.learningFreshness);
      final staleResumeStart = server.calls.length;
      await learner.revalidateOnResume(explicit: true);
      await tester.pumpAndSettle();
      expect(server.calls.skip(staleResumeStart), [
        ('GET', 'app/bootstrap'),
        ('GET', 'auth/me'),
        ('GET', 'learning'),
      ]);
      server.learningDenied = true;
      await api.courses!.learning();
      expect(api.learningFor(178430), isNull);
      expect(await reader.entitlement(), isNull);
      server.learningDenied = false;
      await api.courses!.learning();
      expect(api.learningFor(178430), same(reader));
      expect(
        await reader.entitlement(),
        isA<AccountsSuccess<EntitlementResponse>>(),
      );
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        JmcApp.guestDemo(
          repository: const FixtureCourseRepository(),
          connectedLearner: learner,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(NavigationDestination, 'My Learning'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Verified remote enrolment'));
      await tester.pumpAndSettle();
      expect(find.byType(CourseDetailsPage), findsOneWidget);
      now = now.add(SessionCoursesRepository.learningFreshness);
      final detailsResumeStart = server.calls.length;
      await learner.revalidateOnResume(explicit: true);
      await tester.pumpAndSettle();
      expect(find.byType(CourseDetailsPage), findsOneWidget);
      expect(api.courses!.hasRetainedEnrollment(178430), isTrue);
      expect(
        server.calls
            .skip(detailsResumeStart)
            .where((call) => call == ('GET', 'learning')),
        hasLength(1),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'physical feedback retains pilot My Learning during ordinary navigation',
    (tester) async {
      final server = _PreviewBackend();
      final api = server.create();
      addTearDown(api.session.dispose);
      await api.check();
      await api.session.login(_login);
      var clock = DateTime.now();
      final courses = SessionCoursesRepository(
        session: api.session,
        origin: Uri.parse(_origin),
        request: server.request,
        productionRichReading: true,
        clock: () => clock,
      );
      addTearDown(courses.dispose);
      int reads() =>
          server.calls.where((call) => call == ('GET', 'learning')).length;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => AuthenticatedMyLearning(
                repository: courses,
                active: true,
                onOpenCourse: (_) => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => const Scaffold(body: Text('Course route')),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(reads(), 1);
      clock = clock.add(const Duration(minutes: 3));
      await tester.pump(const Duration(minutes: 3));
      expect(reads(), 1);
      expect(courses.hasRetainedEnrollment(_course), isTrue);
      await tester.tap(find.text('Verified remote enrolment'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Verified remote enrolment'), findsOneWidget);
      expect(reads(), 1);
      server.learningUnavailable = true;
      await Future.wait([courses.learning(), courses.learning()]);
      await tester.pump();
      expect(reads(), 2);
      expect(courses.hasRetainedEnrollment(_course), isTrue);
      expect(find.text('Verified remote enrolment'), findsOneWidget);
      server.learningDenied = true;
      await courses.learning();
      await tester.pump();
      expect(reads(), 3);
      expect(courses.hasRetainedEnrollment(_course), isFalse);
      expect(find.text('Verified remote enrolment'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'production Vimeo pilot refreshes eligibility after account switch',
    () async {
      final english = _PreviewBackend(
        origin: _designatedOrigin,
        designatedPreview: true,
        course: 178430,
        lesson: 178432,
      );
      final hindi = _PreviewBackend(
        origin: _designatedOrigin,
        designatedPreview: true,
        pilotId: 8994,
        pilotIdentifier: 'jmc_pilot_02',
        course: 173275,
        lesson: 173375,
      );
      var server = english;
      final api = RemoteDemoBackend(
        suppliedBase: '$_designatedOrigin/wp-json/jmc-mobile/v1',
        approvedBase: '$_designatedOrigin/wp-json/jmc-mobile/v1',
        designatedPreview: true,
        enableProductionRichReading: true,
        enableProductionVideoPilot: true,
        request: (method, uri, {body, bearer, onResponse}) => server.request(
          method,
          uri,
          body: body,
          bearer: bearer,
          onResponse: onResponse,
        ),
      );
      addTearDown(api.session.dispose);
      addTearDown(api.courses!.dispose);
      await api.check();
      await _loginPilot(api);
      await api.courses!.learning();
      final beforeSwitch =
          api.learningFor(english.course) as VideoLearningRepository;
      await beforeSwitch.entitlement();
      await beforeSwitch.curriculum();
      expect(beforeSwitch.canPlayVideo(english.lesson), isFalse);
      await beforeSwitch.refreshVideoEligibility(english.lesson);
      expect(beforeSwitch.canPlayVideo(english.lesson), isTrue);

      await api.session.signOut();
      expect(beforeSwitch.canPlayVideo(english.lesson), isFalse);
      server = hindi;
      await _loginPilot(api, identifier: hindi.pilotIdentifier);
      expect(api.learningFor(english.course), isNull);
      expect(api.learningFor(hindi.course), isNull);
      expect(await beforeSwitch.issueVideoGrant(english.lesson), isNull);
      await api.courses!.learning(force: false);
      final afterSwitch =
          api.learningFor(hindi.course) as VideoLearningRepository;
      await afterSwitch.entitlement();
      await afterSwitch.curriculum();
      await afterSwitch.refreshVideoEligibility(hindi.lesson);
      expect(afterSwitch.canPlayVideo(hindi.lesson), isTrue);
      expect(afterSwitch.canPlayVideo(english.lesson), isFalse);

      final refreshing = api.check();
      expect(afterSwitch.canPlayVideo(hindi.lesson), isFalse);
      await refreshing;
      expect(afterSwitch.canPlayVideo(hindi.lesson), isFalse);
      await api.courses!.learning(force: false);
      expect(afterSwitch.canPlayVideo(hindi.lesson), isFalse);
      await afterSwitch.entitlement();
      await afterSwitch.curriculum();
      await afterSwitch.refreshVideoEligibility(hindi.lesson, forGrant: true);
      expect(afterSwitch.canPlayVideo(hindi.lesson), isTrue);
      expect(
        await afterSwitch.issueVideoGrant(hindi.lesson),
        isA<AccountsSuccess<VideoGrant>>(),
      );
      expect(
        [
          ...english.calls,
          ...hindi.calls,
        ].where((call) => call.$2.endsWith('/video/grant')),
        [('POST', 'lessons/173375/video/grant')],
      );
    },
  );

  for (final (
        pilot,
        identity,
        course,
        firstLesson,
        firstOnboarding,
        otherCourse,
        otherLesson,
        otherOnboarding,
      )
      in [
        ('jmc_pilot_01', 8993, 178430, 178432, 187997, 173275, 173375, 188021),
        ('jmc_pilot_02', 8994, 173275, 173375, 188021, 178430, 178432, 187997),
      ]) {
    final approvedLessons = [
      for (var offset = 0; offset < 4; offset++) firstOnboarding + offset,
      for (var offset = 0; offset < 3; offset++) firstLesson + offset,
    ];
    for (final lesson in approvedLessons) {
      test(
        'production Vimeo pilot $identity is gated for lesson $lesson',
        () async {
          for (final armed in [false, true]) {
            final backend = _PreviewBackend(
              origin: _designatedOrigin,
              designatedPreview: true,
              pilotId: identity,
              pilotIdentifier: pilot,
              course: course,
              lesson: lesson,
            );
            backend.stageACurriculumOverride = {
              'course_id': course,
              'access_mode': 'enrolled',
              'drip_mode': 'off',
              'topics': [
                {
                  'id': 713,
                  'title': 'Verified curriculum',
                  'items': [
                    for (final id in approvedLessons)
                      {
                        ...backend._item(),
                        'id': id,
                        'native_type': 'lesson',
                        'lock_reason': null,
                        'unlock_message': null,
                        'mobile_available': true,
                        'quiz_progress': null,
                      },
                  ],
                },
              ],
              'next_item_id': firstOnboarding,
              'progress': {
                'completed_items': 0,
                'total_items': approvedLessons.length,
                'percent': 0,
              },
            };
            final api = backend.create(
              flags: const RemoteLearningFlags(),
              rich: true,
              video: armed,
              productionAccounts: true,
              stageA: true,
            );
            addTearDown(api.session.dispose);
            await api.check();
            await _loginPilot(api, identifier: pilot);
            await api.courses!.learning();
            final repository =
                api.learningFor(course) as VideoLearningRepository;
            final controller = LocalLearningController(repository);
            addTearDown(controller.dispose);
            await controller.refresh();
            expect(approvedLessons.every(controller.canOpenLesson), isTrue);
            expect(controller.nextLessonId, firstOnboarding);
            expect(
              backend.calls.where((call) => call.$2.contains('/curriculum')),
              [('GET', 'courses/$course/curriculum/full')],
            );
            if (lesson == firstOnboarding) {
              await controller.openLesson(firstOnboarding, resume: true);
              expect(controller.lesson?.id, firstOnboarding);
              repository.clearVideoEligibility();
            }
            expect(repository.supportsLesson(lesson), isTrue);
            expect(repository.canPlayVideo(lesson), isFalse);
            await repository.refreshVideoEligibility(lesson, forGrant: true);
            expect(repository.canPlayVideo(lesson), armed);
            for (final denied in [
              otherLesson,
              otherLesson + 1,
              otherLesson + 2,
              otherOnboarding,
              firstLesson + 3,
            ]) {
              expect(await repository.lesson(denied), isNull);
              await api.courses!.readProtected(
                CoursesRequests.localReadingLesson(course, denied),
              );
              expect(
                backend.calls,
                isNot(contains(('GET', 'lessons/$denied'))),
              );
              expect(repository.canPlayVideo(denied), isFalse);
              expect(await repository.issueVideoGrant(denied), isNull);
              await api.courses!.issueVideoGrant(denied);
            }
            if (armed) {
              final grant =
                  await repository.issueVideoGrant(lesson)
                      as AccountsSuccess<VideoGrant>;
              expect(
                grant.data.playerPage.toString(),
                '$_designatedOrigin/wp-json/jmc-mobile/v1/lessons/$lesson/video/player',
              );
              expect(grant.data.takeForm(DateTime.now()), 'grant=${'a' * 64}');
              expect(grant.data.takeForm(DateTime.now()), isNull);
            } else {
              expect(await repository.issueVideoGrant(lesson), isNull);
              await api.courses!.issueVideoGrant(lesson);
            }
            expect(repository.canSubmitLesson, isFalse);
            expect(repository.canSubmitCourse, isFalse);
            expect(
              backend.calls.where((call) => call.$2.endsWith('/video/grant')),
              armed ? [('POST', 'lessons/$lesson/video/grant')] : isEmpty,
            );
          }
        },
      );
    }
    final lesson = firstLesson;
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
    'pilot feedback keeps authorized curriculum cards on return from reading',
    (tester) async {
      final server = _PreviewBackend(
        origin: _designatedOrigin,
        designatedPreview: true,
        course: 178430,
        lesson: 178432,
      );
      final api = server.create(
        rich: true,
        richRequest: (uri, {required bearer, imageKey, onResponse}) =>
            server.request('GET', uri, bearer: bearer),
      );
      await api.check();
      await _loginPilot(api);
      await tester.pumpWidget(
        JmcApp.guestDemo(
          repository: const FixtureCourseRepository(),
          connectedLearner: server.learner(api),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(NavigationDestination, 'My Learning'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('View Curriculum'));
      await tester.pumpAndSettle();
      final card = find.widgetWithText(Card, 'Verified remote lesson');
      expect(card, findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.byIcon(Icons.chevron_right)),
        findsOneWidget,
      );
      await tester.tap(find.text('Verified remote lesson'));
      await tester.pumpAndSettle();
      expect(find.text('Authoritative remote reading.'), findsOneWidget);
      final calls = server.calls.length;
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(card, findsOneWidget);
      expect(server.calls, hasLength(calls));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'pilot feedback refreshes stale My Learning only after the visible route returns',
    (tester) async {
      final server = _PreviewBackend();
      final api = server.create();
      addTearDown(api.session.dispose);
      await api.check();
      await api.session.login(_login);
      var clock = DateTime.now();
      final courses = SessionCoursesRepository(
        session: api.session,
        origin: Uri.parse('$_origin/wp-json/jmc-mobile/v1'),
        request: server.request,
        clock: () => clock,
      );
      addTearDown(courses.dispose);
      int reads() =>
          server.calls.where((call) => call == ('GET', 'learning')).length;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => AuthenticatedMyLearning(
                repository: courses,
                active: true,
                onOpenCourse: (_) => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => const Scaffold(
                      appBar: null,
                      body: Text('Course route'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(reads(), 1);
      await tester.tap(find.text('Verified remote enrolment'));
      await tester.pumpAndSettle();
      expect(find.text('Course route'), findsOneWidget);
      clock = clock.add(const Duration(seconds: 50));
      await tester.pump(const Duration(seconds: 50));
      expect(reads(), 1);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Verified remote enrolment'), findsOneWidget);
      expect(reads(), 2);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final (identifier, identity, course, lesson) in [
    ('jmc_pilot_01', 8993, 178430, 178432),
    ('jmc_pilot_02', 8994, 173275, 173375),
  ]) {
    testWidgets(
      'production lesson for pilot $identity survives ordinary foreground transitions',
      (tester) async {
        final server = _PreviewBackend(
          origin: _designatedOrigin,
          designatedPreview: true,
          pilotId: identity,
          pilotIdentifier: identifier,
          course: course,
          lesson: lesson,
        );
        final reading = identity == 8994
            ? 'हिंदी पाठ और English'
            : 'English reading';
        var now = fixture.fixtureClock;
        final api = server.create(
          rich: true,
          video: true,
          productionAccounts: true,
          clock: () => now,
          richRequest: (uri, {required bearer, imageKey, onResponse}) async {
            expectSync(uri.path, '/wp-json/jmc-mobile/v1/lessons/$lesson');
            server.calls.add(('GET', 'lessons/$lesson'));
            return _ok({
              ...server._item(),
              'course_id': course,
              'content_format': 'rich_html_v1',
              'content_html': '<p>$reading</p>',
              'images': [],
              'video_playback': server.videoEligibility,
            });
          },
        );
        await api.check();
        await _loginPilot(api, identifier: identifier);
        await tester.pumpWidget(
          JmcApp.guestDemo(
            repository: const FixtureCourseRepository(),
            connectedLearner: server.learner(api),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(NavigationDestination, 'My Learning'),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('View Curriculum'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Continue Learning'));
        await tester.pumpAndSettle();
        expect(find.text(reading, findRichText: true), findsOneWidget);
        expect(find.text('Play video'), findsOneWidget);

        final calls = server.calls.length;
        final authorization = api.session.authorizationContext;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(server.calls, hasLength(calls));
        expect(find.text(reading, findRichText: true), findsOneWidget);
        expect(find.text('Play video'), findsOneWidget);

        for (final duration in [386, 2350, 13897, 129869]) {
          now = now.add(Duration(milliseconds: duration));
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.hidden,
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.paused,
          );
          await tester.pump(Duration(milliseconds: duration));
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.hidden,
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await tester.pumpAndSettle();
          expect(api.session.authorizationContext, authorization);
          expect(server.calls, hasLength(calls));
        }
        expect(find.text(reading, findRichText: true), findsOneWidget);
        expect(find.text('Play video'), findsOneWidget);
        // Crossing the access-token deadline is a genuine authorization
        // event. Keep the reader closed until the coordinated refresh succeeds.
        final refresh = Completer<void>();
        server.holdRefresh = refresh;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        now = fixture.fixtureClock.add(const Duration(seconds: 901));
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        expect(server.holdRefresh, isNull);
        expect(api.session.authorizationContext, isNull);
        expect(find.text(reading, findRichText: true), findsNothing);
        refresh.complete();
        await tester.pumpAndSettle();
        expect(api.session.authorizationContext?.scope, authorization?.scope);
        expect(
          api.session.authorizationContext?.revision,
          isNot(authorization?.revision),
        );
        expect(find.text(reading, findRichText: true), findsOneWidget);
        expect(
          server.calls
              .skip(calls)
              .where((call) => call == ('POST', 'auth/refresh')),
          hasLength(1),
        );
        expect(
          server.calls.skip(calls).where((call) => call == ('GET', 'auth/me')),
          hasLength(1),
        );
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('Verified curriculum'), findsOneWidget);

        await api.session.signOut();
        await tester.pumpAndSettle();
        expect(find.text('Verified curriculum'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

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
      final fields = find.byType(TextField);
      expect(
        tester.getTopLeft(fields.last).dy -
            tester.getBottomLeft(fields.first).dy,
        greaterThanOrEqualTo(12),
      );
      expect(
        tester.getTopLeft(checkbox).dy - tester.getBottomLeft(fields.last).dy,
        greaterThanOrEqualTo(12),
      );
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
      expect(server.calls, contains(('GET', 'courses/$_course/completion')));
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
      await tester.tap(find.text('View Curriculum'));
      await tester.pumpAndSettle();
      expect(find.text('Verified curriculum'), findsOneWidget);
      expect(find.text('0 of 1 items completed'), findsOneWidget);
      await tester.tap(find.text('Continue Learning'));
      await tester.pumpAndSettle();
      expect(find.text('Authoritative remote reading.'), findsOneWidget);
      expect(find.textContaining('Synthetic reading lesson'), findsNothing);
      expect(find.text('Mark as Complete'), findsNothing);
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

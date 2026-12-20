import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_local/controlled_accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/fixture_session_controller.dart';
import 'package:jmc_app_v2/features/courses_contract/course_fixture_adapter.dart';
import 'package:jmc_app_v2/features/courses_contract/course_requests.dart';
import 'package:jmc_app_v2/features/courses_contract/video_grant.dart';
import 'package:jmc_app_v2/features/courses_repository/local_learning_repository.dart';
import 'package:jmc_app_v2/features/courses_repository/session_courses_repository.dart';
import 'package:jmc_app_v2/features/learner/video_lesson_preview.dart';
import 'package:jmc_app_v2/shared/json_client.dart';
import 'package:jmc_app_v2/shared/jmc_theme.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixture;
import 'fixtures/video_eligibility.dart';

final _origin = Uri.https('jmc-dev.local');
final _page = CoursesRequests.videoPlayerPage(_origin, localVideoLessonId);
final _token = List.filled(64, 'a').join();

Map<String, Object?> _wireGrant() => {
  'grant': _token,
  'expires_in': 45,
  'player_url': _page.toString(),
  'method': 'POST',
  'content_type': 'application/x-www-form-urlencoded',
};

JsonResponse _ok(Map<String, Object?> data) =>
    (status: 200, payload: jsonDecode(fixture.success(data)));

VideoGrant _grant(DateTime requestedAt, {String? token}) {
  final result =
      CoursesRequests.issueVideoGrant(
        _origin,
        localVideoLessonId,
        requestedAt,
      ).parse(
        CoursesFixtureResponse.success({
          ..._wireGrant(),
          if (token != null) 'grant': token,
        }),
      );
  return (result as CoursesSuccess<VideoGrant>).data;
}

class _Harness {
  _Harness() {
    session = FixtureSessionController(
      repository: ControlledAccountsRepository((
        method,
        uri, {
        body,
        bearer,
        onResponse,
      }) async {
        final actor = {'id': student, 'display_name': 'Sample Student'};
        if (uri.path == AccountsEndpoints.login.route) {
          return _ok({...fixture.session(), 'user': actor});
        }
        if (uri.path == AccountsEndpoints.refresh.route) {
          return _ok({...fixture.session(rotated: true), 'user': actor});
        }
        if (uri.path == AccountsEndpoints.me.route) return _ok({'user': actor});
        if (uri.path == AccountsEndpoints.logout.route)
          return _ok(fixture.revoked);
        throw StateError('Unexpected Accounts call');
      }),
      clock: () => fixture.fixtureClock,
    );
    repository = SessionCoursesRepository(
      session: session,
      origin: _origin,
      request: (method, uri, {body, bearer, onResponse}) async {
        if (method == 'GET' && uri.path.endsWith('/lessons/26541')) {
          return _ok({
            'id': 26541,
            'course_id': 26539,
            'title': 'Video reading fixture',
            'type': 'lesson',
            'access': 'available',
            'lesson_type': 'reading',
            'completed': false,
            'content_html': '<p>Reading</p>',
            'video_playback': availableVideoEligibility,
          });
        }
        requests++;
        expect(method, 'POST');
        expect(
          uri.toString(),
          '${_origin.origin}/wp-json/jmc-mobile/v1/lessons/26541/video/grant',
        );
        expect(body, isNull);
        expect(bearer, isNotNull);
        return await pending?.future ?? _ok(_wireGrant());
      },
    );
  }

  int student = 8983;
  int requests = 0;
  Completer<JsonResponse>? pending;
  late final FixtureSessionController session;
  late final SessionCoursesRepository repository;
  Future<void> login() => session.login(
    LoginRequest(
      identifier: student == 8983
          ? 'jmc_test_student_01'
          : 'jmc_test_student_02',
      password: fixture.fixturePassword,
    ),
  );
  void dispose() {
    repository.dispose();
    session.dispose();
  }
}

void main() {
  testWidgets('branded retry shows after a stall and issues one fresh grant', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final harness = _Harness();
    addTearDown(harness.dispose);
    await harness.login();
    final messenger = tester.binding.defaultBinaryMessenger;
    final players = <MethodChannel>[];
    final forms = <String>[];
    final issued = <VideoGrant>[];
    final navigator = GlobalKey<NavigatorState>();
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
      call,
    ) async {
      if (call.method == 'create') {
        final player = MethodChannel(
          'jmc/vimeo_player/${call.arguments['id']}',
        );
        players.add(player);
        messenger.setMockMethodCallHandler(player, (call) async {
          if (call.method == 'prepare') return true;
          if (call.method == 'redeem') {
            forms.add(call.arguments['body'] as String);
            return true;
          }
          return null;
        });
      }
      return null;
    });
    Future<void> events(List<Map<String, Object>> entries) async {
      await messenger.handlePlatformMessage(
        players.last.name,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('events', entries),
        ),
        (_) {},
      );
      await tester.pump();
    }

    addTearDown(() {
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
      for (final player in players) {
        messenger.setMockMethodCallHandler(player, null);
      }
    });
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        theme: jmcTheme(reduceMotion: true),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(1.5)),
          child: child!,
        ),
        home: const Scaffold(body: Text('Reading lesson fixture')),
      ),
    );
    await tester.binding.setSurfaceSize(const Size(320, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    navigator.currentState!.push<void>(
      MaterialPageRoute(
        builder: (_) => VideoLessonPreview.redeem(
          title: 'Sample pilot video',
          session: harness.session,
          readingAvailable: () => true,
          redemption: (
            page: _page,
            issue: () async {
              final grant = _grant(
                DateTime.now(),
                token: issued.isEmpty ? _token : List.filled(64, 'b').join(),
              );
              issued.add(grant);
              return AccountsSuccess(200, 'fixture-video-grant', grant);
            },
            authorized: () => true,
            changes: harness.session,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await events([
      {'type': 'ready', 'at': 1},
    ]);
    await tester.pump(const Duration(seconds: 26));
    expect(find.byType(AndroidView), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await events([
      {'type': 'bufferstart', 'at': 2},
    ]);
    await tester.pump(const Duration(seconds: 10));
    await events([
      {'type': 'bufferend', 'at': 3},
    ]);
    await tester.pump(const Duration(seconds: 26));
    expect(find.byType(AndroidView), findsOneWidget);
    await events([
      {'type': 'play', 'at': 4},
    ]);
    await tester.pump(const Duration(seconds: 18));
    await events([
      {'type': 'playing', 'at': 5},
      {'type': 'timeupdate', 'at': 6, 'seconds': 1, 'duration': 90},
    ]);
    await tester.pump(const Duration(seconds: 18));
    await events([
      {'type': 'timeupdate', 'at': 7, 'seconds': 1, 'duration': 90},
    ]);
    expect(find.byType(AndroidView), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text("Video couldn't start"), findsOneWidget);
    expect(
      find.text('Playback is taking longer than expected. Please try again.'),
      findsOneWidget,
    );
    expect(find.text('Sample pilot video'), findsOneWidget);
    expect(find.byIcon(Icons.videocam_off_rounded), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Return to reading material'), findsOneWidget);
    final retry = find.widgetWithText(FilledButton, 'Retry video');
    final style = tester.widget<FilledButton>(retry).style!;
    expect(style.backgroundColor!.resolve({}), JmcColors.yellow);
    expect(style.foregroundColor!.resolve({}), JmcColors.navy);
    expect(tester.getSize(retry).height, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
    expect(forms, ['grant=$_token']);
    await tester.ensureVisible(retry);
    await tester.pump();
    await tester.tap(retry);
    await tester.pump();
    await tester.pump();
    expect(players, hasLength(2));
    expect(issued, hasLength(2));
    expect(forms, hasLength(2));
    expect(forms.last, isNot(forms.first));
    expect(issued.first.takeForm(DateTime.now()), isNull);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await events([
      {'type': 'ready', 'at': 1},
      {'type': 'play', 'at': 2},
      {'type': 'pause', 'at': 3},
    ]);
    await tester.pump(const Duration(seconds: 26));
    expect(find.byType(AndroidView), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await events([
      {'type': 'bufferstart', 'at': 4},
    ]);
    await tester.pump(const Duration(seconds: 21));
    final returnToReading = find.text('Return to reading material');
    await tester.ensureVisible(returnToReading);
    await tester.pump();
    await tester.tap(returnToReading);
    await tester.pumpAndSettle();
    expect(find.text('Reading lesson fixture'), findsOneWidget);
    await harness.session.signOut();
    await tester.pump();
    expect(find.text('Retry video'), findsNothing);
    expect(find.byType(AndroidView), findsNothing);
  });

  test('grant request uses the lesson POST route and no request body', () {
    final request = CoursesRequests.issueVideoGrant(
      _origin,
      localVideoLessonId,
      fixture.fixtureClock,
    );
    expect(request.route, '/wp-json/jmc-mobile/v1/lessons/26541/video/grant');
    expect(request.method, 'POST');
    expect(request.body, isNull);
    expect(request.query, isEmpty);
    expect(request.operation.requiresActor, isTrue);
    final off = localProtectedLearningRoutes(completion: false);
    final on = localProtectedLearningRoutes(completion: false, video: true);
    expect(on.difference(off), {
      (
        path: request.route,
        method: 'POST',
        query: null,
        bearer: true,
        body: false,
      ),
    });
    expect(on.any((route) => route.path == _page.path), isFalse);
  });

  test(
    'form body is consumed once and expiration includes receipt latency',
    () {
      final now = DateTime.utc(2026, 12, 12);
      final grant = _grant(now);
      expect(grant.playerPage, _page);
      expect(grant.expiresAt, now.add(const Duration(seconds: 45)));
      expect(
        grant.takeForm(now.add(const Duration(seconds: 44))),
        'grant=$_token',
      );
      expect(grant.takeForm(now), isNull);
      final expired = _grant(now);
      expect(expired.takeForm(now.add(const Duration(seconds: 45))), isNull);
      expect(expired.takeForm(now), isNull);
    },
  );

  test(
    'grant rejects unexpected origin, route, method, format and lifetime',
    () {
      final request = CoursesRequests.issueVideoGrant(
        _origin,
        localVideoLessonId,
        fixture.fixtureClock,
      );
      for (final invalid in [
        {'player_url': _page.replace(scheme: 'http').toString()},
        {'player_url': _page.replace(host: 'other.example').toString()},
        {'player_url': _page.replace(port: 444).toString()},
        {'player_url': _page.replace(userInfo: 'user').toString()},
        {'player_url': _page.replace(query: 'grant=other').toString()},
        {'player_url': _page.replace(fragment: 'fragment').toString()},
        {'player_url': _page.toString().replaceAll('26541', '26542')},
        {'method': 'GET'},
        {'content_type': 'application/json'},
        {'expires_in': 46},
        {'expires_in': '45'},
        {'grant': 'grant&extra=value'},
      ]) {
        expect(
          () => request.parse(
            CoursesFixtureResponse.success({..._wireGrant(), ...invalid}),
          ),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'grant dispatch stays disabled and enforces the lesson and enrolled pilot scope',
    () async {
      final harness = _Harness();
      addTearDown(harness.dispose);
      await harness.login();
      final off = LocalLearningRepository(
        harness.repository,
        completionEnabled: false,
      );
      final on = LocalLearningRepository(
        harness.repository,
        completionEnabled: false,
        videoEnabled: true,
      );
      expect(await off.issueVideoGrant(localVideoLessonId), isNull);
      expect(await on.issueVideoGrant(26542), isNull);
      expect(harness.requests, 0);
      expect(await on.issueVideoGrant(localVideoLessonId), isNull);
      await on.refreshVideoEligibility(localVideoLessonId, forGrant: true);
      expect(
        await on.issueVideoGrant(localVideoLessonId),
        isA<AccountsSuccess<VideoGrant>>(),
      );
      expect(harness.requests, 1);
      harness.student = 8984;
      await harness.login();
      expect(await on.issueVideoGrant(localVideoLessonId), isNull);
      expect(harness.requests, 1);
    },
  );

  test(
    'in-flight grant is rejected after rotation and no POST is replayed',
    () async {
      final harness = _Harness();
      addTearDown(harness.dispose);
      await harness.login();
      final result = harness.pending = Completer<JsonResponse>();
      final request = harness.repository.issueVideoGrant(localVideoLessonId);
      expect(harness.requests, 1);
      expect((await harness.session.verifyRotation()).rotated, isTrue);
      result.complete(_ok(_wireGrant()));
      expect(await request, isNull);
      expect(harness.requests, 1);
    },
  );

  testWidgets(
    'player prepares before requesting a grant and never retries a rejected redemption',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final harness = _Harness();
      addTearDown(harness.dispose);
      await harness.login();
      final messenger = tester.binding.defaultBinaryMessenger;
      final prepare = Completer<bool>();
      final calls = <String>[];
      MethodChannel? player;
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
        call,
      ) async {
        if (call.method == 'create') {
          player = MethodChannel('jmc/vimeo_player/${call.arguments['id']}');
          messenger.setMockMethodCallHandler(player!, (call) async {
            calls.add(call.method);
            if (call.method == 'prepare') return prepare.future;
            if (call.method == 'redeem') {
              expect(call.arguments['body'], 'grant=$_token');
              expect(call.arguments['expiresAt'], isA<int>());
              expect(call.arguments.keys, ['body', 'expiresAt']);
              return false;
            }
            return null;
          });
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
        if (player != null) messenger.setMockMethodCallHandler(player!, null);
      });

      var issues = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: VideoLessonPreview.redeem(
            title: 'Sample native playback',
            session: harness.session,
            redemption: (
              page: _page,
              issue: () async {
                issues++;
                return AccountsSuccess(
                  200,
                  'fixture-video-grant',
                  _grant(DateTime.now()),
                );
              },
              authorized: () => true,
              changes: harness.session,
            ),
          ),
        ),
      );
      expect(calls, ['prepare']);
      expect(issues, 0);
      prepare.complete(true);
      await tester.pump();
      await tester.pump();
      expect(calls, ['prepare', 'redeem', 'close']);
      expect(issues, 1);
      expect(find.text("Video couldn't start"), findsOneWidget);
    },
  );

  testWidgets('logout discards a grant arriving after the view closes', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final harness = _Harness();
    addTearDown(harness.dispose);
    await harness.login();
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <String>[];
    MethodChannel? player;
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
      call,
    ) async {
      if (call.method == 'create') {
        player = MethodChannel('jmc/vimeo_player/${call.arguments['id']}');
        messenger.setMockMethodCallHandler(player!, (call) async {
          calls.add(call.method);
          return call.method == 'prepare' ? true : null;
        });
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
      if (player != null) messenger.setMockMethodCallHandler(player!, null);
    });
    final pending = Completer<AccountsResult<VideoGrant>?>();
    await tester.pumpWidget(
      MaterialApp(
        home: VideoLessonPreview.redeem(
          title: 'Sample native playback',
          session: harness.session,
          redemption: (
            page: _page,
            issue: () => pending.future,
            authorized: () => true,
            changes: harness.repository,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(calls, ['prepare']);
    await harness.session.signOut();
    final late = _grant(DateTime.now());
    pending.complete(AccountsSuccess(200, 'fixture-video-grant', late));
    await tester.pump();
    expect(calls, ['prepare', 'close']);
    expect(late.takeForm(DateTime.now()), isNull);
    expect(find.text('Video unavailable.'), findsOneWidget);
  });
}

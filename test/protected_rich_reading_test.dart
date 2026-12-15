import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_endpoints.dart';
import 'package:jmc_app_v2/features/accounts_contract/accounts_requests.dart';
import 'package:jmc_app_v2/features/accounts_local/controlled_accounts_repository.dart';
import 'package:jmc_app_v2/features/accounts_session/fixture_session_controller.dart';
import 'package:jmc_app_v2/features/courses_access/local_learning_controller.dart';
import 'package:jmc_app_v2/features/courses_contract/course_requests.dart';
import 'package:jmc_app_v2/features/courses_contract/course_responses.dart';
import 'package:jmc_app_v2/features/courses_repository/local_learning_repository.dart';
import 'package:jmc_app_v2/features/courses_repository/session_courses_repository.dart';
import 'package:jmc_app_v2/features/learner/reading_lesson_preview.dart';
import 'package:jmc_app_v2/shared/debug_local_https_transport.dart';
import 'package:jmc_app_v2/shared/json_client.dart';
import 'package:jmc_app_v2/shared/protected_reading_format.dart';
import 'package:jmc_app_v2/shared/rich_content.dart';

import 'fixtures/accounts_contract_fixtures.dart' as fixtures;

const _course = 26539;
const _lesson = 26541;
const _otherLesson = 26542;
const _key = 'figure_123';
const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAIAAAB7QOjdAAAAD0lEQVR4nGP4z8DA8J8BAAf/Af8Bf4mnAAAAAElFTkSuQmCC';
const _markup = '''
<h2>पत्रकारिता और Media</h2>
<p>हिन्दी <strong>पाठ</strong> and English <em>reading</em>.</p>
<table><tbody>
 <tr><th colspan="2">Merged heading</th><th>Third field</th></tr>
 <tr><td rowspan="2">Merged label</td><td>Row A</td><td>First value</td></tr>
 <tr><td>Row B</td><td>Second value</td></tr>
</tbody></table>
<img src="jmc-image:figure_123" alt="पाठ का चित्र" width="2" height="1">
<img src="https://jmcstudyhub.com/wp-content/uploads/private.jpg" alt="Unapproved source">
<form><input type="password"><p>Hidden form text</p></form>
<script>Hidden script text</script>
''';

JsonResponse _ok(Map<String, Object?> data) =>
    (status: 200, payload: jsonDecode(fixtures.success(data)));

JsonResponse _error(int status, String code) =>
    (status: status, payload: jsonDecode(fixtures.jmcError(code)));

Map<String, Object?> _lessonData(int id, {bool rich = true}) => {
  'id': id,
  'course_id': _course,
  'title': 'Native reading',
  'type': 'lesson',
  'access': 'available',
  'lesson_type': 'reading',
  'completed': false,
  'content_html': rich ? _markup : '<p>Legacy reading text.</p>',
  if (rich) ...{
    'content_format': protectedReadingFormat,
    'images': [
      {'key': _key, 'mime_type': 'image/png', 'width': 2, 'height': 1},
    ],
  },
};

Map<String, Object?> _imageData({
  String key = _key,
  String mime = 'image/png',
  int width = 2,
  int height = 1,
  String encoded = _png,
}) => {
  'key': key,
  'mime_type': mime,
  'width': width,
  'height': height,
  'content_base64': encoded,
};

class _LocalFixture {
  _LocalFixture({bool richEnabled = true}) {
    session = FixtureSessionController(
      clock: () => fixtures.fixtureClock,
      repository: ControlledAccountsRepository((
        _,
        uri, {
        bearer,
        body,
        onResponse,
      }) async {
        if (uri.path == AccountsEndpoints.logout.route)
          return _ok({'revoked': true});
        return _ok({
          ...fixtures.session(),
          'user': {
            'id': approvedLocalStudents[body?['identifier']],
            'display_name': 'Approved fixture student',
          },
        });
      }),
    );
    courses = SessionCoursesRepository(
      session: session,
      origin: Uri.https(localCoursesHost),
      request: _legacy,
    );
    repository = LocalLearningRepository(
      courses,
      completionEnabled: false,
      richReading: richEnabled ? _rich : null,
    );
  }

  late final FixtureSessionController session;
  late final SessionCoursesRepository courses;
  late final LocalLearningRepository repository;
  final richCalls = <({int lesson, String? key})>[];
  final legacyCalls = <String>[];
  Future<JsonResponse>? delayed;
  Future<JsonResponse>? delayedLesson;
  JsonResponse? lessonOverride;
  JsonResponse? imageOverride;
  bool opened = true;
  bool dripLocked = false;

  Future<void> login([String name = 'jmc_test_student_01']) async {
    await session.login(
      LoginRequest(identifier: name, password: fixtures.fixturePassword),
    );
  }

  Future<JsonResponse> _rich(
    Uri uri, {
    required String bearer,
    String? imageKey,
    void Function(int, Duration)? onResponse,
  }) async {
    expect(uri.origin, 'https://jmc-dev.local');
    expect(uri.hasQuery, isFalse);
    expect(bearer, fixtures.session()['access_token']);
    final id = int.parse(uri.pathSegments.last);
    richCalls.add((lesson: id, key: imageKey));
    if (session.presentation.identity?.id != 8983 || !opened) {
      return _error(403, 'CONTENT_LOCKED');
    }
    if (imageKey == null) {
      if (delayedLesson case final pending?) return pending;
      return lessonOverride ?? _ok(_lessonData(id));
    }
    if (delayed case final pending?) return pending;
    return imageOverride ?? _ok({'lesson_id': id, 'image': _imageData()});
  }

  Future<JsonResponse> _legacy(
    String method,
    Uri uri, {
    String? bearer,
    Map<String, Object?>? body,
    void Function(int, Duration)? onResponse,
  }) async {
    expect(method, 'GET');
    expect(bearer, fixtures.session()['access_token']);
    expect(body, isNull);
    final path = uri.pathSegments.last;
    legacyCalls.add(path);
    if (path == 'entitlement') {
      return _ok({'course_id': _course, 'entitled': true, 'reason': null});
    }
    if (path == 'curriculum') {
      return _ok({
        'course_id': _course,
        'access_mode': 'enrolled',
        'topics': [
          {
            'id': 26540,
            'title': 'Topic',
            'items': [
              {
                'id': _lesson,
                'title': 'Native reading',
                'type': 'lesson',
                'access': dripLocked ? 'locked' : 'available',
                if (dripLocked)
                  'unlock_message': 'Complete the earlier lesson.',
                'completed': false,
                'lesson_type': 'reading',
              },
            ],
          },
        ],
        'progress': {'completed_items': 0, 'total_items': 1, 'percent': 0},
        'next_item_id': dripLocked ? null : _lesson,
      });
    }
    return _ok(_lessonData(int.parse(path), rich: false));
  }

  Future<ProtectedLessonResponse> lesson([int id = _lesson]) async =>
      ((await repository.lesson(id))!
              as AccountsSuccess<ProtectedLessonResponse>)
          .data;

  void dispose() {
    repository.disposeRichReading();
    session.dispose();
  }
}

void main() {
  test(
    'content drip refresh invalidates a previously cached protected image',
    () async {
      final f = _LocalFixture();
      addTearDown(f.dispose);
      await f.login();
      final controller = LocalLearningController(f.repository);
      addTearDown(controller.dispose);
      await controller.openLesson(_lesson);
      final lease = controller.lesson!;
      expect(await controller.loadReadingImage(_key), base64Decode(_png));

      f.dripLocked = true;
      await controller.refresh();
      expect(controller.lesson, isNull);
      expect(controller.nextLessonId, isNull);
      expect(
        controller.curriculum?.curriculum.items.single.unlockMessage,
        'Complete the earlier lesson.',
      );
      expect(await f.repository.image(lease, _key), isNull);
      expect(f.richCalls.where((call) => call.key != null), hasLength(1));
    },
  );

  test(
    'content drip image denial revokes the open rich reading lease',
    () async {
      final f = _LocalFixture();
      addTearDown(f.dispose);
      await f.login();
      final controller = LocalLearningController(f.repository);
      addTearDown(controller.dispose);
      await controller.openLesson(_lesson);
      final lesson = controller.lesson!;
      f.imageOverride = _error(403, 'CONTENT_LOCKED');
      expect(await controller.loadReadingImage(_key), isNull);
      expect(controller.lesson, isNull);
      expect(f.repository.hasReadingAccess(lesson), isFalse);
      expect(await f.repository.image(lesson, _key), isNull);
      expect(f.richCalls.where((call) => call.key != null), hasLength(1));
      expect(f.session.presentation.status, FixtureSessionStatus.authenticated);
    },
  );

  test(
    'header wire contract uses bearer, GET and exact lesson route',
    () async {
      final requests = <_RecordingRequest>[];
      final client = const JsonClient();
      final uri = Uri.https(
        localCoursesHost,
        CoursesRequests.localReadingLesson(_course, _lesson).route,
      );
      final bearer = fixtures.session()['access_token']! as String;
      await HttpOverrides.runZoned(() async {
        await client.getProtectedReading(uri, bearer: bearer);
        await client.getProtectedReading(uri, bearer: bearer, imageKey: _key);
      }, createHttpClient: (_) => _RecordingClient(requests));
      expect(requests.map((request) => request.uri), [uri, uri]);
      expect(requests.map((request) => request.method), ['GET', 'GET']);
      for (final request in requests) {
        expect(
          request.headers.values[HttpHeaders.authorizationHeader],
          'Bearer $bearer',
        );
        expect(
          request.headers.values[protectedReadingFormatHeader],
          protectedReadingFormat,
        );
        expect(request.followRedirects, isFalse);
      }
      expect(
        requests.first.headers.values.containsKey(protectedReadingImageHeader),
        isFalse,
      );
      expect(requests.last.headers.values[protectedReadingImageHeader], _key);
      expect(
        () => client.getProtectedReading(
          uri.replace(host: 'jmcstudyhub.com'),
          bearer: bearer,
          imageKey: _key,
        ),
        throwsArgumentError,
      );
    },
  );

  test(
    'the debug transport requires opt-in and rejects non-lesson paths and malformed keys',
    () {
      final bearer = fixtures.session()['access_token']! as String;
      final uri = Uri.https(
        localCoursesHost,
        CoursesRequests.localReadingLesson(_course, _lesson).route,
      );
      final routes = localProtectedLearningRoutes(completion: false);
      final disabled = DebugLocalHttpsTransport(
        certificate: Uint8List(0),
        authorizedRoutes: routes,
      );
      final enabled = DebugLocalHttpsTransport(
        certificate: Uint8List(0),
        authorizedRoutes: routes,
        richReadingEnabled: true,
      );
      expect(
        () => disabled.getProtectedReading(uri, bearer: bearer),
        throwsArgumentError,
      );
      expect(
        () => enabled.getProtectedReading(
          uri,
          bearer: bearer,
          imageKey: 'a\r\nb',
        ),
        throwsArgumentError,
      );
      expect(
        () => enabled.getProtectedReading(
          uri.replace(path: '/wp-json/jmc-mobile/v1/lessons/99999'),
          bearer: bearer,
        ),
        throwsArgumentError,
      );
      expect(
        () => enabled.getProtectedReading(
          uri.replace(path: CoursesRequests.localCurriculum(_course).route),
          bearer: bearer,
        ),
        throwsArgumentError,
      );
      expect(
        () => enabled.getProtectedReading(
          uri.replace(host: 'jmcstudyhub.com'),
          bearer: bearer,
        ),
        throwsArgumentError,
      );
    },
  );

  test(
    'deduplicates authenticated images within each issued lesson and reuses successful bytes',
    () async {
      final f = _LocalFixture();
      addTearDown(f.dispose);
      await f.login();
      final reading = await f.lesson();
      expect(reading.richContent!.images.keys, [_key]);
      expect(await f.repository.image(reading, 'missing'), isNull);
      final first = f.repository.image(reading, _key);
      final duplicate = f.repository.image(reading, _key);
      expect(identical(first, duplicate), isTrue);
      expect(await first, base64Decode(_png));
      expect(await f.repository.image(reading, _key), base64Decode(_png));
      final nextReading = await f.lesson(_otherLesson);
      expect(await f.repository.image(nextReading, _key), base64Decode(_png));
      expect(f.richCalls.where((entry) => entry.key != null), [
        (lesson: _lesson, key: _key),
        (lesson: _otherLesson, key: _key),
      ]);
    },
  );

  test(
    'rejects malformed keys, MIME, bodies, and inconsistent declared or encoded dimensions',
    () async {
      final f = _LocalFixture();
      addTearDown(f.dispose);
      await f.login();
      final reading = await f.lesson();
      for (final payload in [
        _imageData(key: 'wrong'),
        _imageData(mime: 'image/svg+xml'),
        _imageData(encoded: '%%%'),
        _imageData(encoded: base64Encode(utf8.encode('<svg>unsafe</svg>'))),
        _imageData(encoded: 'A' * (maxProtectedImageEncodedLength + 1)),
        _imageData(width: 4097),
        _imageData(width: 1),
      ]) {
        f.imageOverride = _ok({'image': payload});
        expect(await f.repository.image(reading, _key), isNull);
      }
      // With no manifest dimensions, the codec still checks the actual file.
      f.lessonOverride = _ok({
        ..._lessonData(_lesson),
        'images': [
          {'key': _key},
          {'key': '../escape'},
          {'key': 'duplicate'},
          {'key': 'duplicate'},
        ],
      });
      final sparse = await f.lesson();
      expect(sparse.richContent!.images.keys, [_key]);
      f.imageOverride = _ok({'image': _imageData(width: 1)});
      expect(await f.repository.image(sparse, _key), isNull);
      f.imageOverride = _ok({'lesson_id': _otherLesson, 'image': _imageData()});
      expect(await f.repository.image(sparse, _key), isNull);
      f.imageOverride = _ok({'image': _imageData()});
      expect(await f.repository.image(sparse, _key), base64Decode(_png));
    },
  );

  test(
    'fallback handles legacy servers while keeping denied lessons unavailable',
    () async {
      final f = _LocalFixture();
      addTearDown(f.dispose);
      await f.login();
      f.lessonOverride = _ok(_lessonData(_lesson, rich: false));
      expect((await f.lesson()).richContent, isNull);
      expect(f.legacyCalls, isEmpty);
      f.lessonOverride = _error(406, 'UNSUPPORTED_FORMAT');
      expect((await f.lesson()).contentHtml, '<p>Legacy reading text.</p>');
      expect(f.legacyCalls, ['$_lesson']);
      f.lessonOverride = _error(403, 'CONTENT_LOCKED');
      expect((await f.repository.lesson(_lesson))?.status, 403);
      expect(f.legacyCalls, ['$_lesson']);

      final disabled = _LocalFixture(richEnabled: false);
      addTearDown(disabled.dispose);
      await disabled.login();
      expect((await disabled.lesson()).richContent, isNull);
      expect(disabled.richCalls, isEmpty);
    },
  );

  test(
    'logout and account switch reject previous content, image caches and late responses',
    () async {
      final f = _LocalFixture();
      addTearDown(f.dispose);
      await f.login();
      final reading = await f.lesson();
      f.repository.saveReadingOffset(reading, 420);
      expect(f.repository.readingOffset(reading), 420);
      final lateResponse = Completer<JsonResponse>();
      final lateLesson = Completer<JsonResponse>();
      f.delayed = lateResponse.future;
      final pending = f.repository.image(reading, _key);
      await Future<void>.delayed(Duration.zero);
      expect(f.richCalls.last.key, _key);
      f.delayedLesson = lateLesson.future;
      final pendingLesson = f.repository.lesson(_lesson);
      await f.session.signOut();
      await f.login('jmc_test_student_02');
      lateResponse.complete(_ok({'image': _imageData()}));
      lateLesson.complete(_ok(_lessonData(_lesson)));
      expect(await pending, isNull);
      expect(await pendingLesson, isNull);
      expect(await f.repository.image(reading, _key), isNull);
      expect((await f.repository.lesson(_lesson))?.status, 403);
      expect(f.repository.readingOffset(reading), 0);

      await f.session.signOut();
      await f.login();
      f.delayed = null;
      f.delayedLesson = null;
      final fresh = await f.lesson();
      expect(await f.repository.image(reading, _key), isNull);
      expect(await f.repository.image(fresh, _key), base64Decode(_png));
      expect(f.repository.readingOffset(fresh), 0);
    },
  );

  test(
    'definitive session invalidation drops displayed reading and cached attachments',
    () async {
      final f = _LocalFixture();
      addTearDown(f.dispose);
      await f.login();
      final controller = LocalLearningController(f.repository);
      addTearDown(controller.dispose);
      await controller.openLesson(_lesson);
      final reading = controller.lesson!;
      expect(reading.richContent, isNotNull);
      expect(await controller.loadReadingImage(_key), base64Decode(_png));
      f.lessonOverride = _error(401, 'SESSION_REVOKED');
      await f.repository.lesson(_lesson);
      expect(controller.lesson, isNull);
      expect(await f.repository.image(reading, _key), isNull);
    },
  );

  test(
    'an entitlement recheck clears the previous rich reading and image grants',
    () async {
      final f = _LocalFixture();
      addTearDown(f.dispose);
      await f.login();
      final controller = LocalLearningController(f.repository);
      addTearDown(controller.dispose);
      await controller.openLesson(_lesson);
      final reading = controller.lesson!;
      expect(await f.repository.image(reading, _key), base64Decode(_png));
      f.opened = false;
      await controller.openLesson(_lesson);
      expect(controller.lesson, isNull);
      expect(await f.repository.image(reading, _key), isNull);
    },
  );

  test(
    'a fresh read-only curriculum is reused on return and reopened lessons are verified',
    () async {
      final f = _LocalFixture();
      addTearDown(f.dispose);
      await f.login();
      final controller = LocalLearningController(
        f.repository,
        clock: () => fixtures.fixtureClock,
      );
      addTearDown(controller.dispose);
      await controller.openLesson(_lesson);
      expect(f.legacyCalls, ['entitlement', 'curriculum']);
      await controller.afterReading();
      expect(controller.curriculum, isNotNull);
      expect(f.legacyCalls, ['entitlement', 'curriculum']);
      await controller.openLesson(_lesson);
      expect(f.legacyCalls, [
        'entitlement',
        'curriculum',
        'entitlement',
        'curriculum',
      ]);
      expect(f.richCalls.where((call) => call.key == null), hasLength(2));
    },
  );

  testWidgets(
    'SCR-15 renders rich content with Hindi and correctly placed merged cells',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final f = _LocalFixture();
      addTearDown(f.dispose);
      await f.login();
      final reading = await f.lesson();
      await tester.pumpWidget(
        MaterialApp(
          home: ReadingLessonPreview.guarded(lesson: reading, local: true),
        ),
      );
      expect(find.text('पत्रकारिता और Media'), findsOneWidget);
      expect(find.textContaining('Hidden'), findsNothing);
      final header = tester.getRect(find.text('Merged heading'));
      final label = tester.getRect(find.text('Merged label'));
      final rowA = tester.getRect(find.text('Row A'));
      final rowB = tester.getRect(find.text('Row B'));
      expect(header.width, greaterThan(rowA.width * 1.8));
      expect(label.left, lessThan(rowA.left));
      expect(rowA.left, closeTo(rowB.left, 0.1));
      expect(rowA.top, lessThan(rowB.top));
      final horizontal = find.byWidgetPredicate(
        (widget) =>
            widget is SingleChildScrollView &&
            widget.scrollDirection == Axis.horizontal,
      );
      final scroll = tester.state<ScrollableState>(
        find.descendant(of: horizontal, matching: find.byType(Scrollable)),
      );
      expect(scroll.position.maxScrollExtent, greaterThan(0));
      await tester.drag(horizontal, const Offset(-150, 0));
      await tester.pumpAndSettle();
      expect(scroll.position.pixels, greaterThan(0));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'rich image dispatch uses only manifest placeholders and zoom closes when access ends',
    (tester) async {
      final access = ValueNotifier(true);
      addTearDown(access.dispose);
      final requests = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RichContent(
                markup:
                    '<p><img src="jmc-image:$_key" width="2" height="1" alt="चित्र">'
                    '<img src="https://jmcstudyhub.com/wp-content/uploads/private.jpg"></p>',
                loadProtectedImage: (key) async {
                  requests.add(key);
                  return base64Decode(_png);
                },
                protectedImageAccess: (
                  changes: access,
                  allowed: () => access.value,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(requests, [_key]);
      await tester.tap(find.byType(RichContentImage));
      await tester.pumpAndSettle();
      final viewer = find.byType(InteractiveViewer);
      expect(viewer, findsOneWidget);
      final viewport = tester.getRect(viewer);
      expect(viewport.width, tester.getSize(find.byType(Scaffold).last).width);
      final origin = viewport.center;
      final left = await tester.startGesture(
        origin - const Offset(35, 0),
        pointer: 1,
      );
      final right = await tester.startGesture(
        origin + const Offset(35, 0),
        pointer: 2,
      );
      await left.moveTo(origin - const Offset(100, 0));
      await right.moveTo(origin + const Offset(100, 0));
      await tester.pump();
      await left.moveTo(origin - const Offset(150, 0));
      await right.moveTo(origin + const Offset(150, 0));
      await tester.pump();
      expect(
        tester.getRect(find.byType(Image).last).width,
        greaterThan(viewport.width),
      );
      await left.up();
      await right.up();
      access.value = false;
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsNothing);
      expect(find.byType(Image), findsNothing);
    },
  );
}

class _RecordingClient implements HttpClient {
  _RecordingClient(this.requests);
  final List<_RecordingRequest> requests;

  @override
  set findProxy(String Function(Uri)? callback) {}

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    final request = _RecordingRequest(method, url);
    requests.add(request);
    return request;
  }

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingRequest implements HttpClientRequest {
  _RecordingRequest(this.method, this.uri);

  @override
  final String method;
  @override
  final Uri uri;
  @override
  bool followRedirects = true;
  @override
  bool persistentConnection = true;
  @override
  final _RecordingHeaders headers = _RecordingHeaders();
  @override
  Future<HttpClientResponse> close() async => _JsonResponse();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingHeaders implements HttpHeaders {
  final values = <String, Object>{};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) =>
      values[name] = value;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _JsonResponse extends Stream<List<int>> implements HttpClientResponse {
  @override
  int get statusCode => 200;
  @override
  int get contentLength => 2;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream.value(utf8.encode('{}')).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

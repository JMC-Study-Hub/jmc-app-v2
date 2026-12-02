import 'dart:async';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/features/catalogue/catalogue_storage.dart';
import 'package:jmc_app_v2/features/catalogue/dynamic_catalogue_repository.dart';
import 'package:jmc_app_v2/main.dart';
import 'package:jmc_app_v2/shared/json_client.dart';

class _MemoryStorage implements CatalogueStorage {
  final entries = <CatalogueStorageEntry, String>{};
  bool failWrites = false;

  @override
  Future<String?> read(CatalogueStorageEntry entry) async => entries[entry];

  @override
  Future<void> write(CatalogueStorageEntry entry, String value) async {
    if (failWrites) throw const FileSystemException('Test disk unavailable');
    entries[entry] = value;
  }

  @override
  Future<T> withRequestLock<T>(Future<T> Function() operation) => operation();
}

Map<String, Object?> _response({
  String? title = 'Sample remote catalogue',
  int? totalCourses,
  int? totalPages,
  Map<String, Object?> extraFields = const {},
}) => {
  'code': 'tutor_read_course',
  'message': 'Synthetic catalogue fixture',
  'data': {
    'posts': [
      if (title != null)
        {
          'ID': 80,
          'post_title': title,
          'post_name': 'sample-course',
          'price': '30',
          'thumbnail_url': 'https://example.invalid/image.png',
          'post_author': {'ID': 13, 'display_name': 'Sample author'},
          'course_category': [
            {'term_id': 14, 'name': 'Sample category', 'slug': 'sample'},
          ],
          ...extraFields,
        },
    ],
    'total_course': totalCourses ?? (title == null ? 0 : 1),
    'total_page': totalPages ?? (title == null ? 0 : 1),
  },
};

class _Scenario {
  _Scenario([_MemoryStorage? storage]) : storage = storage ?? _MemoryStorage();

  final _MemoryStorage storage;
  DateTime now = DateTime.utc(2026, 12, 2);
  int requests = 0;
  final uris = <Uri>[];
  Future<Object?> Function() respond = () async => _response();

  DynamicCatalogueRepository repository({
    CatalogueStorage? overrideStorage,
    Duration Function()? elapsed,
  }) => DynamicCatalogueRepository(
    storage: overrideStorage ?? storage,
    clock: () => now,
    elapsed: elapsed,
    transport: (uri) {
      uris.add(uri);
      requests++;
      return respond();
    },
  );

  void advance(Duration elapsed) => now = now.add(elapsed);
}

void main() {
  test(
    'fresh cache survives restart and becomes stale at exactly 15 minutes',
    () async {
      final scenario = _Scenario();
      final original = scenario.repository();
      await original.start();
      final stored = scenario.storage.entries[CatalogueStorageEntry.response]!;
      expect(stored, isNot(contains('thumbnail_url')));
      expect(stored, isNot(contains('"price"')));
      expect(stored, isNot(contains('Sample author')));
      expect(original.catalogue?.courses.single.author, isEmpty);
      expect(original.catalogue?.courses.single.thumbnailUrl, isNull);

      scenario.advance(const Duration(minutes: 15, milliseconds: -1));
      final cached = scenario.repository();
      await cached.start();
      expect(cached.fromCache, isTrue);
      expect(cached.stale, isFalse);
      expect(cached.cacheAge, const Duration(minutes: 15, milliseconds: -1));
      expect(scenario.requests, 1);
      expect(scenario.uris, [AppConfig.productionCatalogueUri]);

      scenario.advance(const Duration(milliseconds: 1));
      expect(cached.stale, isTrue);
      scenario.respond = () async =>
          throw const SocketException('Offline fixture');
      final stale = scenario.repository();
      await stale.start();
      expect(stale.issue, CatalogueIssue.offline);
      expect(stale.fromCache, isTrue);
      expect(stale.stale, isTrue);
      expect(stale.catalogue?.courses.single.title, 'Sample remote catalogue');
      expect(scenario.storage.entries[CatalogueStorageEntry.response], stored);
      expect(scenario.requests, 2);
    },
  );

  test(
    'concurrent startup and refresh share one request, then honor cooldown',
    () async {
      final scenario = _Scenario();
      final pending = Completer<Object?>();
      scenario.respond = () => pending.future;
      final repository = scenario.repository();
      final first = repository.start();
      expect(repository.start(), same(first));
      expect(repository.refresh(), same(first));
      pending.complete(_response());
      await first;
      expect(scenario.requests, 1);
      scenario.advance(const Duration(seconds: 59, milliseconds: 999));
      await repository.refresh();
      expect(repository.issue, CatalogueIssue.cooldown);
      expect(scenario.requests, 1);
      scenario.advance(const Duration(milliseconds: 1));
      scenario.respond = () async => _response(title: null);
      await repository.refresh();
      expect(repository.catalogue?.courses, isEmpty);
      expect(repository.issue, isNull);
      expect(scenario.requests, 2);
    },
  );

  test(
    'only ten failed attempts per rolling hour survive repository restart',
    () async {
      final scenario = _Scenario()
        ..respond = (() async =>
            throw const SocketException('Offline fixture'));
      final repository = scenario.repository();
      await repository.start();
      for (var attempt = 1; attempt < 10; attempt++) {
        scenario.advance(const Duration(minutes: 1));
        await repository.refresh();
      }
      expect(scenario.requests, 10);
      final restarted = scenario.repository();
      await restarted.start();
      expect(restarted.issue, CatalogueIssue.rateLimited);
      expect(restarted.catalogue, isNull);
      scenario.advance(
        const Duration(minutes: 50, seconds: 59, milliseconds: 999),
      );
      await restarted.refresh();
      expect(scenario.requests, 10);
      scenario.advance(const Duration(milliseconds: 1));
      await restarted.refresh();
      expect(restarted.issue, CatalogueIssue.milestoneExhausted);
      expect(scenario.requests, 10);
      scenario.advance(const Duration(hours: 3));
      final later = scenario.repository();
      await later.start();
      expect(later.issue, CatalogueIssue.milestoneExhausted);
      expect(scenario.requests, 10);
    },
  );

  for (final format in ['seconds', 'HTTP-date', 'invalid']) {
    test('HTTP 429 persists Retry-After in $format form', () async {
      final scenario = _Scenario();
      final wait = format == 'invalid'
          ? const Duration(minutes: 15)
          : const Duration(minutes: 4);
      final header = switch (format) {
        'seconds' => '240',
        'HTTP-date' => HttpDate.format(scenario.now.add(wait)),
        _ => 'invalid',
      };
      scenario.respond = () async => throw JsonHttpException(
        429,
        uri: AppConfig.productionCatalogueUri,
        retryAfter: header,
      );
      final repository = scenario.repository();
      await repository.start();
      expect(repository.issue, CatalogueIssue.rateLimited);
      expect(repository.retryAt, scenario.now.add(wait));
      scenario.advance(wait - const Duration(milliseconds: 1));
      final restarted = scenario.repository();
      await restarted.start();
      expect(restarted.issue, CatalogueIssue.halted);
      expect(restarted.retryAt, repository.retryAt);
      expect(scenario.requests, 1);
      scenario.advance(const Duration(milliseconds: 1));
      scenario.respond = () async => _response();
      await restarted.refresh();
      expect(scenario.requests, 1);
      expect(restarted.halted, isTrue);
    });
  }

  testWidgets('timeout is bounded and pending transport prevents overlap', (
    tester,
  ) async {
    final scenario = _Scenario();
    final pending = Completer<Object?>();
    scenario.respond = () => pending.future;
    final repository = scenario.repository();
    final started = repository.start();
    await tester.pump();
    expect(scenario.requests, 1);
    await tester.pump(const Duration(seconds: 14));
    expect(repository.loading, isTrue);
    await tester.pump(const Duration(seconds: 1));
    await started;
    expect(repository.issue, CatalogueIssue.offline);
    expect(repository.catalogue, isNull);
    scenario.advance(const Duration(minutes: 2));
    final denied = repository.refresh();
    await tester.pump();
    await denied;
    expect(scenario.requests, 1);
    final restarted = scenario.repository();
    final startup = restarted.start();
    await tester.pump();
    await startup;
    expect(restarted.issue, CatalogueIssue.storage);
    expect(scenario.requests, 1);
    pending.complete(_response(title: 'Ignored late result'));
    await tester.pump();
    expect(repository.catalogue, isNull);
    scenario.respond = () async => _response();
    final retry = repository.refresh();
    await tester.pump();
    await retry;
    expect(scenario.requests, 2);
    expect(
      repository.catalogue?.courses.single.title,
      'Sample remote catalogue',
    );
  });

  test(
    'a malformed or server response preserves successful cached data',
    () async {
      for (final status in [200, 503]) {
        final scenario = _Scenario();
        final repository = scenario.repository();
        await repository.start();
        final original =
            scenario.storage.entries[CatalogueStorageEntry.response];
        scenario.advance(const Duration(minutes: 1));
        scenario.respond = () async {
          if (status == 200) return {'success': true};
          throw JsonHttpException(
            status,
            uri: AppConfig.productionCatalogueUri,
            retryAfter: '240',
          );
        };
        await repository.refresh();
        expect(
          repository.issue,
          status == 200
              ? CatalogueIssue.invalidResponse
              : CatalogueIssue.server,
        );
        if (status == 503) {
          expect(
            repository.retryAt,
            scenario.now.add(const Duration(minutes: 4)),
          );
        }
        expect(
          repository.catalogue?.courses.single.title,
          'Sample remote catalogue',
        );
        expect(
          scenario.storage.entries[CatalogueStorageEntry.response],
          original,
        );
        scenario.advance(const Duration(minutes: 15));
        final restarted = scenario.repository();
        await restarted.start();
        expect(restarted.halted, isTrue);
        expect(scenario.requests, 2);
      }
    },
  );

  test(
    'bad cache is recoverable but corrupt ledger or unwritable budget fails closed',
    () async {
      final scenario = _Scenario();
      scenario.storage.entries[CatalogueStorageEntry.response] = '{';
      await scenario.repository().start();
      expect(scenario.requests, 1);

      scenario.advance(const Duration(minutes: 16));
      scenario.storage.entries[CatalogueStorageEntry.budget] =
          '{"attempts":[-1],"milestone_attempts":1,"pending":false,"blocked_until":null}';
      final corrupt = scenario.repository();
      await corrupt.start();
      expect(corrupt.stale, isTrue);
      expect(corrupt.issue, CatalogueIssue.storage);
      expect(scenario.requests, 1);

      final unwritable = _Scenario()..storage.failWrites = true;
      final repository = unwritable.repository();
      await repository.start();
      expect(repository.issue, CatalogueIssue.storage);
      expect(unwritable.requests, 0);
    },
  );

  test(
    'missing initialized ledger and failed settlement block later sessions',
    () async {
      final missing = _Scenario();
      await missing.repository().start();
      missing.storage.entries.remove(CatalogueStorageEntry.budget);
      missing.advance(const Duration(minutes: 16));
      final restarted = missing.repository();
      await restarted.start();
      expect(restarted.issue, CatalogueIssue.storage);
      expect(missing.requests, 1);

      final interrupted = _Scenario();
      interrupted.respond = () async {
        interrupted.storage.failWrites = true;
        throw JsonHttpException(
          429,
          uri: AppConfig.productionCatalogueUri,
          retryAfter: '3600',
        );
      };
      await interrupted.repository().start();
      interrupted.storage.failWrites = false;
      interrupted.advance(const Duration(hours: 2));
      final afterFailure = interrupted.repository();
      await afterFailure.start();
      expect(afterFailure.issue, CatalogueIssue.storage);
      expect(interrupted.requests, 1);
    },
  );

  test(
    'unexpected sensitive fields and invalid types never replace the snapshot',
    () async {
      for (final fields in <Map<String, Object?>>[
        {'lesson_content': 'Synthetic protected body'},
        {
          'post_author': {
            'ID': 13,
            'display_name': 'Sample',
            'email': 'synthetic sentinel',
          },
        },
        {'thumbnail_url': 42},
        {'post_title': 42},
      ]) {
        final scenario = _Scenario();
        final repository = scenario.repository();
        await repository.start();
        final original =
            scenario.storage.entries[CatalogueStorageEntry.response];
        scenario.advance(const Duration(minutes: 1));
        scenario.respond = () async => _response(extraFields: fields);
        await repository.refresh();
        expect(repository.issue, CatalogueIssue.invalidResponse);
        expect(repository.halted, isTrue);
        expect(repository.catalogue?.courses.single.author, isEmpty);
        expect(
          scenario.storage.entries[CatalogueStorageEntry.response],
          original,
        );
        await scenario.repository().refresh();
        expect(scenario.requests, 2);
      }
    },
  );

  test(
    'backward clock cannot erase attempts or make future cache fresh',
    () async {
      final scenario = _Scenario();
      await scenario.repository().start();
      scenario.advance(const Duration(minutes: -1));
      final restarted = scenario.repository();
      await restarted.start();
      expect(restarted.cacheAge, isNull);
      expect(restarted.stale, isTrue);
      expect(restarted.issue, CatalogueIssue.clock);
      expect(scenario.requests, 1);
    },
  );

  test(
    'forward wall-clock jumps pause requests in a running session',
    () async {
      final scenario = _Scenario();
      var elapsed = Duration.zero;
      final repository = scenario.repository(elapsed: () => elapsed);
      await repository.start();
      scenario.advance(const Duration(hours: 2));
      elapsed += const Duration(minutes: 1);
      await repository.refresh();
      expect(repository.issue, CatalogueIssue.clock);
      expect(scenario.requests, 1);
      scenario.advance(const Duration(hours: -2, minutes: 1));
      await repository.refresh();
      expect(repository.issue, isNull);
      expect(scenario.requests, 2);
    },
  );

  test(
    'file storage serializes requests and preserves data across instances',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'jmc-catalogue-test-',
      );
      addTearDown(() => directory.delete(recursive: true));
      FileCatalogueStorage storage() =>
          FileCatalogueStorage(() async => directory);
      final scenario = _Scenario();
      final inFlight = Completer<Object?>();
      final transportStarted = Completer<void>();
      scenario.respond = () {
        transportStarted.complete();
        return inFlight.future;
      };
      final first = scenario.repository(overrideStorage: storage()).start();
      await transportStarted.future;
      final competing = scenario.repository(overrideStorage: storage());
      await competing.start();
      expect(competing.issue, CatalogueIssue.storage);
      expect(scenario.requests, 1);
      inFlight.complete(_response());
      await first;
      final cached = scenario.repository(overrideStorage: storage());
      await cached.start();
      expect(cached.fromCache, isTrue);
      expect(scenario.requests, 1);
      await cached.refresh();
      expect(cached.issue, CatalogueIssue.cooldown);
    },
  );

  testWidgets('dynamic Home and Courses share a single loaded snapshot', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final scenario = _Scenario();
    scenario.respond = () async => _response(totalCourses: 3, totalPages: 2);
    final repository = scenario.repository();
    await tester.pumpWidget(
      JmcApp(repository: repository, source: CatalogueSource.controlledDynamic),
    );
    await tester.pumpAndSettle();
    expect(scenario.requests, 0);
    expect(find.text('Sample remote catalogue'), findsNothing);
    await tester.tap(find.widgetWithText(NavigationDestination, 'Courses'));
    await tester.pumpAndSettle();
    expect(find.text('Sample remote catalogue'), findsOneWidget);
    expect(find.text('Algebra & Functions'), findsNothing);
    await tester.tap(find.widgetWithText(NavigationDestination, 'Home'));
    await tester.pumpAndSettle();
    expect(find.text('Current catalogue'), findsOneWidget);
    const partial =
        'Partial catalogue. Search and categories cover the first page only.';
    expect(find.text(partial), findsOneWidget);
    await tester.tap(find.widgetWithText(ActionChip, 'Sample category'));
    await tester.pumpAndSettle();
    expect(find.text('Sample remote catalogue'), findsOneWidget);
    expect(find.text(partial), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(scenario.requests, 1);
    expect(
      tester
          .widget<ChoiceChip>(
            find.widgetWithText(ChoiceChip, 'Sample category'),
          )
          .selected,
      isTrue,
    );
  });

  test('redirect and access denial stop requests across restarts', () async {
    for (final status in [302, 401, 403]) {
      final scenario = _Scenario();
      scenario.respond = () async => throw JsonHttpException(
        status,
        uri: AppConfig.productionCatalogueUri,
      );
      await scenario.repository().start();
      final restarted = scenario.repository();
      await restarted.refresh();
      expect(restarted.halted, isTrue);
      expect(scenario.requests, 1);
    }
  });

  test('dynamic validation checks envelope, unique IDs and counts', () async {
    for (final fault in ['message', 'duplicate', 'ID', 'counts', 'slug']) {
      final scenario = _Scenario();
      final response = _response();
      final data = response['data'] as Map<String, Object?>;
      final posts = data['posts'] as List<Map<String, Object?>>;
      switch (fault) {
        case 'message':
          response.remove('message');
        case 'duplicate':
          posts.add(Map.of(posts.single));
          data['total_course'] = 2;
        case 'ID':
          posts.single['ID'] = 0;
        case 'counts':
          data['total_course'] = 0;
        case 'slug':
          posts.single.remove('post_name');
      }
      scenario.respond = () async => response;
      final repository = scenario.repository();
      await repository.start();
      expect(repository.halted, fault != 'slug', reason: fault);
      expect(repository.catalogue != null, fault == 'slug', reason: fault);
    }
  });

  test('either first-page count signal survives cache restoration', () async {
    for (final (courses, pages) in [(3, 1), (1, 2), (1, 1)]) {
      final scenario = _Scenario();
      scenario.respond = () async =>
          _response(totalCourses: courses, totalPages: pages);
      await scenario.repository().start();
      final cached = scenario.repository();
      await cached.start();
      expect(cached.catalogue?.isPartial, courses > 1 || pages > 1);
      expect(scenario.requests, 1);
    }
  });
}

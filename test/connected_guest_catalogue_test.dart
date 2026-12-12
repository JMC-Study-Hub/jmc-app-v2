import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/app_config.dart';
import 'package:jmc_app_v2/features/catalogue/cached_catalogue_repository.dart';
import 'package:jmc_app_v2/features/catalogue/catalogue_storage.dart';
import 'package:jmc_app_v2/features/catalogue/connected_guest_catalogue_repository.dart';
import 'package:jmc_app_v2/features/catalogue/guest_thumbnail_cache.dart';

const _archive = 'assets/catalogue/jmc_catalogue_snapshot.json';

void main() {
  test(
    'startup exposes the bundled catalogue while one background check runs',
    () async {
      final archive = File(_archive).readAsStringSync();
      final pending = Completer<Object?>();
      final dispatched = Completer<void>();
      var calls = 0;
      final repository = ConnectedGuestCatalogueRepository(
        storage: _MemoryStorage(),
        offlineCatalogue: CachedCatalogueRepository(
          readCache: () async => null,
          readBundledSnapshot: () async => archive,
        ),
        get: (_) {
          calls++;
          dispatched.complete();
          return pending.future;
        },
      );
      await repository.start();
      expect(repository.snapshot?.courses, hasLength(12));
      final refresh = repository.refresh(force: true);
      expect(repository.snapshot?.courses, hasLength(12));
      await dispatched.future;
      pending.completeError(const SocketException('Offline fixture'));
      await refresh;
      expect(calls, 1);
      expect(repository.snapshot?.courses, hasLength(12));
    },
  );

  test(
    'connected catalogue shares requests and reuses the sanitized cache',
    () async {
      final archive = File(_archive).readAsStringSync();
      final storage = _MemoryStorage();
      final response = Completer<Object?>();
      var now = DateTime.utc(2026, 12, 9);
      var requests = 0;
      ConnectedGuestCatalogueRepository create(
        Future<Object?> Function() get,
      ) => ConnectedGuestCatalogueRepository(
        storage: storage,
        offlineCatalogue: CachedCatalogueRepository(
          readCache: () async => null,
          readBundledSnapshot: () async => archive,
        ),
        clock: () => now,
        get: (uri) {
          expect(uri, AppConfig.productionCatalogueUri);
          requests++;
          return get();
        },
      );

      final repository = create(() => response.future);
      final home = repository.fetch();
      expect(repository.fetch(), same(home));
      response.complete(jsonDecode(archive));
      final first = await home;
      expect(first.courses.length, 12);
      expect(first.categoryNames.length, 4);
      expect(first.courses.first.thumbnailUrl, isNotNull);
      expect(requests, 1);
      final stored = storage.entries[CatalogueStorageEntry.response];
      expect(stored, contains('thumbnail_url'));
      expect(stored, isNot(contains('post_author')));

      expect(
        (await create(
          () => throw StateError('Unexpected request'),
        ).fetch()).courses.length,
        12,
      );
      expect(requests, 1);
      now = now.add(ConnectedGuestCatalogueRepository.freshness);
      final stale = await create(
        () => throw const SocketException('Offline fixture'),
      ).fetch();
      expect(stale.courses.first.id, first.courses.first.id);
      expect(requests, 2);
      await create(
        () => throw StateError('Unexpected immediate retry'),
      ).fetch();
      expect(requests, 2);
      expect(
        const LineSplitter().convert(
          storage.entries[CatalogueStorageEntry.requestHistory]!,
        ),
        hasLength(2),
      );
      expect(storage.entries, isNot(contains(CatalogueStorageEntry.budget)));
      expect(
        storage.entries,
        isNot(contains(CatalogueStorageEntry.initialized)),
      );
    },
  );

  test(
    'first offline launch uses the genuine bundle after a recorded attempt',
    () async {
      final storage = _MemoryStorage();
      final repository = ConnectedGuestCatalogueRepository(
        storage: storage,
        offlineCatalogue: CachedCatalogueRepository(
          readCache: () async => null,
          readBundledSnapshot: () async => File(_archive).readAsStringSync(),
        ),
        get: (_) async => throw const SocketException('Offline fixture'),
      );
      final listing = await repository.fetch();
      expect(listing.courses.first.id, 173275);
      expect(storage.entries[CatalogueStorageEntry.requestHistory], isNotEmpty);
      expect(storage.entries[CatalogueStorageEntry.response], isNull);
    },
  );

  test(
    'thumbnail downloads are validated, shared, and reused on restart',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'jmc-guest-image-test-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final uri = Uri.parse(
        'https://jmcstudyhub.com/wp-content/uploads/2026/sample.webp',
      );
      final download = Completer<Uint8List>();
      var requests = 0;
      final cache = GuestThumbnailCache(
        directory: () async => directory,
        download: (url) {
          expect(url, uri);
          requests++;
          return download.future;
        },
      );
      expect(await cache.load(uri.replace(host: 'example.test')), isNull);
      expect(await cache.load(uri.replace(query: 'token=fixture')), isNull);
      final first = cache.load(uri);
      expect(cache.load(uri), same(first));
      final bytes = Uint8List.fromList([1, 2, 3]);
      download.complete(bytes);
      expect(await first, bytes);

      final restarted = GuestThumbnailCache(
        directory: () async => directory,
        download: (_) => throw StateError('Unexpected download'),
      );
      expect(await restarted.load(uri), bytes);
      expect(requests, 1);
    },
  );
}

final class _MemoryStorage implements CatalogueStorage {
  final entries = <CatalogueStorageEntry, String>{};

  @override
  Future<String?> read(CatalogueStorageEntry entry) async => entries[entry];

  @override
  Future<void> write(CatalogueStorageEntry entry, String value) async {
    entries[entry] = value;
  }

  @override
  Future<T> withRequestLock<T>(Future<T> Function() operation) => operation();
}

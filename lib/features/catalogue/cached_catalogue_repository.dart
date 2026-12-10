import 'dart:convert';

import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/services.dart';

import 'catalogue_snapshot.dart';
import 'catalogue_storage.dart';
import 'course.dart';
import 'repository.dart';

/// The normal catalogue has local reads only and shares one validated snapshot.
class CachedCatalogueRepository implements CourseRepository {
  CachedCatalogueRepository({
    required Future<String?> Function() readCache,
    required Future<String> Function() readBundledSnapshot,
  }) : _readCache = readCache,
       _readBundledSnapshot = readBundledSnapshot;

  factory CachedCatalogueRepository.android() {
    final storage = FileCatalogueStorage.android();
    return CachedCatalogueRepository(
      readCache: () => storage.read(CatalogueStorageEntry.response),
      readBundledSnapshot: () =>
          rootBundle.loadString('assets/catalogue/jmc_catalogue_snapshot.json'),
    );
  }

  factory CachedCatalogueRepository.bundled() => CachedCatalogueRepository(
    readCache: () async => null,
    readBundledSnapshot: () =>
        rootBundle.loadString('assets/catalogue/jmc_catalogue_snapshot.json'),
  );

  final Future<String?> Function() _readCache;
  final Future<String> Function() _readBundledSnapshot;
  Future<CourseCatalogue>? _snapshot;

  @override
  Future<CourseCatalogue> fetch() => _snapshot ??= _load();

  Future<CourseCatalogue> _load() async {
    try {
      final raw = await _readCache();
      if (raw != null) return decodeStoredCatalogue(raw).$1;
    } on Exception {
      // A missing or unusable device cache falls back to the bundled capture.
    }

    try {
      return parsePublicCatalogueSnapshot(
        jsonDecode(await _readBundledSnapshot()),
      );
    } on Exception {
      throw const _SavedCatalogueUnavailable();
    } on FlutterError {
      throw const _SavedCatalogueUnavailable();
    }
  }
}

class _SavedCatalogueUnavailable implements Exception {
  const _SavedCatalogueUnavailable();
}

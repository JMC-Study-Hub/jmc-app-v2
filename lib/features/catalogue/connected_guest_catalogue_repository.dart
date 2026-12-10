import 'dart:convert';

import '../../app_config.dart';
import '../../shared/json_client.dart';
import 'catalogue_snapshot.dart';
import 'catalogue_storage.dart';
import 'course.dart';
import 'repository.dart';

/// The connected demo uses its own cache and attempt history.
final class ConnectedGuestCatalogueRepository implements CourseRepository {
  ConnectedGuestCatalogueRepository({
    required CatalogueStorage storage,
    required CourseRepository offlineCatalogue,
    Future<Object?> Function(Uri)? get,
    DateTime Function()? clock,
  }) : _storage = storage,
       _offlineCatalogue = offlineCatalogue,
       _get = get ?? const JsonClient().get,
       _clock = clock ?? DateTime.now;

  static const freshness = Duration(minutes: 30);
  static const retryInterval = Duration(minutes: 5);

  final CatalogueStorage _storage;
  final CourseRepository _offlineCatalogue;
  final Future<Object?> Function(Uri) _get;
  final DateTime Function() _clock;
  Future<CourseCatalogue>? _snapshot;

  @override
  Future<CourseCatalogue> fetch() => _snapshot ??= _load();

  Future<CourseCatalogue> _load() async {
    var cached = await _readCache();
    try {
      final result = await _storage.withRequestLock(() async {
        cached = await _readCache() ?? cached;
        final now = _clock().toUtc();
        if (cached case (final catalogue, final savedAt)?
            when !now.isBefore(savedAt) &&
                now.difference(savedAt) < freshness) {
          return catalogue;
        }

        final history =
            await _storage.read(CatalogueStorageEntry.requestHistory) ?? '';
        final entries = const LineSplitter().convert(history);
        if (entries.isNotEmpty) {
          final previous = DateTime.parse(entries.last);
          if (now.difference(previous) < retryInterval) return null;
        }
        // Reserve and record the attempt before sending it, including failures.
        await _storage.write(
          CatalogueStorageEntry.requestHistory,
          '$history${now.toIso8601String()}\n',
        );
        final raw = await _get(AppConfig.productionCatalogueUri);
        final catalogue = parsePublicCatalogueSnapshot(raw);
        try {
          await _storage.write(
            CatalogueStorageEntry.response,
            jsonEncode({
              'saved_at': _clock().millisecondsSinceEpoch,
              'response': publicCatalogueResponse(raw as Map<String, Object?>),
            }),
          );
        } on Exception {
          // A verified response can still be shown for this session.
        }
        return catalogue;
      });
      if (result != null) return result;
    } on Exception {
      // A failed request or unavailable cache must leave guest discovery usable.
    }
    return cached?.$1 ?? await _offlineCatalogue.fetch();
  }

  Future<(CourseCatalogue, DateTime)?> _readCache() async {
    try {
      final raw = await _storage.read(CatalogueStorageEntry.response);
      return raw == null ? null : decodeStoredCatalogue(raw);
    } on Exception {
      return null;
    }
  }
}

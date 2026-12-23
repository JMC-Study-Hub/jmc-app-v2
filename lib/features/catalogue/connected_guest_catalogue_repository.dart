import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../app_config.dart';
import '../../shared/json_client.dart';
import 'catalogue_snapshot.dart';
import 'catalogue_storage.dart';
import 'course.dart';
import 'production_course_catalogue.dart';
import 'repository.dart';

/// The connected demo uses its own cache and attempt history.
final class ConnectedGuestCatalogueRepository extends ChangeNotifier
    implements CourseRepository {
  ConnectedGuestCatalogueRepository({
    required CatalogueStorage storage,
    required CourseRepository offlineCatalogue,
    Future<Object?> Function(Uri)? get,
    DateTime Function()? clock,
    this.enableProductionDiscovery = false,
    ProductionCourseCatalogue? productionDiscovery,
  }) : _storage = storage,
       _productionDiscovery = productionDiscovery,
       _offlineCatalogue = offlineCatalogue,
       _get = get ?? const JsonClient().get,
       _clock = clock ?? DateTime.now;

  static const freshness = Duration(minutes: 30);
  static const retryInterval = Duration(minutes: 5);

  final CatalogueStorage _storage;
  final CourseRepository _offlineCatalogue;
  final Future<Object?> Function(Uri) _get;
  final DateTime Function() _clock;
  final bool enableProductionDiscovery;
  final ProductionCourseCatalogue? _productionDiscovery;
  late final ProductionCourseCatalogue? discovery =
      _productionDiscovery ??
      (enableProductionDiscovery
          ? ProductionCourseCatalogue(
              ratings: (id) => _snapshot?.courses
                  .where((course) => course.id == id)
                  .firstOrNull
                  ?.ratings,
            )
          : null);
  CourseCatalogue? _snapshot;
  CourseCatalogue? get snapshot => _snapshot;
  bool initialUnavailable = false;
  Future<void>? _startup;
  Future<CourseCatalogue>? _network;
  DateTime? _checkedAt;

  @override
  Future<CourseCatalogue> fetch() {
    final saved = _snapshot;
    if (saved != null) return Future.value(saved);
    final startup = _startup;
    return startup == null
        ? _request(force: false)
        : startup.then((_) => _snapshot ?? _request(force: false));
  }

  Future<void> start() => _startup ??= _showSaved();

  Future<void> _showSaved() async {
    try {
      final saved = await _readCache();
      if (_snapshot == null) {
        final snapshot = saved?.$1 ?? await _offlineCatalogue.fetch();
        if (_snapshot == null) _publish(snapshot);
      }
    } on Exception {
      if (_snapshot == null) {
        initialUnavailable = true;
        notifyListeners();
      }
    }
    unawaited(refresh());
  }

  Future<void> refresh({bool force = false}) async {
    final age = _checkedAt == null ? null : _clock().difference(_checkedAt!);
    if (!force &&
        _snapshot != null &&
        age != null &&
        !age.isNegative &&
        age < retryInterval)
      return;
    try {
      await _request(force: force);
    } on Exception {
      if (_snapshot == null) {
        initialUnavailable = true;
        notifyListeners();
      }
    }
  }

  Future<CourseCatalogue> _request({required bool force}) {
    if (_network case final pending?) return pending;
    late final Future<CourseCatalogue> flight;
    flight = _load(force: force)
        .then((catalogue) {
          _checkedAt = _clock();
          _publish(catalogue);
          return catalogue;
        })
        .whenComplete(() {
          if (identical(_network, flight)) _network = null;
        });
    return _network = flight;
  }

  void _publish(CourseCatalogue catalogue) {
    if (identical(_snapshot, catalogue)) return;
    _snapshot = catalogue;
    initialUnavailable = false;
    notifyListeners();
  }

  Future<CourseCatalogue> _load({required bool force}) async {
    var cached = await _readCache();
    try {
      final result = await _storage.withRequestLock(() async {
        cached = await _readCache() ?? cached;
        final now = _clock().toUtc();
        if (cached case (final catalogue, final savedAt)?
            when !force &&
                !now.isBefore(savedAt) &&
                now.difference(savedAt) < freshness) {
          return _snapshot ?? catalogue;
        }

        final history =
            await _storage.read(CatalogueStorageEntry.requestHistory) ?? '';
        final entries = const LineSplitter().convert(history);
        if (entries.isNotEmpty) {
          final previous = DateTime.parse(entries.last);
          final successfulAttempt =
              cached != null && !cached!.$2.isBefore(previous);
          if (now.difference(previous) < retryInterval &&
              !(force && successfulAttempt))
            return null;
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
    return _snapshot ?? cached?.$1 ?? await _offlineCatalogue.fetch();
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

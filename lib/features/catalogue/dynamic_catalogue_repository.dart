import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../app_config.dart';
import '../../shared/json_client.dart';
import 'catalogue_storage.dart';
import 'course.dart';
import 'repository.dart';

enum CatalogueIssue {
  offline,
  server,
  invalidResponse,
  rateLimited,
  milestoneExhausted,
  cooldown,
  storage,
  clock,
  halted,
}

class DynamicCatalogueRepository extends ChangeNotifier
    implements CourseRepository {
  DynamicCatalogueRepository({
    required CatalogueStorage storage,
    required Future<Object?> Function(Uri) transport,
    DateTime Function()? clock,
    Duration Function()? elapsed,
  }) : _storage = storage,
       _transport = transport,
       _clock = clock ?? DateTime.now,
       _elapsed = elapsed ?? (clock == null ? _monotonicClock() : null);

  static const freshness = Duration(minutes: 15);
  static const cooldown = Duration(seconds: 60);
  static const timeout = Duration(seconds: 15);
  static const _window = Duration(hours: 1);
  static const _limit = 10;
  static const _milestoneLimit = 10;
  static const _initializationMarker = 'mc-cp-003-initialized';
  static const _maxTimestamp = 8640000000000000;

  final CatalogueStorage _storage;
  final Future<Object?> Function(Uri) _transport;
  final DateTime Function() _clock;
  final Duration Function()? _elapsed;
  Future<void>? _operation;
  Future<void>? _startup;
  Future<void>? _restoration;
  bool _transportPending = false;
  bool _disposed = false;
  int? _lastObservedTime;
  int? _clockOffset;
  CourseCatalogue? _catalogue;
  DateTime? _savedAt;
  bool _fromCache = false;
  bool _loading = true;
  CatalogueIssue? _issue;
  DateTime? _retryAt;
  bool _halted = false;

  CourseCatalogue? get catalogue => _catalogue;
  bool get loading => _loading;
  bool get fromCache => _fromCache;
  CatalogueIssue? get issue => _issue;
  DateTime? get retryAt => _retryAt;
  bool get halted => _halted;

  Duration? get cacheAge {
    final savedAt = _savedAt;
    if (savedAt == null) return null;
    final age = _clock().difference(savedAt);
    return age.isNegative ? null : age;
  }

  bool get stale => _catalogue != null && (cacheAge ?? freshness) >= freshness;

  Future<void> restore() => _restoration ??= _restoreCache().whenComplete(() {
    if (_operation == null) _loading = false;
    _emit();
  });

  Future<void> start() => _startup ??= _run(manual: false, initialize: true);

  Future<void> refresh() =>
      _operation ??
      (_startup == null
          ? (_startup = _run(manual: true, initialize: true))
          : _run(manual: true, initialize: false));

  @override
  Future<CourseCatalogue> fetch() async {
    await start();
    return _catalogue ?? (throw StateError('Catalogue unavailable: $_issue'));
  }

  Future<void> _run({required bool manual, required bool initialize}) {
    return _operation ??= Future<void>.microtask(() async {
      _loading = true;
      _issue = null;
      _retryAt = null;
      _emit();
      try {
        if (initialize) {
          await restore();
          if (!manual && _catalogue != null && !stale) return;
        }
        if (_transportPending) {
          _issue = CatalogueIssue.offline;
          return;
        }
        await _storage.withRequestLock(() => _request(manual));
      } on Exception {
        _issue = CatalogueIssue.storage;
      } finally {
        _loading = false;
        _operation = null;
        _emit();
      }
    });
  }

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> _restoreCache() async {
    try {
      final raw = await _storage.read(CatalogueStorageEntry.response);
      if (raw == null) return;
      final cache = _object(jsonDecode(raw));
      final savedAt = _timestamp(cache['saved_at']);
      _validateRecords(
        parseControlledCatalogue(cache['response'], allowMissingSlug: true),
      );
      final parsed = parseControlledCatalogue(
        _publicResponse(_object(cache['response'])),
        allowMissingSlug: true,
      );
      _savedAt = DateTime.fromMillisecondsSinceEpoch(savedAt, isUtc: true);
      _catalogue = parsed;
      _fromCache = true;
    } on Exception {
      // The request ledger is checked independently before any outbound call.
    }
  }

  Future<void> _request(bool manual) async {
    final raw = await _storage.read(CatalogueStorageEntry.budget);
    final marker = await _storage.read(CatalogueStorageEntry.initialized);
    final firstUse = raw == null && marker == null && _savedAt == null;
    if (!firstUse && (raw == null || marker != _initializationMarker)) {
      throw const FormatException('Missing catalogue request accounting');
    }
    final ledger = firstUse ? <String, Object?>{} : _object(jsonDecode(raw!));
    final total = firstUse ? 0 : ledger['milestone_attempts'];
    final storedAttempts = ledger['attempts'];
    final attempts = <int>[];
    if (total is! int ||
        total < (firstUse ? 0 : 1) ||
        total > _milestoneLimit) {
      throw const FormatException('Invalid catalogue milestone counter');
    }
    if (!firstUse) {
      final hasHalt = ledger.containsKey('halted');
      if (ledger.length != (hasHalt ? 5 : 4) ||
          (hasHalt && ledger['halted'] is! bool) ||
          !ledger.containsKey('blocked_until') ||
          ledger['pending'] != false ||
          storedAttempts is! List ||
          storedAttempts.length > _limit ||
          storedAttempts.length > total ||
          (total > 0 && storedAttempts.isEmpty)) {
        throw const FormatException('Invalid catalogue request ledger');
      }
      for (final entry in storedAttempts) {
        final time = _timestamp(entry);
        if (attempts.isNotEmpty && time < attempts.last) {
          throw const FormatException('Unordered catalogue request ledger');
        }
        attempts.add(time);
      }
    }
    final blockedUntil = ledger['blocked_until'] == null
        ? null
        : _timestamp(ledger['blocked_until']);
    if (ledger['halted'] == true) {
      _halted = true;
      _issue = CatalogueIssue.halted;
      if (blockedUntil != null) _block(CatalogueIssue.halted, blockedUntil);
      return;
    }
    final now = _clock().millisecondsSinceEpoch;
    if (now < 0 ||
        !_clockIsStable(now) ||
        now < (_lastObservedTime ?? 0) ||
        now < (_savedAt?.millisecondsSinceEpoch ?? 0) ||
        (attempts.isNotEmpty && now < attempts.last)) {
      _issue = CatalogueIssue.clock;
      return;
    }
    _lastObservedTime = now;
    if (blockedUntil != null && now < blockedUntil) {
      _block(CatalogueIssue.rateLimited, blockedUntil);
      return;
    }
    attempts.removeWhere((time) => now - time >= _window.inMilliseconds);
    if (attempts.length >= _limit) {
      _block(
        CatalogueIssue.rateLimited,
        attempts.first + _window.inMilliseconds,
      );
      return;
    }
    if (total >= _milestoneLimit) {
      _issue = CatalogueIssue.milestoneExhausted;
      return;
    }
    if (manual &&
        attempts.isNotEmpty &&
        now - attempts.last < cooldown.inMilliseconds) {
      _block(CatalogueIssue.cooldown, attempts.last + cooldown.inMilliseconds);
      return;
    }

    if (firstUse) {
      // Mark initialization before creating the ledger. Interrupted setup
      // leaves the store closed to requests.
      await _storage.write(
        CatalogueStorageEntry.initialized,
        _initializationMarker,
      );
    }
    attempts.add(now);
    final nextTotal = total + 1;
    await _saveLedger(attempts, nextTotal, pending: true);
    final CourseCatalogue parsed;
    final Map<String, Object?> publicResponse;
    int? nextBlockedUntil;
    var finalizeNow = true;
    _transportPending = true;
    final transport = Future<Object?>.sync(
      () => _transport(AppConfig.productionCatalogueUri),
    ).whenComplete(() => _transportPending = false);
    try {
      final response = _object(await transport.timeout(timeout));
      _validateResponse(response);
      publicResponse = _publicResponse(response);
      parsed = parseControlledCatalogue(publicResponse, allowMissingSlug: true);
    } on JsonHttpException catch (error) {
      _halted = _stopStatus(error.status);
      if (error.status == HttpStatus.tooManyRequests) {
        nextBlockedUntil = _responseRetryDeadline(error, now);
        _block(CatalogueIssue.rateLimited, nextBlockedUntil);
      } else {
        _issue = CatalogueIssue.server;
        if (error.status == HttpStatus.serviceUnavailable &&
            error.retryAfter != null) {
          nextBlockedUntil = _responseRetryDeadline(error, now);
          _block(CatalogueIssue.server, nextBlockedUntil);
        }
      }
      return;
    } on HttpException {
      _issue = CatalogueIssue.server;
      return;
    } on FormatException {
      _halted = true;
      _issue = CatalogueIssue.invalidResponse;
      return;
    } on TimeoutException {
      _issue = CatalogueIssue.offline;
      if (_transportPending) {
        finalizeNow = false;
        unawaited(_settleTimedOut(transport, attempts, nextTotal, now));
      }
      return;
    } on Exception {
      _issue = CatalogueIssue.offline;
      return;
    } finally {
      // If this write fails, the pending reservation remains durable and
      // prevents another session from losing an unknown Retry-After deadline.
      if (finalizeNow) {
        await _saveLedger(
          attempts,
          nextTotal,
          blockedUntil: nextBlockedUntil,
          halted: _halted,
        );
      }
    }

    final completedAt = _clock().millisecondsSinceEpoch;
    if (completedAt < now || !_clockIsStable(completedAt)) {
      _issue = CatalogueIssue.clock;
      return;
    }
    _lastObservedTime = completedAt;
    await _storage.write(
      CatalogueStorageEntry.response,
      jsonEncode({'saved_at': completedAt, 'response': publicResponse}),
    );
    _savedAt = DateTime.fromMillisecondsSinceEpoch(completedAt, isUtc: true);
    _catalogue = parsed;
    _fromCache = false;
  }

  Future<void> _saveLedger(
    List<int> attempts,
    int total, {
    bool pending = false,
    int? blockedUntil,
    bool halted = false,
  }) => _storage.write(
    CatalogueStorageEntry.budget,
    _ledgerJson(
      attempts,
      total,
      pending: pending,
      blockedUntil: blockedUntil,
      halted: halted,
    ),
  );

  String _ledgerJson(
    List<int> attempts,
    int total, {
    required bool pending,
    int? blockedUntil,
    bool halted = false,
  }) => jsonEncode({
    'attempts': attempts,
    'milestone_attempts': total,
    'pending': pending,
    'blocked_until': blockedUntil,
    'halted': halted,
  });

  Future<void> _settleTimedOut(
    Future<Object?> transport,
    List<int> attempts,
    int total,
    int startedAt,
  ) async {
    int? blockedUntil;
    var halted = false;
    try {
      await transport;
    } on JsonHttpException catch (error) {
      halted = _stopStatus(error.status);
      if (error.status == HttpStatus.tooManyRequests ||
          (error.status == HttpStatus.serviceUnavailable &&
              error.retryAfter != null)) {
        blockedUntil = _responseRetryDeadline(error, startedAt);
      }
    } on FormatException {
      halted = true;
    } on Exception {
      // The attempt is already counted. No late body is accepted.
    }
    await _operation;
    try {
      await _storage.withRequestLock(() async {
        final current = await _storage.read(CatalogueStorageEntry.budget);
        final marker = await _storage.read(CatalogueStorageEntry.initialized);
        if (marker == _initializationMarker &&
            current == _ledgerJson(attempts, total, pending: true)) {
          await _saveLedger(
            attempts,
            total,
            blockedUntil: blockedUntil,
            halted: halted,
          );
          _halted = halted;
          if (halted) _emit();
        }
      });
    } on Exception {
      // Leave the pending reservation in place if it cannot be settled.
    }
  }

  static bool _stopStatus(int status) =>
      (status >= 300 && status < 400) ||
      const {401, 403, 429, 503}.contains(status);

  static void _validateResponse(Map<String, Object?> response) {
    if (response['message'] is! String) {
      throw const FormatException('Invalid catalogue message');
    }
    _validateRecords(
      parseControlledCatalogue(response, allowMissingSlug: true),
    );
  }

  static void _validateRecords(CourseCatalogue catalogue) {
    final ids = catalogue.courses.map((course) => course.id).toSet();
    final count = catalogue.courses.length;
    if (ids.any((id) => id <= 0) ||
        ids.length != count ||
        catalogue.totalCourses < count ||
        (count == 0 &&
            (catalogue.totalCourses != 0 || catalogue.totalPages > 1)) ||
        (count > 0 && catalogue.totalPages == 0)) {
      throw const FormatException('Inconsistent catalogue records');
    }
  }

  int _responseRetryDeadline(JsonHttpException error, int startedAt) {
    final receivedAt = _clock().millisecondsSinceEpoch;
    return _retryDeadline(
      error.retryAfter,
      receivedAt < startedAt ? startedAt : receivedAt,
    );
  }

  void _block(CatalogueIssue issue, int until) {
    _issue = issue;
    _retryAt = DateTime.fromMillisecondsSinceEpoch(until, isUtc: true);
  }

  bool _clockIsStable(int wallTime) {
    final elapsed = _elapsed;
    if (elapsed == null) return true;
    final offset = wallTime - elapsed().inMilliseconds;
    final original = _clockOffset ??= offset;
    return (offset - original).abs() <=
        const Duration(seconds: 30).inMilliseconds;
  }

  static Duration Function() _monotonicClock() {
    final stopwatch = Stopwatch()..start();
    return () => stopwatch.elapsed;
  }

  /// Retain only the public fields used by Home, filtering and Course Details.
  static Map<String, Object?> _publicResponse(Map<String, Object?> raw) {
    final data = _object(raw['data']);
    return {
      'code': raw['code'],
      'data': {
        'total_course': data['total_course'],
        'total_page': data['total_page'],
        'posts': [
          for (final post in (data['posts'] as List).map(_object))
            {
              for (final key in const [
                'ID',
                'post_title',
                'post_name',
                'course_category',
                'course_tag',
              ])
                if (post.containsKey(key)) key: post[key],
            },
        ],
      },
    };
  }

  static Map<String, Object?> _object(Object? value) {
    if (value is Map<String, Object?>) return value;
    throw const FormatException('Invalid catalogue storage object');
  }

  static int _timestamp(Object? value) {
    if (value is int && value >= 0 && value <= _maxTimestamp) return value;
    throw const FormatException('Invalid catalogue timestamp');
  }

  static int _retryDeadline(String? header, int now) {
    final value = header?.trim();
    final fallback = now + freshness.inMilliseconds;
    if (value == null || value.isEmpty) return fallback;
    if (RegExp(r'^\d+$').hasMatch(value)) {
      final seconds = int.tryParse(value);
      if (seconds == null || seconds > (_maxTimestamp - now) ~/ 1000) {
        return _maxTimestamp;
      }
      return now + seconds * 1000;
    }
    try {
      final date = HttpDate.parse(value).millisecondsSinceEpoch;
      return date > now ? date : now;
    } on HttpException {
      return fallback;
    } on FormatException {
      return fallback;
    }
  }
}

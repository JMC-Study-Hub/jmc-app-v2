import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../shared/json_client.dart';
import '../../shared/pilot_diagnostics.dart';
import '../accounts_contract/accounts_endpoints.dart';
import '../courses_contract/course_requests.dart';
import '../courses_contract/course_responses.dart';
import '../courses_contract/protected_rich_reading.dart';
import 'session_courses_repository.dart';

/// In-memory image leases and offsets bound to one course and authorized session.
final class ProtectedReadingRepository {
  ProtectedReadingRepository({
    required this.courses,
    required this.courseId,
    required this.transport,
    required this.supportsLesson,
  }) {
    _scope = courses.session.accountScope;
    _authorization = courses.session.authorizationContext;
    courses.session.addListener(_sessionChanged);
  }

  final SessionCoursesRepository courses;
  final int courseId;
  final ProtectedReadingRequest transport;
  final bool Function(int) supportsLesson;
  bool _disposed = false;
  int? _scope;
  ({int scope, int revision})? _authorization;
  final _grants = <int, ProtectedRichContent>{};
  final _images = <_LessonImageKey, Uint8List>{};
  final _loadingImages = <_LessonImageKey, Future<Uint8List?>>{};
  final _imageWaiters = Queue<Completer<void>>();
  int _activeImageRequests = 0;
  final _offsets = <int, double>{};
  int _cachedImageBytes = 0;
  static const _maxCacheBytes = 8 * 1024 * 1024;

  Future<AccountsResult<ProtectedLessonResponse>?> lesson(int id) async {
    final scope = _scope;
    if (!_current(scope) || !supportsLesson(id)) return null;
    final result = await courses.readProtectedReading(
      CoursesRequests.localReadingLesson(courseId, id, rich: true),
      transport,
    );
    if (!_current(scope) || !sessionContextEstablished || !supportsLesson(id))
      return null;
    _updateGrant(
      id,
      result is AccountsSuccess<ProtectedLessonResponse>
          ? result.data.richContent
          : null,
    );
    // A successful legacy projection already contains the text. Retry the read
    // without negotiation only when the server says the format is unavailable.
    if (const {406, 415, 501}.contains(result?.status)) {
      final legacy = await courses.readProtected(
        CoursesRequests.localReadingLesson(courseId, id),
      );
      return _current(scope) && sessionContextEstablished && supportsLesson(id)
          ? legacy
          : null;
    }
    return result;
  }

  bool _current(int? scope) =>
      !_disposed &&
      scope != null &&
      scope == _scope &&
      scope == courses.session.accountScope;

  bool _authorized(ProtectedLessonResponse lesson) =>
      _current(_scope) &&
      sessionContextEstablished &&
      lesson.courseId == courseId &&
      supportsLesson(lesson.id) &&
      lesson.richContent != null &&
      identical(_grants[lesson.id], lesson.richContent);

  bool hasReadingAccess(ProtectedLessonResponse lesson) => _authorized(lesson);

  void _updateGrant(int id, ProtectedRichContent? next) {
    if (next == null) {
      _grants.remove(id);
    } else {
      _grants[id] = next;
    }
    final stale = _images.keys
        .where(
          (key) =>
              key.lesson == id &&
              next?.images[key.metadata.key] != key.metadata,
        )
        .toList();
    for (final key in stale) {
      _cachedImageBytes -= _images.remove(key)!.length;
    }
    _loadingImages.removeWhere(
      (key, _) =>
          key.lesson == id && next?.images[key.metadata.key] != key.metadata,
    );
  }

  Future<Uint8List?> image(ProtectedLessonResponse lesson, String key) {
    final metadata = lesson.richContent?.images[key];
    if (!_authorized(lesson) || metadata == null) {
      return Future.value(null);
    }
    final cacheKey = (lesson: lesson.id, metadata: metadata);
    if (_images.remove(cacheKey) case final cached?) {
      _images[cacheKey] = cached;
      return Future.value(cached);
    }
    return _loadingImages.putIfAbsent(cacheKey, () {
      final scope = _scope;
      late final Future<Uint8List?> pending;
      pending =
          _loadImage(
            cacheKey,
            scope,
            transport,
            () => identical(_loadingImages[cacheKey], pending),
          ).whenComplete(() {
            if (identical(_loadingImages[cacheKey], pending)) {
              _loadingImages.remove(cacheKey);
            }
          });
      return pending;
    });
  }

  Future<Uint8List?> _loadImage(
    _LessonImageKey key,
    int? scope,
    ProtectedReadingRequest transport,
    bool Function() isPending,
  ) async {
    final timer = pilotTimer();
    if (_activeImageRequests < 3) {
      _activeImageRequests++;
      // Allow the in-flight entry to be installed before validating the lease.
      await Future<void>.value();
    } else {
      final waiter = Completer<void>();
      _imageWaiters.add(waiter);
      await waiter.future;
    }
    try {
      if (!isPending() || !_imageAllowed(key, scope)) return null;
      final result = await courses.readProtectedReading(
        CoursesRequests.protectedReadingImage(
          courseId,
          key.lesson,
          key.metadata,
        ),
        transport,
        imageKey: key.metadata.key,
      );
      if (!isPending() || !_imageAllowed(key, scope)) return null;
      if (result?.status == 403 || result?.status == 404) {
        invalidateLesson(key.lesson);
      }
      if (result is! AccountsSuccess<ProtectedReadingImage>) return null;
      final image = result.data;
      if (!await _matchesDimensions(image) ||
          !isPending() ||
          !_imageAllowed(key, scope))
        return null;
      while (_cachedImageBytes + image.bytes.length > _maxCacheBytes &&
          _images.isNotEmpty) {
        _cachedImageBytes -= _images.remove(_images.keys.first)!.length;
      }
      _images[key] = image.bytes;
      _cachedImageBytes += image.bytes.length;
      pilotResult(timer, 'reader.image_validated');
      return image.bytes;
    } finally {
      if (_imageWaiters.isEmpty) {
        _activeImageRequests--;
      } else {
        _imageWaiters.removeFirst().complete();
      }
    }
  }

  bool _imageAllowed(_LessonImageKey key, int? scope) =>
      _current(scope) &&
      sessionContextEstablished &&
      supportsLesson(key.lesson) &&
      _grants[key.lesson]?.images[key.metadata.key] == key.metadata;

  bool get sessionContextEstablished =>
      courses.session.authorizationContext != null &&
      _authorization == courses.session.authorizationContext;

  static Future<bool> _matchesDimensions(ProtectedReadingImage image) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(image.bytes);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        return descriptor.width == image.width &&
            descriptor.height == image.height;
      } finally {
        descriptor.dispose();
      }
    } on Exception {
      return false;
    } finally {
      buffer.dispose();
    }
  }

  double readingOffset(ProtectedLessonResponse lesson) =>
      _authorized(lesson) ? _offsets[lesson.id] ?? 0 : 0;

  void saveReadingOffset(ProtectedLessonResponse lesson, double offset) {
    if (_authorized(lesson) && offset.isFinite && offset >= 0) {
      _offsets[lesson.id] = offset;
    }
  }

  void _sessionChanged() {
    final next = courses.session.accountScope;
    final authorization = courses.session.authorizationContext;
    if (_scope == next && _authorization == authorization) return;
    _scope = next;
    _authorization = authorization;
    _clearRichReading();
  }

  void invalidate() => _clearRichReading();

  void releaseLesson(ProtectedLessonResponse lesson) {
    if (lesson.richContent != null &&
        identical(_grants[lesson.id], lesson.richContent)) {
      _updateGrant(lesson.id, null);
    }
  }

  void invalidateLesson(int id) {
    _updateGrant(id, null);
    _offsets.remove(id);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    courses.session.removeListener(_sessionChanged);
    _clearRichReading();
  }

  void _clearRichReading() {
    _grants.clear();
    _images.clear();
    _loadingImages.clear();
    _offsets.clear();
    _cachedImageBytes = 0;
  }
}

typedef _LessonImageKey = ({int lesson, ProtectedImageMetadata metadata});

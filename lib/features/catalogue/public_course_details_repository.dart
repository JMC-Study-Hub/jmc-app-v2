import 'dart:convert';
import 'dart:io';

import '../../shared/json_client.dart';
import 'course.dart';
import 'connected_guest_catalogue_repository.dart';
import 'course_details_metadata.dart';
import 'repository.dart';
import 'wordpress_course_description.dart';

typedef PublicCourseDetails = ({
  Future<CourseDetailsMetadata?> native,
  Future<WordPressCourseDescription?> description,
});

class PublicCourseDetailsUnavailable implements Exception {
  const PublicCourseDetailsUnavailable();
}

/// These readers are bound to the exact course objects from the genuine
/// catalogue. Native metadata and WordPress descriptions have separate caches.
final class PublicCourseDetailsRepository {
  PublicCourseDetailsRepository({
    required CourseRepository catalogue,
    required Future<Directory> Function() directory,
    Future<Object?> Function(Uri)? get,
    DateTime Function()? clock,
  }) : _catalogue = catalogue,
       _directory = directory,
       _get = get ?? const JsonClient().get,
       _clock = clock ?? DateTime.now;

  static const freshness = Duration(minutes: 30);
  static const _host = 'jmcstudyhub.com';
  static const _descriptionFields =
      'id,slug,link,title,content,excerpt,featured_media';
  final CourseRepository _catalogue;
  final Future<Directory> Function() _directory;
  final Future<Object?> Function(Uri) _get;
  final DateTime Function() _clock;
  final _native = <int, Future<CourseDetailsMetadata?>>{};
  final _descriptions = <int, Future<WordPressCourseDescription?>>{};
  Future<void> _history = Future.value();

  PublicCourseDetails open(Course course) {
    final id = course.id;
    return (
      native: _open(
        course,
        _native,
        Uri.https(_host, '/wp-json/tutor/v1/courses/$id'),
        'native',
        CourseDetailsMetadata.fromTutorJson,
        (_, response) => _nativeCachePayload(response as Map<String, Object?>),
      ),
      description: _open(
        course,
        _descriptions,
        Uri.https(_host, '/wp-json/wp/v2/courses/$id', {
          '_fields': _descriptionFields,
        }),
        'wordpress',
        (response) => WordPressCourseDescription.fromJson(response, id),
        (description, _) => description.toCacheJson(),
      ),
    );
  }

  Future<T?> _open<T>(
    Course course,
    Map<int, Future<T?>> inFlight,
    Uri uri,
    String source,
    T? Function(Object?) parse,
    Map<String, Object?> Function(T, Object?) project,
  ) async {
    try {
      final catalogue = _catalogue;
      if (course.id <= 0) return null;
      if (catalogue is! ConnectedGuestCatalogueRepository ||
          catalogue.discovery?.contains(course) != true) {
        final listing = await catalogue.fetch();
        if (!listing.courses.any((entry) => identical(entry, course)))
          return null;
      }
    } on Exception {
      return null;
    }
    return inFlight.putIfAbsent(
      course.id,
      () => _load(course.id, uri, source, parse, project).whenComplete(() {
        inFlight.remove(course.id);
      }),
    );
  }

  Future<T?> _load<T>(
    int id,
    Uri uri,
    String source,
    T? Function(Object?) parse,
    Map<String, Object?> Function(T, Object?) project,
  ) async {
    final Directory directory;
    try {
      final root = await _directory();
      directory = await Directory(
        '${root.path}/public-course-details',
      ).create(recursive: true);
    } on Exception {
      return null;
    }
    final cache = File('${directory.path}/$source-$id.json');
    T? stale;
    try {
      final saved =
          jsonDecode(await cache.readAsString()) as Map<String, Object?>;
      final timestamp = saved['saved_at'];
      if (timestamp is int && saved['course_id'] == id) {
        stale = parse(saved['response']);
        final age = _clock().millisecondsSinceEpoch - timestamp;
        if (stale != null && age >= 0 && age < freshness.inMilliseconds) {
          return stale;
        }
      }
    } on FormatException {
      // Ignore unreadable cached responses.
    } on TypeError {
      // Ignore unreadable cached responses.
    } on FileSystemException {
      // A course need not have a cached response.
    }

    final Object? response;
    try {
      await _recordAttempt(directory, uri, id);
      response = await _get(uri);
    } on JsonHttpException catch (error) {
      if (const {401, 403, 404, 410}.contains(error.status)) {
        await _discard(cache);
        return null;
      }
      return stale ?? (throw const PublicCourseDetailsUnavailable());
    } on Exception {
      return stale ?? (throw const PublicCourseDetailsUnavailable());
    }

    final result = parse(response);
    if (result == null) {
      await _discard(cache);
      return null;
    }
    try {
      final temporary = File('${cache.path}.tmp');
      await temporary.writeAsString(
        jsonEncode({
          'course_id': id,
          'saved_at': _clock().millisecondsSinceEpoch,
          'response': project(result, response),
        }),
        flush: true,
      );
      await temporary.rename(cache.path);
    } on FileSystemException {
      // The verified current response is still usable.
      await _discard(cache);
    }
    return result;
  }

  Future<void> _recordAttempt(Directory directory, Uri uri, int id) {
    final entry = jsonEncode({
      'at': _clock().toUtc().toIso8601String(),
      'method': 'GET',
      'course_id': id,
      'url': uri.toString(),
    });
    final write = _history.then<void>((_) async {
      final file = File('${directory.path}/requests.jsonl');
      await file.writeAsString('$entry\n', mode: FileMode.append, flush: true);
    });
    _history = write.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return write;
  }
}

Future<void> _discard(File file) async {
  try {
    await file.delete();
  } on FileSystemException {
    // There may be no previous response to remove.
  }
}

Map<String, Object?> _nativeCachePayload(Map<String, Object?> response) {
  final data = response['data']! as Map<String, Object?>;
  return {
    'code': 'tutor_read_course',
    'data': {
      for (final field in const [
        'course_price_type',
        'course_duration',
        'course_level',
        'course_benefits',
        'course_requirements',
        'course_target_audience',
        'course_material_includes',
      ])
        if (data.containsKey(field)) field: data[field],
    },
  };
}

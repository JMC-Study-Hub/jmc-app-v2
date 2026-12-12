import 'dart:io';
import 'dart:typed_data';

import '../../shared/json_client.dart';
import 'course.dart';

/// Stores bounded, public image responses in the demo's private cache.
final class GuestThumbnailCache {
  GuestThumbnailCache({
    required Future<Directory> Function() directory,
    Future<Uint8List> Function(Uri)? download,
    DateTime Function()? clock,
    this.failureCooldown,
  }) : _directory = directory,
       _download = download ?? const JsonClient().getPublicImage,
       _clock = clock ?? DateTime.now;

  static const freshness = Duration(days: 7);
  final Future<Directory> Function() _directory;
  final Future<Uint8List> Function(Uri) _download;
  final DateTime Function() _clock;
  final Duration? failureCooldown;
  final _inFlight = <Uri, Future<Uint8List?>>{};
  final _unavailable = <Uri, DateTime>{};

  Future<Uint8List?> load(Uri url) {
    final verified = verifiedCatalogueThumbnail(url.toString());
    if (verified == null) return Future.value(null);
    return _inFlight.putIfAbsent(
      verified,
      () => _load(verified).whenComplete(() {
        _inFlight.remove(verified);
      }),
    );
  }

  Future<Uint8List?> _load(Uri url) async {
    File? target;
    Uint8List? stale;
    try {
      final path = url.pathSegments.skip(2).map(Uri.encodeComponent).join('/');
      final directory = await _directory();
      target = File('${directory.path}/thumbnails/$path');
      final stat = await target.stat();
      if (stat.type == FileSystemEntityType.file &&
          stat.size > 0 &&
          stat.size <= JsonClient.maxImageBytes) {
        stale = await target.readAsBytes();
        final age = _clock().difference(stat.modified);
        if (!age.isNegative && age < freshness) return stale;
      }
    } on Exception {
      // Unreadable cache entries are treated as misses.
    }

    final lastFailure = _unavailable[url];
    if (lastFailure != null) {
      final cooldown = failureCooldown;
      if (cooldown == null || _clock().difference(lastFailure) < cooldown) {
        return stale;
      }
      _unavailable.remove(url);
    }
    try {
      final bytes = await _download(url);
      if (bytes.isEmpty || bytes.length > JsonClient.maxImageBytes) {
        throw const FormatException('Invalid public image length');
      }
      if (target != null) {
        try {
          await target.parent.create(recursive: true);
          final temporary = File('${target.path}.tmp');
          await temporary.writeAsBytes(bytes, flush: true);
          await temporary.rename(target.path);
        } on Exception {
          // A cache failure should not hide a successfully downloaded image.
          _unavailable[url] = _clock();
        }
      } else {
        _unavailable[url] = _clock();
      }
      return bytes;
    } on Exception {
      _unavailable[url] = _clock();
      return stale;
    }
  }
}

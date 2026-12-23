import 'dart:io';
import 'dart:typed_data';

import '../../shared/json_client.dart';
import 'course.dart';

Uri? verifiedAuthorAvatar(Object? value) {
  if (verifiedCatalogueThumbnail(value) case final image?) return image;
  final uri = value is String ? Uri.tryParse(value) : null;
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.authority.contains('@') ||
      uri.host != 'secure.gravatar.com' ||
      uri.port != 443 ||
      uri.hasFragment ||
      !RegExp(r'^/avatar/(?:[a-f0-9]{32}|[a-f0-9]{64})$').hasMatch(uri.path)) {
    return null;
  }
  // Request no placeholder. A missing Gravatar should leave the byline alone.
  return Uri.https(uri.host, uri.path, {'s': '96', 'd': '404', 'r': 'g'});
}

/// Stores bounded, public image responses in the demo's private cache.
final class GuestThumbnailCache {
  GuestThumbnailCache({
    required Future<Directory> Function() directory,
    Future<Uint8List> Function(Uri)? download,
    Future<PublicImageResponse> Function(Uri)? downloadResponse,
    DateTime Function()? clock,
    this.failureCooldown,
  }) : _directory = directory,
       _download =
           downloadResponse ??
           (download == null
               ? const JsonClient().getPublicImage
               : ((uri) async =>
                     (bytes: await download(uri), freshness: freshness))),
       _clock = clock ?? DateTime.now;

  static const freshness = Duration(days: 7);
  final Future<Directory> Function() _directory;
  final Future<PublicImageResponse> Function(Uri) _download;
  final DateTime Function() _clock;
  final Duration? failureCooldown;
  final _inFlight = <Uri, Future<Uint8List?>>{};
  final _unavailable = <Uri, DateTime>{};

  Future<Uint8List?> load(Uri url) {
    final verified = verifiedCatalogueThumbnail(url.toString());
    if (verified == null) return Future.value(null);
    final path = verified.pathSegments
        .skip(2)
        .map(Uri.encodeComponent)
        .join('/');
    return _cached(verified, 'thumbnails/$path');
  }

  Future<Uint8List?> loadAuthorAvatar(Uri url) {
    final verified = verifiedAuthorAvatar(url.toString());
    if (verified == null) return Future.value(null);
    if (verified.host == 'jmcstudyhub.com') return load(verified);
    return _cached(verified, 'author-avatars/${verified.pathSegments.last}');
  }

  Future<Uint8List?> _cached(Uri verified, String path) {
    return _inFlight.putIfAbsent(
      verified,
      () => _load(verified, path).whenComplete(() {
        _inFlight.remove(verified);
      }),
    );
  }

  Future<Uint8List?> _load(Uri url, String path) async {
    File? target;
    File? expiry;
    try {
      final directory = await _directory();
      target = File('${directory.path}/http-images-v2/$path');
      expiry = File('${target.path}.expires');
      final stat = await target.stat();
      if (stat.type == FileSystemEntityType.file &&
          stat.size > 0 &&
          stat.size <= JsonClient.maxImageBytes) {
        final expires = DateTime.tryParse(await expiry.readAsString());
        if (expires != null && _clock().isBefore(expires))
          return await target.readAsBytes();
      }
    } on Exception {
      // Unreadable cache entries are treated as misses.
    }

    final lastFailure = _unavailable[url];
    if (lastFailure != null) {
      final cooldown = failureCooldown;
      if (cooldown == null || _clock().difference(lastFailure) < cooldown) {
        return null;
      }
      _unavailable.remove(url);
    }
    try {
      final (bytes: bytes, freshness: allowedFreshness) = await _download(url);
      if (bytes.isEmpty || bytes.length > JsonClient.maxImageBytes) {
        throw const FormatException('Invalid public image length');
      }
      if (target != null && expiry != null) {
        try {
          if (await expiry.exists()) await expiry.delete();
          if (allowedFreshness != null) {
            await target.parent.create(recursive: true);
            final temporary = File('${target.path}.tmp');
            await temporary.writeAsBytes(bytes, flush: true);
            await temporary.rename(target.path);
            await expiry.writeAsString(
              _clock().toUtc().add(allowedFreshness).toIso8601String(),
            );
          } else if (await target.exists()) {
            await target.delete();
          }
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
      return null;
    }
  }
}

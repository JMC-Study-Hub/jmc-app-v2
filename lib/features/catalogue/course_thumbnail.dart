// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'course.dart';
import 'guest_thumbnail_cache.dart';

class CourseThumbnailScope extends InheritedWidget {
  const CourseThumbnailScope({
    super.key,
    required this.cache,
    required super.child,
  });

  final GuestThumbnailCache cache;

  static GuestThumbnailCache? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CourseThumbnailScope>()?.cache;

  @override
  bool updateShouldNotify(CourseThumbnailScope oldWidget) =>
      oldWidget.cache != cache;
}

class CourseThumbnail extends StatelessWidget {
  const CourseThumbnail({
    super.key,
    required this.course,
    required this.placeholder,
  });

  final Course? course;
  final Widget placeholder;

  @override
  Widget build(BuildContext context) {
    final course = this.course;
    final url = verifiedCatalogueThumbnail(course?.thumbnailUrl?.toString());
    if (course == null || url == null) return placeholder;

    // A bundled asset mirrors its reviewed upload path under the course ID.
    final uploadPath = url.pathSegments.skip(2).join('/');
    final asset = 'assets/catalogue/thumbnails/${course.id}/$uploadPath';
    final bundle = DefaultAssetBundle.of(context);
    final cache = CourseThumbnailScope.of(context);
    return FutureBuilder<AssetManifest>(
      future: AssetManifest.loadFromAssetBundle(bundle),
      builder: (context, snapshot) {
        final remote = cache == null
            ? placeholder
            : _PublicThumbnail(
                cache: cache,
                url: url,
                placeholder: placeholder,
              );
        if (snapshot.data?.getAssetVariants(asset) == null) {
          return snapshot.connectionState == ConnectionState.done
              ? remote
              : placeholder;
        }
        return Image.asset(
          asset,
          bundle: bundle,
          fit: BoxFit.contain,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => remote,
        );
      },
    );
  }
}

class _PublicThumbnail extends StatefulWidget {
  const _PublicThumbnail({
    required this.cache,
    required this.url,
    required this.placeholder,
  });

  final GuestThumbnailCache cache;
  final Uri url;
  final Widget placeholder;

  @override
  State<_PublicThumbnail> createState() => _PublicThumbnailState();
}

class _PublicThumbnailState extends State<_PublicThumbnail> {
  late Future<Uint8List?> _image = widget.cache.load(widget.url);

  @override
  void didUpdateWidget(_PublicThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.url != oldWidget.url || widget.cache != oldWidget.cache) {
      _image = widget.cache.load(widget.url);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _image,
    builder: (context, snapshot) {
      if (snapshot.data case final bytes?
          when snapshot.connectionState == ConnectionState.done) {
        return Image.memory(
          bytes,
          cacheWidth: 640,
          fit: BoxFit.contain,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => widget.placeholder,
        );
      }
      return widget.placeholder;
    },
  );
}

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../shared/jmc_theme.dart';

import 'course.dart';
import 'guest_thumbnail_cache.dart';

final _thumbnailManifests = Expando<Future<AssetManifest>>();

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
    required Course? course,
    required this.placeholder,
    this.fit = BoxFit.contain,
    this.aspectRatio,
  }) : _course = course,
       _id = null,
       _url = null;

  const CourseThumbnail.fromListing({
    super.key,
    required int courseId,
    required String? thumbnailUrl,
    required this.placeholder,
    this.fit = BoxFit.contain,
    this.aspectRatio,
  }) : _course = null,
       _id = courseId,
       _url = thumbnailUrl;

  final Course? _course;
  final int? _id;
  final String? _url;
  final Widget placeholder;
  final double? aspectRatio;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final id = _course?.id ?? _id;
    final url = verifiedCatalogueThumbnail(
      _course?.thumbnailUrl?.toString() ?? _url,
    );
    if (id == null || url == null) return placeholder;

    // A bundled asset mirrors its reviewed upload path under the course ID.
    final uploadPath = url.pathSegments.skip(2).join('/');
    final asset = 'assets/catalogue/thumbnails/$id/$uploadPath';
    final bundle = DefaultAssetBundle.of(context);
    final cache = CourseThumbnailScope.of(context);
    return FutureBuilder<AssetManifest>(
      future: _thumbnailManifests[bundle] ??= AssetManifest.loadFromAssetBundle(
        bundle,
      ),
      builder: (context, snapshot) {
        final remote = cache == null
            ? placeholder
            : _PublicThumbnail(
                cache: cache,
                url: url,
                placeholder: placeholder,
                fit: fit,
                aspectRatio: aspectRatio,
              );
        if (snapshot.data?.getAssetVariants(asset) == null) {
          return snapshot.connectionState == ConnectionState.done
              ? remote
              : placeholder;
        }
        return Image.asset(
          asset,
          bundle: bundle,
          fit: fit,
          excludeFromSemantics: true,
          frameBuilder: (_, child, _, _) => _thumbnailFrame(child, aspectRatio),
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
    required this.fit,
    required this.aspectRatio,
  });

  final GuestThumbnailCache cache;
  final Uri url;
  final Widget placeholder;
  final double? aspectRatio;
  final BoxFit fit;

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
          fit: widget.fit,
          excludeFromSemantics: true,
          frameBuilder: (_, child, _, _) =>
              _thumbnailFrame(child, widget.aspectRatio),
          errorBuilder: (_, _, _) => widget.placeholder,
        );
      }
      return widget.placeholder;
    },
  );
}

Widget _thumbnailFrame(Widget child, double? ratio) =>
    ratio == null ? child : AspectRatio(aspectRatio: ratio, child: child);

class CourseFeaturedImage extends StatelessWidget {
  const CourseFeaturedImage({
    super.key,
    required this.course,
    this.fit = BoxFit.contain,
    this.rounded = true,
    this.compactFallback = false,
  }) : courseId = null,
       thumbnailUrl = null;

  const CourseFeaturedImage.fromListing({
    super.key,
    required this.courseId,
    required this.thumbnailUrl,
    this.fit = BoxFit.contain,
    this.rounded = true,
    this.compactFallback = false,
  }) : course = null;

  final Course? course;
  final int? courseId;
  final String? thumbnailUrl;
  final BoxFit fit;
  final bool rounded;
  final bool compactFallback;

  @override
  Widget build(BuildContext context) {
    const placeholder = SizedBox(
      height: 64,
      child: ColoredBox(
        color: JmcColors.paleLemon,
        child: Center(
          child: Icon(Icons.school_outlined, color: JmcColors.navy),
        ),
      ),
    );
    final content = ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: switch (courseId) {
        final id? => CourseThumbnail.fromListing(
          courseId: id,
          thumbnailUrl: thumbnailUrl,
          fit: fit,
          placeholder: placeholder,
          aspectRatio: compactFallback ? null : 16 / 9,
        ),
        null => CourseThumbnail(
          course: course,
          fit: fit,
          placeholder: placeholder,
          aspectRatio: compactFallback ? null : 16 / 9,
        ),
      },
    );
    final image = compactFallback
        ? ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 240),
            child: content,
          )
        : content;
    return rounded
        ? ClipRRect(borderRadius: BorderRadius.circular(14), child: image)
        : image;
  }
}

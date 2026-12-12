import 'dart:convert';
import 'dart:typed_data';

import '../../shared/protected_reading_format.dart';

typedef ProtectedImageMetadata = ({
  String key,
  String? mimeType,
  int? width,
  int? height,
});

/// The image manifest belongs to one freshly authorized lesson response.
final class ProtectedRichContent {
  ProtectedRichContent(Object? manifest)
    : images = Map.unmodifiable(_imageManifest(manifest));

  final Map<String, ProtectedImageMetadata> images;
}

const _imageTypes = {'image/jpeg', 'image/png', 'image/webp', 'image/gif'};
const _maxDimension = 4096;
const _maxPixels = 12 * 1000 * 1000;

bool _validSize(int width, int height) =>
    width > 0 &&
    height > 0 &&
    width <= _maxDimension &&
    height <= _maxDimension &&
    width * height <= _maxPixels;

Map<String, ProtectedImageMetadata> _imageManifest(Object? manifest) {
  if (manifest is! List<Object?> || manifest.length > 64) return {};
  final images = <String, ProtectedImageMetadata>{};
  final seen = <String>{};
  for (final item in manifest) {
    if (item is! Map<String, Object?>) continue;
    final key = item['key'];
    if (key is! String || !isProtectedReadingImageKey(key)) continue;
    if (!seen.add(key)) {
      images.remove(key);
      continue;
    }
    final mime = item['mime_type'];
    final width = item['width'];
    final height = item['height'];
    if (mime != null && (mime is! String || !_imageTypes.contains(mime)))
      continue;
    if (width != null && (width is! int || width < 1 || width > _maxDimension))
      continue;
    if (height != null &&
        (height is! int || height < 1 || height > _maxDimension))
      continue;
    if (width is int && height is int && !_validSize(width, height)) continue;
    images[key] = (
      key: key,
      mimeType: mime as String?,
      width: width as int?,
      height: height as int?,
    );
  }
  return images;
}

final class ProtectedReadingImage {
  ProtectedReadingImage.parse(Object? value, ProtectedImageMetadata metadata) {
    if (value is! Map<String, Object?> ||
        value['key'] != metadata.key ||
        value['mime_type'] is! String ||
        value['width'] is! int ||
        value['height'] is! int ||
        value['content_base64'] is! String) {
      throw const FormatException('Invalid protected image response.');
    }
    final mime = value['mime_type']! as String;
    width = value['width']! as int;
    height = value['height']! as int;
    final encoded = value['content_base64']! as String;
    if (!_imageTypes.contains(mime) ||
        (metadata.mimeType != null && mime != metadata.mimeType) ||
        (metadata.width != null && width != metadata.width) ||
        (metadata.height != null && height != metadata.height) ||
        !_validSize(width, height) ||
        encoded.isEmpty ||
        encoded.length > maxProtectedImageEncodedLength ||
        !RegExp(r'^[A-Za-z0-9+/]+={0,2}$').hasMatch(encoded)) {
      throw const FormatException(
        'Protected image failed metadata validation.',
      );
    }
    bytes = base64Decode(encoded);
    if (bytes.length > maxProtectedImageBytes || !_matchesMime(bytes, mime)) {
      throw const FormatException('Protected image failed binary validation.');
    }
  }

  late final int width;
  late final int height;
  late final Uint8List bytes;
}

bool _matchesMime(Uint8List bytes, String mime) {
  bool starts(List<int> signature, [int offset = 0]) =>
      bytes.length >= signature.length + offset &&
      signature.indexed.every((entry) => bytes[entry.$1 + offset] == entry.$2);
  return switch (mime) {
    'image/jpeg' => starts(const [0xff, 0xd8, 0xff]),
    'image/png' => starts(const [
      0x89,
      0x50,
      0x4e,
      0x47,
      0x0d,
      0x0a,
      0x1a,
      0x0a,
    ]),
    'image/gif' =>
      starts(const [0x47, 0x49, 0x46, 0x38, 0x37, 0x61]) ||
          starts(const [0x47, 0x49, 0x46, 0x38, 0x39, 0x61]),
    'image/webp' =>
      starts(const [0x52, 0x49, 0x46, 0x46]) &&
          starts(const [0x57, 0x45, 0x42, 0x50], 8),
    _ => false,
  };
}

const videoGrantLifetime = Duration(seconds: 45);
const videoFormContentType = 'application/x-www-form-urlencoded';

/// A grant is offered to the WebView at most once, even if delivery fails.
final class VideoGrant {
  VideoGrant.parse({
    required Object? token,
    required Object? expiresIn,
    required Object? playerUrl,
    required Object? method,
    required Object? contentType,
    required this.playerPage,
    required DateTime requestedAt,
  }) : expiresAt = requestedAt.add(videoGrantLifetime) {
    if (token is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(token) ||
        token.length != 64 ||
        expiresIn is! int ||
        expiresIn != videoGrantLifetime.inSeconds ||
        playerUrl != playerPage.toString() ||
        method != 'POST' ||
        contentType != videoFormContentType) {
      throw const FormatException('Invalid video grant response');
    }
    _token = token;
  }

  final Uri playerPage;
  final DateTime expiresAt;
  String? _token;

  String? takeForm(DateTime now) {
    final token = _token;
    discard();
    if (token == null ||
        now.isBefore(expiresAt.subtract(videoGrantLifetime)) ||
        !now.isBefore(expiresAt)) {
      return null;
    }
    return Uri(queryParameters: {'grant': token}).query;
  }

  void discard() => _token = null;
}

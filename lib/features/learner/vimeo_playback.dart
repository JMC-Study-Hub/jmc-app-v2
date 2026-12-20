/// Playback inputs must come from an accepted authenticated player contract.
/// The origin and resource hosts are supplied by the application's trust policy.
final class VimeoPlaybackGrant {
  VimeoPlaybackGrant({
    required this.page,
    required this.embeddingOrigin,
    required this.videoId,
    required this.accountScope,
    required this.expiresAt,
    required Set<String> resourceHosts,
  }) : resourceHosts = Set.unmodifiable(resourceHosts) {
    if (!_securePage(page) ||
        !_securePage(embeddingOrigin) ||
        (embeddingOrigin.path.isNotEmpty && embeddingOrigin.path != '/') ||
        embeddingOrigin.hasQuery ||
        page.origin != embeddingOrigin.origin ||
        page.host == 'player.vimeo.com' ||
        !RegExp(r'^[1-9][0-9]{0,19}$').hasMatch(videoId) ||
        !resourceHosts.every(_publicHost)) {
      throw ArgumentError('Invalid protected player configuration.');
    }
  }

  final Uri page;
  final Uri embeddingOrigin;
  final String videoId;
  final int accountScope;
  final DateTime expiresAt;
  final Set<String> resourceHosts;

  static bool _securePage(Uri uri) =>
      uri.scheme == 'https' &&
      uri.port == 443 &&
      !uri.authority.contains('@') &&
      !uri.hasFragment &&
      _publicHost(uri.host);

  static bool _publicHost(String host) => RegExp(
    r'^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$',
  ).hasMatch(host);
}

/// Transient SDK observations for the active player only.
final class VimeoPlaybackTracker {
  bool ready = false;
  bool buffering = false;
  bool failed = false;
  bool playbackRequested = false;
  double position = 0;
  double watchedSeconds = 0;
  bool _playing = false;
  bool _seeking = false;
  double _lastEvent = -1;
  ({double time, double position})? _anchor;

  void suspendPlayback() {
    playbackRequested = false;
    buffering = false;
    _playing = false;
    _seeking = false;
    _anchor = null;
  }

  bool accept(Object? event) {
    if (event is! Map || failed) return false;
    final type = event['type'];
    final time = _number(event['at']);
    if (time == null || time < 0 || time < _lastEvent) return false;
    if (!ready && type != 'ready' && type != 'error') return false;
    switch (type) {
      case 'ready':
        if (ready) return false;
        ready = true;
      case 'play':
        playbackRequested = true;
      case 'playing':
        playbackRequested = true;
        _playing = true;
        _anchor = null;
      case 'pause':
      case 'ended':
        playbackRequested = false;
        buffering = false;
        _playing = false;
        _anchor = null;
      case 'bufferstart':
        buffering = true;
        _anchor = null;
      case 'bufferend':
        buffering = false;
        _anchor = null;
      case 'seeking':
        _seeking = true;
        _anchor = null;
      case 'seeked':
      case 'timeupdate':
        final seconds = _number(event['seconds']);
        final duration = _number(event['duration']);
        if (seconds == null ||
            duration == null ||
            duration <= 0 ||
            seconds < 0 ||
            seconds > duration) {
          return false;
        }
        position = seconds;
        if (type == 'seeked') {
          _seeking = false;
          _anchor = null;
        } else if (_playing && !_seeking && !buffering) {
          if (_anchor case final previous?) {
            final elapsed = (time - previous.time) / 1000;
            final advanced = seconds - previous.position;
            if (elapsed > 0 &&
                elapsed <= 2 &&
                advanced > 0 &&
                advanced <= elapsed * 2 + 0.25) {
              watchedSeconds += advanced < elapsed ? advanced : elapsed;
            }
          }
          _anchor = (time: time, position: seconds);
        }
      case 'error':
        failed = true;
        playbackRequested = false;
        buffering = false;
        _anchor = null;
      default:
        return false;
    }
    _lastEvent = time;
    return true;
  }

  static double? _number(Object? value) =>
      value is num && value.isFinite ? value.toDouble() : null;
}

import 'package:flutter_test/flutter_test.dart';
import 'package:jmc_app_v2/features/learner/vimeo_playback.dart';

VimeoPlaybackGrant grant(String page, {Set<String> hosts = const {}}) =>
    VimeoPlaybackGrant(
      page: Uri.parse(page),
      embeddingOrigin: Uri.parse('https://embed.example.com'),
      videoId: '185351',
      accountScope: 1,
      expiresAt: DateTime.utc(2030),
      resourceHosts: hosts,
    );

void main() {
  test('player document must be HTTPS on the exact approved origin', () {
    const valid = 'https://embed.example.com/player';
    final hosts = {'video.example.com'};
    final config = grant(valid, hosts: hosts);
    hosts.clear();
    expect(config.page.toString(), valid);
    expect(config.resourceHosts, {'video.example.com'});
    for (final url in [
      'http://embed.example.com/player',
      'https://embed.example.com.other.example/player',
      'https://embed.example.com:8443/player',
      'https://user@embed.example.com/player',
      'https://embed.example.com/player#fragment',
      'https://player.vimeo.com/video/185351',
    ]) {
      expect(() => grant(url), throwsArgumentError, reason: url);
    }
    for (final host in ['*.example.com', '127.0.0.1', 'localhost']) {
      expect(() => grant(valid, hosts: {host}), throwsArgumentError);
    }
  });

  test('SDK rejects events with invalid shape, position or ordering', () {
    final tracker = VimeoPlaybackTracker();
    expect(tracker.accept({'type': 'playing', 'at': 0}), isFalse);
    expect(tracker.accept({'type': 'ready', 'at': 100}), isTrue);
    expect(tracker.accept({'type': 'ready', 'at': 101}), isFalse);
    expect(tracker.accept({'type': 'playing', 'at': 90}), isFalse);
    expect(tracker.accept({'type': 'complete', 'at': 120}), isFalse);
    for (final value in [double.nan, double.infinity, -1, 61, '12']) {
      expect(
        tracker.accept({
          'type': 'timeupdate',
          'at': 130,
          'seconds': value,
          'duration': 60,
        }),
        isFalse,
      );
    }
    expect(tracker.position, 0);
    expect(tracker.watchedSeconds, 0);
    expect(tracker.accept({'type': 'error', 'at': 140}), isTrue);
    expect(tracker.accept({'type': 'playing', 'at': 150}), isFalse);
  });

  test('watched time excludes pause, seeks, buffering and stale gaps', () {
    final tracker = VimeoPlaybackTracker();
    void emit(String type, int at, [double? seconds]) {
      expect(
        tracker.accept({
          'type': type,
          'at': at,
          'seconds': seconds,
          'duration': 60,
        }),
        isTrue,
      );
    }

    emit('ready', 0);
    emit('playing', 5);
    emit('timeupdate', 10, 0);
    emit('timeupdate', 510, .5);
    emit('pause', 520);
    emit('timeupdate', 900, .5);
    emit('playing', 1000);
    emit('timeupdate', 1010, .5);
    emit('seeking', 1100);
    emit('timeupdate', 1300, 30);
    emit('seeked', 1350, 30);
    emit('timeupdate', 1500, 30.15);
    emit('timeupdate', 2000, 30.65);
    emit('bufferstart', 2010);
    emit('timeupdate', 2400, 30.65);
    emit('bufferend', 3000);
    emit('timeupdate', 3100, 30.75);
    emit('timeupdate', 7000, 34.65);
    emit('timeupdate', 7200, 50);
    emit('ended', 7300);
    expect(tracker.position, 50);
    expect(tracker.watchedSeconds, closeTo(1, .001));
  });

  test(
    'background playback suspension preserves position and resets the progress anchor',
    () {
      final tracker = VimeoPlaybackTracker();
      expect(tracker.accept({'type': 'ready', 'at': 0}), isTrue);
      expect(tracker.accept({'type': 'playing', 'at': 1}), isTrue);
      expect(
        tracker.accept({
          'type': 'timeupdate',
          'at': 1001,
          'seconds': 17.0,
          'duration': 60.0,
        }),
        isTrue,
      );
      tracker.suspendPlayback();
      expect(tracker.ready, isTrue);
      expect(tracker.position, 17.0);
      expect(tracker.playbackRequested, isFalse);
      expect(tracker.buffering, isFalse);
      expect(tracker.accept({'type': 'playing', 'at': 131001}), isTrue);
      expect(
        tracker.accept({
          'type': 'timeupdate',
          'at': 131002,
          'seconds': 17.0,
          'duration': 60.0,
        }),
        isTrue,
      );
      expect(tracker.watchedSeconds, 0);
    },
  );
}

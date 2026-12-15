import 'dart:async';

import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../shared/jmc_theme.dart';
import '../accounts_session/fixture_session_controller.dart';
import '../courses_contract/video_grant.dart';
import 'vimeo_playback.dart';

typedef VimeoRedemption = ({
  Uri page,
  Future<VideoGrant?> Function() issue,
  bool Function() authorized,
  Listenable changes,
});

class ProtectedVimeoView extends StatefulWidget {
  const ProtectedVimeoView({
    super.key,
    required VimeoPlaybackGrant this.grant,
    required this.session,
  }) : redemption = null,
       readingAvailable = null,
       revalidateBeforeGrant = null,
       onPlaybackFailure = null,
       startManually = false;

  const ProtectedVimeoView.redeem({
    super.key,
    required VimeoRedemption this.redemption,
    required this.session,
    this.readingAvailable,
    this.revalidateBeforeGrant,
    this.onPlaybackFailure,
    this.startManually = false,
  }) : grant = null;

  final VimeoPlaybackGrant? grant;
  final VimeoRedemption? redemption;
  final FixtureSessionController session;
  final bool Function()? readingAvailable;
  final Future<bool> Function()? revalidateBeforeGrant;
  final Future<void> Function()? onPlaybackFailure;
  final bool startManually;

  @override
  State<ProtectedVimeoView> createState() => _ProtectedVimeoViewState();
}

class _ProtectedVimeoViewState extends State<ProtectedVimeoView>
    with WidgetsBindingObserver {
  var _tracker = VimeoPlaybackTracker();
  late final _session = widget.session;
  late final _grant = widget.grant;
  late final _redemption = widget.redemption;
  late final _authorization = _session.authorizationContext;
  MethodChannel? _channel;
  Timer? _expiry;
  Timer? _initialization;
  Timer? _playbackProgress;
  int _attempt = 0;
  bool _closed = false;
  bool _fullscreen = false;
  bool _showReturnToReading = false;
  late bool _started = !widget.startManually;
  bool _resetOnReturn = false;
  bool _routeCurrent = true;

  bool get _authorized =>
      _authorization != null &&
      _session.authorizationContext == _authorization &&
      _session.presentation.status == FixtureSessionStatus.authenticated &&
      switch (_grant) {
        final grant? =>
          _session.accountScope == grant.accountScope &&
              grant.expiresAt.isAfter(DateTime.now()),
        null => _redemption?.authorized() == true,
      };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _session.addListener(_checkAuthorization);
    _redemption?.changes.addListener(_checkAuthorization);
    _checkAuthorization();
    if (!_closed && _started) _startDeadline();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeCurrent = ModalRoute.isCurrentOf(context) ?? true;
    if (!_routeCurrent) {
      _suspend();
    } else {
      _restoreManualStart();
    }
  }

  @override
  void didUpdateWidget(ProtectedVimeoView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.session != _session ||
        widget.grant != _grant ||
        widget.redemption != _redemption) {
      _close();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _suspend();
    } else if (state == AppLifecycleState.resumed && _restoreManualStart()) {
      setState(() {});
    }
  }

  void _suspend() {
    if (!_closed) _resetOnReturn = widget.startManually;
    _close();
  }

  bool _restoreManualStart() {
    if (!_resetOnReturn ||
        !_routeCurrent ||
        !_authorized ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return false;
    }
    _resetOnReturn = false;
    _closed = false;
    _started = false;
    _checkAuthorization();
    return true;
  }

  void _checkAuthorization() {
    if (_closed) {
      final readingAvailable = widget.readingAvailable?.call() == true;
      if ((_playbackError && !_authorized) ||
          readingAvailable != _showReturnToReading) {
        setState(() {
          if (!_authorized) _playbackError = false;
          _showReturnToReading = readingAvailable;
        });
      }
      return;
    }
    if (!_authorized) {
      _close();
      return;
    }
    final deadlines = [
      if (_grant case final grant?) grant.expiresAt.difference(DateTime.now()),
      if (_session.remainingAccessTime case final duration?) duration,
      if (_session.remainingSessionTime case final duration?) duration,
    ];
    deadlines.sort();
    _expiry?.cancel();
    if (deadlines.isNotEmpty) {
      _expiry = Timer(deadlines.first, _checkAuthorization);
    }
  }

  void _startDeadline() {
    _initialization = Timer(const Duration(seconds: 25), () {
      _close(playbackError: true);
    });
  }

  void _start() {
    if (_started && !_closed) return;
    if (!_authorized || !_routeCurrent) {
      setState(() => _playbackError = false);
      return;
    }
    setState(() {
      _closed = false;
      _playbackError = false;
      _started = true;
      _attempt++;
    });
    _checkAuthorization();
    _startDeadline();
  }

  void _attach(int id, int attempt) {
    final channel = MethodChannel('jmc/vimeo_player/$id');
    if (_channel != null ||
        _closed ||
        !_started ||
        !mounted ||
        attempt != _attempt ||
        !_authorized) {
      unawaited(_send(channel, 'close'));
      return;
    }
    _channel = channel;
    channel.setMethodCallHandler((call) async {
      if (_channel != channel) return;
      if (!_authorized) {
        _close();
        return;
      }
      switch (call.method) {
        case 'fullscreen':
          if (call.arguments case final bool fullscreen) {
            setState(() => _fullscreen = fullscreen);
          }
        case 'events':
          if (call.arguments case final List<Object?> events
              when events.length <= 48) {
            final wasReady = _tracker.ready;
            for (final event in events) {
              _track(event);
            }
            if (_tracker.failed) {
              _close();
            } else if (_tracker.ready && !wasReady) {
              _initialization?.cancel();
              setState(() {});
            }
          }
        case 'error':
          _close(playbackError: true);
      }
    });
    if (_redemption case final redemption?) {
      unawaited(_redeem(channel, redemption));
    } else {
      unawaited(_send(channel, 'start'));
    }
  }

  void _track(Object? event) {
    final previousPosition = _tracker.position;
    if (!_tracker.accept(event) || _redemption == null) return;
    if (!_tracker.playbackRequested && !_tracker.buffering) {
      _playbackProgress?.cancel();
      _playbackProgress = null;
      return;
    }
    final type = (event as Map)['type'];
    if (_playbackProgress == null ||
        type == 'seeked' ||
        (type == 'timeupdate' && _tracker.position > previousPosition)) {
      _playbackProgress?.cancel();
      _playbackProgress = Timer(const Duration(seconds: 20), () {
        _close(playbackError: true, playbackStalled: true);
      });
    }
  }

  Future<void> _redeem(
    MethodChannel channel,
    VimeoRedemption redemption,
  ) async {
    VideoGrant? grant;
    bool current() => _channel == channel && _authorized;
    try {
      final prepared = await channel.invokeMethod<bool>('prepare');
      if (!current()) return;
      if (prepared != true) {
        _close(playbackError: true);
        return;
      }
      if (widget.revalidateBeforeGrant case final revalidate?) {
        final eligible = await revalidate();
        if (!current()) return;
        if (!eligible) {
          _close();
          return;
        }
      }
      grant = await redemption.issue();
      if (!current()) return;
      final body = grant?.takeForm(DateTime.now());
      if (grant == null ||
          body == null ||
          grant.playerPage != redemption.page) {
        _close(playbackError: true);
        return;
      }
      final accepted = await channel.invokeMethod<bool>('redeem', {
        'body': body,
        'expiresAt': grant.expiresAt.millisecondsSinceEpoch,
      });
      if (current() && accepted != true) _close(playbackError: true);
    } on Exception {
      if (current()) _close(playbackError: true);
    } finally {
      grant?.discard();
    }
  }

  bool _playbackError = false;
  bool _checkingPlaybackEligibility = false;

  void _close({
    bool playbackError = false,
    bool playbackStalled = false,
    bool redraw = true,
  }) {
    if (_closed) return;
    _closed = true;
    _playbackError = playbackError || _tracker.failed;
    final refresh = widget.onPlaybackFailure;
    if (redraw && _playbackError && _authorized && refresh != null) {
      _checkingPlaybackEligibility = true;
      unawaited(
        refresh().whenComplete(() {
          if (mounted) setState(() => _checkingPlaybackEligibility = false);
        }),
      );
    }
    _showReturnToReading = widget.readingAvailable?.call() == true;
    _tracker = VimeoPlaybackTracker();
    _fullscreen = false;
    _expiry?.cancel();
    _initialization?.cancel();
    _playbackProgress?.cancel();
    _playbackProgress = null;
    final channel = _channel;
    _channel = null;
    channel?.setMethodCallHandler(null);
    if (channel != null) {
      unawaited(_send(channel, playbackStalled ? 'playbackStalled' : 'close'));
    }
    if (redraw && mounted) setState(() {});
  }

  Future<void> _send(MethodChannel channel, String method) async {
    try {
      await channel.invokeMethod<void>(method);
    } on PlatformException {
      if (method == 'start' && _channel == channel) _close(playbackError: true);
    } on MissingPluginException {
      if (method == 'start' && _channel == channel) _close(playbackError: true);
    }
  }

  @override
  void dispose() {
    _close(redraw: false);
    _session.removeListener(_checkAuthorization);
    _redemption?.changes.removeListener(_checkAuthorization);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_closed || defaultTargetPlatform != TargetPlatform.android || kIsWeb) {
      return _VideoErrorPanel(
        playbackError: _playbackError,
        retry:
            _playbackError &&
                !_checkingPlaybackEligibility &&
                _redemption != null &&
                _authorized
            ? _start
            : null,
        returnToReading: _showReturnToReading
            ? () {
                if (widget.readingAvailable?.call() == true) {
                  Navigator.of(context).maybePop();
                }
              }
            : null,
      );
    }
    if (!_started) {
      return AspectRatio(
        aspectRatio: 16 / 9,
        child: Material(
          color: JmcColors.navy,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: Center(
            child: FilledButton.icon(
              onPressed: _start,
              style: FilledButton.styleFrom(
                backgroundColor: JmcColors.yellow,
                foregroundColor: JmcColors.navy,
                minimumSize: const Size(48, 48),
              ),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Play video'),
            ),
          ),
        ),
      );
    }
    final attempt = _attempt;
    return PopScope(
      canPop: !_fullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (_channel case final channel? when !didPop && _fullscreen) {
          unawaited(_send(channel, 'exitFullscreen'));
        }
      },
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(
          fit: StackFit.expand,
          children: [
            AbsorbPointer(
              absorbing: !_tracker.ready,
              child: AndroidView(
                key: ValueKey(attempt),
                viewType: 'jmc/secure_vimeo',
                creationParamsCodec: const StandardMessageCodec(),
                creationParams: _creationParams(),
                onPlatformViewCreated: (id) => _attach(id, attempt),
              ),
            ),
            if (!_tracker.ready)
              IgnorePointer(
                child: ColoredBox(
                  color: Colors.black,
                  child: Center(
                    child: Semantics(
                      label: 'Loading video',
                      child: const CircularProgressIndicator(),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Map<String, Object?> _creationParams() {
    if (_redemption case final redemption?) {
      return {
        'page': redemption.page.toString(),
        'origin': redemption.page.origin,
        'redeem': true,
      };
    }
    final grant = _grant!;
    return {
      'page': grant.page.toString(),
      'origin': grant.embeddingOrigin.origin,
      'videoId': grant.videoId,
      'resourceHosts': grant.resourceHosts.toList(),
    };
  }
}

class _VideoErrorPanel extends StatelessWidget {
  const _VideoErrorPanel({
    required this.playbackError,
    this.retry,
    this.returnToReading,
  });

  final bool playbackError;
  final VoidCallback? retry;
  final VoidCallback? returnToReading;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: JmcColors.navy,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                const Icon(
                  Icons.videocam_off_rounded,
                  color: JmcColors.white,
                  size: 36,
                ),
                const SizedBox(height: 12),
                Semantics(
                  header: true,
                  liveRegion: playbackError,
                  child: Text(
                    playbackError
                        ? "Video couldn't start"
                        : 'Video unavailable.',
                    style: text.titleMedium?.copyWith(color: JmcColors.white),
                    textAlign: TextAlign.center,
                  ),
                ),
                if (playbackError) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Playback is taking longer than expected. Please try again.',
                    style: text.bodyMedium?.copyWith(color: JmcColors.white),
                    textAlign: TextAlign.center,
                  ),
                ],
                if (retry case final action?) ...[
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: action,
                    style: FilledButton.styleFrom(
                      backgroundColor: JmcColors.yellow,
                      foregroundColor: JmcColors.navy,
                      minimumSize: const Size(48, 48),
                    ),
                    child: const Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      children: [
                        Icon(Icons.refresh, size: 20),
                        Text('Retry video', textAlign: TextAlign.center),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (returnToReading case final action?) ...[
          const SizedBox(height: 8),
          TextButton(
            onPressed: action,
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            child: const Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Icon(Icons.menu_book_outlined, size: 20),
                Text('Return to reading material', textAlign: TextAlign.center),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

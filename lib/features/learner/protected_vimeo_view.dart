import 'dart:async';

import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../shared/jmc_theme.dart';
import '../../shared/pilot_diagnostics.dart';
import '../accounts_contract/accounts_endpoints.dart';
import '../accounts_session/fixture_session_controller.dart';
import '../courses_contract/video_grant.dart';
import 'vimeo_playback.dart';

typedef VimeoRedemption = ({
  Uri page,
  Future<AccountsResult<VideoGrant>?> Function() issue,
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
  bool _backgrounded = false;
  bool _rendererRecoveryPending = false;
  bool _automaticRecoveryUsed = false;
  bool _redeeming = false;
  double? _resumePosition;
  String? _failureMessage;
  bool _grantDenied = false;
  Stopwatch? _startup;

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
    if (!_closed && _started) {
      _startup = pilotTimer();
      _startDeadline();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeCurrent = ModalRoute.isCurrentOf(context) ?? true;
    if (!_routeCurrent) {
      _rendererRecoveryPending = false;
      _resumePosition = null;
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
    if (state == AppLifecycleState.detached) {
      _rendererRecoveryPending = false;
      _suspend();
    } else if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      if (_backgrounded) return;
      _backgrounded = true;
      if (_closed || !_started) return;
      if (!_authorized || !_tracker.ready || _channel == null) {
        // An interrupted initialization must never replay a consumed grant.
        _suspend();
        return;
      }
      _playbackProgress?.cancel();
      _playbackProgress = null;
      _tracker.suspendPlayback();
      unawaited(_send(_channel!, 'pausePlayback'));
    } else if (state == AppLifecycleState.resumed) {
      final wasBackgrounded = _backgrounded;
      _backgrounded = false;
      _checkAuthorization();
      if (_rendererRecoveryPending) {
        _recoverRenderer();
      } else if (_restoreManualStart()) {
        setState(() {});
      } else if (_channel case final channel?
          when wasBackgrounded && !_closed && _authorized) {
        // Resume the existing WebView. The student can continue playback
        // using the player's controls from its current position.
        unawaited(_send(channel, 'resumePlayback'));
      }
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
      if (!_authorized) _rendererRecoveryPending = false;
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

  void _start({bool automatic = false}) {
    if (_started && !_closed) return;
    if (!_authorized || !_routeCurrent || _backgrounded || _redeeming) return;
    setState(() {
      _rendererRecoveryPending = false;
      if (!automatic) _automaticRecoveryUsed = false;
      _closed = false;
      _playbackError = false;
      _failureMessage = null;
      _grantDenied = false;
      _started = true;
      _attempt++;
    });
    _checkAuthorization();
    _startup = pilotTimer();
    _startDeadline();
  }

  void _recoverRenderer() {
    if (!_rendererRecoveryPending ||
        !_authorized ||
        _redeeming ||
        !_routeCurrent ||
        ModalRoute.of(context)?.isCurrent == false ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _automaticRecoveryUsed = true;
    _start(automatic: true);
  }

  void _rendererExited() {
    if (_tracker.position > 0) _resumePosition = _tracker.position;
    _failureMessage =
        'The video player stopped unexpectedly. Try playing it again.';
    _rendererRecoveryPending =
        !_automaticRecoveryUsed && _redemption != null && _routeCurrent;
    _close(playbackError: true, refreshEligibility: false);
    _recoverRenderer();
  }

  void _attach(int id, int attempt) {
    final channel = MethodChannel('jmc/vimeo_player/$id');
    if (_channel != null ||
        _closed ||
        !_started ||
        !mounted ||
        _backgrounded ||
        !_routeCurrent ||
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
              pilotResult(_startup, 'video.ready');
              if (_resumePosition case final position?) {
                unawaited(_send(channel, 'seekPlayback', position));
              }
              setState(() {});
            }
          }
        case 'error':
          _close(playbackError: true);
        case 'rendererExited':
          _rendererExited();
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
    if (!_tracker.accept(event) || _redemption == null || _backgrounded) return;
    if (!_tracker.playbackRequested && !_tracker.buffering) {
      _playbackProgress?.cancel();
      _playbackProgress = null;
      return;
    }
    final type = (event as Map)['type'];
    if (type == 'timeupdate' &&
        _tracker.position > previousPosition &&
        _startup != null) {
      pilotResult(_startup, 'video.first_progress');
      _startup = null;
    }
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
    _redeeming = true;
    VideoGrant? grant;
    bool current() => _channel == channel && _authorized;
    try {
      // Prepare the blank WebView while the explicitly requested access check
      // runs. Issue a single-use grant only after both have succeeded.
      final prepare = channel
          .invokeMethod<bool>('prepare')
          .then((value) => value == true);
      final revalidate = widget.revalidateBeforeGrant;
      final (prepared, eligible) = await (
        prepare,
        revalidate == null ? Future.value(true) : Future.sync(revalidate),
      ).wait;
      if (!current()) return;
      pilotResult(_startup, 'video.prepared');
      if (prepared != true) {
        _close(playbackError: true);
        return;
      }
      if (!eligible) {
        _failureMessage =
            'Video access could not be checked. Check your connection and try again.';
        _close(playbackError: true, refreshEligibility: false);
        return;
      }
      final result = await redemption.issue();
      pilotResult(_startup, 'video.grant', status: result?.status);
      if (result case AccountsSuccess<VideoGrant>(:final data)) grant = data;
      if (!current()) return;
      if (result?.status == 403) {
        _grantDenied = true;
        _failureMessage = 'The server refused access to this video.';
        _close(playbackError: true, refreshEligibility: false);
        return;
      }
      final body = grant?.takeForm(DateTime.now());
      if (grant == null ||
          body == null ||
          grant.playerPage != redemption.page) {
        _failureMessage =
            'The video could not be loaded. Check your connection and try again.';
        _close(
          playbackError: true,
          refreshEligibility: !_automaticRecoveryUsed,
        );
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
      _redeeming = false;
      if (mounted && _closed) setState(() {});
      if (mounted) _recoverRenderer();
    }
  }

  bool _playbackError = false;
  bool _checkingPlaybackEligibility = false;

  void _close({
    bool playbackError = false,
    bool playbackStalled = false,
    bool redraw = true,
    bool refreshEligibility = true,
  }) {
    if (_closed) return;
    _closed = true;
    _playbackError = playbackError || _tracker.failed;
    final refresh = widget.onPlaybackFailure;
    if (redraw &&
        refreshEligibility &&
        !_automaticRecoveryUsed &&
        _playbackError &&
        _authorized &&
        refresh != null) {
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

  Future<void> _send(
    MethodChannel channel,
    String method, [
    Object? arguments,
  ]) async {
    try {
      await channel.invokeMethod<void>(method, arguments);
    } on PlatformException {
      if (_channel == channel &&
          (method == 'start' ||
              method == 'pausePlayback' ||
              method == 'resumePlayback'))
        _close(playbackError: true);
    } on MissingPluginException {
      if (_channel == channel &&
          (method == 'start' ||
              method == 'pausePlayback' ||
              method == 'resumePlayback'))
        _close(playbackError: true);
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
        failureMessage: _failureMessage,
        retry:
            _playbackError &&
                !_redeeming &&
                !_grantDenied &&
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
      return _withPlayerHint(
        AspectRatio(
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
        ),
      );
    }
    final attempt = _attempt;
    final player = PopScope(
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
    return _withPlayerHint(player);
  }

  Widget _withPlayerHint(Widget player) {
    if (!widget.startManually) return player;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        player,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Text(
            'If needed, tap Play in the player. Scroll inside Settings → Quality for more options.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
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
    this.failureMessage,
    this.retry,
    this.returnToReading,
  });

  final bool playbackError;
  final String? failureMessage;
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
                    failureMessage ??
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

import 'dart:async';

import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../accounts_session/fixture_session_controller.dart';
import 'vimeo_playback.dart';

class ProtectedVimeoView extends StatefulWidget {
  const ProtectedVimeoView({
    super.key,
    required this.grant,
    required this.session,
  });

  final VimeoPlaybackGrant grant;
  final FixtureSessionController session;

  @override
  State<ProtectedVimeoView> createState() => _ProtectedVimeoViewState();
}

class _ProtectedVimeoViewState extends State<ProtectedVimeoView>
    with WidgetsBindingObserver {
  final _tracker = VimeoPlaybackTracker();
  late final _session = widget.session;
  late final _grant = widget.grant;
  MethodChannel? _channel;
  Timer? _expiry;
  bool _closed = false;
  bool _fullscreen = false;

  bool get _authorized =>
      _session.accountScope == _grant.accountScope &&
      _session.presentation.status == FixtureSessionStatus.authenticated &&
      _grant.expiresAt.isAfter(DateTime.now());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _session.addListener(_checkAuthorization);
    _checkAuthorization();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false) _close();
  }

  @override
  void didUpdateWidget(ProtectedVimeoView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.session != _session || widget.grant != _grant) _close();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _close();
    }
  }

  void _checkAuthorization() {
    if (_closed) return;
    if (!_authorized) {
      _close();
      return;
    }
    final deadlines = [
      _grant.expiresAt.difference(DateTime.now()),
      if (_session.remainingAccessTime case final duration?) duration,
      if (_session.remainingSessionTime case final duration?) duration,
    ];
    deadlines.sort();
    _expiry?.cancel();
    _expiry = Timer(deadlines.first, _checkAuthorization);
  }

  void _attach(int id) {
    final channel = MethodChannel('jmc/vimeo_player/$id');
    if (_closed || !mounted || !_authorized) {
      unawaited(_send(channel, 'close'));
      return;
    }
    _channel = channel;
    channel.setMethodCallHandler((call) async {
      if (_closed) return;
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
            final wasBuffering = _tracker.buffering;
            for (final event in events) {
              _tracker.accept(event);
            }
            if (_tracker.failed) {
              _close();
            } else if (_tracker.ready != wasReady ||
                _tracker.buffering != wasBuffering) {
              setState(() {});
            }
          }
        case 'error':
          _close(playbackError: true);
      }
    });
    unawaited(_send(channel, 'start'));
  }

  bool _playbackError = false;

  void _close({bool playbackError = false, bool redraw = true}) {
    if (_closed) return;
    _closed = true;
    _playbackError = playbackError || _tracker.failed;
    _fullscreen = false;
    _expiry?.cancel();
    final channel = _channel;
    _channel = null;
    channel?.setMethodCallHandler(null);
    if (channel != null) unawaited(_send(channel, 'close'));
    if (redraw && mounted) setState(() {});
  }

  Future<void> _send(MethodChannel channel, String method) async {
    try {
      await channel.invokeMethod<void>(method);
    } on PlatformException {
      if (method == 'start') _close(playbackError: true);
    } on MissingPluginException {
      if (method == 'start') _close(playbackError: true);
    }
  }

  @override
  void dispose() {
    _close(redraw: false);
    _session.removeListener(_checkAuthorization);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_closed || defaultTargetPlatform != TargetPlatform.android || kIsWeb) {
      return Center(
        child: Text(_playbackError ? 'Playback error.' : 'Video unavailable.'),
      );
    }
    return PopScope(
      canPop: !_fullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (_channel case final channel? when !didPop && _fullscreen) {
          unawaited(_send(channel, 'exitFullscreen'));
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          AbsorbPointer(
            absorbing: !_tracker.ready,
            child: AndroidView(
              viewType: 'jmc/secure_vimeo',
              creationParamsCodec: const StandardMessageCodec(),
              creationParams: {
                'page': _grant.page.toString(),
                'origin': _grant.embeddingOrigin.origin,
                'videoId': _grant.videoId,
                'resourceHosts': _grant.resourceHosts.toList(),
              },
              onPlatformViewCreated: _attach,
            ),
          ),
          if (!_tracker.ready || _tracker.buffering)
            IgnorePointer(
              child: Center(
                child: Semantics(
                  label: _tracker.ready ? 'Buffering video' : 'Loading video',
                  child: const CircularProgressIndicator(),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

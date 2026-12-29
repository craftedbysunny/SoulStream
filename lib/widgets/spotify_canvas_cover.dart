import 'dart:async';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:video_player/video_player.dart';
import '../models/song.dart';
import '../services/app_haptics.dart';
import '../services/spotify_canvas_service.dart';

/// Optional, silent, full-player-only decoration. Still art never waits for it.
class SpotifyCanvasCover extends StatefulWidget {
  const SpotifyCanvasCover({
    super.key,
    required this.song,
    required this.duration,
    required this.enabled,
    required this.fallback,
  });
  final Song song;
  final Duration duration;
  final bool enabled;
  final Widget fallback;

  @override
  State<SpotifyCanvasCover> createState() => _SpotifyCanvasCoverState();
}

class _SpotifyCanvasCoverState extends State<SpotifyCanvasCover>
    with WidgetsBindingObserver {
  VideoPlayerController? _video;
  http.Client? _client;
  Timer? _retryTimer;
  bool _ready = false;
  bool _active = false;
  bool _foreground = true;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant SpotifyCanvasCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.song.id != widget.song.id ||
        (oldWidget.duration.inSeconds <= 0 && widget.duration.inSeconds > 0) ||
        (oldWidget.duration.inSeconds - widget.duration.inSeconds).abs() > 2 ||
        oldWidget.song.title != widget.song.title ||
        oldWidget.song.displayArtist != widget.song.displayArtist ||
        oldWidget.song.album != widget.song.album) {
      _reset();
    }
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (mounted) setState(_sync);
  }

  void _reset() {
    _revision++;
    _retryTimer?.cancel();
    _retryTimer = null;
    _client?.close();
    _client = null;
    final previous = _video;
    _video = null;
    _ready = false;
    _active = false;
    if (previous != null) unawaited(previous.dispose());
  }

  void _sync() {
    final active = widget.enabled && _foreground &&
        TickerMode.of(context) && !MediaQuery.disableAnimationsOf(context) &&
        AppHaptics().fluidMotion &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    if (!active) {
      if (_active) _reset();
      return;
    }
    if (_active) return;
    _active = true;
    unawaited(_load(++_revision));
  }

  Future<void> _load(int revision, {bool retried = false}) async {
    final client = http.Client();
    _client = client;
    final result = await SpotifyCanvasService.lookupDetailed(
      client, widget.song, widget.duration,
    );
    if (!mounted || revision != _revision) return;
    client.close();
    _client = null;
    final uri = result.uri;
    if (uri == null) {
      final retryAfter = result.retryAfter;
      if (!retried && retryAfter != null) {
        _retryTimer = Timer(retryAfter, () {
          if (mounted && _active && revision == _revision) {
            unawaited(_load(revision, retried: true));
          }
        });
      }
      return;
    }
    final video = VideoPlayerController.networkUrl(
      uri,
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _video = video;
    try {
      await video.initialize();
      if (!mounted || revision != _revision) return;
      await video.setVolume(0);
      await video.setLooping(true);
      if (!mounted || revision != _revision) return;
      await video.play();
      if (mounted && revision == _revision) setState(() => _ready = true);
    } catch (_) {
      debugPrint('Spotify Canvas: video initialization or playback failed');
      if (mounted && revision == _revision) {
        setState(() { _video = null; _ready = false; });
        await video.dispose();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reset();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final video = _video;
    if (!_ready || video == null) return widget.fallback;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.fallback,
        IgnorePointer(
          child: ValueListenableBuilder<VideoPlayerValue>(
            valueListenable: video,
            builder: (context, value, _) {
              if (!value.isInitialized || value.hasError || value.size.isEmpty) {
                return const SizedBox.shrink();
              }
              return ClipRect(
                child: FittedBox(
                  fit: BoxFit.cover,
                  child: SizedBox(
                    width: value.size.width,
                    height: value.size.height,
                    child: VideoPlayer(video),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

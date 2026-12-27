import 'dart:async';

import '../models/song.dart';

typedef StreamResolver = Future<Uri?> Function(
  String videoId, {
  required bool lowQuality,
});
typedef LocalFileCheck = Future<bool> Function(Song song);
typedef StreamPrebuffer = Future<void> Function(Song song, Uri uri);

/// Maintains a sliding-window `[index - 1, index + 2]` of pre-resolved
/// (and optionally pre-buffered) streams around the active queue index.
///
/// Rapid skips are debounced and stale background work is ignored via a
/// generation counter so it never competes with or interrupts the active track.
class QueuePrebufferManager {
  QueuePrebufferManager({
    required StreamResolver resolveStream,
    required LocalFileCheck isLocalDownloaded,
    StreamPrebuffer? prebufferStream,
    this.debounce = const Duration(milliseconds: 300),
  })  : _resolveStream = resolveStream,
        _isLocalDownloaded = isLocalDownloaded,
        _prebufferStream = prebufferStream;

  final StreamResolver _resolveStream;
  final LocalFileCheck _isLocalDownloaded;
  final StreamPrebuffer? _prebufferStream;
  final Duration debounce;

  Timer? _debounceTimer;
  int _generation = 0;
  final Set<String> _warmedKeys = <String>{};

  int get generation => _generation;

  /// Schedules sliding-window pre-resolution for `[index - 1, index + 2]`
  /// excluding [index] itself.
  void schedule({
    required List<Song> queue,
    required int index,
    required bool lowQuality,
  }) {
    _debounceTimer?.cancel();
    _generation++;
    final gen = _generation;

    if (queue.isEmpty || index < 0 || index >= queue.length) return;

    final targets = <Song>[];
    for (final offset in const [1, 2, -1]) {
      final targetIndex = index + offset;
      if (targetIndex >= 0 && targetIndex < queue.length) {
        targets.add(queue[targetIndex]);
      }
    }
    if (targets.isEmpty) return;

    _debounceTimer = Timer(debounce, () {
      if (gen != _generation) return;
      unawaited(_warmTargets(targets, lowQuality: lowQuality, gen: gen));
    });
  }

  /// Cancels any pending or in-flight prebuffer generation.
  void cancel() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _generation++;
  }

  void invalidate(String videoId) {
    _warmedKeys.remove('$videoId:false');
    _warmedKeys.remove('$videoId:true');
  }

  Future<void> _warmTargets(
    List<Song> targets, {
    required bool lowQuality,
    required int gen,
  }) async {
    for (final song in targets) {
      if (gen != _generation) return;
      if (!song.isYouTubeMusic || song.youtubeVideoId.isEmpty) continue;
      if (await _isLocalDownloaded(song)) continue;
      if (gen != _generation) return;

      final key = '${song.youtubeVideoId}:$lowQuality';
      if (_warmedKeys.contains(key)) continue;

      try {
        final uri = await _resolveStream(
          song.youtubeVideoId,
          lowQuality: lowQuality,
        );
        if (gen != _generation || uri == null) continue;
        _warmedKeys.add(key);
        if (_warmedKeys.length > 64) {
          _warmedKeys.remove(_warmedKeys.first);
        }
        if (_prebufferStream != null) {
          await _prebufferStream(song, uri);
        }
      } catch (_) {
        // Pre-resolution is best-effort; never surface errors to the user.
      }
    }
  }

  void dispose() {
    cancel();
    _warmedKeys.clear();
  }
}

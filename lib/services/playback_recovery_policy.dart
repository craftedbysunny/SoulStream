import 'dart:async';

/// Playback retry decisions are separate from source selection and the audio
/// engine. A missing recording gets the original finite retry budget.
abstract final class PlaybackRecoveryPolicy {
  static const fastAttempts = 3;
  static const offlinePoll = Duration(seconds: 15);
  static const bufferWindow = Duration(seconds: 20);

  static bool isPermanent(Object? error) {
    if (error == null) return false;
    final message = error.toString().toLowerCase();
    return const [
      'video unavailable',
      'song unavailable',
      'video is private',
      'video has been removed',
      'video has been deleted',
      'not playable',
      'age restricted',
      'geo restricted',
      'content not available',
      '404 not found',
      'http 404',
      'response code: 404',
    ].any(message.contains);
  }

  static bool isTransient(Object? error) {
    if (error == null || isPermanent(error)) return false;
    if (error is TimeoutException) return true;
    final message = error.toString().toLowerCase();
    return const [
      'socketexception',
      'unknownhostexception',
      'failed host lookup',
      'network is unreachable',
      'network unreachable',
      'network connection failed',
      'network_connection_failed',
      'network_connection_timeout',
      'no internet connection',
      'connection reset',
      'connection refused',
      'connection closed',
      'connection aborted',
      'connection timeout',
      'connection timed out',
      'read timed out',
      'timed out',
      'timeout',
      'unexpected end of stream',
      'broken pipe',
      'http 502',
      'http 503',
      'http 504',
      'response code: 502',
      'response code: 503',
      'response code: 504',
    ].any(message.contains);
  }

  static bool canRetry(int attemptsUsed, {required bool recoveringNetwork}) =>
      attemptsUsed < fastAttempts || recoveringNetwork;

  static Duration delay(int nextAttempt, {required bool offline,
      bool immediate = false}) {
    if (offline) return offlinePoll;
    if (immediate) return Duration.zero;
    if (nextAttempt >= 5) return const Duration(seconds: 30);
    return Duration(seconds: 1 << nextAttempt.clamp(1, 4).toInt());
  }

  /// The watchdog measures stalled progress, not how long the UI says
  /// "buffering". A trickle of usable media must be allowed to keep loading.
  static bool hasProgress({
    required Duration previousBuffered,
    required Duration buffered,
    required Duration previousPosition,
    required Duration position,
  }) =>
      buffered > previousBuffered || position > previousPosition;
}

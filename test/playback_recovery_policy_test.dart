import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/playback_recovery_policy.dart';

void main() {
  test('original retry budget is three for missing/unknown tracks', () {
    for (var used = 0; used < 3; used++) {
      expect(PlaybackRecoveryPolicy.canRetry(used, recoveringNetwork: false),
          isTrue);
    }
    expect(PlaybackRecoveryPolicy.canRetry(3, recoveringNetwork: false),
        isFalse);
    expect(PlaybackRecoveryPolicy.isTransient(
        StateError('No usable audio stream was available')), isFalse);
    expect(PlaybackRecoveryPolicy.isPermanent(
        StateError('Video unavailable')), isTrue);
    expect(PlaybackRecoveryPolicy.isTransient(
        StateError('Video unavailable due to timeout')), isFalse);
  });

  test('transport failures keep recovery with bounded delay', () {
    expect(PlaybackRecoveryPolicy.isTransient(TimeoutException('source')),
        isTrue);
    expect(PlaybackRecoveryPolicy.isTransient(
        StateError('ERROR_CODE_IO_NETWORK_CONNECTION_FAILED')), isTrue);
    expect(PlaybackRecoveryPolicy.isTransient(
        StateError('Failed host lookup')), isTrue);
    expect(PlaybackRecoveryPolicy.isTransient(
        StateError('HTTP 503')), isTrue);
    expect(PlaybackRecoveryPolicy.isTransient(
        StateError('403 Forbidden')), isFalse);
    expect(PlaybackRecoveryPolicy.canRetry(9, recoveringNetwork: true), isTrue);
    expect(
      [for (var attempt = 1; attempt <= 7; attempt++)
        PlaybackRecoveryPolicy.delay(attempt, offline: false).inSeconds],
      [2, 4, 8, 16, 30, 30, 30],
    );
  });

  test('offline status waits and reconnection can retry promptly', () {
    expect(PlaybackRecoveryPolicy.delay(1, offline: true),
        const Duration(seconds: 15));
    expect(PlaybackRecoveryPolicy.delay(100, offline: true, immediate: true),
        const Duration(seconds: 15));
    expect(PlaybackRecoveryPolicy.delay(1, offline: false, immediate: true),
        Duration.zero);
  });

  test('slow but progressing buffer is not classified as stalled', () {
    const position = Duration(seconds: 21);
    const before = Duration(seconds: 22);
    expect(PlaybackRecoveryPolicy.hasProgress(
        previousBuffered: before, buffered: before + const Duration(milliseconds: 10),
        previousPosition: position, position: position), isTrue);
    expect(PlaybackRecoveryPolicy.hasProgress(
        previousBuffered: before, buffered: before,
        previousPosition: position, position: position + const Duration(milliseconds: 10)),
        isTrue);
    expect(PlaybackRecoveryPolicy.hasProgress(
        previousBuffered: before, buffered: before,
        previousPosition: position, position: position), isFalse);
  });
}

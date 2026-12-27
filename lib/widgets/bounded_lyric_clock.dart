import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// Paint-only interpolation between actual playback samples. Keeps one
/// vsync ticker active through contiguous samples instead of restarting a
/// controller (and losing its first frame) at each 200 ms status update.
/// The next provider boundary is always confirmed by a real sample, never
/// crossed by visual extrapolation alone.
class BoundedLyricClock extends ChangeNotifier {
  BoundedLyricClock(TickerProvider vsync) {
    _ticker = vsync.createTicker(_tick);
  }

  static const sampleHorizon = Duration(milliseconds: 200);
  late final Ticker _ticker;
  Duration _elapsed = Duration.zero;
  Duration _sampleElapsed = Duration.zero;
  Duration _sample = Duration.zero;
  Duration _anchor = Duration.zero;
  Duration _painted = Duration.zero;
  Duration? _boundary;
  Object? _cue;
  double _speed = 1;
  double _rate = 1;
  bool _animate = false;
  bool _initialized = false;

  Duration get position => _painted;

  static double safeSpeed(double speed) =>
      speed.isFinite && speed > 0 ? speed.clamp(.1, 5.0) : 1.0;

  /// A 200 ms wall-clock sample at 2× advances 400 media ms. Allow normal
  /// sampling jitter but snap across larger discontinuities and backwards
  /// seeks instead of treating them as ongoing playback.
  static bool continuousDelta(Duration delta, double speed) =>
      delta > Duration.zero &&
      delta.inMicroseconds <= (300000 * safeSpeed(speed)).round();

  int get _horizonMicros => (sampleHorizon.inMicroseconds * _speed).round();

  Duration _bounded(int micros) {
    var cap = _sample.inMicroseconds + _horizonMicros;
    final boundary = _boundary;
    if (boundary != null && boundary > _sample) {
      cap = math.min(cap, boundary.inMicroseconds - 1);
    }
    return Duration(
        microseconds: math.max(_sample.inMicroseconds, math.min(micros, cap)));
  }

  /// Called by the owning widget before its build, so no notification is
  /// needed here. Frame ticks notify only if the visible position changes.
  void update({
    required Duration sample,
    required bool animate,
    required double speed,
    Duration? boundary,
    Object? cue,
    bool snap = false,
  }) {
    final nextSpeed = safeSpeed(speed);
    if (_initialized &&
        !snap &&
        sample == _sample &&
        animate == _animate &&
        nextSpeed == _speed &&
        boundary == _boundary &&
        cue == _cue) {
      return;
    }
    final continuous = _initialized &&
        !snap &&
        _animate &&
        animate &&
        nextSpeed == _speed &&
        cue == _cue &&
        boundary == _boundary &&
        continuousDelta(sample - _sample, nextSpeed);
    // Use the exact previously painted value, not an estimate based on
    // controller progress. An early sample must not rewind the glyph.
    final previousPainted = _painted;
    _initialized = true;
    _sample = sample;
    _speed = nextSpeed;
    _boundary = boundary;
    _cue = cue;
    _animate = animate;
    _anchor = continuous && previousPainted > sample
        ? _bounded(previousPainted.inMicroseconds)
        : sample;
    _painted = animate ? _anchor : sample;
    final lead = math.max(0, (_anchor - sample).inMicroseconds);
    // Smoothly consume an existing small lead rather than racing travel
    // through a fresh full interval on every early status sample.
    final multiplier =
        (1 - lead * .65 / math.max(1, _horizonMicros)).clamp(.35, 1.0);
    _rate = nextSpeed * multiplier;

    if (animate && !_ticker.isActive) {
      _elapsed = Duration.zero;
      _sampleElapsed = Duration.zero;
      _ticker.start();
    } else {
      _sampleElapsed = _elapsed;
      if (!animate && _ticker.isActive) _ticker.stop();
    }
  }

  void _tick(Duration elapsed) {
    _elapsed = elapsed;
    if (!_animate) return;
    final wall = math.max(0, (elapsed - _sampleElapsed).inMicroseconds);
    final candidate = _bounded(_anchor.inMicroseconds + (wall * _rate).round());
    if (candidate == _painted) {
      // After a genuine sample goes stale, the bounded visual position has
      // reached its cap. Stop requesting empty vsync frames. Normal 200ms
      // samples (including 180/220ms jitter) keep the same ticker alive.
      if (wall >= 400000) _ticker.stop();
      return;
    }
    // A frame can advance or remain at a known boundary; no backward
    // motion within a confirmed cue between actual samples.
    if (candidate < _painted) return;
    _painted = candidate;
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

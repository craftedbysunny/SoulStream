import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'festive_scene_config.dart';

/// Depth plane for layered snowfall (far atmospheric mist -> near DOF bokeh).
enum SnowDepthLayer { far, mid, nearBokeh }

@immutable
class SnowFlakeParticle {
  const SnowFlakeParticle({
    required this.layer,
    required this.xNorm,
    required this.yNorm,
    required this.radius,
    required this.fallSpeed,
    required this.swayAmplitude,
    required this.swayFrequency,
    required this.phase,
    required this.opacity,
    required this.densityOrder,
  });

  final SnowDepthLayer layer;
  final double xNorm;
  final double yNorm;
  final double radius;
  final double fallSpeed;
  final double swayAmplitude;
  final double swayFrequency;
  final double phase;
  final double opacity;
  final double densityOrder;
}

@immutable
class StarParticle {
  const StarParticle({
    required this.xNorm,
    required this.yNorm,
    required this.radius,
    required this.frequency,
    required this.phase,
    required this.color,
  });

  final double xNorm;
  final double yNorm;
  final double radius;
  final double frequency;
  final double phase;
  final Color color;
}

@immutable
class FireworkBurst {
  const FireworkBurst({
    required this.cxNorm,
    required this.cyNorm,
    required this.periodSeconds,
    required this.timeOffsetSeconds,
    required this.color,
    required this.sparkAngles,
    required this.sparkSpeeds,
  });

  final double cxNorm;
  final double cyNorm;
  final double periodSeconds;
  final double timeOffsetSeconds;
  final Color color;
  final List<double> sparkAngles;
  final List<double> sparkSpeeds;
}

/// Deterministic LCG so particles are reproducible across tests and frames
/// without ever moving synchronously or repeating identically.
class _DeterministicRng {
  _DeterministicRng(int seed) : _state = seed & 0xFFFFFFFF;
  int _state;

  int nextU32() {
    _state = (_state * 1664525 + 1013904223) & 0xFFFFFFFF;
    return _state;
  }

  double range(double min, double max) =>
      min + (max - min) * (nextU32() / 4294967296.0);
}

/// Single shared deterministic particle and time controller.
/// Mount once inside [FestiveAtmosphereHost] so Home, Soul, Search, Library,
/// Downloads, Mini-Player, and Full-Player all share one continuous snow field.
class WinterParticleEngine extends ChangeNotifier {
  WinterParticleEngine({
    int seed = 20261225,
    FestiveSeasonState initialState = FestiveSeasonState.christmasFull,
  }) : _state = initialState {
    _initParticles(seed);
  }

  FestiveSeasonState _state;
  double _elapsedSeconds = 0.0;
  Duration? _lastTick;
  Ticker? _ticker;
  bool _pausedByLifecycle = false;
  bool _pausedByVisibility = false;

  late final List<SnowFlakeParticle> flakes;
  late final List<StarParticle> stars;
  late final List<FireworkBurst> fireworks;

  // Lightweight rolling paint telemetry for benchmarking.
  int _lastPaintMicros = 0;
  double _avgPaintMicros = 0.0;

  FestiveSeasonState get state => _state;
  double get elapsedSeconds => _elapsedSeconds;
  bool get isRunning => _ticker?.isActive ?? false;
  int get lastPaintMicros => _lastPaintMicros;
  double get avgPaintMicros => _avgPaintMicros;

  void recordPaintDuration(int micros) {
    _lastPaintMicros = micros;
    _avgPaintMicros = _avgPaintMicros == 0.0
        ? micros.toDouble()
        : _avgPaintMicros * 0.9 + micros * 0.1;
  }

  /// Active flake cap scaled by [FestiveQualityTier] for lower-end Android budgets.
  int get activeFlakeBudget => switch (_state.quality) {
        FestiveQualityTier.low => 48,
        FestiveQualityTier.medium => 96,
        FestiveQualityTier.high => flakes.length,
      };

  void updateState(FestiveSeasonState next) {
    if (_state == next) return;
    _state = next;
    _syncTickerState();
    notifyListeners();
  }

  /// Advances deterministic simulation time manually (for tests or scrubbing).
  void advanceBy(double deltaSeconds) {
    if (deltaSeconds <= 0) return;
    _advance(deltaSeconds);
  }

  double get visualTime => _state.still ? 7.375 : _elapsedSeconds;
  // Wind changes only the derivative. Scrubbing assumes the supplied constant wind.
  double _travel = 0;
  double get travel => _state.still ? 0 : _travel;
  void _advance(double dt) {
    if (_state.still) return;
    final step = dt * _state.motionScale.clamp(0.0, 1.0);
    _travel += step * _state.wind.clamp(-1.0, 1.0);
    _elapsedSeconds += step;
    notifyListeners();
  }

  void seekTo(double seconds) {
    if (!seconds.isFinite || seconds < 0) throw ArgumentError.value(seconds);
    _elapsedSeconds = seconds;
    _travel = seconds * _state.wind.clamp(-1.0, 1.0);
    notifyListeners();
  }

  void detachTicker() {
    _ticker?.dispose();
    _ticker = null;
    _lastTick = null;
  }

  void attachTicker(TickerProvider vsync) {
    _ticker?.dispose();
    _ticker = vsync.createTicker(_onTick);
    _lastTick = null;
    _syncTickerState();
  }

  void setLifecyclePaused(bool paused) {
    if (_pausedByLifecycle == paused) return;
    _pausedByLifecycle = paused;
    _syncTickerState();
  }

  void setVisibilityPaused(bool paused) {
    if (_pausedByVisibility == paused) return;
    _pausedByVisibility = paused;
    _syncTickerState();
  }

  void _syncTickerState() {
    final ticker = _ticker;
    if (ticker == null) return;
    final shouldRun = !_pausedByLifecycle &&
        !_pausedByVisibility &&
        !_state.reducedMotion &&
        !_state.isOrdinarySoulStream &&
        _state.motionScale > 0.0;
    if (shouldRun && !ticker.isActive) {
      _lastTick = null;
      ticker.start();
    } else if (!shouldRun && ticker.isActive) {
      ticker.stop();
      _lastTick = null;
    }
  }

  void _onTick(Duration elapsed) {
    final prev = _lastTick;
    _lastTick = elapsed;
    if (prev == null) return;
    final dt = ((elapsed - prev).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _advance(dt);
  }

  void _initParticles(int seed) {
    final rng = _DeterministicRng(seed);
    final generatedFlakes = <SnowFlakeParticle>[];
    const spec = [
      (SnowDepthLayer.far, 78),
      (SnowDepthLayer.mid, 52),
      (SnowDepthLayer.nearBokeh, 18),
    ];
    for (final (layer, count) in spec) {
      for (var i = 0; i < count; i++) {
        final (rMin, rMax, vMin, vMax, aMin, aMax, ampScale) = switch (layer) {
          SnowDepthLayer.far => (1.0, 2.1, 16.0, 35.0, 0.28, 0.54, 0.6),
          SnowDepthLayer.mid => (2.3, 4.0, 30.0, 64.0, 0.56, 0.86, 1.0),
          SnowDepthLayer.nearBokeh => (5.0, 8.4, 68.0, 116.0, 0.30, 0.52, 1.45),
        };
        generatedFlakes.add(SnowFlakeParticle(
          layer: layer,
          xNorm: rng.range(0.0, 1.0),
          yNorm: rng.range(0.0, 1.0),
          radius: rng.range(rMin, rMax),
          fallSpeed: rng.range(vMin, vMax),
          swayAmplitude: rng.range(4.8, 13.1) * ampScale,
          swayFrequency: rng.range(0.45, 1.38),
          phase: rng.range(0.0, math.pi * 2),
          opacity: rng.range(aMin, aMax),
          densityOrder: rng.range(0.0, 1.0),
        ));
      }
    }
    // A stable, decorrelated interleave retains every plane under a low cap.
    generatedFlakes.sort((a, b) => a.phase.compareTo(b.phase));
    final shuffled = List.generate(148, (i) => generatedFlakes[(i * 59) % 148]);
    flakes = List.unmodifiable(shuffled);

    stars = List.unmodifiable(List.generate(52, (_) {
      final warm = rng.range(0.0, 1.0);
      return StarParticle(
        xNorm: rng.range(0.03, 0.97),
        yNorm: rng.range(0.04, 0.78),
        radius: rng.range(0.8, 2.0),
        frequency: rng.range(0.55, 2.15),
        phase: rng.range(0.0, math.pi * 2),
        color: Color.lerp(
          const Color(0xFFDCEEFF),
          const Color(0xFFFFEDC2),
          warm,
        )!,
      );
    }));

    const fwColors = [
      Color(0xFFFFDB70),
      Color(0xFFFABD94),
      Color(0xFFFFDE95),
      Color(0xFFFAE0B8),
    ];
    fireworks = List.unmodifiable(List.generate(3, (i) {
      const sparks = 39;
      final angles = <double>[];
      final speeds = <double>[];
      for (var s = 0; s < sparks; s++) {
        angles.add((s / sparks) * math.pi * 2 + rng.range(-0.08, 0.08));
        speeds.add(rng.range(40.0, 88.0));
      }
      return FireworkBurst(
        cxNorm: const [.244, .576, .457][i],
        cyNorm: const [.136, .155, .136][i],
        periodSeconds: const [4.94, 5.23, 5.56][i],
        timeOffsetSeconds: const [.29, .28, -.23][i],
        color: fwColors[i % fwColors.length],
        sparkAngles: List.unmodifiable(angles),
        sparkSpeeds: List.unmodifiable(speeds),
      );
    }));
  }

  @override
  void dispose() {
    detachTicker();
    super.dispose();
  }
}

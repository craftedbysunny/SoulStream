import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'festive_scene_config.dart';
import 'winter_particle_engine.dart';

/// Inherited scope exposing the single shared [WinterParticleEngine] so any
/// descendant screen, card, mini-player, or full-player stays synchronized.
class FestiveAtmosphereScope extends InheritedWidget {
  FestiveAtmosphereScope({
    super.key,
    required this.engine,
    required super.child,
  }) : state = engine.state;
  final WinterParticleEngine engine;
  final FestiveSeasonState state;
  @override
  bool updateShouldNotify(FestiveAtmosphereScope old) =>
      old.engine != engine || old.state != state;

  static WinterParticleEngine? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<FestiveAtmosphereScope>()
      ?.engine;

  static WinterParticleEngine of(BuildContext context) {
    final engine = maybeOf(context);
    assert(engine != null, 'FestiveAtmosphereHost must wrap this subtree.');
    return engine!;
  }
}

/// Wraps the app navigation shell (Home, Soul, Search, Library, Downloads,
/// Mini-Player, Full-Player) in ONE continuity-preserving snowfall & celebration
/// host. Preserves all touch input ([IgnorePointer]) and semantics ([ExcludeSemantics]).
class FestiveAtmosphereHost extends StatefulWidget {
  const FestiveAtmosphereHost({
    super.key,
    required this.state,
    required this.child,
    this.engine,
    this.manual = false,
    this.visible = true,
    this.clearZones = const [],
    this.showBackdropSnow = true,
    this.showForegroundSnow = true,
  });

  final FestiveSeasonState state;
  final Widget child;
  final WinterParticleEngine? engine;
  final bool manual, visible;

  /// Rectangles in host logical pixels, reserved for text and controls.
  final List<Rect> clearZones;
  final bool showBackdropSnow;
  final bool showForegroundSnow;

  @override
  State<FestiveAtmosphereHost> createState() => _FestiveAtmosphereHostState();
}

class _FestiveAtmosphereHostState extends State<FestiveAtmosphereHost>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late WinterParticleEngine engine;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    mountClock();
  }

  void mountClock() {
    engine = widget.engine ?? WinterParticleEngine(initialState: widget.state);
    if (!widget.manual) engine.attachTicker(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    engine.setLifecyclePaused(
        lifecycle != null && lifecycle != AppLifecycleState.resumed);
  }

  void release(FestiveAtmosphereHost old) {
    if (old.engine == null) {
      engine.dispose();
    } else if (!old.manual) {
      engine.detachTicker();
    }
  }

  void sync() {
    engine.setVisibilityPaused(
        !widget.visible || !TickerMode.valuesOf(context).enabled);
    engine.updateState(widget.state.copyWith(
        reducedMotion: widget.state.reducedMotion ||
            MediaQuery.disableAnimationsOf(context)));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    sync();
  }

  @override
  void didUpdateWidget(FestiveAtmosphereHost old) {
    super.didUpdateWidget(old);
    if (widget.engine != old.engine || widget.manual != old.manual) {
      release(old);
      mountClock();
    }
    sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      engine.setLifecyclePaused(state != AppLifecycleState.resumed);
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    release(widget);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FestiveAtmosphereScope(
      engine: engine,
      child: Stack(fit: StackFit.expand, children: [
        widget.child,
        if (!engine.state.isOrdinarySoulStream && widget.visible &&
            (widget.showBackdropSnow || widget.showForegroundSnow))
          IgnorePointer(
              child: ExcludeSemantics(
                  child: RepaintBoundary(
                      child: CustomPaint(
                          painter: _Field(engine, widget.showBackdropSnow,
                              widget.showForegroundSnow, widget.clearZones),
                          willChange: !engine.state.still))))
      ]));
}

/// Production integration edge: opt actual screens into the existing painter
/// without adding a second ticker or drawing over consent/settings routes.
class FestiveSnowLayer extends StatelessWidget {
  const FestiveSnowLayer({super.key, this.clearZones = const []});
  final List<Rect> clearZones;
  @override
  Widget build(BuildContext context) {
    final engine = FestiveAtmosphereScope.maybeOf(context);
    if (engine == null || engine.state.isOrdinarySoulStream) {
      return const SizedBox.shrink();
    }
    return IgnorePointer(child: ExcludeSemantics(child: RepaintBoundary(
      child: CustomPaint(painter: _Field(engine, true, true, clearZones),
        willChange: !engine.state.still),
    )));
  }
}

class _Field extends CustomPainter {
  _Field(this.engine, this.far, this.near, this.clear) : super(repaint: engine);
  final WinterParticleEngine engine;
  final bool far, near;
  final List<Rect> clear;
  double transmission(double x, double y, double r) {
    var k = 1.0;
    for (final rect in clear) {
      final dx = math.max(rect.left - x, x - rect.right);
      final dy = math.max(rect.top - y, y - rect.bottom);
      k = math.min(k, ramp(r, 9 + r, math.max(dx, dy)));
    }
    return k;
  }

  @override
  void paint(Canvas c, Size size) {
    final tick = Stopwatch()..start();
    final s = engine.state, pal = FestivePalette.resolve(s);
    final t = engine.visualTime;
    final w = size.width + 56, h = size.height + 56;
    final wind = engine.travel * 19 +
        s.wind.clamp(-1, 1) *
            (9.5 * math.sin(.83 * t + .2) +
                6.08 * math.sin(1.37 * t - 1) +
                3.42 * math.sin(2.17 * t));
    final visibility = s.effectiveVisibility;
    final p = Paint()..strokeCap = StrokeCap.round;
    final low = s.quality == FestiveQualityTier.low;
    for (final layer in SnowDepthLayer.values) {
      final bg = layer == SnowDepthLayer.far,
          front = layer == SnowDepthLayer.nearBokeh;
      if (bg ? !far : !near) continue;
      final depth = bg
          ? .51
          : front
              ? 1.68
              : 1.0;
      for (var i = 0; i < engine.activeFlakeBudget; i++) {
        final f = engine.flakes[i];
        if (layer != f.layer) continue;
        final density = ramp(f.densityOrder - .055, f.densityOrder + .055,
            pal.flakeDensityMultiplier);
        if (density == 0) continue;
        final a = t * f.swayFrequency + f.phase;
        final x = (f.xNorm * w +
                    wind * depth +
                    math.sin(a) * f.swayAmplitude +
                    depth * math.cos(a * 1.7 + f.phase) * 6) %
                w -
            28;
        final y = (f.yNorm * h +
                    t * f.fallSpeed +
                    math.sin(a * 1.31) * f.swayAmplitude * .38) %
                h -
            28;
        final r = f.radius *
            (bg
                ? .33
                : front
                    ? .627
                    : .373) *
            (.89 + .11 * math.sin(a * 2.6));
        final opacity = visibility *
            density *
            f.opacity *
            (1 - s.party * .89) *
            transmission(x, y, (front && !low ? 3 : 1.4) * r + 1.5) *
            (front ? .78 : .91);
        if (opacity <= .003) continue;
        p.color = pal.snowHighlight.withValues(alpha: opacity);
        p.strokeWidth = r * 1.54;
        p.maskFilter =
            front && !low ? MaskFilter.blur(BlurStyle.normal, r * .69) : null;
        final o = Offset(x, y);
        c.drawLine(
            o,
            o +
                Offset(r * (.2 * math.cos(a) + .32 * s.wind.clamp(-1, 1)),
                    r * .73),
            p);
        if (!front && !bg && !low) {
          p.color = Colors.white.withValues(alpha: .76 * opacity);
          c.drawCircle(o - Offset(r * .18, r * .26), r * .45, p);
        }
      }
    }
    p.maskFilter = null;
    engine.recordPaintDuration(tick.elapsedMicroseconds);
  }

  @override
  bool shouldRepaint(_Field old) =>
      old.engine != engine ||
      old.clear != clear ||
      old.far != far ||
      old.near != near;
}

/// Wraps any artwork card, shelf tile, mini-player pill, or full-player surface
/// so shaded snow organically settles along the top edge (and morphs into a
/// champagne-gold celebration shimmer during New Year). Preserves all taps.
class SnowSettledSurface extends StatelessWidget {
  const SnowSettledSurface({
    super.key,
    required this.child,
    this.borderRadius = 16.0,
    this.seed = 101,
    this.accumulation = 1.0,
    this.stateOverride,
  });

  final Widget child;
  final double borderRadius;
  final int seed;
  final double accumulation;
  final FestiveSeasonState? stateOverride;

  @override
  Widget build(BuildContext context) {
    final e = FestiveAtmosphereScope.maybeOf(context);
    final s =
        stateOverride ?? e?.state ?? FestiveSeasonState.ordinarySoulStream;
    return Stack(clipBehavior: Clip.none, children: [
      child,
      if (!s.isOrdinarySoulStream && accumulation > 0)
        Positioned(
            left: 0,
            right: 0,
            top: -12,
            height: 17,
            child: IgnorePointer(
                child: ExcludeSemantics(
                    child: RepaintBoundary(
                        child: CustomPaint(
                            painter: _Drift(
                                e,
                                s,
                                borderRadius,
                                seed,
                                accumulation,
                                TickerMode.valuesOf(context).enabled))))))
    ]);
  }
}

class _Drift extends CustomPainter {
  _Drift(this.e, this.s, this.radius, this.seed, this.amount, bool live)
      : super(repaint: live && !s.still ? e : null);
  final WinterParticleEngine? e;
  final FestiveSeasonState s;
  final double radius, amount;
  final int seed;
  @override
  void paint(Canvas c, Size size) {
    final w = size.width;
    if (w < 14) return;
    final t = s.still ? 7.375 : e?.visualTime ?? 7.375;
    final a = s.effectiveVisibility * (1 - ramp(.08, .96, s.party));
    if (a < .004) return;
    final q = (seed % 991) * .567;
    final pal = FestivePalette.resolve(s);
    final inset = math.min(radius, w * .21);
    final topWidth = w - 2 * inset;
    final span = math.min(54.0, topWidth * (.27 + .21 * ((seed * .42513) % 1)));
    final left = inset + (topWidth - span) * ((q * .3621) % 1);
    final height = math.min(2.65, w * .034) *
        amount.clamp(0, 1.25) *
        (.34 + .66 * ramp(0, 7 + q % 5, t)) *
        (1 - .54 * s.party);
    final p = Paint();
    c.save();
    c.translate(0, 12);
    double top(double x) {
      final envelope = ramp(0, .28, x) * (1 - ramp(.57, 1, x));
      return -height *
          envelope *
          (.68 +
              .26 * math.sin(11 * x + q) +
              .21 * math.cos(17 * x - q) +
              .11 * math.cos(43 * x + q) +
              .063 * math.cos(x * 97 - q));
    }

    final path = Path()..moveTo(left, 0);
    final n = math.max(9, (span / 1.1).ceil());
    for (var i = 0; i <= n; i++) {
      final x = i / n;
      path.lineTo(left + span * x, top(x));
    }
    for (var i = n; i >= 0; i--) {
      final x = i / n;
      path.lineTo(left + span * x,
          (.27 + .16 * math.sin(29 * x + q)) * math.sin(math.pi * x));
    }
    path.close();
    final base = Color.lerp(pal.snowShadow, const Color(0xffb87927), s.party)!;
    final glint =
        Color.lerp(pal.snowHighlight, const Color(0xffffdf92), s.party)!;
    c.save();
    c.translate(0, .44);
    c.drawPath(
        path, p..color = const Color(0xff07182f).withValues(alpha: a * .26));
    c.restore();
    p.shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [glint, glint, base],
            stops: const [0, .45, 1])
        .createShader(Rect.fromLTRB(0, -height, span, 2));
    c.drawPath(path, p..color = Colors.white.withValues(alpha: a));
    p.shader = null;
    final budget = s.quality == FestiveQualityTier.low ? 1 : 2;
    for (var i = 0; i < budget + 2; i++) {
      final x = .11 + .78 * ((q + i * .381966) % 1);
      final o = Offset(left + span * x, top(x) + .4);
      final shimmer = math
          .pow(math.max(0, math.cos(q + t * (1.37 + x) + i * 3.76)), 10)
          .toDouble();
      if (shimmer > .01) {
        p.color = glint.withValues(
            alpha: a *
                shimmer *
                (.36 + .56 * math.max(s.party, pal.sparkleIntensity)));
        p.strokeWidth = .65;
        c.drawLine(o - const Offset(.86, 0), o + const Offset(.86, 0), p);
        c.drawLine(o - const Offset(0, .81), o + const Offset(0, .81), p);
      }
      if (i >= budget || s.still) continue;
      // Each surface has independent contact events with a short powder plume.
      final age = (t + q * .463 + i * 1.73) % (4.69 + x * 2) - 1.16;
      final alpha = a *
          (1 - s.party) *
          pal.flakeDensityMultiplier *
          ramp(-1.16, -.76, age) *
          (1 - ramp(1.7, 3.35, age));
      if (alpha <= .01) continue;
      p.color = glint.withValues(alpha: alpha);
      if (age < 0) {
        c.drawCircle(
            o +
                Offset(3 * age * s.wind.clamp(-1, 1) + 1 * math.sin(age * 3),
                    age * (6 - 2 * age)),
            .81,
            p);
      } else {
        c.drawOval(
            Rect.fromCenter(
                center: o,
                width: 1.4 + 1.25 * ramp(0, .2, age),
                height: 1.45 - .75 * ramp(0, 1, age)),
            p);
        if (age < .35) {
          p.color = glint.withValues(alpha: alpha * (1 - age / .35));
          for (final k in [-1, 1]) {
            c.drawCircle(
                o + Offset(k * age * 12, age * (68 * age - 24)), .47, p);
          }
        }
      }
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_Drift old) =>
      old.e != e ||
      old.s != s ||
      old.radius != radius ||
      old.seed != seed ||
      old.amount != amount;
}

import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'festive_atmosphere_host.dart';
import 'festive_scene_config.dart';
import 'winter_particle_engine.dart';

/// Baked Cycles layers and projected rig data from tool/alpine/export.py.
/// One bundle per shell. Release when the last consumer is unmounted.
class WinterArt {
  WinterArt._(this.planes, this.bulbs, this.cloth, this.tree);
  final List<ui.Image> planes;
  final List<List<double>> bulbs, cloth;
  final Offset tree;
  int get decodedBytes =>
      planes.fold(0, (bytes, image) => bytes + image.width * image.height * 4);
  static Future<ui.Image> decode(String name, {int? width}) async {
    final data = await rootBundle.load(name);
    final codec = await ui.instantiateImageCodec(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      targetWidth: width,
      allowUpscaling: false,
    );
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  static Future<WinterArt> load({
    bool compact = false,
    String directory = 'assets/winter',
  }) async {
    final j = jsonDecode(await rootBundle.loadString('$directory/rig.json'));
    Offset xy(String name) => Offset(j[name][0], j[name][1]);
    List<List<double>> rows(String name) => [
          for (final row in j[name])
            [for (final n in row) (n as num).toDouble()],
        ];
    final images = <ui.Image>[];
    // Limit concurrent decompression spikes. The shell owns one resident set.
    try {
      for (final (name, count) in [('sky', 6), ('range', 6), ('bank', 7)]) {
        for (var i = 0; i < count; ++i) {
          images.add(
            await decode(
              '$directory/$name$i.webp',
              width: compact ? (name == 'sky' ? 192 : 342) : null,
            ),
          );
        }
      }
      return WinterArt._(images, rows('bulbs'), rows('cloth'), xy('tree'));
    } catch (_) {
      for (final image in images) {
        image.dispose();
      }
      rethrow;
    }
  }

  void dispose() {
    for (final x in planes) {
      x.dispose();
    }
  }
}

class WinterHeroScene extends StatelessWidget {
  const WinterHeroScene({
    super.key,
    this.height = 320,
    this.stateOverride,
    this.art,
    this.ordinary = const SizedBox.shrink(),
    this.pan = 0,
  });
  final double height;
  final FestiveSeasonState? stateOverride;
  final WinterArt? art;
  final Widget ordinary;
  final double pan;
  @override
  Widget build(BuildContext context) {
    final e = FestiveAtmosphereScope.maybeOf(context);
    final raw = stateOverride ?? e?.state ?? FestiveSeasonState.christmasFull;
    final s = raw.copyWith(
      reducedMotion: raw.still ||
          MediaQuery.disableAnimationsOf(context) ||
          (e?.state.still ?? false),
    );
    final live = TickerMode.valuesOf(context).enabled && !s.still;
    return SizedBox(
      width: double.infinity,
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ordinary,
          if (!s.isOrdinarySoulStream && art != null)
            IgnorePointer(
              child: ExcludeSemantics(
                child: Opacity(
                  opacity: s.sceneVisibility,
                  child: RepaintBoundary(
                    child: ClipRect(
                      child: CustomPaint(
                        painter: _Landscape(
                          art!,
                          e,
                          s,
                          s.still ? 0 : pan.clamp(-1, 1),
                          live,
                        ),
                        willChange: live,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Pull-to-refresh reveals the sky immediately above the approved Home hero.
/// Extend the tiny top-edge strip from the same registered sky plates rather
/// than showing the previous procedural lake sky or a second miniature scene.
class WinterSkyExtension extends StatelessWidget {
  const WinterSkyExtension({super.key, required this.art});
  final WinterArt art;

  @override
  Widget build(BuildContext context) {
    final engine = FestiveAtmosphereScope.of(context);
    return RepaintBoundary(
      child: CustomPaint(
        painter: _WinterSkyEdge(art, engine),
        willChange: !engine.state.still,
        size: Size.infinite,
      ),
    );
  }
}

class _WinterSkyEdge extends CustomPainter {
  _WinterSkyEdge(this.art, this.engine) : super(repaint: engine);
  final WinterArt art;
  final WinterParticleEngine engine;

  @override
  bool shouldRepaint(_WinterSkyEdge old) =>
      old.art != art || old.engine != engine;

  @override
  void paint(Canvas c, Size size) {
    if (size.isEmpty) return;
    final s = engine.state;
    final t = s.still ? 7.375 : engine.visualTime;
    final travel = s.still ? 0.0 : engine.travel;
    final view = .004 * math.sin(.46 * t) + .0022 * math.sin(.83 * t - .57);
    final shift = .0105 * math.sin(.27 * travel) +
        .0036 * math.sin(.58 * travel + .9) +
        view * .16;
    // Match the landscape overscan and horizontal alignment. Its cropped
    // visible top sits 1.74% down the original plate.
    const overscan = 1.036;
    const edge = (1 - 1 / overscan) / 2;
    final w = size.width, h = size.height;
    c.save();
    c.clipRect(Offset.zero & size);
    c.translate(w / 2, 0);
    c.scale(overscan, 1);
    c.translate(-w / 2, 0);
    final paint = Paint()..filterQuality = FilterQuality.medium;
    void layer(int index, double alpha) {
      final img = art.planes[index];
      final y = img.height * edge;
      // Reflect a proportionally sized real sky region about the hero's actual
      // top edge. The old 1.74% strip was stretched over the entire pull area.
      final depth = math.min(img.height * .32,
          math.max(1.0, h * img.width / (w * overscan)));
      c.save();
      c.translate(0, h);
      c.scale(1, -1);
      c.drawImageRect(
          img,
          Rect.fromLTWH(0, y, img.width.toDouble(), depth),
          Rect.fromLTWH(w * shift, 0, w, h),
          paint..color = Colors.white.withValues(alpha: alpha));
      c.restore();
    }

    final k = s.keyLight <= 2 ? s.keyLight : 2 + (s.keyLight - 2) * 2;
    if (s.dawnMix >= .999) {
      layer(4, 1);
    } else {
      if (s.dawnPlate > 0) {
        layer(0, 1);
        layer(5, s.dawnPlate);
      } else {
        final i = k.floor();
        layer(i, 1);
        if (k > i) layer(i + 1, k - i);
      }
      if (s.dawnMix > 0) layer(4, s.dawnMix);
    }
    c.restore();
    // Match the actual approved header's top gradient stop.
    c.drawColor(const Color(0x2b04091a), BlendMode.srcOver);
  }
}

class _Landscape extends CustomPainter {
  _Landscape(this.art, this.engine, this.s, this.pan, bool live)
      : super(repaint: live ? engine : null);
  final WinterArt art;
  final WinterParticleEngine? engine;
  final FestiveSeasonState s;
  final double pan;
  @override
  bool shouldRepaint(_Landscape old) =>
      old.art != art || old.engine != engine || old.pan != pan || old.s != s;
  @override
  void paint(Canvas c, Size size) {
    if (size.isEmpty) return;
    final t = s.still ? 7.375 : engine?.visualTime ?? 7.375;
    final travel = s.still ? 0.0 : engine?.travel ?? 0.0;
    final low = s.quality == FestiveQualityTier.low;
    final w = size.width, h = size.height;
    c.save();
    c.clipRect(Offset.zero & size);
    // All passes use the same lens. A small overscan leaves room for parallax.
    c.translate(w / 2, h / 2);
    c.scale(1.036);
    c.translate(-w / 2, -h / 2);
    final view =
        .008 * pan + .004 * math.sin(.46 * t) + .0022 * math.sin(.83 * t - .57);
    final wind = s.wind.clamp(-1.0, 1.0);
    final gust = wind *
        (.5 * math.sin(.83 * t + .2) +
            .32 * math.sin(1.37 * t - 1) +
            .18 * math.sin(2.17 * t));
    final k = s.keyLight <= 2 ? s.keyLight : 2 + (s.keyLight - 2) * 2;
    final pal = FestivePalette.resolve(s);
    final ink = Paint()..filterQuality = FilterQuality.low;
    void light(int offset, double frame, void Function(ui.Image, double) pass) {
      if (s.dawnMix >= .999) {
        pass(art.planes[offset + 4], 1);
        return;
      }
      if (s.dawnPlate > 0) {
        pass(art.planes[offset], 1);
        pass(art.planes[offset + (offset == 12 ? 6 : 5)], s.dawnPlate);
      } else {
        final i = frame.floor();
        pass(art.planes[offset + i], 1);
        if (frame > i) pass(art.planes[offset + i + 1], frame - i);
      }
      if (s.dawnMix > 0) pass(art.planes[offset + 4], s.dawnMix);
    }

    final skyShift = .0105 * math.sin(.27 * travel) +
        .0036 * math.sin(.58 * travel + .9) +
        view * .16;
    light(0, k, (img, a) {
      c.drawImageRect(
        img,
        Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        Rect.fromLTWH(w * skyShift, 0, w, h),
        ink..color = Colors.white.withValues(alpha: a),
      );
    });
    void halo(Offset center, double radius, Color color, double strength) {
      if (strength <= .001) return;
      final p = Paint()
        ..shader = ui.Gradient.radial(
          center,
          radius,
          [
            color.withValues(alpha: strength.clamp(0, 1)),
            color.withValues(alpha: (.28 * strength).clamp(0, 1)),
            color.withValues(alpha: 0),
          ],
          const [0, .33, 1],
        );
      c.drawCircle(center, radius, p);
    }

    final p = Paint()..strokeCap = StrokeCap.round;
    final e = engine;
    if (e != null && pal.starOpacity > .01) {
      for (final a in e.stars.take(low ? 17 : 49)) {
        final o = Offset((a.xNorm + .16 * view) * w, a.yNorm * .46 * h);
        p.color = a.color.withValues(
          alpha: pal.starOpacity *
              (.50 +
                  .18 * math.sin(a.phase + t * a.frequency) +
                  .10 * math.cos(a.phase * 3 + .7 * t)),
        );
        c.drawCircle(o, w * .00093 * a.radius, p);
      }
    }
    double reflectedLight = 0;
    // A gold willow slows under drag, bends in the same wind, and drops behind the ridge.
    if (e != null && s.party > 0 && s.celebrationEvents) {
      for (final (j, b) in e.fireworks.take(low ? 2 : 3).indexed) {
        final age = (t - b.timeOffsetSeconds) % b.periodSeconds;
        if (age > 1.94) continue;
        final o = Offset(b.cxNorm * w, b.cyNorm * h);
        final f = ramp(.017, .194, age) *
            (1 - ramp(.33, 1.91, age)) *
            ramp(.06, .8, s.party);
        halo(o, w * .104, b.color, f * .232);
        if (j > 0) reflectedLight = math.max(reflectedLight, f);
        for (var i = 0; i < b.sparkAngles.length; i += low ? 2 : 1) {
          final angle = b.sparkAngles[i] + j;
          final v = Offset(math.cos(angle), math.sin(angle)) *
              b.sparkSpeeds[i] *
              w *
              .00165;
          Offset dart(double time) =>
              o +
              v * ((1 - math.exp(-1.85 * time)) * .62) +
              Offset(.011 * wind, .081) * h * time * time;
          final alpha = f * (.775 + .199 * math.sin(i * 18.1 + age * 4.1));
          p
            ..color = b.color.withValues(alpha: alpha)
            ..strokeWidth = .00279 * w;
          c.drawLine(dart(age), dart(math.max(0, age - .073)), p);
          if (!low) {
            p
              ..color = b.color.withValues(alpha: .36 * alpha)
              ..strokeWidth = .00142 * w;
            c.drawLine(
              dart(math.max(0, age - .065)),
              dart(math.max(0, age - .197)),
              p,
            );
          }
        }
      }
    }
    final rangeGrid = low ? _sparse : _basin;
    // Only the projected lake receives capillary waves. Swell goes to zero at the shore.
    final lake = rangeGrid.deform(size, (x, y) {
      final envelope = ramp(.512, .577, y) *
          (1 - ramp(.72, .78, y)) *
          ramp(.262, .41, x) *
          (1 - ramp(.578, .72, x));
      final wave = math.sin(y * (low ? 92 : 202) - 1.91 * t + 5 * x + travel) +
          .41 * math.sin(y * (low ? 136 : 256) - 2.78 * t - 16 * x + .7 * gust);
      final drift = .00086 * envelope * math.sin(y * 61 - t * 1.26 + 13 * x);
      return Offset(
        view * .41 + drift + .0013 * envelope * math.cos(y * 67 - t + x * 21),
        envelope * wave * (.00196 + .00131 * wind.abs()),
      );
    });
    light(6, k, (img, a) => rangeGrid.draw(c, img, lake, a));
    if (!low && reflectedLight > .005) {
      // Short, broken reflections follow the two unobstructed flares.
      for (var i = 0; i < 12; i++) {
        final y = .592 + .0113 * i, phase = t * 2.1 + i * 9.71;
        final dx = .021 * math.cos(phase);
        final center = Offset(
          (.528 + .017 * math.sin(phase * .57) + view * .41) * w,
          h * (y + .0018 * math.cos(phase)),
        );
        p
          ..color = const Color(
            0xffffc27b,
          ).withValues(alpha: reflectedLight * (.086 + .039 * math.sin(phase)))
          ..strokeWidth = .0022 * h;
        c.drawLine(
          center - Offset(w * (.025 + dx), 0),
          center + Offset(w * (.025 + dx), 0),
          p,
        );
      }
    }
    if (e != null) {
      // Far snow is behind the shore, scarf, and tree. It cannot fall through them.
      for (final f in e.flakes.take(e.activeFlakeBudget)) {
        if (f.layer != SnowDepthLayer.far) continue;
        final alpha = pal.flakeDensityMultiplier;
        final a = ramp(f.densityOrder - .052, f.densityOrder + .052, alpha) *
            (1 - .68 * s.party);
        if (a < .01) continue;
        final angle = t * f.swayFrequency + f.phase;
        final x =
            (f.xNorm + travel * .053 + gust * .012 + math.sin(angle) * .016) %
                1;
        final y =
            (f.yNorm + t * f.fallSpeed * .00254 + math.cos(angle) * .012) % .83;
        final opacity = a * ramp(0, .031, y) * (1 - ramp(.61, .819, y));
        c.drawCircle(
          Offset(w * x, h * y),
          w * f.radius * .00162,
          p
            ..color = pal.snowHighlight.withValues(
              alpha: 1.35 * f.opacity * opacity,
            ),
        );
      }
    }
    final grid = low ? _lightBank : _bank;
    final start = art.cloth.first, end = art.cloth.last;
    final pivot = art.tree;
    final sway = gust * .0062;
    Offset move(double x, double y) {
      double dx = 0, dy = 0;
      if (x > .5) {
        final a = ramp(.51, .63, x) * (1 - ramp(.71, .8, y));
        dx = a * (sway + .0021 * wind * math.sin(1.87 * t + y * 26 + x * 7.86));
        dy = a * .0029 * wind * math.sin(1.43 * t + y * 18.75 + x * 33);
      } else if (y >= start[1] - .014 &&
          y <= end[1] + .059 &&
          x > .223 &&
          x < .397) {
        final z = ramp(start[1], end[1], y);
        final d = (x - start[0] - (end[0] - start[0]) * z).abs();
        final a = z *
            (1 - ramp(.008, .049, d)) *
            (1 - ramp(end[1], end[1] + .055, y));
        dx = a * (gust * .021 + .005 * wind * math.sin(t * 3.09 - z * 4.3));
        dy = -.41 * dx;
      }
      return Offset(view + dx, dy);
    }

    final bank = grid.deform(size, move);
    light(12, k, (img, a) => grid.draw(c, img, bank, a));
    final dim = ramp(.024, .99, s.party);
    if (dim * s.night > .001) grid.draw(c, art.planes[17], bank, dim * s.night);
    final gold = pal.fairyLightGlow * (1 - .98 * dim);
    const ember = Color(0xffffad4c);
    if (!low)
      halo(
        Offset((pivot.dx + view) * w, pivot.dy * h),
        .184 * w,
        ember,
        .074 * gold,
      );
    for (final (i, l) in art.bulbs.indexed) {
      final apex = i == art.bulbs.length - 1;
      if (!apex && low && i % 3 != 0) continue;
      final o = Offset(l[0], l[1]) + move(l[0], l[1]);
      final center = Offset(o.dx * w, o.dy * h);
      final pulse = gold *
          (.73 +
              .17 * math.sin(t * (1.49 + .143 * l[2]) + l[2] * 3.41) +
              .063 * math.cos(t * 3.772 + i));
      if (apex || !low)
        halo(
          center,
          w * (apex ? .033 : .0128),
          ember,
          pulse * (apex ? .88 : .57),
        );
      p.color = const Color(0xffffeabe).withValues(alpha: pulse);
      c.drawCircle(center, w * (apex ? .0037 : .00169), p);
    }
    c.restore();
  }
}

// Immutable topology is shared. Only the displaced coordinates change each tick.
class _Mesh {
  _Mesh(this.x, this.y) {
    final list = <int>[];
    for (var j = 0; j < y.length - 1; j++) {
      for (var i = 0; i < x.length - 1; i++) {
        final a = j * x.length + i, b = a + x.length;
        list.addAll([a, a + 1, b, b, a + 1, b + 1]);
      }
    }
    indices = Uint16List.fromList(list);
  }
  final List<double> x, y;
  late final Uint16List indices;
  final _uv = <int, Float32List>{};
  // Vertices.raw copies its inputs at construction. Retain staging storage
  // only, and release the engine resources after each submission.
  late final _positions = Float32List(x.length * y.length * 2);
  Float32List deform(Size size, Offset Function(double, double) displacement) {
    final result = _positions;
    int n = 0;
    for (final v in y) {
      for (final u in x) {
        final d = displacement(u, v);
        result[n++] = (u + d.dx) * size.width;
        result[n++] = (v + d.dy) * size.height;
      }
    }
    return result;
  }

  void draw(Canvas c, ui.Image image, Float32List positions, double alpha) {
    final uv = _uv.putIfAbsent(
      image.width * 65536 + image.height,
      () => Float32List.fromList([
        for (final v in y)
          for (final u in x) ...[u * image.width, v * image.height],
      ]),
    );
    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      positions,
      textureCoordinates: uv,
      indices: indices,
    );
    final shader = ui.ImageShader(
      image,
      TileMode.clamp,
      TileMode.clamp,
      _identity,
      filterQuality: FilterQuality.low,
    );
    final p = Paint()
      ..shader = shader
      ..color = Colors.white.withValues(alpha: alpha);
    c.drawVertices(vertices, BlendMode.srcOver, p);
    vertices.dispose();
    shader.dispose();
  }
}

final _identity = Matrix4.identity().storage;
List<double> _axis(double a, double b, int n) => <double>[
      0,
      for (var i = 0; i <= n; i++) a + (b - a) * i / n,
      1,
    ];
final _basin = _Mesh(_axis(.246, .734, 18), _axis(.5, .79, 50));
final _sparse = _Mesh(_axis(.246, .734, 7), _axis(.5, .79, 17));
final _bank = _Mesh([
  ..._axis(.215, .399, 15).take(17),
  .5,
  ..._axis(.55, .929, 14).skip(1),
], _axis(.14, .824, 32));
final _lightBank = _Mesh([
  ..._axis(.215, .399, 7).take(9),
  .5,
  ..._axis(.55, .929, 7).skip(1),
], _axis(.14, .824, 15));

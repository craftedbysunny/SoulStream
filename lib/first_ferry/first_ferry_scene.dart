import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_haptics.dart';
import '../services/app_preferences.dart';
import '../services/weather_atmosphere.dart';
import '../widgets/home_lake_backdrop.dart';
import 'first_ferry_environment.dart';

const ferryMapNames = [
  'karst',
  'banks',
  'diffuse',
  'boat',
  'shade',
  'mirror',
  'garden',
  'clouds',
  'wind',
  'lamp',
  'return',
  'arcs',
  'sun',
];

class FerryArtwork {
  FerryArtwork(this.program, this.images);
  final ui.FragmentProgram program;
  final List<ui.Image> images;
  static Future<FerryArtwork> load({required bool compact}) async {
    final program = await ui.FragmentProgram.fromAsset(
      compact
          ? 'shaders/first_ferry_natural_compact.frag'
          : 'shaders/first_ferry_natural.frag',
    );
    final images = <ui.Image>[];
    try {
      for (final name in ferryMapNames) {
        if (compact && (name == 'diffuse' || name == 'shade')) continue;
        final bytes = await rootBundle.load('assets/first_ferry/$name.webp');
        final buffer = await ui.ImmutableBuffer.fromUint8List(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        );
        final descriptor = await ui.ImageDescriptor.encoded(buffer);
        final shrink = compact && name != 'wind';
        try {
          final codec = await descriptor.instantiateCodec(
            targetWidth: shrink
                ? (descriptor.width / 2).round()
                : descriptor.width,
            targetHeight: shrink
                ? (descriptor.height / 2).round()
                : descriptor.height,
          );
          try {
            images.add((await codec.getNextFrame()).image);
          } finally {
            codec.dispose();
          }
        } finally {
          descriptor.dispose();
          buffer.dispose();
        }
      }
      return FerryArtwork(program, images);
    } catch (_) {
      for (final image in images) {
        image.dispose();
      }
      rethrow;
    }
  }

  void dispose() {
    for (final image in images) {
      image.dispose();
    }
  }
}

/// One bounded frame clock and decoded shader set for the entire real app.
/// Frame notifications repaint only registered decorative surfaces, not the Navigator.
class FerryController extends ChangeNotifier {
  FerryController({DateTime Function()? clock})
    : clock = clock ?? DateTime.now,
      environment = FerryEnvironment(stormSeed: math.Random().nextInt(100000));
  final DateTime Function() clock;
  final FerryEnvironment environment;
  final art = ValueNotifier<FerryArtwork?>(null);
  final failed = ValueNotifier(false);
  final visible = <Object>{};
  bool paused = false, compact = false, disposed = false;
  Timer? _timer;
  final _watch = Stopwatch();
  double _last = 0;
  late List<double> frame = environment.frame();
  final surface = ValueNotifier<HomeLakePalette>(
    const HomeLakePalette(
      Color(0xff1d353e),
      Color(0xff1d353e),
      Color(0xff101820),
      Color(0xff1d353e),
    ),
  );
  double _lastSurface = -10;
  late ({
    Color top,
    Color base,
    Color rim,
    double day,
    double glow,
    double flash,
  })
  palette = ferryPalette(environment.sky, environment.cues, frame);
  void sync({required bool reduced, required bool conserve}) {
    if (disposed) return;
    final w = WeatherAtmosphere.instance, now = clock();
    compact = conserve;
    environment.sync(
      w.effectiveClock(now),
      w.effectiveWeather(now),
      w.sceneCoordinates,
      reduced ? 0 : w.effectIntensity,
    );
    _update(forceSurface: true);
    _schedule();
  }

  void _update({bool forceSurface = false}) {
    if (disposed) return;
    frame = environment.frame();
    palette = ferryPalette(environment.sky, environment.cues, frame);
    if (forceSurface || environment.t - _lastSurface >= .25) {
      _lastSurface = environment.t;
      // Lightning only illuminates decorative layers, not the real UI palette.
      final calm = List<double>.of(frame)..[20] = 0;
      final colors = ferryPalette(environment.sky, environment.cues, calm);
      if (surface.value.edge != colors.top ||
          surface.value.feed != colors.base) {
        surface.value = HomeLakePalette(
          colors.top,
          colors.top,
          colors.base,
          colors.top,
        );
      }
    }
    notifyListeners();
  }

  void registration(Object token, bool showing) {
    if (disposed) return;
    if (showing) {
      visible.add(token);
    } else {
      visible.remove(token);
    }
    _schedule();
  }

  void setPaused(bool value) {
    paused = value;
    _schedule();
  }

  void _schedule() {
    if (disposed) return;
    final run = !paused && visible.isNotEmpty && environment.motion > 0;
    if (!run) {
      _timer?.cancel();
      _timer = null;
      _watch.stop();
      return;
    }
    if (_timer != null) return;
    _watch.reset();
    _watch.start();
    _last = 0;
    _timer = Timer.periodic(Duration(milliseconds: compact ? 67 : 50), (_) {
      final now = _watch.elapsedMicroseconds / 1000000;
      environment.step(now - _last);
      _last = now;
      _update();
    });
  }

  Future<void> load({
    Future<FerryArtwork> Function(bool compact)? artLoader,
  }) async {
    try {
      final result =
          await (artLoader?.call(compact) ??
              FerryArtwork.load(compact: compact));
      if (disposed) {
        result.dispose();
        return;
      }
      art.value = result;
    } catch (err) {
      if (!disposed) {
        failed.value = true;
        debugPrint('First Ferry renderer unavailable: ${err.runtimeType}');
      }
    }
  }

  @override
  void dispose() {
    disposed = true;
    _timer?.cancel();
    _watch.stop();
    art.value?.dispose();
    art.dispose();
    failed.dispose();
    surface.dispose();
    super.dispose();
  }
}

class FerryScope extends InheritedWidget {
  const FerryScope({
    super.key,
    required this.controller,
    required this.homePalette,
    required super.child,
  });
  final FerryController controller;
  final HomeLakePalette homePalette;
  static FerryScope? of(BuildContext c) =>
      c.dependOnInheritedWidgetOfExactType<FerryScope>();
  @override
  bool updateShouldNotify(FerryScope old) =>
      old.controller != controller ||
      old.homePalette.edge != homePalette.edge ||
      old.homePalette.feed != homePalette.feed;
}

class FirstFerryHost extends StatefulWidget {
  const FirstFerryHost({
    super.key,
    required this.child,
    this.clock,
    this.artLoader,
  });
  final Widget child;
  final DateTime Function()? clock;
  final Future<FerryArtwork> Function(bool compact)? artLoader;
  @override
  State<FirstFerryHost> createState() => _FirstFerryHostState();
}

class _FirstFerryHostState extends State<FirstFerryHost>
    with WidgetsBindingObserver {
  late final controller = FerryController(clock: widget.clock);
  Timer? minute;
  bool loadStarted = false;
  bool _reduced = false, _conserve = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    minute = Timer.periodic(const Duration(minutes: 1), (_) => _sync());
    controller.surface.addListener(_surfaceChanged);
    WeatherAtmosphere.instance.addListener(_sync);
    AppHaptics().addListener(_sync);
    AppPreferences.instance.addListener(_sync);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced =
        MediaQuery.disableAnimationsOf(context) || !AppHaptics().fluidMotion;
    // Do not lower approved artwork fidelity just because a high-DPI phone
    // has a narrow logical viewport. Use the app's existing adaptive/user
    // performance preference to select the authored Compact tier.
    _conserve = AppPreferences.instance.effectiveGlassPerformance;
    _sync();
    if (!loadStarted) {
      loadStarted = true;
      unawaited(controller.load(artLoader: widget.artLoader));
    }
  }

  void _surfaceChanged() {
    if (mounted) setState(() {});
  }

  void _sync() {
    if (!mounted) return;
    controller.sync(
      reduced: _reduced || !AppHaptics().fluidMotion,
      conserve: _conserve || AppPreferences.instance.effectiveGlassPerformance,
    );
    setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    controller.setPaused(state != AppLifecycleState.resumed);
    if (state == AppLifecycleState.resumed) _sync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    minute?.cancel();
    WeatherAtmosphere.instance.removeListener(_sync);
    AppHaptics().removeListener(_sync);
    AppPreferences.instance.removeListener(_sync);
    controller.surface.removeListener(_surfaceChanged);
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = controller.surface.value;
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        scaffoldBackgroundColor: Color.lerp(
          theme.scaffoldBackgroundColor,
          p.feed,
          .54,
        ),
        extensions: [
          ...theme.extensions.values,
          FerrySurfaceTheme(p.edge, p.feed),
        ],
      ),
      child: FerryScope(
        controller: controller,
        homePalette: p,
        child: widget.child,
      ),
    );
  }
}

class FerryHeroBackdrop extends StatefulWidget {
  const FerryHeroBackdrop({super.key, required this.homeHeader,
    this.skyExtension = false});
  final bool homeHeader;
  final bool skyExtension;
  @override
  State<FerryHeroBackdrop> createState() => _FerryHeroBackdropState();
}

class _FerryHeroBackdropState extends State<FerryHeroBackdrop> {
  FerryController? _controller;
  FerryArtwork? _art;
  ui.FragmentShader? _shader;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = FerryScope.of(context)?.controller;
    if (next != _controller) {
      _controller?.art.removeListener(_artChanged);
      _controller?.registration(this, false);
      _controller = next;
      next?.art.addListener(_artChanged);
      _artChanged();
    }
    final showing =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    next?.registration(this, showing);
  }

  void _artChanged() {
    if (!mounted) return;
    final next = _controller?.art.value;
    if (next == _art) return;
    _shader?.dispose();
    _art = next;
    try {
      _shader = next?.program.fragmentShader();
      if (_shader != null) {
        for (var i = 0; i < next!.images.length; i++) {
          _shader!.setImageSampler(i, next.images[i]);
        }
      }
    } catch (err) {
      _shader?.dispose();
      _shader = null;
      debugPrint('First Ferry shader bind failed: ${err.runtimeType}');
    }
    setState(() {});
  }

  @override
  void dispose() {
    _controller?.art.removeListener(_artChanged);
    _controller?.registration(this, false);
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    if (c == null) return const SizedBox.expand();
    return LayoutBuilder(
      builder: (context, box) {
        if (widget.skyExtension) {
          return IgnorePointer(child: ExcludeSemantics(
            child: RepaintBoundary(
              child: CustomPaint(
                key: const ValueKey('first_ferry_refresh_sky'),
                painter: _FerrySkyExtensionPainter(c, _shader),
                size: Size.infinite,
              ),
            ),
          ));
        }
        final h = widget.homeHeader
            ? math.min(box.maxHeight, box.maxWidth * 425 / 680)
            : box.maxHeight;
        return IgnorePointer(
          child: ExcludeSemantics(
            child: RepaintBoundary(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: c.surface.value.edge),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: h,
                    child: _shader == null
                        ? Image.asset(
                            'assets/first_ferry/poster.webp',
                            fit: BoxFit.cover,
                            alignment: Alignment.topCenter,
                          )
                        : CustomPaint(
                            key: const ValueKey('first_ferry_live_shader'),
                            painter: FerryShaderPainter(c, _shader!),
                          ),
                  ),
                  if (widget.homeHeader)
                    CustomPaint(painter: _FerryHeaderGradient(c)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class FerryShaderPainter extends CustomPainter {
  FerryShaderPainter(this.controller, this.shader) : super(repaint: controller);
  final FerryController controller;
  final ui.FragmentShader shader;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    shader.setFloat(0, size.width);
    shader.setFloat(1, size.height);
    for (var i = 0; i < controller.frame.length; i++) {
      shader.setFloat(i + 2, controller.frame[i]);
    }
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant FerryShaderPainter old) =>
      old.shader != shader || old.controller != controller;
}

/// Extend the actual First Ferry sky with its current shader uniforms.
class _FerrySkyExtensionPainter extends CustomPainter {
  _FerrySkyExtensionPainter(this.c, this.shader) : super(repaint: c);
  final FerryController c;
  final ui.FragmentShader? shader;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final top = c.surface.value.edge;
    canvas.drawRect(Offset.zero & size, Paint()..color = top);
    final live = shader;
    if (live == null) return;
    final sceneHeight = size.width * 425 / 680;
    final depth = math.min(size.height, sceneHeight * .40);
    if (depth <= 0) return;
    // Use full-size scene coordinates but only paint the visible sky strip;
    // no second mini landscape, stretched image, or blurred filter.
    live.setFloat(0, size.width);
    live.setFloat(1, sceneHeight);
    for (var i = 0; i < c.frame.length; i++) {
      live.setFloat(i + 2, c.frame[i]);
    }
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, size.height - depth, size.width, depth));
    canvas.translate(0, size.height);
    canvas.scale(1, -1);
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, sceneHeight), Paint()..shader = live);
    canvas.restore();
    if (size.height > depth) {
      final start = size.height - depth;
      final end = math.min(size.height, start + 20);
      canvas.drawRect(Rect.fromLTRB(0, start, size.width, end), Paint()
        ..shader = ui.Gradient.linear(Offset(0, start), Offset(0, end),
          [top, top.withValues(alpha: 0)]));
    }
  }

  @override
  bool shouldRepaint(covariant _FerrySkyExtensionPainter old) =>
      old.c != c || old.shader != shader;
}

class _FerryHeaderGradient extends CustomPainter {
  _FerryHeaderGradient(this.c) : super(repaint: c);
  final FerryController c;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, unit = w / 680;
    final edge = c.surface.value.edge;
    final start = math.min(h, 304 * unit), end = math.min(h, 440 * unit);
    if (end > start) {
      canvas.drawRect(
        Rect.fromLTRB(0, start, w, h),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, start),
            Offset(0, end),
            [
              edge.withValues(alpha: 0),
              edge.withValues(alpha: .734),
              edge,
              edge,
            ],
            [0, .507, .85, 1],
          ),
      );
    }
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(33 * unit, 396 * unit),
          326 * unit,
          [
            const Color(0xab06111b),
            const Color(0x5907121d),
            const Color(0x00061017),
          ],
          [0, .69, 1],
        ),
    );
    final a = math.min(h, 464 * unit), b = math.min(h, 530 * unit);
    if (b > a)
      canvas.drawRect(
        Rect.fromLTRB(0, a, w, h),
        Paint()
          ..shader = ui.Gradient.linear(Offset(0, a), Offset(0, b), [
            edge.withValues(alpha: 0),
            edge,
          ]),
      );
  }

  @override
  bool shouldRepaint(covariant _FerryHeaderGradient old) => old.c != c;
}

/// Decorative edge weather uses the same authored particle IDs and global
/// wind/charge as the scene, while respecting actual live-widget clear zones.
class FerryEdgePainter extends CustomPainter {
  FerryEdgePainter(this.c, this.clearZones, {required this.home})
    : super(repaint: c);
  final FerryController c;
  final List<Rect> clearZones;
  final bool home;
  Size? _clipSize;
  Path? _clip;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final frame = c.frame, p = c.palette, w = size.width, h = size.height;
    // Clip each clear zone by subtraction, so overlapping protected widgets
    // never cancel one another through even-odd parity.
    if (_clip == null || _clipSize != size) {
      var safe = Path()..addRect(Offset.zero & size);
      for (final r in clearZones) {
        final clipped = r.intersect(Offset.zero & size);
        if (clipped.isEmpty) continue;
        safe = Path.combine(
          PathOperation.difference,
          safe,
          Path()..addRect(clipped),
        );
      }
      _clip = safe;
      _clipSize = size;
    }
    canvas.save();
    canvas.clipPath(_clip!);
    canvas.scale(w / 680, h / 1411);
    final t = frame[0],
        rain = frame[5],
        fog = frame[6],
        snow = frame[16],
        hot = frame[17],
        m = frame[19],
        drift = frame[11],
        cross = frame[28],
        gust = frame[30],
        source = frame[21] * 680;
    void wash(
      double x,
      double y,
      double r,
      Color col,
      double alpha,
      double stretch,
    ) {
      if (alpha < .001) return;
      canvas.save();
      canvas.translate(x, y);
      canvas.scale(1, stretch);
      canvas.drawCircle(
        Offset.zero,
        r,
        Paint()
          ..shader = ui.Gradient.radial(Offset.zero, r, [
            col.withValues(alpha: ferrySat(alpha)),
            col.withValues(alpha: 0),
          ]),
      );
      canvas.restore();
    }

    wash(
      676 + 31 * math.sin(t * .183),
      829,
      488,
      p.rim,
      .085 + .127 * p.flash * (source / 680) + .038 * hot,
      1.16,
    );
    wash(
      0,
      1143 + 87 * math.cos(t * .091),
      301,
      p.rim,
      .066 + .154 * p.flash * (1 - source / 680),
      1.6,
    );
    wash(
      source,
      home ? 489 : 152,
      321 + 183 * frame[32],
      const Color(0xff8db5fb),
      .174 * p.flash,
      1.53,
    );
    if (fog > .026 || hot > .07) {
      for (var i = 0; i < 5; i++) {
        final x = -640 + ferryWrap(i * 509 + drift * (i + 2) * 7.6, 1960);
        wash(
          x,
          525 + i * 162 + math.sin(t * .157 + 1.53 * i + frame[31] * .096) * 43,
          585,
          hot > .41 ? const Color(0xfff8c681) : const Color(0xffb8d9e4),
          (.066 + .1 * p.day) * fog + .058 * hot,
          .25 + .09 * math.sin(2 * i),
        );
      }
    }
    if (rain > .008) {
      final n = c.compact ? 209 : 382;
      for (var layer = 0; layer < 3; layer++) {
        final streaks = Path();
        for (var i = layer; i < n; i += 3) {
          final x = ferryRand(231 + i * 5),
              y = ferryRand(131 + i * 5.2),
              a = ferryRand(518 + i * 3),
              b = ferryRand(138 + i * 3.24);
          if (b > .26 + .74 * rain) continue;
          final Y =
              ferryWrap(1560 * y + t * (617 + 211 * layer + 301 * a), 1560) -
              88;
          if (home && Y < 323) continue;
          final tilt = .303 * cross,
              X =
                  ferryWrap(
                    782 * x + (Y - 746) * tilt + drift * (12 + a * 3),
                    782,
                  ) -
                  56,
              len = (8 + 12 * a + 9 * layer) * (.46 + .58 * rain + .08 * gust);
          streaks.moveTo(X, Y);
          streaks.lineTo(X + tilt * len, Y + len);
        }
        canvas.drawPath(
          streaks,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = (.77 + layer * .412) * (.77 + .24 * rain)
            ..color = const Color(0xffc3e1fa).withValues(
              alpha: ferrySat(
                (.118 + .029 * layer + .058 * p.flash) *
                    (.55 + .45 * m) *
                    math.sqrt(rain),
              ),
            ),
        );
      }
    }
    if (snow > .003) {
      for (var i = 0; i < (c.compact ? 89 : 194); i++) {
        final x = ferryRand(231 + i * 5),
            y = ferryRand(131 + i * 5.2),
            a = ferryRand(518 + i * 3),
            b = ferryRand(138 + i * 3.24);
        final Y = ferryWrap(y * 1492 + (53 + 123 * a) * t, 1492) - 39;
        if (home && Y < 296) continue;
        final X =
            ferryWrap(
              737 * x +
                  drift * (13 + a * 26) +
                  26 * math.sin(.71 * t + 17 * b + Y * .005),
              737,
            ) -
            29;
        canvas.drawCircle(
          Offset(X, Y),
          1.01 + 2.94 * a * a,
          Paint()
            ..color = const Color(0xffe8f5ff).withValues(
              alpha: ferrySat((.247 + .61 * b) * snow * (.76 + .24 * m)),
            ),
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant FerryEdgePainter old) =>
      old.c != c || old.clearZones != clearZones || old.home != home;
}

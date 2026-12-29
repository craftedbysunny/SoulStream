import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

import '../festive_motion/festive_atmosphere_host.dart';
import '../festive_motion/festive_scene_config.dart';
import '../festive_motion/winter_hero_scene.dart';
import '../models/lake_sky.dart';
import '../services/solstice_season.dart';
import '../services/weather_atmosphere.dart';
import '../services/app_preferences.dart';
import '../services/app_haptics.dart';
import '../screens/festive_collection_screen.dart';
import '../first_ferry/first_ferry_scene.dart';
import 'home_lake_backdrop.dart';

/// Mount a single clock and one decoded art set above the actual Navigator.
/// No new routes, playback, catalogs, permissions or persistence are introduced.
class SolsticeIntegrationHost extends StatefulWidget {
  const SolsticeIntegrationHost({
    super.key,
    required this.child,
    this.clock,
    this.artLoader,
  });
  final Widget child;
  final DateTime Function()? clock;
  final Future<WinterArt> Function(bool compact)? artLoader;
  @override
  State<SolsticeIntegrationHost> createState() =>
      _SolsticeIntegrationHostState();
}

class _SolsticeIntegrationHostState extends State<SolsticeIntegrationHost>
    with WidgetsBindingObserver {
  Timer? _minute;
  WinterArt? _art;
  bool _loading = false;
  bool _failedArt = false;
  final _visible = <Object>{};
  FestiveSeasonState _season(BuildContext context) {
    final atmosphere = WeatherAtmosphere.instance;
    final now = widget.clock?.call() ?? DateTime.now();
    final weather = atmosphere.effectiveWeather(now);
    final sceneClock = atmosphere.effectiveClock(now);
    return solsticeSeasonAt(
      now,
      sky: LakeSky.at(
        sceneClock,
        coordinates: atmosphere.sceneCoordinates,
        sunrise: weather?.sunrise,
        sunset: weather?.sunset,
      ),
      cloudCover: weather?.cloudCover.toDouble(),
      windKph: weather?.windSpeed,
      intensity: atmosphere.effectIntensity,
      reducedMotion:
          MediaQuery.disableAnimationsOf(context) || !AppHaptics().fluidMotion,
      quality: suggestedTier(
        MediaQuery.sizeOf(context),
        MediaQuery.devicePixelRatioOf(context),
        conserve: AppPreferences.instance.effectiveGlassPerformance,
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _minute = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted)
      setState(() {
        _failedArt = false;
      });
  }

  void _visibility(Object key, bool active) {
    if (!mounted) return;
    final changed = active ? _visible.add(key) : _visible.remove(key);
    if (changed) setState(() {});
  }

  void _syncArt(FestiveSeasonState season) {
    if (season.isOrdinarySoulStream || _loading || _art != null || _failedArt) {
      return;
    }
    _loading = true;
    // Device-adaptive particle and mesh budgets remain independent of texture
    // resolution. Never silently downsample a normal high-DPI phone just
    // because its logical width is 360 dp. Decode the approved native art
    // once; compact art is a recovery path only after a real decode failure.
    Future<WinterArt> load(bool compact) =>
        widget.artLoader?.call(compact) ?? WinterArt.load(compact: compact);
    () async {
      try {
        WinterArt next;
        try {
          next = await load(false);
        } catch (_) {
          if (!mounted) return;
          next = await load(true);
        }
        if (!mounted) {
          next.dispose();
          return;
        }
        setState(() {
          _loading = false;
          _art = next;
        });
      } catch (error) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _failedArt = true;
        });
        debugPrint('Solstice artwork unavailable: ${error.runtimeType}');
      }
    }();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _minute?.cancel();
    _art?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([
          WeatherAtmosphere.instance,
          AppHaptics(),
          AppPreferences.instance,
        ]),
        builder: (context, child) {
          final season = _season(context);
          _syncArt(season);
          final active = _art != null && !season.isOrdinarySoulStream;
          return _SolsticeScope(
            art: active ? _art : null,
            seasonal: !season.isOrdinarySoulStream,
            register: _visibility,
            child: FestiveAtmosphereHost(
              state: season,
              visible: active && _visible.isNotEmpty,
              showBackdropSnow: false,
              showForegroundSnow: false,
              child: child!,
            ),
          );
        },
        child: widget.child,
      );
}

class _SolsticeScope extends InheritedWidget {
  const _SolsticeScope({
    required this.art,
    required this.seasonal,
    required this.register,
    required super.child,
  });
  final WinterArt? art;
  final bool seasonal;
  final void Function(Object, bool) register;
  static _SolsticeScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SolsticeScope>();
  @override
  bool updateShouldNotify(_SolsticeScope old) =>
      old.art != art || old.seasonal != seasonal;
}

bool solsticeActiveOf(BuildContext context) =>
    FerryScope.of(context) != null ||
    (_SolsticeScope.of(context)?.seasonal ?? false);

/// Home-only palette derived from the same live seasonal state as its hero.
HomeLakePalette? solsticeHomePaletteOf(BuildContext context) {
  final state = FestiveAtmosphereScope.maybeOf(context)?.state;
  return state == null || state.isOrdinarySoulStream
      ? null : HomeLakePalette.fromFestiveScene(state);
}

/// Main Home refresh strip inherits the exact same sky plates and shared clock.
class SolsticeRefreshBackdrop extends StatelessWidget {
  const SolsticeRefreshBackdrop({super.key});
  @override
  Widget build(BuildContext context) {
    final ferry = FerryScope.of(context);
    if (ferry != null)
      return const FerryHeroBackdrop(homeHeader: true, skyExtension: true);
    final art = _SolsticeScope.of(context)?.art;
    final state = FestiveAtmosphereScope.maybeOf(context)?.state;
    final sky = state == null ? const Color(0xff1d353e) : FestivePalette.resolve(state).skyTop;
    return ColoredBox(
      key: const ValueKey('solstice-refresh-sky'),
      color: sky,
      child:
          art == null ? const SizedBox.expand() : WinterSkyExtension(art: art),
    );
  }
}

class SolsticeHeroBackdrop extends StatelessWidget {
  const SolsticeHeroBackdrop({
    super.key,
    required this.ordinary,
    this.pan = 0,
    this.homeHeader = false,
    this.enabled = true,
  });
  final Widget ordinary;
  final double pan;
  final bool homeHeader, enabled;
  @override
  Widget build(BuildContext context) {
    if (enabled && FerryScope.of(context) != null)
      return FerryHeroBackdrop(homeHeader: homeHeader);
    final scope = enabled ? _SolsticeScope.of(context) : null;
    final art = scope?.art;
    // This version never reverts its main scenery to the old theme. During
    // load/failure use the matching neutral backdrop, not an ordinary lake.
    final homePalette = homeHeader ? solsticeHomePaletteOf(context) : null;
    final backdrop = scope?.seasonal == true
        ? ColoredBox(color: homePalette?.edge ?? const Color(0xff1d353e))
        : ordinary;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!homeHeader)
          return WinterHeroScene(
            art: art,
            height: constraints.maxHeight,
            ordinary: backdrop,
            pan: pan,
          );
        // The approved review's header framing and gradient, using actual app
        // controls rather than captured screenshots.
        final state = FestiveAtmosphereScope.maybeOf(context)?.state;
        return Stack(
          fit: StackFit.expand,
          children: [
            backdrop,
            if (art != null && state != null && !state.isOrdinarySoulStream)
              IgnorePointer(
                child: ExcludeSemantics(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(color: homePalette?.edge ?? const Color(0xff1d353e)),
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: constraints.maxHeight * 198 / 228,
                        child: WinterHeroScene(art: art, pan: pan),
                      ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              const Color(0x2b04091a),
                              Colors.transparent,
                              Colors.transparent,
                              homePalette?.bridge ?? const Color(0xff112231),
                              homePalette?.edge ?? const Color(0xff1d353e),
                            ],
                            stops: const [0, .31, .66, .861, 1],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Overlay on an explicitly opted-in product page, below dialogs and navigation
/// controls. Its painter is the approved renderer, shared clock, never a demo.
class SolsticeScreenSurface extends StatefulWidget {
  const SolsticeScreenSurface({
    super.key,
    required this.child,
    this.list = false,
    this.player = false,
    this.home = false,
  });
  final Widget child;
  final bool list, player, home;
  @override
  State<SolsticeScreenSurface> createState() => _SolsticeScreenSurfaceState();
}

class _SolsticeScreenSurfaceState extends State<SolsticeScreenSurface> {
  void Function(Object, bool)? _register;
  bool _lastVisible = false;
  FerryController? _ferry;
  bool _ferryVisible = false;
  final _screenKey = GlobalKey();
  final _protected = <Object, BuildContext>{};
  List<Rect> _rects = const [];
  bool _measurementPending = false;

  void _registerProtection(Object token, BuildContext? context) {
    if (context == null) {
      _protected.remove(token);
    } else {
      _protected[token] = context;
    }
    _measureSoon();
  }

  void _measureSoon() {
    if (_measurementPending) return;
    _measurementPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measurementPending = false;
      if (!mounted) return;
      final screen = _screenKey.currentContext?.findRenderObject();
      if (screen is! RenderBox || !screen.hasSize || !screen.attached) return;
      final bounds = Offset.zero & screen.size;
      final next = <Rect>[];
      for (final context in _protected.values) {
        if (!context.mounted) continue;
        final render = context.findRenderObject();
        if (render is! RenderBox || !render.hasSize || !render.attached)
          continue;
        final rect = MatrixUtils.transformRect(
          render.getTransformTo(screen),
          Offset.zero & render.size,
        ).intersect(bounds);
        if (!rect.isEmpty && rect.isFinite) next.add(rect.inflate(3));
      }
      if (!listEquals(next, _rects))
        setState(() => _rects = List.unmodifiable(next));
    });
  }

  @override
  void dispose() {
    _ferry?.registration(this, false);
    final register = _register;
    if (register != null && _lastVisible) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => register(this, false),
      );
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = _SolsticeScope.of(context);
    final ferry = FerryScope.of(context)?.controller;
    final ferryVisible = ferry != null &&
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    if (ferry != _ferry) {
      _ferry?.registration(this, false);
      _ferry = ferry;
      _ferryVisible = false;
    }
    if (ferryVisible != _ferryVisible) {
      _ferryVisible = ferryVisible;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _ferryVisible == ferryVisible)
          _ferry?.registration(this, ferryVisible);
      });
    }
    final visible = scope?.art != null &&
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    _register = scope?.register;
    if (_lastVisible != visible) {
      _lastVisible = visible;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _lastVisible == visible) _register?.call(this, visible);
      });
    }
    final show = visible && MediaQuery.viewInsetsOf(context).bottom == 0;
    return LayoutBuilder(
      builder: (context, c) {
        _measureSoon();
        final bounded = c.hasBoundedWidth && c.hasBoundedHeight;
        final w = bounded ? c.maxWidth : 0.0, h = bounded ? c.maxHeight : 0.0;
        final top = (MediaQuery.paddingOf(context).top + 70).clamp(0.0, h);
        final bottom =
            MediaQuery.paddingOf(context).bottom + (widget.player ? 260 : 155);
        return Stack(
          key: _screenKey,
          fit: StackFit.passthrough,
          children: [
            _SolsticeClearScope(
              register: _registerProtection,
              child: NotificationListener<ScrollNotification>(
                onNotification: (_) {
                  _measureSoon();
                  return false;
                },
                child: widget.child,
              ),
            ),
            if (ferryVisible &&
                bounded &&
                w > 100 &&
                h > 200 &&
                MediaQuery.viewInsetsOf(context).bottom == 0)
              Positioned.fill(
                  child: IgnorePointer(
                      child: ExcludeSemantics(
                          child: RepaintBoundary(
                              child: CustomPaint(
                key: const ValueKey('first_ferry_weather_edges'),
                painter: FerryEdgePainter(
                    ferry,
                    [
                      ..._rects,
                      Rect.fromLTWH(0, 0, w, top),
                      Rect.fromLTWH(0, (h - bottom).clamp(0.0, h), w, bottom),
                      Rect.fromLTRB(
                          w * .045, top, w * .955, (h - bottom).clamp(top, h)),
                    ],
                    home: widget.home),
              ))))),
            if (show && bounded && w > 100 && h > 200)
              Positioned.fill(
                child: FestiveSnowLayer(
                  clearZones: [
                    ..._rects,
                    Rect.fromLTWH(0, 0, w, top),
                    Rect.fromLTWH(0, (h - bottom).clamp(0.0, h), w, bottom),
                    if (widget.list)
                      Rect.fromLTRB(57, top, w - 8, (h - bottom).clamp(top, h)),
                    if (widget.player) Rect.fromLTRB(w * .08, top, w * .92, h),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Real interactive labels/controls can register their actual painted bounds.
/// No screenshot coordinates; scrolling and layout refresh the shared masks.
class _SolsticeClearScope extends InheritedWidget {
  const _SolsticeClearScope({required this.register, required super.child});
  final void Function(Object, BuildContext?) register;
  @override
  bool updateShouldNotify(_SolsticeClearScope old) => false;
}

class SolsticeProtectedRegion extends StatefulWidget {
  const SolsticeProtectedRegion({super.key, required this.child});
  final Widget child;
  @override
  State<SolsticeProtectedRegion> createState() =>
      _SolsticeProtectedRegionState();
}

class _SolsticeProtectedRegionState extends State<SolsticeProtectedRegion> {
  _SolsticeClearScope? _scope;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope =
        context.dependOnInheritedWidgetOfExactType<_SolsticeClearScope>();
    if (!identical(scope, _scope)) {
      _scope?.register(this, null);
      _scope = scope;
    }
  }

  @override
  void dispose() {
    _scope?.register(this, null);
    super.dispose();
  }

  void _geometry() {
    if (mounted) _scope?.register(this, context);
  }

  @override
  Widget build(BuildContext context) =>
      _MeasureSolsticeRegion(onGeometry: _geometry, child: widget.child);
}

class _MeasureSolsticeRegion extends SingleChildRenderObjectWidget {
  const _MeasureSolsticeRegion({
    required this.onGeometry,
    required super.child,
  });
  final VoidCallback onGeometry;
  @override
  _RenderSolsticeRegion createRenderObject(BuildContext context) =>
      _RenderSolsticeRegion(onGeometry);
  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSolsticeRegion renderObject,
  ) {
    renderObject.onGeometry = onGeometry;
  }
}

/// Transparent proxy preserves ListTile intrinsic sizes, text baselines and
/// hit testing while reporting changes to actual painted geometry.
class _RenderSolsticeRegion extends RenderProxyBox {
  _RenderSolsticeRegion(this.onGeometry);
  VoidCallback onGeometry;
  @override
  void performLayout() {
    super.performLayout();
    onGeometry();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    onGeometry();
  }
}

/// Keep the existing artwork provider and gestures, only the approved edge
/// accumulation is added. No replacement album images.
class SolsticeArtworkSurface extends StatelessWidget {
  const SolsticeArtworkSurface({
    super.key,
    required this.child,
    required this.seed,
    required this.radius,
    this.accumulation = 1,
  });
  final Widget child;
  final String seed;
  final double radius, accumulation;
  @override
  Widget build(BuildContext context) => SnowSettledSurface(
        seed: seed.hashCode,
        borderRadius: radius,
        accumulation: accumulation,
        child: child,
      );
}

/// The approved seasonal label doubles as a gateway to a real catalog search.
class SolsticeSeasonBadge extends StatelessWidget {
  const SolsticeSeasonBadge({super.key, this.searchCatalog});
  final FestiveCatalogSearch? searchCatalog;
  @override
  Widget build(BuildContext context) {
    final state = FestiveAtmosphereScope.maybeOf(context)?.state;
    if (state == null || state.isOrdinarySoulStream)
      return const SizedBox.shrink();
    final m = ramp(.37, .69, state.party);
    final label = m < .5 ? 'Christmas Special' : 'New Year Special';
    return Semantics(
      label: 'Open $label music',
      button: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => FestiveCollectionScreen.open(
            context,
            newYear: m >= .5,
            searchCatalog: searchCatalog,
          ),
          child: ExcludeSemantics(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Color.lerp(
                  const Color(0x55173a5b),
                  const Color(0x554c3921),
                  m,
                ),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: Color.lerp(
                    const Color(0x88d9ebff),
                    const Color(0xaaffd58f),
                    m,
                  )!,
                ),
              ),
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: m < .5 ? Colors.white : const Color(0xffffdf9c),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

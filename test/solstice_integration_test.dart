import 'dart:ui' as ui;
import 'dart:async';
import 'package:soulstream/widgets/home_refresh_music.dart';
import 'package:soulstream/widgets/soul_refresh_stage.dart';
import 'package:soulstream/widgets/cloudy_night.dart' show LakeSkyContinuation;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:soulstream/screens/settings_screen.dart';
import 'package:soulstream/services/app_haptics.dart';
import 'package:soulstream/widgets/samsung_weather_canvas.dart';
import 'package:soulstream/festive_motion/festive_scene_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/festive_motion/festive_atmosphere_host.dart';
import 'package:soulstream/festive_motion/winter_hero_scene.dart';
import 'package:soulstream/services/weather_atmosphere.dart';
import 'package:soulstream/widgets/solstice_integration.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await WeatherAtmosphere.instance.ready;
  });

  testWidgets(
    'Real bundled art, shared clock, route controls, seasonal badge and reduced motion',
    (tester) async {
      final art = await tester.runAsync(() => WinterArt.load(compact: true));
      expect(art, isNotNull);
      final decoded = art!;
      expect(decoded.planes, hasLength(19));
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          builder: (ctx, child) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(disableAnimations: true),
            child: SolsticeIntegrationHost(
              clock: () => DateTime(2027, 1, 10, 16),
              artLoader: (_) async => decoded,
              child: child!,
            ),
          ),
          home: Scaffold(
            body: SolsticeScreenSurface(
              child: Column(
                children: [
                  const SizedBox(
                    height: 180,
                    child: SolsticeHeroBackdrop(
                      homeHeader: true,
                      ordinary: ColoredBox(color: Colors.black),
                    ),
                  ),
                  const SolsticeSeasonBadge(),
                  Builder(
                    builder: (context) => SolsticeProtectedRegion(
                      child: ElevatedButton(
                        onPressed: () {
                          taps++;
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => Scaffold(
                                appBar: AppBar(),
                                body: const Center(
                                  child: Text('Settings fixture'),
                                ),
                              ),
                            ),
                          );
                        },
                        child: const Text('Open settings'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final hero = tester.widget<WinterHeroScene>(find.byType(WinterHeroScene));
      expect(identical(hero.art, art), true);
      expect(find.text('New Year Special'), findsOneWidget);
      final scopeContext = tester.element(find.byType(WinterHeroScene));
      final engine = FestiveAtmosphereScope.of(scopeContext);
      expect(engine.state.fadeOutToNormal, 0);
      expect(engine.state.celebrationEvents, false);
      expect(engine.state.still, true);
      expect(engine.isRunning, false);
      expect(find.byType(FestiveSnowLayer), findsOneWidget);
      final snow = tester.widget<FestiveSnowLayer>(
        find.byType(FestiveSnowLayer),
      );
      final origin = tester.getTopLeft(find.byType(SolsticeScreenSurface));
      final button = tester.getCenter(find.text('Open settings')) - origin;
      expect(snow.clearZones.any((rect) => rect.contains(button)), true);
      await tester.tap(find.text('Open settings'));
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(find.text('Settings fixture'), findsOneWidget);
      expect(find.byType(FestiveSnowLayer), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        identical(
          engine,
          FestiveAtmosphereScope.of(
            tester.element(find.byType(WinterHeroScene)),
          ),
        ),
        true,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
      'Real Home banner at 360 dp: native texture, motion, Appearance OFF-ON-OFF and static scenery',
      (tester) async {
    for (final name in [
      'com.soulstream.app/call_mode',
      'com.soulstream.app/audio_route'
    ]) {
      final channel = MethodChannel(name);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async => null);
      addTearDown(() => TestDefaultBinaryMessengerBinding
          .instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null));
    }
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final preferences = WeatherAtmosphere.instance;
    await preferences.setEffectIntensity(1);
    await AppHaptics().setFluidMotion(true);
    final art = (await tester.runAsync(() => WinterArt.load()))!;
    final requests = <bool>[];
    final capture = GlobalKey();
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigator,
      builder: (context, child) => SolsticeIntegrationHost(
        // Deliberately before the calendar gate; appearance is version-owned.
        clock: () => DateTime(2026, 12, 24, 16),
        artLoader: (compact) async {
          requests.add(compact);
          return art;
        },
        child: child!,
      ),
      home: Scaffold(
          body: SolsticeScreenSurface(
              child: Builder(
                  builder: (context) => ListView(children: [
                        RepaintBoundary(
                            key: capture,
                            child: SamsungWeatherBanner(
                                localLakeScene: true,
                                compactHomeHeader: true,
                                onSearch: () {})),
                        ElevatedButton(
                            onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                    builder: (_) => const SettingsScreen())),
                            child: const Text('Open settings')),
                      ])))),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final heroFinder = find.byType(WinterHeroScene);
    final engine = FestiveAtmosphereScope.of(tester.element(heroFinder));
    expect(engine.state.quality, FestiveQualityTier.low);
    expect(requests, [false]);
    expect(art.planes[6].width, 810);
    expect(art.planes.first.width, 480);
    expect(engine.state.sceneVisibility, 1);
    expect(engine.isRunning, true);
    expect(engine.state.still, false);
    expect(find.text('Christmas Special'), findsOneWidget);
    expect(tester.widget<WinterHeroScene>(heroFinder).art, same(art));
    Future<List<int>> frame() async => (await tester.runAsync(() async {
          final boundary = capture.currentContext!.findRenderObject()
              as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 1);
          try {
            return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!
                .buffer
                .asUint8List();
          } finally {
            image.dispose();
          }
        }))!;
    final first = await frame();
    final prior = engine.elapsedSeconds;
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 33));
    }
    expect(engine.elapsedSeconds, greaterThan(prior + .5));
    final second = await frame();
    expect(listEquals(first, second), false,
        reason: 'The actual banner must visibly change across frames');

    Future<void> openAppearance() async {
      await tester.tap(find.text('Open settings'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.ensureVisible(find.text('Appearance'));
      await tester.tap(find.text('Appearance'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.ensureVisible(find.text('Reduce animation'));
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> backHome() async {
      navigator.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      navigator.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
    }

    await openAppearance();
    await tester.tap(find.text('Reduce animation'));
    await tester.pump();
    expect(AppHaptics().fluidMotion, false);
    expect(preferences.effectIntensity, 1,
        reason: 'Reduce motion must never erase the saved intensity');
    await backHome();
    expect(tester.widget<WinterHeroScene>(heroFinder).art, same(art));
    expect(engine.state.still, true);
    expect(engine.state.sceneVisibility, 1);
    expect(engine.isRunning, false);
    final still1 = await frame();
    await tester.pump(const Duration(seconds: 1));
    final still2 = await frame();
    expect(listEquals(still1, still2), true,
        reason: 'Reduced-motion scenery must remain static');
    await openAppearance();
    await tester.tap(find.text('Reduce animation'));
    await tester.pump();
    expect(AppHaptics().fluidMotion, true);
    await backHome();
    expect(engine.isRunning, true);
    expect(tester.widget<WinterHeroScene>(heroFinder).art, same(art));
    expect(engine.state.still, false);
    expect(preferences.effectIntensity, 1);
    // A prior bad build may have persisted Off. Even Off and Light must keep
    // the exact landscape and logo rather than show or blend the old scene.
    for (final level in [0.0, .35, 1.0]) {
      await preferences.setEffectIntensity(level);
      await tester.pump();
      expect(engine.state.sceneVisibility, 1);
      expect(engine.state.motionScale, level);
      expect(engine.state.still, level == 0);
      expect(tester.widget<WinterHeroScene>(heroFinder).art, same(art));
      expect(engine.isRunning, level > 0);
    }
    expect(requests, [false]);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
      'Pull to refresh reveals registered Solstice sky, not ordinary lake',
      (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final art = (await tester.runAsync(() => WinterArt.load()))!;
    final pending = Completer<void>();
    final old = LakeSkyContinuation();
    addTearDown(old.dispose);
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => SolsticeIntegrationHost(
          clock: () => DateTime(2026, 12, 26, 16),
          artLoader: (_) async => art,
          child: child!),
      home: Scaffold(
          body: SolsticeScreenSurface(
              child: SoulRefreshWrapper(
        musicNotes: true,
        homeSkyEdgeColor: Colors.red,
        homeSkyContinuation: old,
        onRefresh: () => pending.future,
        child: ListView(
            physics: const ClampingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics()),
            children: const [SizedBox(height: 900)]),
      ))),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final drag = await tester.startGesture(const Offset(200, 30));
    for (var i = 0; i < 7; i++) {
      await drag.moveBy(const Offset(0, 44));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump();
    await drag.up();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(HomeMusicRefreshStage), findsOneWidget);
    expect(find.byKey(const ValueKey('solstice-refresh-sky')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-refresh-sky')), findsNothing);
    expect(find.byKey(const ValueKey('home-refresh-cloud-sky')), findsNothing);
    expect(
        tester.widget<WinterSkyExtension>(find.byType(WinterSkyExtension)).art,
        same(art));
    pending.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('Native decode failure uses matching neutral, never old theme',
      (tester) async {
    final calls = <bool>[];
    final old = const ValueKey('old-normal-scene');
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => SolsticeIntegrationHost(
        clock: () => DateTime(2026, 12, 26),
        artLoader: (compact) async {
          calls.add(compact);
          throw StateError('Synthetic decode failure');
        },
        child: child!,
      ),
      home: Scaffold(
          body: SolsticeScreenSurface(
              child: Column(children: [
        SizedBox(
            height: 160,
            child: SolsticeHeroBackdrop(
                homeHeader: true,
                ordinary: ColoredBox(key: old, color: Colors.red))),
        const SolsticeSeasonBadge(),
      ]))),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(calls, [false, true]);
    expect(find.byKey(old), findsNothing);
    expect(find.text('Christmas Special'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}

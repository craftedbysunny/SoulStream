import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/first_ferry/first_ferry_environment.dart';
import 'package:soulstream/first_ferry/first_ferry_scene.dart';
import 'package:soulstream/services/weather_atmosphere.dart';
import 'package:soulstream/services/soul_color_mode.dart';
import 'package:soulstream/widgets/home_lake_backdrop.dart';
import 'package:soulstream/widgets/samsung_weather_canvas.dart';
import 'package:soulstream/widgets/solstice_integration.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await WeatherAtmosphere.instance.ready;
    final sdk = Platform.environment['FLUTTER_ROOT'];
    if (sdk == null) return;
    final fontDir = '$sdk/bin/cache/artifacts/material_fonts';
    if (!Directory(fontDir).existsSync()) return;
    final regular = FontLoader('PreviewRoboto');
    for (final name in ['Roboto-Regular.ttf', 'Roboto-Bold.ttf']) {
      regular.addFont(Future.value(
          ByteData.sublistView(File('$fontDir/$name').readAsBytesSync())));
    }
    await regular.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.sublistView(
          File('$fontDir/MaterialIcons-Regular.otf').readAsBytesSync())));
    await icons.load();
  });
  testWidgets(
      'authored Compact shader in actual Home banner and real route controls at 320dp',
      (tester) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    WeatherAtmosphere.instance.setPreset(WeatherScenePreset.sunnyMorning);
    addTearDown(
        () => WeatherAtmosphere.instance.setPreset(WeatherScenePreset.live));
    final c = FerryController(clock: () => DateTime(2026, 12, 27, 8, 30));
    addTearDown(c.dispose);
    c.sync(reduced: true, conserve: true);
    debugPrint('Compact fixture: ready preferences; decoding exact maps');
    final art = await tester.runAsync(() => FerryArtwork.load(compact: true));
    debugPrint('Compact fixture: shader & maps ready');
    expect(art, isNotNull);
    expect(art!.images.length, 11);
    c.art.value = art;
    final p = c.palette,
        home = HomeLakePalette(p.top, p.top, p.base, p.top),
        stage = GlobalKey();
    var search = 0, action = 0;
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData(
            brightness: Brightness.dark,
            fontFamily: 'PreviewRoboto',
            extensions: [FerrySurfaceTheme(p.top, p.base)]),
        home: MediaQuery(
            data: const MediaQueryData(
                size: Size(320, 740), disableAnimations: true),
            child: FerryScope(
                controller: c,
                homePalette: home,
                child: Scaffold(
                    body: RepaintBoundary(
                        key: stage,
                        child: SolsticeScreenSurface(
                            home: true,
                            child: HomeLakeFeedView(
                                palette: home,
                                banner: SamsungWeatherBanner(
                                    localLakeScene: true,
                                    compactHomeHeader: true,
                                    onSearch: () => search++,
                                    sceneClock: () =>
                                        DateTime(2026, 12, 27, 8, 30),
                                    homeEdgeColor: home.edge),
                                feed: Column(children: [
                                  TextButton(
                                      onPressed: () => action++,
                                      child: const Text(
                                          'Synthetic live catalog control')),
                                  const SizedBox(height: 600)
                                ])))))))));
    await tester.pump();
    expect(
        find.byKey(const ValueKey('first_ferry_live_shader')), findsOneWidget);
    expect(find.byKey(const ValueKey('weatherSummary')), findsOneWidget);
    expect(find.byKey(const ValueKey('first_ferry_weather_edges')),
        findsOneWidget);
    expect(find.byTooltip('Search songs or artists'), findsOneWidget);
    await tester.tap(find.byTooltip('Search songs or artists'));
    expect(search, 1);
    await tester.tap(find.text('Synthetic live catalog control'));
    expect(action, 1);
    debugPrint('Compact fixture: live hit targets verified');
    await tester.runAsync(() async {
      final r =
          stage.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await r.toImage(pixelRatio: 1);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      const dir = String.fromEnvironment('FIRST_FERRY_VISUAL_DIR');
      if (dir.isNotEmpty)
        await File('$dir/320-actual-home-compact.png')
            .writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(MaterialApp(home: FerryScope(
      controller: c, homePalette: home,
      child: const Align(alignment: Alignment.topCenter,
        child: SizedBox(width: 320, height: 82, child: SolsticeRefreshBackdrop())),
    )));
    await tester.pump();
    expect(find.byKey(const ValueKey('first_ferry_refresh_sky')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
  testWidgets('weather tint is decorative and opt-in; normal theme unchanged',
      (tester) async {
    Color? base, changed, player;
    await tester.pumpWidget(MaterialApp(
        themeAnimationDuration: Duration.zero,
        theme: ThemeData.dark(),
        home: Builder(builder: (context) {
          base = SoulPalette.page(context);
          return const SizedBox();
        })));
    expect(base, Colors.black);
    const p = FerrySurfaceTheme(Color(0xff263b52), Color(0xff101c31));
    await tester.pumpWidget(MaterialApp(
        themeAnimationDuration: Duration.zero,
        theme: ThemeData.dark().copyWith(extensions: [p]),
        home: Builder(builder: (context) {
          changed = SoulPalette.page(context);
          player = FerrySurfaceTheme.playerTint(context, Colors.black);
          return const SizedBox();
        })));
    await tester.pumpAndSettle();
    expect(changed, isNot(base));
    expect(player, isNot(base));
    expect(changed!.computeLuminance(), lessThan(.12));
  });
}

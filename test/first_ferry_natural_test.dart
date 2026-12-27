import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/first_ferry/first_ferry_environment.dart';
import 'package:soulstream/first_ferry/first_ferry_scene.dart';
import 'package:soulstream/models/weather_mood.dart';
import 'package:soulstream/widgets/solstice_integration.dart';
import 'package:soulstream/widgets/home_lake_backdrop.dart';

void main() {
  final fixture = jsonDecode(
      File('test/fixtures/first_ferry_approved_vectors.json')
          .readAsStringSync()) as Map;
  test(
      'solar vectors and non-storm code weather agree with approved exact JS model',
      () {
    for (final row in fixture['solar']) {
      final minute = row['minute'] as int;
      final got = ferrySolar(
          DateTime.utc(2026, 3, 29).add(Duration(minutes: minute)),
          (latitude: 24.8, longitude: 92.8));
      final expected = row['values'] as List;
      for (var i = 0; i < got.length; i++)
        expect(got[i], closeTo((expected[i] as num).toDouble(), 1e-6));
    }
    for (final row in fixture['weather']) {
      final code = row['code'] as int;
      final report = WeatherData.fromWmoCode(
          temperature: code == 73 ? -3 : 18,
          code: code,
          cityName: 'Fixture',
          cloudCover: 70,
          windSpeed: 22);
      final got = ferryWeather(report);
      final expected = row['values'] as List;
      for (var i = 0; i < got.length; i++) {
        if (code == 95 && [0, 1, 2, 8].contains(i)) continue;
        expect(got[i], closeTo((expected[i] as num).toDouble(), 1e-7),
            reason: 'code $code channel $i');
      }
    }
    expect(
        ferryWeather(WeatherData.fromWmoCode(
            temperature: -6, code: 0, cityName: 'Dry'))[7],
        0);
    expect(
        ferryWeather(WeatherData.fromWmoCode(
            temperature: -2, code: 73, cityName: 'Snow'))[7],
        greaterThan(.5));
  });
  test(
      'authored 40-uniform frame, bounded continuous wind and no motion when Off',
      () {
    final e = FerryEnvironment();
    e.sync(DateTime.utc(2026, 3, 29, 6), null,
        (latitude: 24.8, longitude: 92.8), 0);
    expect(e.frame().length, 40);
    final before = e.frame();
    e.step(.16);
    expect(e.frame(), before);
    final raw = fixture['frame'] as List;
    for (var i = 0; i < 40; i++) {
      expect(before[i], closeTo((raw[i] as num).toDouble(), 1e-6),
          reason: 'uniform $i');
    }
    e.sync(DateTime.utc(2026, 3, 29, 6), null, null, 1);
    e.step(5);
    expect(e.t, lessThanOrEqualTo(.16));
    expect(e.drift, isNot(0));
  });
  test(
      'weather targets blend continuously and Off freezes the authored wet state',
      () {
    final e = FerryEnvironment();
    final now = DateTime.utc(2026, 3, 29, 6);
    e.sync(now, null, null, 1);
    final old = e.cues[1];
    final storm = WeatherData.fromWmoCode(
        temperature: 16,
        code: 95,
        cityName: 'Fixture',
        cloudCover: 98,
        windSpeed: 35);
    e.sync(now, storm, null, 1);
    expect(e.cues[1], old);
    e.step(.05);
    expect(e.cues[1], greaterThan(old));
    expect(e.cues[1], lessThan(1));
    expect(e.wet, greaterThan(0));
    e.sync(now, storm, null, 0);
    expect(e.cues[1], 1);
    expect(e.wet, 1);
    final frozen = e.frame();
    e.step(.1);
    expect(e.frame(), frozen);
    final snow =
        WeatherData.fromWmoCode(temperature: -2, code: 73, cityName: 'Fixture');
    e.sync(now, snow, null, 0);
    expect(e.cues[7], greaterThan(0));
    e.sync(now, null, null, 1);
    expect(e.cues[7], 0);
  });
  testWidgets(
      'exact bundled runtime shader actually draws at 320 and 390 dp, changing with time/weather',
      (tester) async {
    final art = await tester.runAsync(() => FerryArtwork.load(compact: false));
    expect(art, isNotNull);
    final a = art!;
    addTearDown(a.dispose);
    final shader = a.program.fragmentShader();
    for (var i = 0; i < a.images.length; i++)
      shader.setImageSampler(i, a.images[i]);
    addTearDown(shader.dispose);
    final c = FerryController(clock: () => DateTime.utc(2026, 3, 29, 6));
    addTearDown(c.dispose);
    final key = GlobalKey();
    Future<List<int>> draw(double width, DateTime at, WeatherData? weather,
        {required String label}) async {
      c.environment.sync(at, weather, (latitude: 24.8, longitude: 92.8), 0);
      c.frame = c.environment.frame();
      // A simulated frame is delivered to the repaint listener, as in real playback.
      // ignore: invalid_use_of_protected_member
      c.notifyListeners();
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Center(
                  child: RepaintBoundary(
                      key: key,
                      child: SizedBox(
                          width: width,
                          height: width / 1.6,
                          child: CustomPaint(
                              painter: FerryShaderPainter(c, shader))))))));
      await tester.pump();
      final bytes = await tester.runAsync(() async {
        final r =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final image = await r.toImage(pixelRatio: 1);
        final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        const dir = String.fromEnvironment('FIRST_FERRY_VISUAL_DIR');
        if (dir.isNotEmpty) {
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('$dir/$label.png')
              .writeAsBytes(data!.buffer.asUint8List());
        }
        image.dispose();
        return rgba!.buffer.asUint8List();
      });
      expect(tester.takeException(), isNull);
      final data = bytes!;
      expect(data.where((v) => v > 20 && v < 240).length,
          greaterThan(data.length ~/ 15));
      return data;
    }

    for (final w in [320.0, 390.0]) {
      final dawn = await draw(w, DateTime.utc(2026, 3, 29, 0), null,
          label: '${w.toInt()}-dawn');
      final storm = await draw(
          w,
          DateTime.utc(2026, 3, 29, 9),
          WeatherData.fromWmoCode(
              temperature: 16,
              code: 95,
              cityName: 'Fixture',
              cloudCover: 98,
              windSpeed: 35),
          label: '${w.toInt()}-storm');
      expect(storm, isNot(equals(dawn)));
      final night = await draw(w, DateTime.utc(2026, 3, 29, 17), null,
          label: '${w.toInt()}-night');
      expect(night, isNot(equals(storm)));
    }
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
      'actual route wrapper keeps live navigation and touchable contents, source scenery is noninteractive',
      (tester) async {
    final c = FerryController();
    addTearDown(c.dispose);
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
        home: FerryScope(
            controller: c,
            homePalette: const HomeLakePalette(Color(0xff223344),
                Color(0xff223344), Color(0xff111122), Color(0xff333344)),
            child: SolsticeScreenSurface(
                home: true,
                child: Scaffold(
                    body: Center(
                        child: TextButton(
                            onPressed: () => taps++,
                            child: const Text('Live catalog control'))))))));
    await tester.pump();
    expect(find.byKey(const ValueKey('first_ferry_weather_edges')),
        findsOneWidget);
    await tester.tap(find.text('Live catalog control'));
    expect(taps, 1);
    await tester.pumpWidget(const SizedBox());
  });
}

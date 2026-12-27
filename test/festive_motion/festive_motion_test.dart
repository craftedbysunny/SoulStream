import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/festive_motion/festive_atmosphere_host.dart';
import 'package:soulstream/festive_motion/festive_music_shelves.dart';
import 'package:soulstream/festive_motion/festive_scene_config.dart';
import 'package:soulstream/festive_motion/lyric_motion_prototypes.dart';
import 'package:soulstream/festive_motion/winter_hero_scene.dart';
import 'package:soulstream/festive_motion/winter_particle_engine.dart';

void main() {
  group('FestiveSeasonState & FestivePalette', () {
    test('Christmas -> New Year -> Ordinary interpolation bounds hold', () {
      expect(FestiveSeasonState.christmasFull.christmasWeight, 1.0);
      expect(FestiveSeasonState.christmasFull.newYearWeight, 0.0);
      expect(FestiveSeasonState.newYearPeak.christmasWeight, 0.0);
      expect(FestiveSeasonState.newYearPeak.newYearWeight, 1.0);
      expect(FestiveSeasonState.ordinarySoulStream.isOrdinarySoulStream, true);

      final mid = FestiveSeasonState.lerp(
        FestiveSeasonState.christmasFull,
        FestiveSeasonState.newYearPeak,
        0.5,
      );
      expect(mid.celebrationMorph, closeTo(0.5, 1e-6));
      expect(mid.christmasWeight, closeTo(0.5, 1e-6));
      expect(mid.newYearWeight, closeTo(0.5, 1e-6));
    });

    test('Weather visual states adjust flake density, wind, and night stars',
        () {
      final sunny = FestivePalette.resolve(
        FestiveSeasonState.christmasFull
            .copyWith(weather: FestiveWeatherVisualState.warmSunnyDay),
      );
      final cloudy = FestivePalette.resolve(
        FestiveSeasonState.christmasFull
            .copyWith(weather: FestiveWeatherVisualState.cloudyColdDay),
      );
      final night = FestivePalette.resolve(
        FestiveSeasonState.christmasFull
            .copyWith(weather: FestiveWeatherVisualState.deepBlueNight),
      );

      expect(sunny.flakeDensityMultiplier,
          lessThan(cloudy.flakeDensityMultiplier));
      expect(sunny.starOpacity, 0.0);
      expect(night.starOpacity, greaterThan(0.8));
      expect(night.auroraOpacity, greaterThan(0.5));
    });
  });

  group('WinterParticleEngine', () {
    test('Deterministic initialization with independent particle frequencies',
        () {
      final a = WinterParticleEngine(seed: 42);
      final b = WinterParticleEngine(seed: 42);
      expect(a.flakes.length, b.flakes.length);
      expect(a.flakes.first.swayFrequency, b.flakes.first.swayFrequency);

      final uniqueStarFreqs = a.stars.map((s) => s.frequency).toSet();
      expect(uniqueStarFreqs.length, greaterThan(a.stars.length ~/ 2));

      a.dispose();
      b.dispose();
    });

    test('Quality tier scales active particle budget for lower-end Android',
        () {
      final engine = WinterParticleEngine(
        initialState: FestiveSeasonState.christmasFull
            .copyWith(quality: FestiveQualityTier.low),
      );
      final lowBudget = engine.activeFlakeBudget;
      engine.updateState(
        engine.state.copyWith(quality: FestiveQualityTier.medium),
      );
      final medBudget = engine.activeFlakeBudget;
      engine.updateState(
        engine.state.copyWith(quality: FestiveQualityTier.high),
      );
      final highBudget = engine.activeFlakeBudget;

      expect(lowBudget, lessThan(medBudget));
      expect(medBudget, lessThan(highBudget));
      engine.dispose();
    });
  });

  group('FestiveAtmosphereHost, SnowSettledSurface & WinterHeroScene', () {
    testWidgets(
        'Preserves touch input, semantics, and snow continuity across tabs',
        (tester) async {
      final engine = WinterParticleEngine();
      var tapped = false;
      var activeTab = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) => FestiveAtmosphereHost(
              engine: engine,
              state: FestiveSeasonState.christmasFull,
              child: Scaffold(
                body: Column(
                  children: [
                    const WinterHeroScene(height: 200),
                    SnowSettledSurface(
                      child: ElevatedButton(
                        onPressed: () => setState(() {
                          tapped = true;
                          activeTab = 1;
                        }),
                        child: Text('Tab $activeTab'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      engine.advanceBy(1.25);
      await tester.pump();
      final beforeTime = engine.elapsedSeconds;

      await tester.tap(find.text('Tab 0'));
      await tester.pump();

      expect(tapped, true);
      expect(find.text('Tab 1'), findsOneWidget);
      // Shared engine stays continuous without resetting time across tab switches.
      expect(engine.elapsedSeconds, greaterThanOrEqualTo(beforeTime));
      engine.dispose();
    });

    testWidgets(
        'Reduced motion stops ticker and renders static variant cleanly',
        (tester) async {
      final engine = WinterParticleEngine();
      await tester.pumpWidget(
        MaterialApp(
          home: FestiveAtmosphereHost(
            engine: engine,
            state:
                FestiveSeasonState.christmasFull.copyWith(reducedMotion: true),
            child: const Scaffold(body: WinterHeroScene(height: 180)),
          ),
        ),
      );
      await tester.pump();
      expect(engine.isRunning, false);
      engine.dispose();
    });

    testWidgets(
        'FestiveSpecialShelf hides in ordinarySoulStream and fires tap when visible',
        (tester) async {
      String? tappedId;
      const items = [
        FestiveShelfItem(
          id: 'c1',
          title: 'Winter Hearth',
          subtitle: 'Acoustic',
          accentStart: Colors.blueGrey,
          accentEnd: Colors.black,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FestiveSpecialShelf(
              title: 'Christmas Special',
              items: items,
              stateOverride: FestiveSeasonState.christmasFull,
              onItemTap: (item) => tappedId = item.id,
            ),
          ),
        ),
      );
      await tester.tap(find.text('Winter Hearth'));
      expect(tappedId, 'c1');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FestiveSpecialShelf(
              title: 'Christmas Special',
              items: items,
              stateOverride: FestiveSeasonState.ordinarySoulStream,
              onItemTap: (_) {},
            ),
          ),
        ),
      );
      expect(find.text('Winter Hearth'), findsNothing);
    });
  });

  group('Lyric Motion Prototypes (Kinetic & Cinematic Flow)', () {
    const wordLines = [
      TimedLyricLine(
        text: 'Snow falls softly',
        start: Duration.zero,
        end: Duration(seconds: 2),
        words: [
          TimedLyricWord(
              text: 'Snow',
              start: Duration.zero,
              end: Duration(milliseconds: 600)),
          TimedLyricWord(
              text: 'falls',
              start: Duration(milliseconds: 600),
              end: Duration(milliseconds: 1200)),
          TimedLyricWord(
              text: 'softly',
              start: Duration(milliseconds: 1200),
              end: Duration(seconds: 2)),
        ],
      ),
      TimedLyricLine(
        text: 'Golden lights shine',
        start: Duration(seconds: 2),
        end: Duration(seconds: 4),
        words: [
          TimedLyricWord(
              text: 'Golden',
              start: Duration(seconds: 2),
              end: Duration(milliseconds: 2700)),
          TimedLyricWord(
              text: 'lights',
              start: Duration(milliseconds: 2700),
              end: Duration(milliseconds: 3300)),
          TimedLyricWord(
              text: 'shine',
              start: Duration(milliseconds: 3300),
              end: Duration(seconds: 4)),
        ],
      ),
    ];

    const lineOnly = [
      TimedLyricLine(
          text: 'First line only',
          start: Duration.zero,
          end: Duration(seconds: 2)),
      TimedLyricLine(
          text: 'Second line only',
          start: Duration(seconds: 2),
          end: Duration(seconds: 4)),
    ];

    testWidgets(
        'KineticLyricsView handles word timing, seek/replay, line-only, and reduced motion',
        (tester) async {
      // Forward to line 2
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: KineticLyricsView(
              lines: wordLines,
              position: Duration(milliseconds: 2800),
            ),
          ),
        ),
      );
      expect(find.text('Golden'), findsOneWidget);
      expect(find.text('lights'), findsOneWidget);

      // Seek backward / replay to line 1
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: KineticLyricsView(
              lines: wordLines,
              position: Duration(milliseconds: 700),
            ),
          ),
        ),
      );
      expect(find.text('Snow'), findsOneWidget);
      expect(find.text('falls'), findsOneWidget);

      // Line-only fallback + reduced motion
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: KineticLyricsView(
              lines: lineOnly,
              position: Duration(milliseconds: 2500),
              reducedMotion: true,
            ),
          ),
        ),
      );
      expect(find.text('Second line only'), findsOneWidget);
    });

    testWidgets(
        'CinematicFlowLyricsView handles word timing, seek, line-only, and reduced motion',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CinematicFlowLyricsView(
              lines: wordLines,
              position: Duration(milliseconds: 800),
            ),
          ),
        ),
      );
      expect(find.text('Snow'), findsOneWidget);
      expect(find.text('Golden lights shine'), findsOneWidget);

      // Line-only fallback with reduced motion
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CinematicFlowLyricsView(
              lines: lineOnly,
              position: Duration(milliseconds: 2600),
              reducedMotion: true,
            ),
          ),
        ),
      );
      expect(find.text('Second line only'), findsOneWidget);
    });
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/festive_motion/lyric_motion_prototypes.dart';
import 'package:soulstream/services/lyrics_service.dart';
import 'package:soulstream/widgets/solstice_lyrics_view.dart';

Duration at(int milliseconds) => Duration(milliseconds: milliseconds);

void main() {
  final source = [
    LyricLine(
      timestamp: at(1000),
      text: 'Bright stars',
      words: [
        LyricWord(timestamp: at(1000), text: 'Bright '),
        LyricWord(timestamp: at(1600), text: 'stars'),
      ],
    ),
    LyricLine(timestamp: at(2500), text: ''),
    LyricLine(
      timestamp: at(5000),
      text: 'مرحبا بالعالم',
      words: [
        LyricWord(timestamp: at(5000), text: 'مرحبا '),
        LyricWord(timestamp: at(5500), text: 'بالعالم'),
      ],
    ),
    LyricLine(
      timestamp: at(7000),
      text: 'Soft light',
      words: [
        LyricWord(timestamp: at(7000), text: 'So'),
        LyricWord(timestamp: at(7300), text: 'ft '),
        LyricWord(timestamp: at(7600), text: 'light'),
      ],
    ),
    LyricLine(timestamp: at(9000), text: List.filled(30, 'snow').join(' ')),
  ];
  final timeline = SolsticeLyricsTimeline.fromLines(source, hinglish: false);

  test('exact word timestamps and known boundaries; no fabricated markers', () {
    expect(timeline.lines.length, 4);
    expect(timeline.lines.first.words.map((word) => word.start), [
      at(1000),
      at(1600),
    ]);
    expect(timeline.lines.first.words.map((word) => word.end), [
      at(1600),
      at(2500),
    ]);
    expect(timeline.lines[1].words, isEmpty, reason: 'keep RTL shaped');
    expect(timeline.lines[2].words, isEmpty, reason: 'do not split syllables');
    expect(timeline.lines.last.end, isNull);
    expect(timeline.activeIndex(at(999)), -1);
    expect(timeline.activeSource(at(1000)), same(source.first));
    expect(timeline.activeIndex(at(2500)), -1);
    expect(timeline.activeIndex(at(4999)), -1);
    expect(timeline.activeSource(at(5000)), same(source[2]));
  });

  test('LRC silent marker survives parse and normalization', () {
    final result = LyricsService.normalizeTimedResult(LyricsResult(
      syncedLines: LyricsService.parseLrc(
          '[00:01]Bright stars\n[00:02.500]\n[00:05]Soft light'),
      isSynced: true,
    ));
    expect(result.syncedLines.length, 2);
    expect(result.syncedLines.first.endTimestamp, at(2500));
    final parsed =
        SolsticeLyricsTimeline.fromLines(result.syncedLines, hinglish: false);
    expect(parsed.activeIndex(at(3000)), -1);
    expect(parsed.activeIndex(at(5000)), 1);
  });

  for (final kinetic in [true, false]) {
    testWidgets(
        'compact high-DPI frame cadence and real cue barrier kinetic=$kinetic',
        (tester) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(960, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      Future<void> show(int ms,
          {bool playing = true, bool reduced = false}) async {
        await tester.pumpWidget(MaterialApp(
            home: Scaffold(
                body: SolsticeLyricsView(
          timeline: timeline,
          position: at(ms),
          kinetic: kinetic,
          reducedMotion: reduced,
          fontScale: 1.3,
          onSeek: (_) {},
          playing: playing,
          meaning: 'Synthetic meaning',
        ))));
      }

      Duration visual() => kinetic
          ? tester
              .widget<KineticLyricsView>(find.byType(KineticLyricsView))
              .position
          : tester
              .widget<CinematicFlowLyricsView>(
                  find.byType(CinematicFlowLyricsView))
              .position;
      await show(1500);
      expect(visual(), at(1500));
      await tester.pump(const Duration(milliseconds: 16));
      final first = visual();
      await tester.pump(const Duration(milliseconds: 16));
      final second = visual();
      await tester.pump(const Duration(milliseconds: 16));
      final third = visual();
      expect(second, greaterThan(first));
      expect(third, greaterThan(second));
      await tester.pump(const Duration(milliseconds: 200));
      expect(visual(), lessThan(at(1600)),
          reason: 'never cross provider word boundary');
      await show(1600);
      expect(visual(), at(1600));
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      expect(visual(), greaterThan(at(1600)));
      await show(1150);
      expect(visual(), at(1150), reason: 'seek backward snaps');
      await show(1150, playing: false);
      await tester.pump(const Duration(milliseconds: 100));
      expect(visual(), at(1150));
      await show(1700, reduced: true);
      await tester.pump(const Duration(milliseconds: 100));
      expect(visual(), at(1700), reason: 'reduced motion uses actual clock');
      await show(5001, playing: false);
      final stage =
          tester.getRect(find.byKey(const ValueKey('solstice_lyrics_stage')));
      final active = tester.getRect(find.text('مرحبا بالعالم'));
      expect(stage.inflate(2).contains(active.topLeft), isTrue);
      expect(stage.inflate(2).contains(active.bottomRight), isTrue);
      // The Flow incoming active band used to run below the viewport on
      // a contiguous line transition. Validate that exact entry as well.
      await show(7480, playing: false);
      final incoming =
          tester.getRect(find.text('Soft light', findRichText: true));
      expect(stage.inflate(2).contains(incoming.topLeft), isTrue);
      expect(stage.inflate(2).contains(incoming.bottomRight), isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  for (final kinetic in [true, false]) {
    testWidgets(
      'exact prototype stage kinetic=$kinetic: seek, gaps, size, translation and reduced motion',
      (tester) async {
        final seeks = <Duration>[];
        Future<void> show(
          int milliseconds, {
          double scale = 1,
          bool still = true,
          String? meaning,
        }) async {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 300,
                    height: 270,
                    child: SolsticeLyricsView(
                      timeline: timeline,
                      position: at(milliseconds),
                      kinetic: kinetic,
                      reducedMotion: still,
                      fontScale: scale,
                      meaning: meaning,
                      onSeek: seeks.add,
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        await show(999);
        expect(find.text('Bright stars', findRichText: true), findsOneWidget);
        expect(
            find.byKey(const ValueKey('instrumental_lyric_cue')), findsNothing);
        await show(1800, meaning: 'Synthetic meaning');
        final renderer = kinetic
            ? find.byType(KineticLyricsView)
            : find.byType(CinematicFlowLyricsView);
        expect(renderer, findsOneWidget);
        expect(find.text('Bright stars', findRichText: true), findsOneWidget);
        expect(find.text('Synthetic meaning'), findsOneWidget);
        final label = find.text('Bright stars', findRichText: true);
        double font() {
          final text = tester.widget<RichText>(label);
          return text.text.style!.fontSize!;
        }

        final size = font();
        await show(1800, scale: 1.3);
        expect(
          font(),
          greaterThanOrEqualTo(size - .3),
        );
        await tester.tap(find.byKey(const ValueKey('solstice_lyrics_stage')));
        expect(seeks.last, at(1000));
        await show(3000);
        expect(find.text('Bright stars', findRichText: true), findsOneWidget);
        expect(
            find.byKey(const ValueKey('instrumental_lyric_cue')), findsNothing);
        await show(5500);
        expect(find.text('مرحبا بالعالم'), findsOneWidget);
        await show(7500);
        expect(find.text('Soft light'), findsOneWidget);
        await show(9500, scale: 1.3);
        expect(
          tester.takeException(),
          isNull,
          reason: 'small panel + long line',
        );
        await show(1800, still: false);
        expect(find.text('Bright stars', findRichText: true), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

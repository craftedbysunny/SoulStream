import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/lyrics_appearance.dart';
import 'package:soulstream/services/lyrics_service.dart';
import 'package:soulstream/widgets/reference_lyrics_view.dart';
import 'package:soulstream/widgets/solstice_lyrics_view.dart';

const rows = [
  LyricLine(
      timestamp: Duration.zero,
      endTimestamp: Duration(milliseconds: 900),
      text: 'A quiet dawn'),
  LyricLine(
      timestamp: Duration(seconds: 1),
      endTimestamp: Duration(seconds: 2),
      text:
          'A very long original line continues across the garden as evening shadows drift past the distant hills and the sky glows gently'),
  LyricLine(
      timestamp: Duration(milliseconds: 2501),
      endTimestamp: Duration(seconds: 5),
      text: 'Next actual line waits'),
  LyricLine(
      timestamp: Duration(seconds: 6),
      endTimestamp: Duration(seconds: 7),
      text: 'Beyond the horizon'),
];
const result = LyricsResult(
    match: LyricsMatch.recording,
    provider: LyricsProvider.betterLyrics,
    isSynced: true,
    syncedLines: rows);
const duration = Duration(seconds: 8);
final timeline = SolsticeLyricsTimeline.fromLines(rows, hinglish: false);
const caption =
    'This is the separate English meaning. It is deliberately long so that the caption retains a readable independently scrollable area without changing original lyric text or pushing the next row off screen.';
void main() {
  for (final width in [320.0, 390.0]) {
    testWidgets(
        'Kinetic keeps stable keyed rows through 501ms gap, pause, seek and end at $width',
        (tester) async {
      final stage = GlobalKey();
      Finder row(int i) => find.byKey(ValueKey(('kinetic_context_row', i)));
      final cue = find.byKey(const ValueKey('instrumental_lyric_cue'));
      Future<void> show(int ms,
          {bool playing = true,
          bool ended = false,
          bool meaning = true}) async {
        final p = Duration(milliseconds: ms);
        await tester.pumpWidget(MaterialApp(
            home: Scaffold(
                body: Center(
                    child: SizedBox(
                        key: stage,
                        width: width,
                        height: 315,
                        child: SolsticeLyricsView(
                            timeline: timeline,
                            position: p,
                            kinetic: true,
                            reducedMotion: false,
                            fontScale: 1,
                            onSeek: (_) {},
                            playing: playing,
                            trackEnded: ended,
                            meaning: meaning ? caption : null,
                            showMeaning: meaning,
                            verifiedInstrumentalCue: result.displayGapCueAt(p,
                                trackDuration: duration)))))));
        expect(tester.takeException(), isNull);
      }

      await show(1600);
      await tester.pump(const Duration(milliseconds: 200));
      await show(1800);
      await tester.pump(const Duration(milliseconds: 200));
      await show(1990);
      await tester.pump(const Duration(milliseconds: 200));
      expect(row(0), findsOneWidget);
      expect(row(1), findsOneWidget);
      expect(row(2), findsOneWidget);
      expect(find.text(caption), findsOneWidget);
      final nextElement = tester.element(row(2));
      final nextRect = tester.getRect(row(2));
      final currentElement = tester.element(row(1));
      final viewport = tester.getRect(find.byKey(stage));
      await show(2000);
      await tester.pump(const Duration(milliseconds: 100));
      expect(cue, findsOneWidget);
      expect(row(1), findsOneWidget);
      expect(row(2), findsOneWidget);
      expect(tester.element(row(1)), same(currentElement));
      expect(tester.element(row(2)), same(nextElement));
      expect(tester.getRect(row(2)), nextRect);
      await show(2200);
      await tester.pump(const Duration(milliseconds: 240));
      expect(tester.getRect(row(2)), nextRect);
      expect(tester.getRect(row(1)).bottom, lessThan(tester.getRect(cue).top));
      expect(
          tester.getRect(row(2)).top, greaterThan(tester.getRect(cue).bottom));
      expect(find.text(caption), findsNothing);
      expect(tester.getRect(find.byKey(stage)), viewport);
      await show(2500);
      expect(cue, findsOneWidget);
      await show(2501);
      await tester.pump(const Duration(milliseconds: 250));
      expect(cue, findsNothing);
      expect(row(1), findsOneWidget);
      expect(row(2), findsOneWidget);
      expect(row(3), findsOneWidget);
      expect(tester.element(row(2)), same(nextElement));
      expect(tester.getRect(find.byKey(stage)), viewport);
      expect(find.text(caption), findsOneWidget);
      await show(2100, playing: false);
      await tester.pump(const Duration(milliseconds: 250));
      expect(cue, findsOneWidget);
      final fade =
          find.descendant(of: cue, matching: find.byType(AnimatedOpacity));
      expect(tester.widget<AnimatedOpacity>(fade).opacity, 0);
      await show(1000);
      await tester.pump(const Duration(milliseconds: 250));
      expect(cue, findsNothing);
      expect(row(1), findsOneWidget);
      expect(tester.getRect(find.byKey(stage)), viewport);
      await show(7000, playing: false, ended: true);
      await tester.pump(const Duration(milliseconds: 250));
      expect(cue, findsNothing);
      expect(row(3), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }
  for (final style in [
    LyricsStyle.classic,
    LyricsStyle.bitChord,
    LyricsStyle.karaoke,
    LyricsStyle.underline,
    LyricsStyle.rollingFocus
  ]) {
    testWidgets('gap dots follow lyric alignment ${style.name}',
        (tester) async {
      final stage = GlobalKey();
      final cue = find.byKey(const ValueKey('instrumental_lyric_cue'));
      Future<void> show(int ms) async {
        final p = Duration(milliseconds: ms);
        await tester.pumpWidget(MaterialApp(
            home: Scaffold(
                body: Center(
                    child: SizedBox(
                        key: stage,
                        width: 320,
                        height: 315,
                        child: ReferenceLyricsView(
                            timeline: timeline,
                            position: p,
                            style: style,
                            reducedMotion: true,
                            playing: true,
                            onSeek: (_) {},
                            verifiedInstrumentalCue: result.displayGapCueAt(p,
                                trackDuration: duration)))))));
        await tester.pump(const Duration(milliseconds: 20));
      }

      await show(1900);
      await show(2000);
      await show(2200);
      expect(cue, findsOneWidget);
      final viewport = tester.getRect(find.byKey(stage));
      final dots = tester.getRect(cue);
      if (style == LyricsStyle.karaoke) {
        expect(dots.center.dx, closeTo(viewport.center.dx, 1));
      } else {
        expect(dots.left, closeTo(viewport.left + 16, 1));
      }
      await tester.pumpWidget(const SizedBox());
    });
  }
}

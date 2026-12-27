import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/festive_motion/lyric_motion_prototypes.dart';
import 'package:soulstream/services/artwork_palette.dart';
import 'package:soulstream/services/lyrics_service.dart';
import 'package:soulstream/widgets/solstice_lyrics_view.dart';

void main() {
  test('Solstice uses a soft song-derived pastel with readable contrast', () {
    final palettes = [
      Colors.red,
      Colors.blue,
      Colors.green,
      Colors.orange,
      Colors.purple,
      Colors.cyan,
      Colors.grey,
      Colors.black,
      Colors.white,
    ];
    expect(trackProgressAccent(Colors.grey), const Color(0xffff5e7e));
    for (final primary in palettes) {
      final progress = trackProgressAccent(primary);
      for (final embedded in [true, false]) {
        final bg = solsticeLyricBackdrop(
            ArtworkColors(primary: primary, secondary: const Color(0xff3f3649)),
            embedded: embedded);
        final color = readableTrackLyricAccent(progress, bg);
        expect(lyricColorContrast(color, bg), greaterThanOrEqualTo(4.5));
        final source = HSLColor.fromColor(progress);
        final pastel = HSLColor.fromAHSL(
                1, source.hue, (source.saturation * .60).clamp(0.0, .48), .90)
            .toColor();
        if (lyricColorContrast(pastel, bg) >= 4.5) expect(color, pastel);
        // The deliberate pastel keeps the song hue rather than becoming an unrelated color.
        if (HSLColor.fromColor(color).saturation > .08) {
          final difference =
              (HSLColor.fromColor(color).hue - HSLColor.fromColor(progress).hue)
                  .abs();
          expect(difference < 4 || difference > 356, isTrue);
        }
      }
    }
  });

  for (final kinetic in [true, false]) {
    testWidgets(
        'Track palette transition is paint only, reduced motion instant, kinetic=$kinetic',
        (tester) async {
      const background = Color(0xff292429);
      final timeline = SolsticeLyricsTimeline.fromLines(const [
        LyricLine(timestamp: Duration.zero, text: 'Quiet river'),
        LyricLine(timestamp: Duration(seconds: 2), text: 'Morning light'),
      ], hinglish: false);
      final red = trackProgressAccent(Colors.red);
      final green = trackProgressAccent(Colors.green);
      final blue = trackProgressAccent(Colors.blue);
      Future<void> show(Color accent,
          {bool still = false, bool playing = true}) async {
        await tester.pumpWidget(MaterialApp(
            home: Scaffold(
                body: Center(
                    child: SizedBox(
                        width: 340,
                        height: 290,
                        child: SolsticeLyricsView(
                            timeline: timeline,
                            position: const Duration(milliseconds: 900),
                            kinetic: kinetic,
                            reducedMotion: still,
                            fontScale: 1,
                            progressAccent: accent,
                            lyricBackdrop: background,
                            onSeek: (_) {},
                            playing: playing))))));
      }

      Color paint() => kinetic
          ? tester
              .widget<KineticLyricsView>(find.byType(KineticLyricsView))
              .accentColor
          : tester
              .widget<CinematicFlowLyricsView>(
                  find.byType(CinematicFlowLyricsView))
              .sweepColor;
      Duration position() => kinetic
          ? tester
              .widget<KineticLyricsView>(find.byType(KineticLyricsView))
              .position
          : tester
              .widget<CinematicFlowLyricsView>(
                  find.byType(CinematicFlowLyricsView))
              .position;
      await show(red);
      expect(paint(), readableTrackLyricAccent(red, background));
      await tester.pump(const Duration(milliseconds: 48));
      final playbackBefore = position();
      final stage =
          tester.getRect(find.byKey(const ValueKey('solstice_lyrics_stage')));
      await show(green);
      expect(position(), greaterThanOrEqualTo(playbackBefore));
      expect(paint(), readableTrackLyricAccent(red, background));
      await tester.pump(const Duration(milliseconds: 160));
      expect(paint(), isNot(readableTrackLyricAccent(red, background)));
      expect(paint(), isNot(readableTrackLyricAccent(green, background)));
      expect(
          lyricColorContrast(paint(), background), greaterThanOrEqualTo(4.5));
      await tester.pump(const Duration(milliseconds: 200));
      expect(paint(), readableTrackLyricAccent(green, background));
      expect(
          tester.getRect(find.byKey(const ValueKey('solstice_lyrics_stage'))),
          stage);
      await show(blue, still: true);
      await tester.pump();
      expect(paint(), readableTrackLyricAccent(blue, background));
      expect(position(), const Duration(milliseconds: 900));
      expect(tester.takeException(), isNull);
    });
  }
}

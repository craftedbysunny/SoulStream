import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/lyrics_appearance.dart';
import 'package:soulstream/services/lyrics_service.dart';
import 'package:soulstream/widgets/reference_lyrics_view.dart';
import 'package:soulstream/widgets/solstice_lyrics_view.dart';
import 'package:soulstream/widgets/player_status_text.dart';

void main() {
  const rows = [
    LyricLine(
        timestamp: Duration(milliseconds: 10500),
        endTimestamp: Duration(seconds: 13),
        text: 'The morning light returns'),
    LyricLine(timestamp: Duration(seconds: 14), text: 'A quiet garden waits')
  ];
  const result = LyricsResult(
      match: LyricsMatch.recording,
      provider: LyricsProvider.lrcRed,
      syncedLines: rows,
      isSynced: true);
  final timeline = SolsticeLyricsTimeline.fromLines(rows, hinglish: false);
  for (final style in LyricsStyle.available) {
    testWidgets(
        '10.5s actual first timed onset: visible intro dots through all seven styles ${style.name}',
        (tester) async {
      final stage = GlobalKey();
      final roboto = File(
          '../flutter-sdk/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf');
      final hasRoboto = roboto.existsSync();
      await tester.runAsync(() async {
        if (hasRoboto) {
          final loader = FontLoader('PreviewRoboto');
          for (final f in [
            roboto,
            File(
                '../flutter-sdk/bin/cache/artifacts/material_fonts/Roboto-Bold.ttf')
          ]) {
            loader.addFont(
                Future.value(ByteData.sublistView(await f.readAsBytes())));
          }
          await loader.load();
        }
      });
      Future<void> show(int ms,
          {bool playing = true, bool reduced = false}) async {
        final p = Duration(milliseconds: ms);
        final cue = result.displayIntroCueAt(p,
                trackDuration: const Duration(seconds: 20)) ||
            result.displayGapCueAt(p,
                trackDuration: const Duration(seconds: 20));
        final child = ReferenceLyricsView.supports(style)
            ? ReferenceLyricsView(
                timeline: timeline,
                position: p,
                style: style,
                reducedMotion: reduced,
                playing: playing,
                onSeek: (_) {},
                verifiedInstrumentalCue: cue)
            : SolsticeLyricsView(
                timeline: timeline,
                position: p,
                kinetic: style == LyricsStyle.solsticeKinetic,
                reducedMotion: reduced,
                fontScale: 1,
                onSeek: (_) {},
                playing: playing,
                verifiedInstrumentalCue: cue);
        await tester.pumpWidget(MaterialApp(
            theme: ThemeData(fontFamily: hasRoboto ? 'PreviewRoboto' : null),
            home: Scaffold(
                body: Center(
                    child: SizedBox(
                        key: stage, width: 320, height: 315, child: child)))));
      }

      Finder cue() => find.byKey(const ValueKey('instrumental_lyric_cue'));
      double opacity() => tester
          .widget<AnimatedOpacity>(find.descendant(
              of: cue(), matching: find.byType(AnimatedOpacity)))
          .opacity;
      await show(0);
      expect(cue(), findsOneWidget);
      expect(opacity(), 0);
      final geometry = tester.getRect(find.byKey(stage));
      for (int ms = 200; ms <= 10400; ms += 200) {
        await tester.pump(const Duration(milliseconds: 200));
        await show(ms);
        expect(cue(), findsOneWidget, reason: 'actual intro at $ms ms');
        expect(opacity(), 1,
            reason: 'already advancing intro visible at $ms ms');
        expect(find.text('The morning light returns', findRichText: true),
            findsWidgets);
        expect(tester.getRect(find.byKey(stage)), geometry);
        expect(tester.takeException(), isNull);
      }
      await show(10500);
      await tester.pump(const Duration(milliseconds: 250));
      expect(cue(), findsNothing);
      final first = find.text('The morning light returns', findRichText: true);
      expect(first, findsOneWidget);
      expect(tester.getRect(first).overlaps(geometry), true,
          reason: 'first real lyric remains in the stage as the intro ends');
      await tester.pump(const Duration(milliseconds: 180));
      expect(tester.getRect(first).overlaps(geometry), true);
      // Seek backwards: no playback movement claimed by the discontinuity.
      await show(4000);
      await tester.pump(const Duration(milliseconds: 200));
      expect(cue(), findsOneWidget);
      expect(opacity(), 0);
      await show(4200);
      expect(opacity(), 1);
      await show(4200, playing: false);
      expect(opacity(), 0);
      await show(4200, playing: true, reduced: true);
      expect(opacity(), 0);
      await show(4400, playing: true, reduced: true);
      expect(opacity(), 1);
      final cueWidget = tester
          .widget<InstrumentalLyricCue>(find.byType(InstrumentalLyricCue));
      expect(cueWidget.reducedMotion, true);
      await tester.pumpWidget(const SizedBox());
    });
  }
}

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/lyrics_appearance.dart';
import 'package:soulstream/services/lyrics_service.dart';
import 'package:soulstream/widgets/reference_lyrics_view.dart';
import 'package:soulstream/widgets/solstice_lyrics_view.dart';
import 'package:soulstream/widgets/player_status_text.dart';

void main() {
  const duration = Duration(seconds: 15);
  const rows = [
    LyricLine(
        timestamp: Duration.zero,
        endTimestamp: Duration(seconds: 2),
        text: 'Morning breeze fills the garden',
        words: [
          LyricWord(
              timestamp: Duration.zero,
              endTimestamp: Duration(milliseconds: 1100),
              text: 'Morning breeze '),
          LyricWord(
              timestamp: Duration(milliseconds: 1100),
              endTimestamp: Duration(seconds: 2),
              text: 'fills the garden')
        ]),
    LyricLine(
        timestamp: Duration(seconds: 2),
        endTimestamp: Duration(milliseconds: 3400),
        text: 'A quiet river carries the moon',
        words: [
          LyricWord(
              timestamp: Duration(seconds: 2),
              endTimestamp: Duration(milliseconds: 2800),
              text: 'A quiet river '),
          LyricWord(
              timestamp: Duration(milliseconds: 2800),
              endTimestamp: Duration(milliseconds: 3400),
              text: 'carries the moon')
        ]),
    // Line-only with no supplied end: the last second of the genuinely
    // long onset interval is explicitly an estimated visual transition.
    LyricLine(
        timestamp: Duration(seconds: 4), text: 'A lantern wakes in the breeze'),
    LyricLine(
        timestamp: Duration(seconds: 12),
        endTimestamp: Duration(seconds: 14),
        text: 'Clouds drift above the water')
  ];
  const result = LyricsResult(
      match: LyricsMatch.recording,
      provider: LyricsProvider.betterLyrics,
      isSynced: true,
      syncedLines: rows);
  final timeline = SolsticeLyricsTimeline.fromLines(rows, hinglish: false);
  const directory = String.fromEnvironment('SOULSTREAM_PREVIEW12_VISUAL');
  for (final style in LyricsStyle.available) {
    testWidgets(
        'Continuous 200ms sample cadence and short actual/estimated interline cue: ${style.name}',
        (tester) async {
      final roboto = File(
          '../flutter-sdk/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf');
      final hasRoboto = roboto.existsSync();
      await tester.runAsync(() async {
        if (hasRoboto) {
          final loader = FontLoader('PreviewRoboto');
          for (final file in [
            roboto,
            File(
                '../flutter-sdk/bin/cache/artifacts/material_fonts/Roboto-Bold.ttf')
          ]) {
            loader.addFont(
                Future.value(ByteData.sublistView(await file.readAsBytes())));
          }
          await loader.load();
        }
        for (final entry in {
          'LyricSerif': 'CormorantGaramond_700Bold_Italic.ttf',
          'Pulse': 'BarlowCondensed_700Bold.ttf'
        }.entries) {
          final loader = FontLoader(entry.key);
          loader.addFont(Future.value(ByteData.sublistView(
              await File('assets/solstice_fonts/${entry.value}')
                  .readAsBytes())));
          await loader.load();
        }
      });
      final stage = GlobalKey();
      const backdrop = Color(0xff282538), accent = Color(0xffb52a61);
      Future<void> show(int ms, {bool playing = true}) async {
        final position = Duration(milliseconds: ms);
        final estimated =
            result.estimatedDisplayGapCueAt(position, trackDuration: duration);
        final cue = estimated ||
            result.displayGapCueAt(position, trackDuration: duration);
        final view = ReferenceLyricsView.supports(style)
            ? ReferenceLyricsView(
                timeline: timeline,
                position: position,
                style: style,
                reducedMotion: false,
                playing: playing,
                onSeek: (_) {},
                accent: accent,
                verifiedInstrumentalCue: cue,
                estimatedCue: estimated,
                lyricBackdrop: backdrop)
            : SolsticeLyricsView(
                timeline: timeline,
                position: position,
                kinetic: style == LyricsStyle.solsticeKinetic,
                reducedMotion: false,
                fontScale: 1,
                onSeek: (_) {},
                playing: playing,
                progressAccent: accent,
                verifiedInstrumentalCue: cue,
                estimatedCue: estimated,
                lyricBackdrop: backdrop);
        await tester.pumpWidget(MaterialApp(
            theme: ThemeData(fontFamily: hasRoboto ? 'PreviewRoboto' : null),
            home: Scaffold(
                body: Center(
                    child: RepaintBoundary(
                        key: stage,
                        child: ColoredBox(
                            color: backdrop,
                            child: SizedBox(
                                width: 340, height: 315, child: view)))))));
      }

      Future<void> capture(String name) async {
        if (directory.isEmpty) return;
        await tester.runAsync(() async {
          final image = await (stage.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage(pixelRatio: 1.5);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('$directory/${style.name}-$name.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      Finder cue() => find.byKey(const ValueKey('instrumental_lyric_cue'));
      double opacity() => tester
          .widget<AnimatedOpacity>(find.descendant(
              of: cue(), matching: find.byType(AnimatedOpacity)))
          .opacity;
      Rect? expected;
      for (int ms = 1400; ms <= 4000; ms += 200) {
        await show(ms);
        expected ??= tester.getRect(find.byKey(stage));
        expect(tester.getRect(find.byKey(stage)), expected);
        if (ms == 3400) {
          expect(cue(), findsOneWidget);
          expect(opacity(), 1,
              reason:
                  'known short gap starts visible on already advancing clock');
        }
        if (ms == 3600) {
          expect(cue(), findsOneWidget);
          expect(opacity(), 1);
          expect(
              find.text('A quiet river carries the moon', findRichText: true),
              findsWidgets);
          expect(find.text('A lantern wakes in the breeze', findRichText: true),
              findsWidgets);
        }
        for (int frame = 0; frame < 12; frame++) {
          await tester.pump(const Duration(microseconds: 16667));
          expect(tester.takeException(), isNull);
          if (ms == 1800 && frame == 10) await capture('pre-line');
          if (ms == 2000 && [0, 5, 11].contains(frame))
            await capture('arrival-$frame');
          if (ms == 3400 && frame == 6) await capture('gap-start');
          if (ms == 3600 && frame == 6) await capture('gap-mid');
        }
      }
      // Seek snap, then continuous real position samples into the distinctly
      // labeled approximate visual timing interval. No false vocal claim.
      await show(10600);
      await tester.pump(const Duration(milliseconds: 200));
      await show(10800);
      await tester.pump(const Duration(milliseconds: 200));
      await show(11000);
      await tester.pump(const Duration(milliseconds: 200));
      expect(cue(), findsOneWidget);
      expect(opacity(), 1);
      expect(
          tester
              .widget<InstrumentalLyricCue>(find.byType(InstrumentalLyricCue))
              .estimated,
          true);
      await capture('estimated');
      await show(11000, playing: false);
      await tester.pump(const Duration(milliseconds: 200));
      expect(opacity(), 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}

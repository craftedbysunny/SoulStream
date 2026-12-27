import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/artwork_palette.dart';
import 'package:soulstream/services/lyrics_service.dart';
import 'package:soulstream/widgets/solstice_lyrics_view.dart';

void main() {
  testWidgets(
      'Kinetic multiple visual phases have no black blend and true complete-line gap is visible',
      (tester) async {
    await tester.runAsync(() async {
      for (final entry in {
        'LyricSerif': 'CormorantGaramond_700Bold_Italic.ttf',
        'Pulse': 'BarlowCondensed_700Bold.ttf'
      }.entries) {
        final loader = FontLoader(entry.key);
        loader.addFont(Future.value(ByteData.sublistView(
            await File('assets/solstice_fonts/${entry.value}').readAsBytes())));
        await loader.load();
      }
    });
    const lines = [
      LyricLine(
          timestamp: Duration.zero,
          endTimestamp: Duration(seconds: 2),
          text: 'Morning light fills the garden'),
      LyricLine(
          timestamp: Duration(seconds: 2),
          endTimestamp: Duration(seconds: 4),
          text: 'A quiet river carries the moon',
          words: [
            LyricWord(
                timestamp: Duration(seconds: 2),
                endTimestamp: Duration(milliseconds: 3100),
                text: 'A quiet '),
            LyricWord(
                timestamp: Duration(milliseconds: 3100),
                endTimestamp: Duration(seconds: 4),
                text: 'river carries the moon'),
          ]),
      LyricLine(
          timestamp: Duration(seconds: 6),
          endTimestamp: Duration(seconds: 9),
          text: 'A lantern wakes in the breeze'),
    ];
    const result = LyricsResult(
        match: LyricsMatch.recording,
        provider: LyricsProvider.betterLyrics,
        isSynced: true,
        syncedLines: lines);
    final timeline = SolsticeLyricsTimeline.fromLines(lines, hinglish: false);
    final key = GlobalKey();
    const backdrop = Color(0xff282538);
    final progress = trackProgressAccent(const Color(0xffb52a61));
    Future<void> show(int ms, bool kinetic, {bool playing = false}) async {
      final position = Duration(milliseconds: ms);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Center(
                  child: RepaintBoundary(
                      key: key,
                      child: ColoredBox(
                          color: backdrop,
                          child: SizedBox(
                              width: 340,
                              height: 315,
                              child: SolsticeLyricsView(
                                  timeline: timeline,
                                  position: position,
                                  kinetic: kinetic,
                                  reducedMotion: false,
                                  fontScale: 1,
                                  onSeek: (_) {},
                                  playing: playing,
                                  progressAccent: progress,
                                  lyricBackdrop: backdrop,
                                  verifiedInstrumentalCue:
                                      result.displayGapCueAt(position,
                                          trackDuration: const Duration(
                                              seconds: 9))))))))));
      await tester.pump(const Duration(milliseconds: 500));
    }

    const directory = String.fromEnvironment('SOULSTREAM_PREVIEW10_VISUAL');
    Future<void> capture(String name, {bool noDark = false}) async {
      await tester.runAsync(() async {
        final image = await (key.currentContext!.findRenderObject()
                as RenderRepaintBoundary)
            .toImage(pixelRatio: 2);
        final pixels =
            await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (noDark) {
          var darker = 0;
          final data = pixels!.buffer.asUint8List();
          for (int i = 0; i < data.length; i += 4) {
            if (data[i] < 32 && data[i + 1] < 29 && data[i + 2] < 48) darker++;
          }
          expect(darker, 0,
              reason: '$name contains unwanted black/shadow blend');
        }
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        if (directory.isNotEmpty)
          await File('$directory/$name.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }

    for (final kinetic in [false, true]) {
      Rect? stage;
      for (final ms in [2001, 2100, 2400, 2800, 3099, 3100, 3250, 3700, 3999]) {
        await show(ms, kinetic);
        expect(
            find
                .text('A quiet river carries the moon', findRichText: true)
                .hitTestable(),
            findsOneWidget);
        stage ??= tester.getRect(find.byKey(key));
        expect(tester.getRect(find.byKey(key)), stage);
        expect(tester.takeException(), isNull);
        await capture('${kinetic ? 'kinetic' : 'flow'}-$ms', noDark: kinetic);
      }
      await show(4300, kinetic, playing: true);
      await show(4500, kinetic, playing: true);
      final cue = find.byKey(const ValueKey('instrumental_lyric_cue'));
      expect(cue, findsOneWidget);
      expect(
          tester
              .widget<AnimatedOpacity>(find.descendant(
                  of: cue, matching: find.byType(AnimatedOpacity)))
              .opacity,
          1);
      expect(find.text('A quiet river carries the moon', findRichText: true),
          findsOneWidget);
      expect(find.text('A lantern wakes in the breeze', findRichText: true),
          findsOneWidget);
      expect(tester.getRect(find.byKey(key)), stage);
      await capture('${kinetic ? 'kinetic' : 'flow'}-gap', noDark: kinetic);
      await show(4500, kinetic);
      expect(
          tester
              .widget<AnimatedOpacity>(find.descendant(
                  of: cue, matching: find.byType(AnimatedOpacity)))
              .opacity,
          0);
    }
    await tester.pumpWidget(const SizedBox());
  });
}

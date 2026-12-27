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
      'Real-font lyric color and annotated gap use the same visible context stage',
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
          timestamp: Duration(seconds: 4),
          endTimestamp: Duration(seconds: 6),
          text: '[Instrumental break]'),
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
    Future<void> show(int ms, bool kinetic) async {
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
                                  playing: true,
                                  progressAccent: progress,
                                  lyricBackdrop: backdrop,
                                  verifiedInstrumentalCue:
                                      result.verifiedInstrumentalAt(position,
                                          trackDuration: const Duration(
                                              seconds: 9))))))))));
      await tester.pump(const Duration(milliseconds: 500));
    }

    const directory = String.fromEnvironment('SOULSTREAM_PREVIEW9_VISUAL');
    Future<void> capture(String name) async {
      if (directory.isEmpty) return;
      await tester.runAsync(() async {
        final image = await (key.currentContext!.findRenderObject()
                as RenderRepaintBoundary)
            .toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('$directory/$name.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }

    for (final kinetic in [false, true]) {
      await show(2600, kinetic);
      expect(
          find
              .text('A quiet river carries the moon', findRichText: true)
              .hitTestable(),
          findsOneWidget);
      final stage = tester.getRect(find.byKey(key));
      await capture(kinetic ? 'kinetic-active' : 'flow-active');
      await show(4700, kinetic);
      await show(4900, kinetic);
      expect(
          find.byKey(const ValueKey('instrumental_lyric_cue')), findsOneWidget);
      expect(find.text('A quiet river carries the moon', findRichText: true),
          findsOneWidget);
      expect(find.text('A lantern wakes in the breeze', findRichText: true),
          findsOneWidget);
      expect(tester.getRect(find.byKey(key)), stage);
      expect(tester.takeException(), isNull);
      await capture(kinetic ? 'kinetic-gap' : 'flow-gap');
    }
    await tester.pumpWidget(const SizedBox());
  });
}

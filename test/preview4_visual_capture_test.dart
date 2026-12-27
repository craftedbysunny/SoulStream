import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/lyrics_appearance.dart';
import 'package:soulstream/services/lyrics_service.dart';
import 'package:soulstream/widgets/reference_lyrics_view.dart';
import 'package:soulstream/widgets/solstice_lyrics_view.dart';

void main() {
  const directory = String.fromEnvironment('SOULSTREAM_LYRIC_QA_EXPORT');
  testWidgets('Render each reference at a compact phone stage', (tester) async {
    tester.view.physicalSize = const Size(360, 460);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final timeline = SolsticeLyricsTimeline.fromLines(const [
      LyricLine(timestamp: Duration.zero, text: 'Morning light falls gently'),
      LyricLine(
          timestamp: Duration(seconds: 2), text: 'Along the quiet garden path'),
      LyricLine(
          timestamp: Duration(seconds: 4),
          text: 'Green leaves wake in the wind',
          words: [
            LyricWord(timestamp: Duration(seconds: 4), text: 'Green '),
            LyricWord(timestamp: Duration(milliseconds: 4300), text: 'leaves '),
            LyricWord(
                timestamp: Duration(milliseconds: 4800),
                text: 'wake in the wind'),
          ]),
      LyricLine(
          timestamp: Duration(seconds: 7),
          text: 'A lantern shines on the water'),
      LyricLine(
          timestamp: Duration(seconds: 9),
          text: 'Every color stays for a while'),
      LyricLine(
          timestamp: Duration(seconds: 12), text: 'The sky is blue and clear'),
    ], hinglish: false);
    for (final style in [
      LyricsStyle.centerScroll,
      LyricsStyle.velvetSweep,
      LyricsStyle.rollingFocus,
    ]) {
      final key = GlobalKey();
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: RepaintBoundary(
            key: key,
            child: Container(
              decoration: const BoxDecoration(
                  gradient: LinearGradient(
                colors: [Color(0xff373544), Color(0xff10121b)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              )),
              child: ReferenceLyricsView(
                timeline: timeline,
                position: const Duration(milliseconds: 4650),
                style: style,
                playing: false,
                reducedMotion: false,
                onSeek: (_) {},
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(
          find
              .text('Green leaves wake in the wind', findRichText: true)
              .hitTestable(),
          findsOneWidget);
      expect(tester.takeException(), isNull);
      if (directory.isNotEmpty) {
        await tester.runAsync(() async {
          final image = await (key.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage(pixelRatio: 1.5);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('$directory/${style.name}.png')
              .writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }
    }
  });
}

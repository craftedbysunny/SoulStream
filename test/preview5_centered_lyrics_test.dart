import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/festive_motion/lyric_motion_prototypes.dart';

void main() {
  testWidgets(
      'Centered Flow has stable anchors, full-width wrapping and smooth cue movement',
      (tester) async {
    final font = FontLoader('LyricSerif');
    await tester.runAsync(() async {
      font.addFont(Future.value(ByteData.sublistView(await File(
              'assets/solstice_fonts/CormorantGaramond_700Bold_Italic.ttf')
          .readAsBytes())));
      await font.load();
    });
    const current = 'A soft light moves across the garden';
    const incoming = 'A quiet river carries the moonlight';
    const following = 'A little bird returns to its nest';
    const lines = [
      TimedLyricLine(
          text: current, start: Duration.zero, end: Duration(seconds: 2)),
      TimedLyricLine(
          text: incoming,
          start: Duration(seconds: 2),
          end: Duration(seconds: 4)),
      TimedLyricLine(text: following, start: Duration(seconds: 4)),
    ];
    final key = GlobalKey();
    Future<void> show(int ms, double width, {bool still = false}) async {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Center(
                  child: RepaintBoundary(
                      key: key,
                      child: ColoredBox(
                          color: const Color(0xff493427),
                          child: SizedBox(
                              width: width,
                              height: 290,
                              child: CinematicFlowLyricsView(
                                  lines: lines,
                                  position: Duration(milliseconds: ms),
                                  reducedMotion: still,
                                  fitCompactStage: true))))))));
      await tester.pump();
    }

    Rect rect(String line) =>
        tester.getRect(find.text(line, findRichText: true));
    for (final width in [300.0, 340.0, 380.0]) {
      await show(1999, width);
      final old = rect(current);
      final next = rect(incoming);
      final stage = tester.getRect(find.byKey(key));
      expect(old.center.dy, closeTo(stage.center.dy, 2));
      expect(old.width, greaterThan(next.width));
      expect(old.width, greaterThan(width * .75));
      await show(2000, width);
      expect(rect(incoming).center.dy, closeTo(next.center.dy, 1),
          reason: 'no position jump on cue');
      await show(2200, width);
      expect(rect(incoming).center.dy, lessThan(next.center.dy));
      expect(rect(incoming).width, greaterThan(next.width));
      expect(rect(current).center.dy, lessThan(old.center.dy));
      expect(rect(current).width, lessThan(old.width));
      await show(2450, width);
      final active = rect(incoming);
      expect(active.center.dy, closeTo(stage.center.dy, 2));
      expect(stage.inflate(1).contains(active.topLeft), isTrue);
      expect(stage.inflate(1).contains(active.bottomRight), isTrue);
      expect(tester.takeException(), isNull);
    }
    await show(2200, 340, still: true);
    expect(rect(incoming).center.dy,
        closeTo(tester.getRect(find.byKey(key)).center.dy, 2));
    const output = String.fromEnvironment('SOULSTREAM_PREVIEW5_VISUAL');
    if (output.isNotEmpty) {
      await tester.runAsync(() async {
        final image = await (key.currentContext!.findRenderObject()
                as RenderRepaintBoundary)
            .toImage(pixelRatio: 2);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(output).writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
    }
  });
}

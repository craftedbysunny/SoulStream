import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/lyrics_display_options.dart';
import 'package:soulstream/services/lyrics_appearance.dart';
import 'package:soulstream/services/lyrics_service.dart';
import 'package:soulstream/widgets/reference_lyrics_view.dart';
import 'package:soulstream/widgets/solstice_lyrics_view.dart';
import 'package:soulstream/widgets/timed_lyric_text.dart';

Duration at(int ms) => Duration(milliseconds: ms);

void main() {
  test('legacy lyric scale retired without modifying meaning or Hinglish',
      () async {
    SharedPreferences.setMockInitialValues({
      'lyrics_text_scale_v1': 1.3,
      'lyrics_english_meaning_v1': true,
      'lyrics_hinglish_v1': true,
    });
    final options = LyricsDisplayOptions();
    await options.setEnglishMeaning(true);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('lyrics_text_scale_v1'), isFalse);
    expect(prefs.getBool('lyrics_english_meaning_v1'), isTrue);
    expect(prefs.getBool('lyrics_hinglish_v1'), isTrue);
    options.dispose();
  });

  final timeline = SolsticeLyricsTimeline.fromLines([
    LyricLine(timestamp: at(1000), text: 'Silver light'),
    LyricLine(timestamp: at(3000), text: 'Across a quiet garden', words: [
      LyricWord(timestamp: at(3000), text: 'Across '),
      LyricWord(timestamp: at(3600), text: 'a quiet garden')
    ]),
    LyricLine(timestamp: at(5000), text: ''),
    LyricLine(
        timestamp: at(7000), text: 'A small green leaf rests on the water'),
    for (int i = 0; i < 40; i++)
      LyricLine(
          timestamp: at(9000 + 1000 * i), text: 'Garden lantern number $i'),
  ], hinglish: false);

  for (final style in [
    LyricsStyle.centerScroll,
    LyricsStyle.velvetSweep,
    LyricsStyle.rollingFocus
  ]) {
    testWidgets(
        '${style.label}: stable extent, cue, seek, and compact rendering',
        (tester) async {
      tester.view.physicalSize = const Size(960, 840);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final seeks = <Duration>[];
      Future<void> show(int ms,
          {bool reduced = false, double scale = 1}) async {
        await tester.pumpWidget(MaterialApp(
            home: MediaQuery(
          data: MediaQueryData(
              textScaler: TextScaler.linear(scale), disableAnimations: reduced),
          child: Scaffold(
              body: ReferenceLyricsView(
            timeline: timeline,
            position: at(ms),
            style: style,
            playing: !reduced,
            reducedMotion: reduced,
            onSeek: seeks.add,
          )),
        )));
      }

      final list = find.byKey(const ValueKey('reference_lyrics_list'));
      final first = find.byKey(const ValueKey(('reference_lyrics_row', 0)));
      final second = find.byKey(const ValueKey(('reference_lyrics_row', 1)));
      await show(1500);
      await tester.pumpAndSettle();
      final firstHeight = tester.getSize(first).height;
      final secondHeight = tester.getSize(second).height;
      final rowTop = tester.getTopLeft(first).dy;
      for (final ms in [1550, 1700, 1830, 1950]) {
        await show(ms);
        await tester.pump(const Duration(milliseconds: 17));
        expect(tester.getTopLeft(first).dy, closeTo(rowTop, .1));
        expect(tester.getSize(first).height, firstHeight);
      }
      await show(3200);
      await tester.pump(const Duration(milliseconds: 160));
      expect(find.byType(TimedLyricText), findsOneWidget);
      expect(tester.getSize(second).height, secondHeight);
      await tester.pumpAndSettle();
      expect(tester.getSize(second).height, secondHeight);
      await tester.tap(second);
      expect(seeks.last, at(3000));
      await show(6000, reduced: true);
      await tester.pumpAndSettle();
      expect(find.byType(TimedLyricText), findsNothing);
      expect(
          find.byKey(const ValueKey('instrumental_lyric_cue')), findsNothing);
      // Seeking over offscreen rows must align the exact measured target,
      // not approximate and then jump twice.
      await show(25000, reduced: true);
      await tester.pumpAndSettle();
      expect(
          find.text('Garden lantern number 16').hitTestable(), findsOneWidget);
      await show(1000, reduced: true, scale: 1.5);
      await tester.pumpAndSettle();
      expect(find.text('Silver light').hitTestable(), findsOneWidget);
      expect(list, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}

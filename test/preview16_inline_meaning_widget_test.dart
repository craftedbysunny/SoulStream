import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/lyrics_service.dart';
import 'package:soulstream/widgets/player_status_text.dart';

void main() {
  const primary = LyricsResult(
      match: LyricsMatch.recording,
      isSynced: true,
      provider: LyricsProvider.lrcRed,
      syncedLines: [
        LyricLine(
            timestamp: Duration(seconds: 2),
            endTimestamp: Duration(seconds: 4),
            text: 'صبح کی روشنی'),
        LyricLine(
            timestamp: Duration(seconds: 5),
            endTimestamp: Duration(seconds: 7),
            text: 'باغ میں ہوا'),
        LyricLine(timestamp: Duration(seconds: 8), text: 'دریا کے کنارے'),
      ]);
  testWidgets(
      'private inline original + existing English caption: compact geometry, no stale gap or badges',
      (tester) async {
    if (!privatePrimaryLyricReview) return;
    Future<void> show(int ms, double width,
        {String? meaning,
        bool ready = true,
        LyricsResult data = primary}) async {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                      width: width,
                      child: InlineLyricPreview(
                          lyrics: data,
                          position: Duration(milliseconds: ms),
                          hinglish: false,
                          onTap: () {},
                          trackDuration: const Duration(seconds: 12),
                          showEnglishMeaning: ready,
                          englishMeaning: meaning))))));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 250));
    }

    final label = find.byKey(const ValueKey('inline_english_meaning'));
    final slot = find.byKey(const ValueKey('inline_english_meaning_slot'));
    final row = find.byKey(const ValueKey('inline_lyric_row'));
    for (final width in [320.0, 390.0]) {
      await show(2500, width, meaning: 'Morning light');
      final source =
          find.text('صبح کی روشنی', findRichText: true).hitTestable();
      expect(source, findsOneWidget);
      expect(label, findsOneWidget);
      expect(find.text('Morning light'), findsOneWidget);
      expect(tester.getRect(label).top,
          greaterThanOrEqualTo(tester.getRect(source).bottom - 1));
      expect(
          tester
              .getRect(row)
              .inflate(1)
              .contains(tester.getRect(label).bottomRight),
          true);
      final height = tester.getSize(slot).height;
      await show(5500, width,
          meaning: 'A gentle breeze moves through the quiet garden');
      expect(find.text('Morning light'), findsNothing);
      expect(find.text('A gentle breeze moves through the quiet garden'),
          findsOneWidget);
      expect(tester.getSize(slot).height, height);
      expect(
          tester
              .getRect(row)
              .inflate(1)
              .contains(tester.getRect(label).bottomRight),
          true);
      await show(4500, width, meaning: 'Stale earlier translation');
      expect(
          find.byKey(const ValueKey('instrumental_lyric_cue')), findsOneWidget);
      expect(label, findsNothing);
      expect(find.text('Stale earlier translation'), findsNothing);
      expect(tester.getSize(slot).height, height);
      expect(find.text('lrc.red'), findsNothing);
      expect(
          find.bySemanticsLabel('Powered by Google Translate'), findsNothing);
      await show(2500, width, ready: false);
      expect(slot, findsNothing);
      expect(label, findsNothing);
      expect(tester.takeException(), isNull);
    }
    const alreadyEnglish = LyricsResult(isSynced: true, syncedLines: [
      LyricLine(timestamp: Duration(seconds: 1), text: 'An ordinary morning')
    ]);
    await show(2000, 320, ready: false, data: alreadyEnglish);
    expect(slot, findsNothing);
    expect(label, findsNothing);
    expect(find.text('An ordinary morning'), findsOneWidget);
  });
}

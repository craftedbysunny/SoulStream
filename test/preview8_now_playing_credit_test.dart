import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/lyrics_service.dart';
import 'package:soulstream/widgets/lyrics_credit.dart';
import 'package:soulstream/widgets/player_status_text.dart';

const lines = [
  LyricLine(
      timestamp: Duration(seconds: 1),
      endTimestamp: Duration(seconds: 3),
      text: 'Morning light',
      words: [
        LyricWord(
            timestamp: Duration(seconds: 1),
            text: 'Morning ',
            endTimestamp: Duration(seconds: 2)),
        LyricWord(
            timestamp: Duration(seconds: 2),
            text: 'light',
            endTimestamp: Duration(seconds: 3)),
      ]),
  LyricLine(
      timestamp: Duration(seconds: 4),
      endTimestamp: Duration(seconds: 6),
      text: 'Quiet river',
      words: [
        LyricWord(
            timestamp: Duration(seconds: 4),
            text: 'Quiet ',
            endTimestamp: Duration(seconds: 5)),
        LyricWord(
            timestamp: Duration(seconds: 5),
            text: 'river',
            endTimestamp: Duration(seconds: 6)),
      ]),
  LyricLine(
      timestamp: Duration(seconds: 7),
      endTimestamp: Duration(seconds: 9),
      text: 'A little lantern',
      words: [
        LyricWord(
            timestamp: Duration(seconds: 7),
            text: 'A little ',
            endTimestamp: Duration(seconds: 8)),
        LyricWord(
            timestamp: Duration(seconds: 8),
            text: 'lantern',
            endTimestamp: Duration(seconds: 9)),
      ]),
];
LyricsResult alternate(
        {LyricsProvider source = LyricsProvider.betterLyrics,
        LyricsMatch match = LyricsMatch.recording,
        List<LyricLine> data = lines}) =>
    LyricsResult(
        provider: source, match: match, isSynced: true, syncedLines: data);
LyricsResult primary([LyricsResult? alternative]) => LyricsResult(
    provider: LyricsProvider.lrcRed,
    match: LyricsMatch.recording,
    isSynced: true,
    syncedLines: lines,
    link: Uri.https('lrc.red', '/'),
    compactAlternative: alternative);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LyricsSourcesConfig.instance.init();
  });
  test(
      'An invalid alternative never hides or replaces the primary inline lyrics',
      () {
    final verified = alternate();
    final result = primary(verified);
    expect(result.nowPlayingPreview, same(verified));
    expect(result.provider, LyricsProvider.lrcRed);
    expect(result.requiredCreditLink, Uri.https('lrc.red', '/'));
    expect(
        primary(alternate(source: LyricsProvider.portato))
            .nowPlayingPreview
            ?.provider,
        LyricsProvider.portato);
    for (final bad in [
      alternate(source: LyricsProvider.youtubeCaptions),
      alternate(source: LyricsProvider.youtubeMusic),
      alternate(source: LyricsProvider.lyricsPlus),
      alternate(source: LyricsProvider.unison),
      alternate(match: LyricsMatch.metadata),
      alternate(data: [
        const LyricLine(
            timestamp: Duration(seconds: 1), text: 'Different words'),
        ...lines.skip(1)
      ]),
      alternate(data: [
        const LyricLine(
            timestamp: Duration(milliseconds: 1300), text: 'Morning light'),
        ...lines.skip(1)
      ]),
      alternate(data: [
        const LyricLine(timestamp: Duration(seconds: 1), text: 'Morning light'),
        ...lines.skip(1)
      ]),
    ]) {
      final original = primary(bad);
      expect(original.nowPlayingPreview, same(original),
          reason: 'unsafe or weaker alternative keeps the real primary');
    }
    final noAlternative = primary();
    expect(noAlternative.nowPlayingPreview, same(noAlternative));
    final uncredited = alternate();
    expect(uncredited.nowPlayingPreview, same(uncredited));
  });

  testWidgets(
      'Primary lyric preview and dedicated controls show no visual source credit',
      (tester) async {
    var opened = 0;
    final linked = <Uri>[];
    Future<void> show(LyricsResult data) => tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: InlineLyricPreview(
            lyrics: data,
            position: const Duration(seconds: 2),
            hinglish: false,
            onTap: () => opened++,
            englishMeaning:
                'Synthetic translation not allowed without source credit',
          )),
        ));
    final data = primary();
    await show(data);
    expect(find.text('Open lyrics'), findsNothing);
    expect(find.byKey(const ValueKey('inline_lyric_row')), findsOneWidget);
    expect(find.text('Morning light', findRichText: true), findsOneWidget);
    expect(find.textContaining('Synthetic translation'), findsNothing);
    expect(find.widgetWithText(TextButton, 'lrc.red'), findsNothing);
    expect(
        find.byKey(const ValueKey('inline_lyric_credit_footer')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('inline_lyric_row')));
    expect(opened, 1);
    await show(primary(alternate()));
    await tester.tap(find.byKey(const ValueKey('inline_lyric_row')));
    expect(opened, 2);
    expect(find.text('Morning light', findRichText: true), findsOneWidget);
    expect(find.text('Open lyrics'), findsNothing);
    expect(find.textContaining('Synthetic translation'), findsNothing);
    expect(find.text('lrc.red'), findsNothing);
    // Opening the dedicated lyrics view still exposes the real primary.
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: LyricsCredit(data, showStyle: true, openLink: (uri) async {
      linked.add(uri);
      return true;
    }))));
    expect(find.widgetWithText(TextButton, 'lrc.red'), findsNothing);
    expect(find.byTooltip('Translate lyrics'), findsOneWidget);
    expect(find.byTooltip('Lyrics Style'), findsOneWidget);
    expect(linked, isEmpty);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/screens/about_soulstream_screen.dart';
import 'package:soulstream/services/lyrics_appearance.dart';
import 'package:soulstream/services/lyrics_service.dart';
import 'package:soulstream/services/lyrics_meaning.dart';
import 'package:soulstream/widgets/lyrics_credit.dart';
import 'package:soulstream/widgets/reference_lyrics_view.dart';
import 'package:soulstream/widgets/solstice_lyrics_view.dart';

const _badgeAsset = 'assets/translation/google-translate-attribution.png';
Finder badge() => find.byWidgetPredicate((w) =>
    w is Image &&
    w.image is AssetImage &&
    (w.image as AssetImage).assetName == _badgeAsset);

void main() {
  final timeline = SolsticeLyricsTimeline.fromLines(const [
    LyricLine(
        timestamp: Duration(seconds: 1),
        text: 'Morning light',
        endTimestamp: Duration(seconds: 3)),
    LyricLine(timestamp: Duration(seconds: 4), text: 'Quiet river'),
  ], hinglish: false);
  for (final style in LyricsStyle.available) {
    testWidgets(
        'dedicated ${style.name}: translation remains; official badge only default placement',
        (tester) async {
      const meaning = 'A synthetic translated line';
      const position = Duration(milliseconds: 1800);
      final view = ReferenceLyricsView.supports(style)
          ? ReferenceLyricsView(
              timeline: timeline,
              position: position,
              style: style,
              reducedMotion: true,
              playing: false,
              onSeek: (_) {},
              meaning: meaning,
              showMeaning: true)
          : SolsticeLyricsView(
              timeline: timeline,
              position: position,
              kinetic: style == LyricsStyle.solsticeKinetic,
              reducedMotion: true,
              fontScale: 1,
              onSeek: (_) {},
              meaning: meaning,
              showMeaning: true);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: SizedBox(height: 420, child: view))));
      await tester.pumpAndSettle();
      expect(find.text(meaning).hitTestable(), findsOneWidget);
      expect(find.byType(LyricsMeaningAttribution), findsOneWidget);
      expect(
          badge(),
          localLyricsTranslationReady && !privatePrimaryLyricReview
              ? findsOneWidget
              : findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('non-lyric diagnostic graphic survives either placement',
      (tester) async {
    await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: LyricsMeaningAttribution())));
    await tester.pumpAndSettle();
    expect(
        badge(), localLyricsTranslationReady ? findsOneWidget : findsNothing);
  });
  testWidgets('Legal keeps exact official graphic, source and disclaimer',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: SoulStreamLegalScreen(openLink: (_) => Future.value(true))));
    if (!localLyricsTranslationReady) return;
    await tester.scrollUntilVisible(find.text('English meaning'), 200);
    await tester.scrollUntilVisible(badge(), 120);
    expect(badge(), findsOneWidget);
    expect(tester.widget<Image>(badge()).semanticLabel,
        'Powered by Google Translate');
    await tester.scrollUntilVisible(find.text('Google Cloud Translation'), 150);
    expect(find.text('Google Cloud Translation'), findsOneWidget);
    await tester.scrollUntilVisible(
        find.textContaining('GOOGLE DISCLAIMS ALL WARRANTIES'), 150);
    expect(
        find.textContaining('GOOGLE DISCLAIMS ALL WARRANTIES'), findsOneWidget);
    if (privatePrimaryLyricReview) {
      await tester.scrollUntilVisible(
          find.textContaining('This test placement is not a claim'), -100);
      expect(find.textContaining('This test placement is not a claim'),
          findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });
}

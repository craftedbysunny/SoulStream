import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/artwork_palette.dart';
import 'package:soulstream/services/lyrics_appearance.dart';
import 'package:soulstream/services/lyrics_service.dart';
import 'package:soulstream/widgets/player_status_text.dart';
import 'package:soulstream/widgets/reference_lyrics_view.dart';
import 'package:soulstream/widgets/solstice_lyrics_view.dart';

const backdrop = Color(0xff282538);
const original = 'Original line stays visibly primary';
const longMeaning =
    'A particularly long explanation is deliberately subordinate and always remains in one line even on compact screens, with its complete meaning kept accessible without enlarging the lyric panel.';
const lines = [
  LyricLine(
      timestamp: Duration.zero,
      endTimestamp: Duration(seconds: 4),
      text: original),
  LyricLine(
      timestamp: Duration(seconds: 5),
      text: 'The upcoming lyric remains visible')
];
const result = LyricsResult(isSynced: true, syncedLines: lines);
final timeline = SolsticeLyricsTimeline.fromLines(lines, hinglish: false);
void main() {
  test(
      'neutral secondary caption remains contrast-safe without vivid song tint',
      () {
    for (final bg in [
      Colors.black,
      backdrop,
      Colors.grey,
      Colors.white,
      const Color(0xffa54635)
    ]) {
      final color = lyricMeaningSubtitleColor(bg);
      expect(lyricColorContrast(color, bg), greaterThanOrEqualTo(4.5));
    }
    expect(lyricMeaningSubtitleColor(backdrop), isNot(Colors.white));
  });
  for (final width in [320.0, 390.0]) {
    for (final style in LyricsStyle.available) {
      testWidgets(
          'one-line secondary caption, stable stage, reduced motion $width ${style.name}',
          (tester) async {
        final stage = GlobalKey();
        Future<void> show(String? meaning) async {
          final view = ReferenceLyricsView.supports(style)
              ? ReferenceLyricsView(
                  timeline: timeline,
                  position: const Duration(seconds: 2),
                  style: style,
                  reducedMotion: true,
                  playing: false,
                  onSeek: (_) {},
                  meaning: meaning,
                  showMeaning: true,
                  lyricBackdrop: backdrop)
              : SolsticeLyricsView(
                  timeline: timeline,
                  position: const Duration(seconds: 2),
                  kinetic: style == LyricsStyle.solsticeKinetic,
                  reducedMotion: true,
                  fontScale: 1,
                  playing: false,
                  onSeek: (_) {},
                  meaning: meaning,
                  showMeaning: true,
                  lyricBackdrop: backdrop);
          await tester.pumpWidget(MaterialApp(
              home: Scaffold(
                  body: Center(
                      child: SizedBox(
                          key: stage,
                          width: width,
                          height: 315,
                          child: ColoredBox(color: backdrop, child: view))))));
          await tester.pump();
        }

        await show(null);
        final bounds = tester.getRect(find.byKey(stage));
        final source = find.text(original, findRichText: true).first;
        final originalBefore = tester.getRect(source);
        await show(longMeaning);
        final caption = find.text(longMeaning);
        expect(caption, findsOneWidget);
        final text = tester.widget<Text>(caption);
        expect(text.maxLines, 1);
        expect(text.overflow, TextOverflow.ellipsis);
        expect(text.style!.fontSize, 12);
        expect(text.style!.fontWeight, FontWeight.w400);
        expect(text.semanticsLabel, longMeaning);
        expect(lyricColorContrast(text.style!.color!, backdrop),
            greaterThanOrEqualTo(4.5));
        expect(tester.getRect(find.byKey(stage)), bounds);
        expect(tester.getRect(source), originalBefore);
        expect(tester.getSize(caption).height, lessThan(21));
        expect(
            find
                .ancestor(of: caption, matching: find.byType(ShaderMask))
                .evaluate()
                .length,
            lessThanOrEqualTo(1),
            reason:
                'reduced motion has no per-subtitle sheen; reference list may use its own edge mask');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
    testWidgets('inline single-line meaning is fixed and accessible at $width',
        (tester) async {
      final slot = find.byKey(const ValueKey('inline_english_meaning_slot'));
      final label = find.byKey(const ValueKey('inline_english_meaning'));
      Future<void> show(String? meaning) async {
        await tester.pumpWidget(MaterialApp(
            home: Scaffold(
                body: Center(
                    child: SizedBox(
                        width: width,
                        child: InlineLyricPreview(
                            lyrics: result,
                            position: const Duration(seconds: 2),
                            hinglish: false,
                            onTap: () {},
                            showEnglishMeaning: true,
                            englishMeaning: meaning,
                            lyricBackdrop: backdrop))))));
        await tester.pump(const Duration(milliseconds: 250));
      }

      await show(null);
      final size = tester.getSize(slot);
      await show(longMeaning);
      expect(tester.getSize(slot), size);
      final text = tester.widget<Text>(label);
      expect(text.maxLines, 1);
      expect(text.overflow, TextOverflow.ellipsis);
      expect(text.semanticsLabel, longMeaning);
      expect(text.style!.fontWeight, FontWeight.w400);
      expect(lyricColorContrast(text.style!.color!, backdrop),
          greaterThanOrEqualTo(4.5));
      expect(find.byTooltip(longMeaning), findsOneWidget);
      expect(tester.getRect(label).height, lessThan(21));
      await tester.pumpWidget(const SizedBox());
    });
  }
}

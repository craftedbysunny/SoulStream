import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/lyrics_appearance.dart';
import 'package:soulstream/services/lyrics_service.dart';
import 'package:soulstream/widgets/reference_lyrics_view.dart';
import 'package:soulstream/widgets/solstice_lyrics_view.dart';
import 'package:soulstream/widgets/player_status_text.dart';
import 'package:soulstream/widgets/timed_lyric_text.dart';
import 'package:soulstream/widgets/motion_lyric_text.dart';
import 'package:soulstream/widgets/lyrics_credit.dart';

void main() {
  const accent = Color(0xff76deb1);
  const scenario = [
    LyricLine(
        timestamp: Duration.zero,
        endTimestamp: Duration(milliseconds: 1200),
        text: '[Instrumental intro]'),
    LyricLine(
        timestamp: Duration(milliseconds: 1200),
        endTimestamp: Duration(milliseconds: 3100),
        text: 'Long light',
        words: [
          LyricWord(
              timestamp: Duration(milliseconds: 1200),
              endTimestamp: Duration(milliseconds: 1900),
              text: 'Long '),
          LyricWord(
              timestamp: Duration(milliseconds: 2400),
              endTimestamp: Duration(milliseconds: 3100),
              text: 'light'),
        ]),
    LyricLine(
        timestamp: Duration(milliseconds: 3400),
        endTimestamp: Duration(milliseconds: 4100),
        text: 'Quiet sky'),
    LyricLine(
        timestamp: Duration(milliseconds: 5700),
        endTimestamp: Duration(milliseconds: 6800),
        text: 'Gentle river'),
    LyricLine(
        timestamp: Duration(milliseconds: 6800),
        endTimestamp: Duration(milliseconds: 8300),
        text: '[Instrumental outro]'),
  ];
  const recording = LyricsResult(
      match: LyricsMatch.recording,
      syncedLines: scenario,
      isSynced: true,
      provider: LyricsProvider.betterLyrics);
  final verifiedTimeline =
      SolsticeLyricsTimeline.fromLines(scenario, hinglish: false);
  const duration = Duration(milliseconds: 8300);
  for (final style in LyricsStyle.available) {
    testWidgets(
        'All seven styles: verified cue, unverified short gap, true words, neighbors, motion: ${style.name}',
        (tester) async {
      final stageKey = GlobalKey();
      Future<void> show(int ms,
          {bool playing = false,
          bool reduced = false,
          bool ended = false,
          String? meaning,
          bool authorized = true}) async {
        final position = Duration(milliseconds: ms);
        final evidence = authorized &&
            recording.displayGapCueAt(position, trackDuration: duration);
        final content = ReferenceLyricsView.supports(style)
            ? ReferenceLyricsView(
                timeline: verifiedTimeline,
                position: position,
                style: style,
                reducedMotion: reduced,
                playing: playing,
                onSeek: (_) {},
                accent: accent,
                trackEnded: ended,
                verifiedInstrumentalCue: evidence,
                meaning: meaning,
                showMeaning: meaning != null)
            : SolsticeLyricsView(
                timeline: verifiedTimeline,
                position: position,
                kinetic: style == LyricsStyle.solsticeKinetic,
                reducedMotion: reduced,
                fontScale: 1,
                onSeek: (_) {},
                playing: playing,
                progressAccent: accent,
                trackEnded: ended,
                verifiedInstrumentalCue: evidence,
                meaning: meaning,
                showMeaning: meaning != null);
        await tester.pumpWidget(MaterialApp(
            home: Scaffold(
                body: Center(
                    child: SizedBox(
                        key: stageKey,
                        width: 320,
                        height: 310,
                        child: content)))));
        await tester.pump(const Duration(milliseconds: 400));
      }

      Finder dots() => find.byKey(const ValueKey('instrumental_lyric_cue'));
      Finder text(String value) => find.text(value, findRichText: true);
      InstrumentalLyricCue cue() => tester
          .widget<InstrumentalLyricCue>(find.byType(InstrumentalLyricCue));
      void visible(String value) {
        final found = text(value);
        expect(found, findsOneWidget,
            reason: 'real neighbouring lyric retained: $value');
        expect(
            tester
                .getRect(found)
                .overlaps(tester.getRect(find.byKey(stageKey))),
            isTrue);
      }

      await show(500, authorized: false);
      expect(dots(), findsNothing,
          reason: 'unverified provider evidence must not invent dots');
      visible('Long light');
      await show(500);
      expect(dots(), findsOneWidget);
      expect(cue().active, isFalse);
      await show(700, playing: true);
      expect(cue().active, isTrue);
      await show(900, playing: true, reduced: true);
      expect(cue().active, isTrue);
      expect(cue().reducedMotion, isTrue);
      await show(1500);
      expect(dots(), findsNothing);
      visible('Long light');
      expect(
          find.byWidgetPredicate((w) =>
              w is TimedLyricText &&
                  w.highlight != null &&
                  w.highlight!.a == 1 ||
              w is MotionLyricText && w.accent.a == 1),
          findsOneWidget);
      await show(2180, playing: true); // between two known words of SAME line
      expect(dots(), findsNothing);
      visible('Long light');
      final stage = tester.getRect(find.byKey(stageKey));
      await show(3200); // ordinary unlabelled line gap
      expect(dots(), findsNothing);
      visible('Long light');
      visible('Quiet sky');
      expect(tester.getRect(find.byKey(stageKey)), stage);
      await show(4700,
          playing: true); // >500 ms known complete-line gap, no marker
      expect(dots(), findsOneWidget);
      expect(cue().active, isTrue);
      await show(4900, playing: true);
      expect(
          tester
              .widget<AnimatedOpacity>(find.descendant(
                  of: dots(), matching: find.byType(AnimatedOpacity)))
              .opacity,
          1);
      visible('Quiet sky');
      visible('Gentle river');
      expect(tester.getRect(find.byKey(stageKey)), stage);
      await show(6100, meaning: 'A smaller translated line');
      expect(dots(), findsNothing);
      final lyric = text('Gentle river').hitTestable();
      final meaning = text('A smaller translated line').hitTestable();
      expect(lyric, findsOneWidget);
      expect(meaning, findsOneWidget);
      expect(tester.getRect(meaning).top,
          greaterThanOrEqualTo(tester.getRect(lyric).bottom - 2));
      expect(find.byType(LyricsMeaningAttribution), findsOneWidget);
      await show(7300, playing: true);
      expect(dots(), findsOneWidget);
      visible('Gentle river');
      await show(8300, ended: true);
      expect(dots(), findsNothing);
      visible('Gentle river');
      await show(1600, reduced: true);
      expect(dots(), findsNothing);
      visible('Long light');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
      'Actual long word and terminal supplied duration drive shaped vivid sweep; no fake word timing',
      (tester) async {
    const line = LyricLine(
        timestamp: Duration(seconds: 1),
        endTimestamp: Duration(milliseconds: 3100),
        text: 'Long light',
        words: [
          LyricWord(
              timestamp: Duration(seconds: 1),
              text: 'Long ',
              endTimestamp: Duration(milliseconds: 2700)),
          LyricWord(
              timestamp: Duration(milliseconds: 2700),
              text: 'light',
              endTimestamp: Duration(milliseconds: 3100)),
        ]);
    Future<void> show(LyricLine line, int at, {bool reduced = false}) async {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Center(
                  child: SizedBox(
                      width: 230,
                      child: DefaultTextStyle(
                          style: const TextStyle(
                              fontSize: 28, color: Colors.white),
                          child: TimedLyricText(
                              line: line,
                              position: Duration(milliseconds: at),
                              progressive: true,
                              wordSweep: true,
                              reduceMotion: reduced,
                              highlight: accent)))))));
      await tester.pump();
    }

    LyricWordSweep sweep() => tester
        .widget<CustomPaint>(
            find.byKey(const ValueKey('timed_word_glyph_sweep')))
        .foregroundPainter! as LyricWordSweep;
    await show(line, 1250);
    final start = sweep().progress;
    expect(start, closeTo(250 / 1700, .001));
    final textWidget = tester
        .widgetList<Text>(find.byType(Text))
        .singleWhere((w) => w.textSpan?.toPlainText() == 'Long light');
    final span = textWidget.textSpan! as TextSpan;
    expect((span.children!.first as TextSpan).style!.color!.a, 1);
    await show(line, 2050);
    expect(sweep().progress, closeTo(1050 / 1700, .001));
    expect(sweep().progress, greaterThan(start));
    await show(line, 2900);
    expect(sweep().progress, closeTo(.5, .001));
    await show(line, 2900, reduced: true);
    expect(find.byKey(const ValueKey('timed_word_glyph_sweep')), findsNothing);
    await show(
        const LyricLine(timestamp: Duration.zero, text: 'Line timing only'),
        1000);
    expect(find.text('Line timing only'), findsOneWidget);
    expect(find.byKey(const ValueKey('timed_word_glyph_sweep')), findsNothing);
  });

  testWidgets(
      'Simultaneously starting spans keep independent provider end durations',
      (tester) async {
    const line = LyricLine(
        timestamp: Duration(seconds: 1),
        endTimestamp: Duration(seconds: 2),
        text: 'Blue sky',
        words: [
          LyricWord(
              timestamp: Duration(seconds: 1),
              endTimestamp: Duration(milliseconds: 1400),
              text: 'Blue '),
          LyricWord(
              timestamp: Duration(seconds: 1),
              endTimestamp: Duration(milliseconds: 1900),
              text: 'sky'),
        ]);
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: TimedLyricText(
                line: line,
                position: Duration(milliseconds: 1500),
                progressive: true,
                wordSweep: true))));
    final painter = tester
        .widget<CustomPaint>(
            find.byKey(const ValueKey('timed_word_glyph_sweep')))
        .foregroundPainter! as LyricWordSweep;
    expect(painter.segments.length, 2);
    expect(painter.segments.first.progress, 1);
    expect(painter.segments.last.progress, closeTo(500 / 900, .001));
  });

  testWidgets(
      'Three dots pulse from advancing samples, stop on pause or stalled playback',
      (tester) async {
    Future<void> show(bool playing, int ms) => tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: InstrumentalLyricCue(
                active: playing,
                accent: accent,
                playbackPosition: Duration(milliseconds: ms)))));
    List<Color> colors() => tester
        .widgetList<Container>(find.descendant(
            of: find.byKey(const ValueKey('instrumental_lyric_cue')),
            matching: find.byType(Container)))
        .map((w) => (w.decoration as BoxDecoration).color!)
        .toList();
    await show(true, 1000);
    double opacity() => tester
        .widget<AnimatedOpacity>(find.descendant(
            of: find.byKey(const ValueKey('instrumental_lyric_cue')),
            matching: find.byType(AnimatedOpacity)))
        .opacity;
    expect(opacity(), 0);
    final waiting = colors();
    expect(waiting.length, 3);
    await tester.pump(const Duration(milliseconds: 200));
    expect(colors(), waiting);
    await show(true, 1200);
    expect(opacity(), 1);
    final moving = colors();
    await tester.pump(const Duration(milliseconds: 240));
    expect(colors(), isNot(moving));
    await tester.pump(const Duration(milliseconds: 800));
    expect(opacity(), 0);
    final stalled = colors();
    await tester.pump(const Duration(milliseconds: 300));
    expect(colors(), stalled);
    await show(false, 1300);
    expect(opacity(), 0);
    final paused = colors();
    await tester.pump(const Duration(milliseconds: 240));
    expect(colors(), paused);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'Unknown terminal line is retained, not guessed instrumental on completion',
      (tester) async {
    final unknown = SolsticeLyricsTimeline.fromLines(const [
      LyricLine(timestamp: Duration(seconds: 1), text: 'Only line timing')
    ], hinglish: false);
    Future<void> show(bool ended) => tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ReferenceLyricsView(
                timeline: unknown,
                position: const Duration(seconds: 5),
                style: LyricsStyle.classic,
                playing: false,
                reducedMotion: true,
                onSeek: (_) {},
                trackEnded: ended))));
    await show(false);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('instrumental_lyric_cue')), findsNothing);
    expect(find.text('Only line timing'), findsOneWidget);
    await show(true);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('instrumental_lyric_cue')), findsNothing);
    expect(find.text('Only line timing'), findsOneWidget);
  });
}

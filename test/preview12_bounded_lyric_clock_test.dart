import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/lyrics_service.dart';
import 'package:soulstream/festive_motion/lyric_motion_prototypes.dart';
import 'package:soulstream/widgets/solstice_lyrics_view.dart';
import 'package:soulstream/widgets/bounded_lyric_clock.dart';
import 'package:soulstream/widgets/timed_lyric_text.dart';

class _CountingVsync implements TickerProvider {
  var starts = 0;

  @override
  Ticker createTicker(TickerCallback onTick) =>
      _CountingTicker(onTick, () => starts++);
}

class _CountingTicker extends Ticker {
  _CountingTicker(super.onTick, this.onStart);
  final VoidCallback onStart;
  @override
  TickerFuture start() {
    onStart();
    return super.start();
  }
}

void main() {
  for (final speed in [1.0, 2.0]) {
    testWidgets('200 ms samples keep one advancing ticker at ${speed}x',
        (tester) async {
      final provider = _CountingVsync();
      final clock = BoundedLyricClock(provider);
      addTearDown(clock.dispose);
      const boundary = Duration(seconds: 20);
      var sample = const Duration(seconds: 2);
      void update() => clock.update(
          sample: sample,
          animate: true,
          speed: speed,
          boundary: boundary,
          cue: 0);
      update();
      await tester.pump();
      for (var interval = 0; interval < 10; interval++) {
        for (var ms = 0; ms < 200;) {
          final step = (200 - ms).clamp(0, 16);
          final prior = clock.position;
          await tester.pump(Duration(milliseconds: step));
          expect(clock.position, greaterThanOrEqualTo(prior));
          expect((clock.position - prior).inMicroseconds,
              lessThanOrEqualTo((step * 1000 * speed + 1000).round()));
          ms += step;
        }
        final before = clock.position;
        sample += Duration(microseconds: (200000 * speed).round());
        update();
        expect(clock.position, greaterThanOrEqualTo(before));
        expect((clock.position - before).inMicroseconds,
            lessThanOrEqualTo((32 * 1000 * speed).round()),
            reason: 'normal sample must not cause a visible reset/jump');
      }
      expect(provider.starts, 1);
      clock.update(sample: sample, animate: false, speed: speed);
      await tester.pump();
    });

    testWidgets(
        'early and late samples reconcile exact painted lead at ${speed}x',
        (tester) async {
      final provider = _CountingVsync();
      final clock = BoundedLyricClock(provider);
      addTearDown(clock.dispose);
      const boundary = Duration(seconds: 20);
      var sample = const Duration(seconds: 2);
      void update() => clock.update(
          sample: sample,
          animate: true,
          speed: speed,
          boundary: boundary,
          cue: 0);
      update();
      await tester.pump();
      for (var i = 0; i < 8; i++) {
        for (var ms = 0; ms < 200;) {
          final step = (200 - ms).clamp(0, 16);
          final prior = clock.position;
          await tester.pump(Duration(milliseconds: step));
          expect(clock.position, greaterThanOrEqualTo(prior));
          expect((clock.position - prior).inMicroseconds,
              lessThanOrEqualTo((step * 1000 * speed + 1000).round()));
          ms += step;
        }
        final before = clock.position;
        sample += Duration(
            microseconds: ((i.isEven ? 180000 : 220000) * speed).round());
        update();
        expect(clock.position, greaterThanOrEqualTo(before));
        expect((clock.position - before).inMicroseconds,
            lessThanOrEqualTo((40 * 1000 * speed).round()));
        expect(clock.position, greaterThanOrEqualTo(sample));
      }
      expect(provider.starts, 1);
      clock.update(sample: sample, animate: false, speed: speed);
      await tester.pump();
    });
  }

  testWidgets(
      'stalled sample at cap stops empty vsync frames and new sample restarts',
      (tester) async {
    final provider = _CountingVsync();
    final clock = BoundedLyricClock(provider);
    addTearDown(clock.dispose);
    clock.update(
        sample: const Duration(seconds: 1),
        animate: true,
        speed: 1,
        boundary: const Duration(seconds: 3),
        cue: 0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    final held = clock.position;
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(clock.position, held);
    expect(provider.starts, 1);
    clock.update(
        sample: const Duration(milliseconds: 1250),
        animate: true,
        speed: 1,
        boundary: const Duration(seconds: 3),
        cue: 0);
    expect(provider.starts, 2);
    clock.update(
        sample: const Duration(milliseconds: 1250), animate: false, speed: 1);
    await tester.pump();
  });

  testWidgets(
      'unconfirmed cue barrier; pause/backward seek/reduced motion snap',
      (tester) async {
    final provider = _CountingVsync();
    final clock = BoundedLyricClock(provider);
    addTearDown(clock.dispose);
    clock.update(
        sample: const Duration(milliseconds: 1000),
        animate: true,
        speed: 1,
        boundary: const Duration(milliseconds: 1100),
        cue: 0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    expect(clock.position, lessThan(const Duration(milliseconds: 1100)));
    final held = clock.position;
    await tester.pump(const Duration(milliseconds: 100));
    expect(clock.position, held);
    clock.update(
        sample: const Duration(milliseconds: 1100),
        animate: true,
        speed: 1,
        boundary: const Duration(seconds: 2),
        cue: 1);
    expect(clock.position, const Duration(milliseconds: 1100));
    expect(provider.starts, 1);
    clock.update(
        sample: const Duration(milliseconds: 900),
        animate: true,
        speed: 1,
        boundary: const Duration(milliseconds: 1100),
        cue: 0);
    expect(clock.position, const Duration(milliseconds: 900));
    clock.update(
        sample: const Duration(milliseconds: 930),
        animate: false,
        speed: 1,
        boundary: const Duration(milliseconds: 1100),
        cue: 0);
    await tester.pump(const Duration(milliseconds: 100));
    expect(clock.position, const Duration(milliseconds: 930));
    clock.update(
        sample: const Duration(milliseconds: 970),
        animate: false,
        speed: 1,
        boundary: const Duration(milliseconds: 1100),
        cue: 0,
        snap: true);
    expect(clock.position, const Duration(milliseconds: 970));
  });

  testWidgets(
      'actual word painter advances continuously from 200 ms playback samples',
      (tester) async {
    const line = LyricLine(
        timestamp: Duration(seconds: 1),
        endTimestamp: Duration(seconds: 5),
        text: 'Long light',
        words: [
          LyricWord(
              timestamp: Duration(seconds: 1),
              text: 'Long ',
              endTimestamp: Duration(seconds: 4)),
          LyricWord(
              timestamp: Duration(seconds: 4),
              text: 'light',
              endTimestamp: Duration(seconds: 5)),
        ]);
    Future<void> show(int ms) => tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: DefaultTextStyle(
                style: const TextStyle(fontSize: 28, color: Colors.white),
                child: TimedLyricText(
                    line: line,
                    position: Duration(milliseconds: ms),
                    playing: true,
                    progressive: true,
                    wordSweep: true)))));
    double progress() => (tester
            .widget<CustomPaint>(
                find.byKey(const ValueKey('timed_word_glyph_sweep')))
            .foregroundPainter! as LyricWordSweep)
        .progress;
    await show(1000);
    for (var i = 1; i <= 8; i++) {
      for (var ms = 0; ms < 200;) {
        final step = (200 - ms).clamp(0, 16);
        final prior = progress();
        await tester.pump(Duration(milliseconds: step));
        expect(progress(), greaterThanOrEqualTo(prior));
        expect(progress() - prior, lessThanOrEqualTo(.008));
        ms += step;
      }
      final before = progress();
      await show(1000 + 200 * i);
      expect(progress(), greaterThanOrEqualTo(before));
      expect(progress() - before, lessThanOrEqualTo(.014));
    }
  });

  for (final kinetic in [true, false]) {
    testWidgets(
        'confirmed line movement remains keyed across same-line samples kinetic=$kinetic',
        (tester) async {
      final timeline = SolsticeLyricsTimeline.fromLines(const [
        LyricLine(timestamp: Duration.zero, text: 'Morning light'),
        LyricLine(timestamp: Duration(seconds: 1), text: 'Quiet river'),
        LyricLine(timestamp: Duration(seconds: 3), text: 'Evening sky'),
      ], hinglish: false);
      Future<void> show(int ms, {bool playing = true}) =>
          tester.pumpWidget(MaterialApp(
              home: Scaffold(
                  body: SizedBox(
                      width: 300,
                      height: 280,
                      child: SolsticeLyricsView(
                          timeline: timeline,
                          position: Duration(milliseconds: ms),
                          kinetic: kinetic,
                          reducedMotion: false,
                          fontScale: 1,
                          onSeek: (_) {},
                          playing: playing)))));
      double transition() => kinetic
          ? tester
              .widget<KineticLyricsView>(find.byType(KineticLyricsView))
              .lineTransition
          : tester
              .widget<CinematicFlowLyricsView>(
                  find.byType(CinematicFlowLyricsView))
              .lineTransition!;
      await show(800);
      expect(transition(), 1,
          reason: 'initial mount does not fabricate a transition');
      await tester.pump(const Duration(milliseconds: 200));
      if (kinetic) {
        // P18 keeps the outer stage mounted and animates the actual source
        // row with AnimatedPositioned, rather than restarting a stage-wide
        // scalar tween. The original invariant is now tested in geometry.
        final row = find.byKey(const ValueKey(('kinetic_context_row', 1)));
        final stage = find.byKey(const ValueKey('kinetic_shared_stage'));
        final upcoming = tester.getRect(row);
        final viewport = tester.getRect(stage);
        final originalElement = tester.element(row);
        expect(upcoming.top, closeTo(viewport.top + viewport.height * .755, 1));
        await show(1020);
        expect(tester.element(row), same(originalElement));
        expect(tester.getRect(row).top, closeTo(upcoming.top, 1));
        await tester.pump(const Duration(milliseconds: 100));
        final before = tester.getRect(row).top;
        final settledTop = viewport.top + viewport.height * .245;
        expect(before, lessThan(upcoming.top));
        expect(before, greaterThan(settledTop));
        await show(1220);
        expect(tester.element(row), same(originalElement));
        expect(tester.getRect(row).top, lessThanOrEqualTo(before + 1),
            reason: 'same-line sample cannot restart the row transition');
        await tester.pump(const Duration(milliseconds: 220));
        expect(tester.getRect(row).top, closeTo(settledTop, 1));
        expect(tester.getRect(row).height, closeTo(viewport.height * .51, 1));
        await show(400);
        expect(tester.getRect(row).top,
            closeTo(viewport.top + viewport.height * .755, 1),
            reason: 'backward seek snaps whole-line geometry');
        final paused = tester.getRect(row);
        await show(600, playing: false);
        expect(tester.getRect(row), paused,
            reason: 'paused state never animates an arrival');
        return;
      }
      // Late observed cue: line movement starts at its confirmation, not
      // midway through an arbitrary offset computed from the provider time.
      await show(1020);
      expect(transition(), 0);
      await tester.pump(const Duration(milliseconds: 100));
      final before = transition();
      expect(before, greaterThan(0));
      expect(before, lessThan(1));
      await show(1220);
      expect(transition(), greaterThanOrEqualTo(before),
          reason: 'same active cue keeps its original transition');
      await tester.pump(const Duration(milliseconds: 220));
      expect(transition(), 1);
      await show(400);
      expect(transition(), 1, reason: 'backward seek snaps whole-line motion');
      await show(600, playing: false);
      expect(transition(), 1, reason: 'paused state never animates an arrival');
    });
  }
}

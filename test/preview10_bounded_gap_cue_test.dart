import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/lyrics_service.dart';

Duration ms(int value) => Duration(milliseconds: value);
LyricLine line(int start, String text, [int? end]) => LyricLine(
    timestamp: ms(start),
    text: text,
    endTimestamp: end == null ? null : ms(end));

bool cue(List<LyricLine> lines, int position, {int? duration}) =>
    LyricsService.displayGapCueAt(lines, ms(position),
        trackDuration: duration == null ? null : ms(duration));

void main() {
  test('Strict >500ms full-line interval with exact inclusive/exclusive edges',
      () {
    final equal = [line(100, 'White cloud', 1000), line(1500, 'Blue sky')];
    expect(cue(equal, 1000), isFalse);
    expect(cue(equal, 1499), isFalse);
    final longer = [line(100, 'White cloud', 1000), line(1501, 'Blue sky')];
    expect(cue(longer, 999), isFalse);
    expect(cue(longer, 1000), isTrue);
    expect(cue(longer, 1500), isTrue);
    expect(cue(longer, 1501), isFalse);
    expect(cue(longer, 1700), isFalse);
    expect(cue(longer, 1200, duration: 1400), isFalse);
  });

  test(
      'Line-only uses provided blank timestamp or documented end, never guesses',
      () {
    final known = LyricsService.parseLrc(
        '[00:01.00]Red kite\n[00:02.00]\n[00:03.00]Blue sky');
    expect(known.first.endTimestamp, ms(2000));
    expect(cue(known, 1999), isFalse);
    expect(cue(known, 2000), isTrue);
    expect(cue(known, 2999), isTrue);
    final unknown =
        LyricsService.parseLrc('[00:01.00]Red kite\n[00:03.00]Blue sky');
    expect(unknown.first.endTimestamp, isNull);
    expect(cue(unknown, 2000), isFalse);
    expect(cue([line(2000, 'Red kite', 2500), line(4000, 'Blue sky')], 1000),
        isFalse);
    expect(cue([line(2000, 'Red kite', 2500)], 4000, duration: 6000), isFalse);
  });

  test(
      'Explicit complete last word qualifies, internal word/syllable pause never does',
      () {
    final complete = [
      LyricLine(timestamp: ms(500), text: 'Red kite', words: [
        LyricWord(timestamp: ms(500), text: 'Red ', endTimestamp: ms(700)),
        LyricWord(timestamp: ms(1600), text: 'kite', endTimestamp: ms(2000)),
      ]),
      line(2900, 'Blue sky')
    ];
    expect(cue(complete, 1000), isFalse,
        reason: 'word pause within same complete line');
    expect(cue(complete, 1999), isFalse);
    expect(cue(complete, 2000), isTrue);
    expect(cue(complete, 2899), isTrue);
    final unknown = [
      LyricLine(timestamp: ms(500), text: 'Red kite', words: [
        LyricWord(timestamp: ms(500), text: 'Red ', endTimestamp: ms(700)),
        LyricWord(timestamp: ms(1600), text: 'kite'),
      ]),
      line(2900, 'Blue sky')
    ];
    expect(cue(unknown, 2000), isFalse,
        reason: 'terminal fragment has no real supplied end');
    final completeBound = [
      LyricLine(
          timestamp: ms(500),
          text: 'Red kite',
          endTimestamp: ms(2500),
          words: complete.first.words),
      line(3500, 'Blue sky')
    ];
    expect(cue(completeBound, 2100), isFalse,
        reason: 'honor declared whole line bound');
    expect(cue(completeBound, 2500), isTrue);
  });

  test(
      'Partial coverage and simultaneous fragment with missing explicit end fail closed',
      () {
    final partial = [
      LyricLine(timestamp: ms(500), text: 'Red kite', words: [
        LyricWord(timestamp: ms(500), text: 'Red', endTimestamp: ms(700)),
      ]),
      line(2900, 'Blue sky')
    ];
    expect(cue(partial, 1000), isFalse);
    final incomplete = [
      LyricLine(timestamp: ms(500), text: 'Red kite', words: [
        LyricWord(timestamp: ms(500), text: 'Red '),
        LyricWord(timestamp: ms(1600), text: 'ki'),
        LyricWord(timestamp: ms(1600), text: 'te', endTimestamp: ms(2000)),
      ]),
      line(2900, 'Blue sky')
    ];
    expect(cue(incomplete, 2000), isFalse);
    final known = [
      LyricLine(timestamp: ms(500), text: 'Red kite', words: [
        LyricWord(timestamp: ms(500), text: 'Red '),
        LyricWord(timestamp: ms(1600), text: 'ki', endTimestamp: ms(2200)),
        LyricWord(timestamp: ms(1600), text: 'te', endTimestamp: ms(2000)),
      ]),
      line(2900, 'Blue sky')
    ];
    expect(cue(known, 2100), isFalse);
    expect(cue(known, 2200), isTrue);
  });

  test(
      'Overlapping sung lines invalidate gap; simultaneous lines all need ends',
      () {
    final overlap = [
      line(500, 'Red kite', 3000),
      line(1000, 'Second voice', 2000),
      line(3500, 'Blue sky')
    ];
    expect(cue(overlap, 2100), isFalse);
    final simultaneous = [
      line(500, 'Red kite', 1800),
      line(500, 'Second voice', 2200),
      line(2900, 'Blue sky')
    ];
    expect(cue(simultaneous, 2100), isFalse);
    expect(cue(simultaneous, 2200), isTrue);
    final ambiguous = [
      line(500, 'Red kite', 1800),
      line(500, 'Second voice'),
      line(2900, 'Blue sky')
    ];
    expect(cue(ambiguous, 2200), isFalse);
  });

  test('Annotations and note symbols cannot form next actual onset', () {
    final noNext = [
      line(500, 'Red kite', 1000),
      line(2200, '🎵'),
      line(2900, '[Chorus]')
    ];
    expect(cue(noNext, 1300, duration: 4000), isFalse);
    final actual = [...noNext, line(3500, 'Blue sky')];
    expect(cue(actual, 1300, duration: 4000), isTrue);
  });

  test(
      'Trusted explicit instrumental marker and whole-track flag retain evidence',
      () {
    final marked = [
      line(1000, '[Instrumental intro]', 2500),
      line(3000, 'Red kite')
    ];
    expect(cue(marked, 1200), isTrue);
    expect(
        LyricsResult(
                match: LyricsMatch.recording,
                isSynced: true,
                syncedLines: marked)
            .displayGapCueAt(ms(1200)),
        isTrue);
    const instrumental = LyricsResult(
        match: LyricsMatch.recording,
        provider: LyricsProvider.lrclib,
        verifiedInstrumentalTrack: true);
    expect(instrumental.displayGapCueAt(ms(1000), trackDuration: ms(6000)),
        isTrue);
    expect(instrumental.displayGapCueAt(ms(1000)), isFalse);
    final ordinary = [line(500, 'Red kite', 1000), line(2000, 'Blue sky')];
    final result = LyricsResult(
        match: LyricsMatch.recording, isSynced: true, syncedLines: ordinary);
    expect(result.verifiedInstrumentalAt(ms(1500)), isFalse,
        reason: 'inter-line cue does not claim instrumental metadata');
    expect(result.displayGapCueAt(ms(1500)), isTrue);
    expect(
        LyricsResult(
                match: LyricsMatch.metadata,
                isSynced: true,
                syncedLines: ordinary)
            .displayGapCueAt(ms(1500)),
        isFalse);
  });
}

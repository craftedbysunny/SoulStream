import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/lyrics_service.dart';

Duration ms(int n) => Duration(milliseconds: n);
LyricLine line(int t, String text,
        {int? end, List<LyricWord> words = const []}) =>
    LyricLine(
        timestamp: ms(t),
        text: text,
        endTimestamp: end == null ? null : ms(end),
        words: words);
LyricsResult recording(List<LyricLine> lines,
        {LyricsMatch match = LyricsMatch.recording, bool synced = true}) =>
    LyricsResult(isSynced: synced, match: match, syncedLines: lines);
bool estimated(LyricsResult r, int p) =>
    r.estimatedDisplayGapCueAt(ms(p), trackDuration: ms(20000));
void main() {
  test(
      'only last one second of unusually long onset-only interval is estimated',
      () {
    final r =
        recording([line(1000, 'Morning light'), line(8000, 'Quiet river')]);
    expect(estimated(r, 6999), isFalse);
    expect(estimated(r, 7000), isTrue);
    expect(estimated(r, 7999), isTrue);
    expect(estimated(r, 8000), isFalse);
    expect(r.displayGapCueAt(ms(7500)), isFalse);
    expect(r.verifiedInstrumentalAt(ms(7500)), isFalse);
  });
  test(
      'normal short intervals, intro, outro, and uncertain identity never estimated',
      () {
    final short = [line(1000, 'Morning light'), line(7999, 'Quiet river')];
    expect(estimated(recording(short), 7500), isFalse);
    final long = [line(1000, 'Morning light'), line(9000, 'Quiet river')];
    expect(estimated(recording(long), 500), isFalse);
    expect(estimated(recording(long), 9500), isFalse);
    expect(
        estimated(recording(long, match: LyricsMatch.metadata), 8500), isFalse);
    expect(estimated(recording(long, synced: false), 8500), isFalse);
    expect(
        recording(long)
            .estimatedDisplayGapCueAt(ms(8500), trackDuration: ms(8800)),
        isFalse);
  });
  test(
      'word timing with unknown end, known overlap and simultaneous rows suppress estimate',
      () {
    final next = line(9000, 'Quiet river');
    for (final previous in [
      [
        line(1000, 'Morning',
            words: [LyricWord(timestamp: ms(1000), text: 'Morning')])
      ],
      [line(1000, 'Morning', end: 9500)],
      [line(1000, 'Morning'), line(1000, 'Another voice')],
      [line(500, 'Earlier singing', end: 8500), line(1000, 'Morning')],
      [line(1000, 'Morning'), line(4000, '[Instrumental]')],
      [line(1000, 'Morning'), line(4000, '[Verse 1]')],
    ]) {
      expect(estimated(recording([...previous, next]), 8500), isFalse);
    }
  });
  test('actual complete end gap and explicit instrument marker take precedence',
      () {
    final explicit = recording(
        [line(1000, 'Morning', end: 4000), line(9000, 'Quiet river')]);
    expect(explicit.displayGapCueAt(ms(8500)), isTrue);
    expect(estimated(explicit, 8500), isFalse);
    final marker = recording([
      line(1000, 'Morning'),
      line(4000, '[Instrumental]', end: 9000),
      line(9000, 'Quiet river')
    ]);
    expect(marker.verifiedInstrumentalAt(ms(8500)), isTrue);
    expect(estimated(marker, 8500), isFalse);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/lyrics_service.dart';

Duration ms(int n) => Duration(milliseconds: n);
LyricLine line(int time, String text) =>
    LyricLine(timestamp: ms(time), text: text);
LyricsResult doc(List<LyricLine> lines, {bool synced = true}) => LyricsResult(
    isSynced: synced, match: LyricsMatch.recording, syncedLines: lines);

void main() {
  test(
      '10.5-second source intro: starts at zero, seekable, ends at first actual lyric',
      () {
    final r = doc([line(10500, 'Morning light'), line(15000, 'Quiet river')]);
    for (final p in [0, 501, 5000, 10499, 1000]) {
      expect(r.displayIntroCueAt(ms(p), trackDuration: ms(30000)), isTrue);
    }
    for (final p in [-1, 10500, 12000, 16000, 30000]) {
      expect(r.displayIntroCueAt(ms(p), trackDuration: ms(30000)), isFalse);
    }
    expect(r.verifiedInstrumentalAt(ms(5000)), isFalse);
    expect(r.displayGapCueAt(ms(5000)), isFalse);
  });
  test(
      'strict >500ms threshold, stage annotation/note ignored and valid track bounds',
      () {
    for (final t in [0, 499, 500]) {
      expect(doc([line(t, 'Morning')]).displayIntroCueAt(ms(0)), isFalse);
    }
    final r = doc([
      line(0, '[Intro]'),
      line(100, '♪'),
      line(200, ''),
      line(501, 'Morning')
    ]);
    expect(r.displayIntroCueAt(ms(0)), isTrue);
    expect(r.displayIntroCueAt(ms(500)), isTrue);
    expect(r.displayIntroCueAt(ms(501)), isFalse);
    expect(r.displayIntroCueAt(ms(0), trackDuration: ms(500)), isFalse);
    expect(r.displayIntroCueAt(ms(0), trackDuration: Duration.zero), isFalse);
  });
  test('missing or unsynced lyric documents never create fake cue/outro', () {
    for (final item in [
      doc([]),
      doc([line(1000, '[Instrumental]')]),
      doc([line(1000, 'Morning')], synced: false),
    ]) {
      expect(item.displayIntroCueAt(ms(0)), isFalse);
    }
    final r = doc([line(1000, 'Morning')]);
    expect(r.displayIntroCueAt(ms(1001)), isFalse);
  });
}

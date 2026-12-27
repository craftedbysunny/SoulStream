import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/download_lyrics_store.dart';
import 'package:soulstream/services/lyrics_service.dart';
import 'package:soulstream/services/lyrics_meaning.dart';

Duration ms(int value) => Duration(milliseconds: value);
LyricLine line(int start, String text, [int? end]) => LyricLine(
    timestamp: ms(start),
    text: text,
    endTimestamp: end == null ? null : ms(end));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LyricsSourcesConfig.instance.resetToDefault();
  });
  test('Strict source annotations, not gaps, labels, note symbols or sung text',
      () {
    for (final value in [
      '[Instrumental]',
      '(INSTRUMENTAL)',
      '[instrumental break]',
      '( Instrumental intro )',
      '[Instrumental outro]',
      '[Instrumental interlude]'
    ]) {
      expect(line(500, value).isInstrumentalMarker, isTrue, reason: value);
    }
    for (final value in [
      '',
      '♪',
      '♫ ♪',
      '[Intro]',
      '[Break]',
      '[Silence]',
      '[Music]',
      'instrumental',
      'Words [Instrumental]',
      '[Instrumental] vocals',
      '[Instrumental/Vocals]',
      '[Instrumental)',
      '(Instrumental]'
    ]) {
      expect(line(500, value).isInstrumentalMarker, isFalse, reason: value);
    }
    expect(
        LyricsService.verifiedInstrumentalAt(
            [line(2000, 'First', 3000), line(8000, 'Second')], ms(5000)),
        isFalse);
    expect(
        LyricsService.verifiedInstrumentalAt(
            [line(2000, '♪'), line(8000, 'Second')], ms(5000)),
        isFalse);
  });
  test('Labeled cue exact boundaries and >=1s minimum', () {
    final lines = [
      line(1000, '[Instrumental intro]', 4000),
      line(5000, 'Red kite'),
      line(7000, '(Instrumental)'),
      line(9000, 'Blue sky')
    ];
    for (final at in [999, 4000, 4500, 6999, 9000]) {
      expect(LyricsService.verifiedInstrumentalAt(lines, ms(at)), isFalse,
          reason: '$at');
    }
    for (final at in [1000, 3999, 7000, 8999]) {
      expect(LyricsService.verifiedInstrumentalAt(lines, ms(at)), isTrue,
          reason: '$at');
      expect(LyricsService.activeLineIndex(lines, ms(at)), -1);
    }
    expect(
        LyricsService.verifiedInstrumentalAt(
            [line(1000, '[Instrumental]'), line(1999, 'Kite')], ms(1500)),
        isFalse);
    expect(
        LyricsService.verifiedInstrumentalAt(
            [line(1000, '[Instrumental]'), line(2000, 'Kite')], ms(1500)),
        isTrue);
  });
  test(
      'Source-labeled terminal cue requires known duration, notes cannot bound it',
      () {
    final lines = [
      line(1000, 'Red kite', 2500),
      line(3000, '[Instrumental outro]'),
      line(5500, '♪')
    ];
    expect(LyricsService.verifiedInstrumentalAt(lines, ms(5000)), isFalse);
    expect(
        LyricsService.verifiedInstrumentalAt(lines, ms(5000),
            trackDuration: ms(6500)),
        isTrue);
    expect(
        LyricsService.verifiedInstrumentalAt(lines, ms(6500),
            trackDuration: ms(6500)),
        isFalse);
  });
  test(
      'Reject any actual vocal line or provider word interval overlapping explicit cue',
      () {
    final fixtures = [
      [line(1000, 'Red kite', 3000), line(2000, '[Instrumental]', 4000)],
      [line(2000, '[Instrumental]', 4000), line(2500, 'Red kite')],
      [line(2000, '[Instrumental]', 4000), line(2000, 'Red kite')],
      [
        LyricLine(timestamp: ms(1000), text: 'Red kite', words: [
          LyricWord(timestamp: ms(1000), text: 'Red '),
          LyricWord(timestamp: ms(1800), text: 'kite', endTimestamp: ms(2800))
        ]),
        line(2000, '[Instrumental]', 4000)
      ],
    ];
    for (final lines in fixtures) {
      expect(LyricsService.verifiedInstrumentalAt(lines, ms(3500)), isFalse);
    }
    expect(
        LyricsService.verifiedInstrumentalAt([
          line(1000, 'Red kite', 2000),
          line(2000, '[Instrumental]', 4000),
          line(4000, 'Blue sky')
        ], ms(3500)),
        isTrue);
  });
  test(
      'Only recording evidence confirms source markers; LRC explicit label retained',
      () {
    final lines = LyricsService.parseLrc(
        '[00:00.00][Instrumental intro]\n[00:03.00]\n[00:04.00]Red kite\n'
        '[00:08.00]<00:08.00>(Instrumental outro)<00:10.00>');
    expect(lines.first.isInstrumentalMarker, isTrue);
    expect(lines.first.endTimestamp,
        isNull); // blank marker is not an explicit label end
    expect(lines.last.endTimestamp, ms(10000));
    expect(
        LyricsResult(
                match: LyricsMatch.metadata, isSynced: true, syncedLines: lines)
            .verifiedInstrumentalAt(ms(1500)),
        isFalse);
    expect(
        LyricsResult(
                match: LyricsMatch.recording,
                isSynced: true,
                syncedLines: lines)
            .verifiedInstrumentalAt(ms(1500)),
        isTrue);
  });

  const metadata = {
    'trackName': 'Fixture Tune',
    'artistName': 'Fixture Artist',
    'albumName': 'Fixture Album',
    'duration': 30
  };
  final flag = {
    ...metadata,
    'instrumental': true,
    'plainLyrics': null,
    'syncedLyrics': null
  };
  Future<LyricsResult> request(Map<String, Object?> data,
      {List<Map<String, Object?>> search = const []}) async {
    final service = LyricsService(client: MockClient((req) async {
      if (req.url.path == '/api/get')
        return http.Response(jsonEncode(data), 200);
      if (req.url.path == '/api/search')
        return http.Response(jsonEncode(search), 200);
      return http.Response('', 404);
    }));
    return service.fetchLyrics(
        title: 'Fixture Tune',
        artist: 'Fixture Artist',
        album: 'Fixture Album',
        duration: ms(30000),
        only: LyricsProvider.lrclib,
        rankByRecording: true,
        refresh: true);
  }

  test('Exact LRCLIB instrumental flag bounded only by actual track duration',
      () async {
    final result = await request(flag);
    expect(result.verifiedInstrumentalTrack, isTrue);
    expect(result.isEmpty, isFalse);
    expect(result.verifiedInstrumentalAt(ms(2000)), isFalse);
    expect(
        result.verifiedInstrumentalAt(ms(0), trackDuration: ms(30000)), isTrue);
    expect(result.verifiedInstrumentalAt(ms(30000), trackDuration: ms(30000)),
        isFalse);
  });
  test(
      'Wrong recording, absent duration, missing lyric fields and contradictory data fail closed',
      () async {
    for (final value in [
      {...flag, 'duration': 25},
      {...flag, 'artistName': 'Wrong artist'},
      {...flag, 'albumName': ''},
      {...flag, 'duration': null},
      {...flag, 'instrumental': 'true'},
      {...flag, 'hasWordSync': true},
      {...flag}..remove('syncedLyrics'),
    ]) {
      expect((await request(value)).verifiedInstrumentalTrack, isFalse,
          reason: '$value');
    }
    final sung = await request({...flag, 'plainLyrics': 'Synthetic line'});
    expect(sung.verifiedInstrumentalTrack, isFalse);
    expect(sung.plainLyrics, 'Synthetic line');
    final searchLyrics = await request(flag, search: [
      {...metadata, 'instrumental': false, 'syncedLyrics': '[00:01.00]Red kite'}
    ]);
    expect(searchLyrics.verifiedInstrumentalTrack, isFalse);
    expect(searchLyrics.syncedLines.single.text, 'Red kite');
  });
  test('Whole-track flag survives matched private offline cache', () async {
    const song = Song(
        id: 'p9-fixture',
        title: 'Fixture Tune',
        artist: 'Fixture Artist',
        album: 'Fixture Album',
        imageUrl: '',
        audioUrl: '',
        duration: Duration(seconds: 30));
    final result = await request(flag);
    await DownloadLyricsStore().save(song, result, stillDownloaded: () => true);
    final restored = await DownloadLyricsStore().read(song);
    expect(restored?.verifiedInstrumentalTrack, isTrue);
    expect(
        restored?.verifiedInstrumentalAt(ms(1000),
            trackDuration: song.duration),
        isTrue);
  });
  test('Meaning never submits instrumental annotations or whole-track marker',
      () async {
    final submitted = <List<String>>[];
    final service = LyricsMeaningService(
        supported: true,
        cancel: () {},
        translate: (lines) async {
          submitted.add(List.of(lines));
          throw StateError('Synthetic test: no external translation');
        });
    final whole = await request(flag);
    service.use(whole, true);
    await Future<void>.delayed(Duration.zero);
    expect(submitted, isEmpty);
    final mixed = LyricsResult(
        isSynced: true,
        match: LyricsMatch.recording,
        syncedLines: [
          line(0, '[Instrumental intro]'),
          line(2000, 'Synthetic line'),
          line(4000, '(Instrumental outro)')
        ]);
    service.use(mixed, true);
    await Future<void>.delayed(Duration.zero);
    expect(submitted.single, ['Synthetic line']);
    service.dispose();
  });
}

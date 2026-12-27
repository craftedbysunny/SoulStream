import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/download_lyrics_store.dart';
import 'package:soulstream/services/hinglish_lyrics.dart';
import 'package:soulstream/services/lyrics_service.dart';

Duration ms(int value) => Duration(milliseconds: value);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Exact end precedence, duplicate onsets and unknown terminal end', () {
    final line = LyricLine(timestamp: ms(100), text: 'abcdef', words: [
      LyricWord(timestamp: ms(100), text: 'a'),
      LyricWord(timestamp: ms(100), text: 'bc', endTimestamp: ms(240)),
      LyricWord(timestamp: ms(300), text: 'def'),
    ]);
    expect(line.hasWordTiming, isTrue);
    expect(line.nextDistinctWordStart(0), ms(300));
    expect(line.wordEndAt(0), ms(300));
    expect(line.wordEndAt(1), ms(240));
    expect(line.wordEndAt(2), isNull);
    final bounded = LyricLine(
        timestamp: line.timestamp,
        text: line.text,
        words: line.words,
        endTimestamp: ms(750));
    expect(bounded.wordEndAt(2), ms(750));
    expect(bounded.wordEndAt(-1), isNull);
    expect(bounded.wordEndAt(3), isNull);
  });

  test(
      'Partial coverage, chronology, overlap and out-of-line timing are invalid',
      () {
    LyricLine fixture(List<LyricWord> words) => LyricLine(
        timestamp: ms(500),
        text: 'Red kite',
        words: words,
        endTimestamp: ms(2000));
    final malformed = [
      fixture([LyricWord(timestamp: ms(500), text: 'Red ')]),
      fixture([
        LyricWord(timestamp: ms(1000), text: 'Red '),
        LyricWord(timestamp: ms(500), text: 'kite')
      ]),
      fixture([
        LyricWord(timestamp: ms(500), text: 'Red ', endTimestamp: ms(1500)),
        LyricWord(timestamp: ms(1000), text: 'kite')
      ]),
      fixture([
        LyricWord(timestamp: ms(500), text: 'Red ', endTimestamp: ms(500)),
        LyricWord(timestamp: ms(1000), text: 'kite')
      ]),
      fixture([
        LyricWord(timestamp: ms(500), text: 'Red '),
        LyricWord(timestamp: ms(1000), text: 'kite', endTimestamp: ms(2200))
      ]),
    ];
    for (final line in malformed) {
      expect(line.hasWordTiming, isFalse);
      expect(line.wordEndAt(0), isNull);
      final normalized = LyricsService.normalizeTimedLine(line);
      expect(normalized.words, isEmpty);
      expect(normalized.text, 'Red kite');
      expect(normalized.endTimestamp, ms(2000));
    }
  });

  test('ELRC distinguishes next onset, empty end marker and closing gap', () {
    final lines = LyricsService.parseLrc(
      '[00:00.50]<00:00.50>Red <00:01.10>kite<00:02.00>\n'
      '[00:03.50]<00:03.50>Tiny<00:03.80> <00:04.00>cloud\n'
      '[00:05.00]\n'
      '[00:06.00]Morning\n'
      '[00:07.00]<00:07.00>One <00:07.50>lamp',
    );
    final first = lines[0];
    expect(first.text, 'Red kite');
    expect(first.words.first.endTimestamp, isNull);
    expect(first.wordEndAt(0), ms(1100));
    expect(first.words.last.endTimestamp, ms(2000));
    expect(first.endTimestamp, ms(2000));
    expect(LyricsService.activeLineIndex(lines, ms(1999)), 0);
    expect(LyricsService.activeLineIndex(lines, ms(2000)), -1);
    final second = lines[1];
    expect(second.text, 'Tiny cloud');
    expect(second.words.first.endTimestamp, ms(3800));
    expect(second.wordEndAt(0), ms(3800));
    expect(second.words.last.endTimestamp, isNull);
    expect(second.wordEndAt(1), ms(5000));
    expect(LyricsService.activeLineIndex(lines, ms(5500)), -1);
    expect(lines.last.wordEndAt(1), isNull);
    expect(
        LyricsService.parseLrc('[00:01.00]<00:01.00>Red <00:00.80>kite')
            .single
            .words,
        isEmpty);
  });

  test('TTML reads begin/end, dur, gaps and unmodified syllable fragments', () {
    final result = LyricsFormats.ttml(
      '<tt><body><p begin="1s" end="4s">'
      '<span begin="1s" end="1.7s">lit</span>'
      '<span begin="1.7s" dur="1.1s">tle </span>'
      '<span begin="3s" end="4s">star</span></p>'
      '<p begin="5s" dur="2s"><span begin="5s" dur="2s">dawn</span></p>'
      '</body></tt>',
    );
    final line = result.syncedLines.first;
    expect(line.text, 'little star');
    expect(line.words.map((w) => w.text), ['lit', 'tle ', 'star']);
    expect(
        line.words.map((w) => w.endTimestamp), [ms(1700), ms(2800), ms(4000)]);
    expect(line.endTimestamp, ms(4000));
    expect(line.hasWordTiming, isTrue);
    expect(result.syncedLines.last.hasWordTiming, isTrue);
    expect(result.syncedLines.last.wordEndAt(0), ms(7000));
    expect(LyricsService.activeLineIndex(result.syncedLines, ms(4500)), -1);
    expect(LyricsService.activeLineIndex(result.syncedLines, ms(7000)), -1);
  });

  test('TTML malformed and partial timing retain the complete line only', () {
    final result = LyricsFormats.ttml(
      '<tt><body>'
      '<p begin="1s" end="3s"><span begin="1s" end="2.5s">one </span>'
      '<span begin="2s" end="3s">boat</span></p>'
      '<p begin="4s" end="6s">untimed <span begin="5s" end="6s">boat</span></p>'
      '<p begin="7s" end="8s"><span begin="7s" end="6s">bad </span>'
      '<span begin="7.5s" end="8s">end</span></p>'
      '</body></tt>',
    );
    expect(result.syncedLines.map((l) => l.text),
        ['one boat', 'untimed boat', 'bad end']);
    expect(result.syncedLines.every((l) => l.words.isEmpty), isTrue);
  });

  test(
      'QRC uses absolute starts plus real duration, preserves brackets and gaps',
      () {
    final lines = LyricsFormats.qrc(
      '[1000,2100]A [red] (1000,550)kite(1700,1400)\n'
      '[4000,0]Dry (4000,300)leaf(4300,0)\n'
      '[5000,1200]Wrong (5000,1000)overlap(5500,700)\n'
      '[6500,1200]A (6500,300)kite',
    ).syncedLines;
    expect(lines[0].text, 'A [red] kite');
    expect(lines[0].endTimestamp, ms(3100));
    expect(lines[0].words.first.endTimestamp, ms(1550));
    expect(lines[0].words.last.endTimestamp, ms(3100));
    expect(lines[0].wordEndAt(0), ms(1550));
    expect(lines[1].endTimestamp, isNull);
    expect(lines[1].wordEndAt(1), isNull);
    expect(lines[2].text, 'Wrong overlap');
    expect(lines[2].words, isEmpty);
    expect(lines[3].text, 'A kite');
    expect(lines[3].words, isEmpty);
  });

  test('LyricsPlus v2 documents line and syllabus durations', () {
    final lines = LyricsService.parseLyricsPlus({
      'lyrics': [
        {
          'time': 1000,
          'duration': 2300,
          'text': 'Red kite',
          'syllabus': [
            {'time': 1000, 'duration': 600, 'text': 'Red '},
            {'time': 1800, 'duration': 1500, 'text': 'kite'},
          ]
        },
        {
          'time': 4000,
          'duration': 1500,
          'text': 'Dry leaf',
          'syllabus': [
            {'time': 4000, 'duration': -1, 'text': 'Dry '},
            {'time': 4300, 'duration': 1200, 'text': 'leaf'},
          ]
        },
        {
          'time': 6000,
          'duration': 1800,
          'text': 'Little leaf',
          'syllabus': [
            {'time': 6000, 'text': 'Little '},
            {'time': 7000, 'text': 'leaf'}
          ]
        },
      ]
    }).syncedLines;
    expect(lines[0].endTimestamp, ms(3300));
    expect(lines[0].wordEndAt(0), ms(1600));
    expect(lines[0].wordEndAt(1), ms(3300));
    expect(lines[1].words, isEmpty);
    expect(lines[2].words[1].endTimestamp, isNull);
    expect(lines[2].wordEndAt(1), ms(7800));
  });

  test('Hinglish preserves original fragment and line endpoints', () {
    final original = LyricLine(
        timestamp: ms(1000),
        endTimestamp: ms(2900),
        text: 'नीला नभ',
        words: [
          LyricWord(timestamp: ms(1000), endTimestamp: ms(1200), text: 'नी'),
          LyricWord(timestamp: ms(1250), endTimestamp: ms(1900), text: 'ला '),
          LyricWord(timestamp: ms(1950), endTimestamp: ms(2900), text: 'नभ'),
        ]);
    final display = HinglishLyrics.line(original);
    expect(display.timestamp, original.timestamp);
    expect(display.endTimestamp, original.endTimestamp);
    expect(display.words.map((w) => w.endTimestamp),
        original.words.map((w) => w.endTimestamp));
    expect(display.words.map((w) => w.text).join(), display.text);
    expect(display.hasWordTiming, isTrue);
  });

  test(
      'Permitted LRCLIB offline store retains optional endpoints and reads old schema',
      () async {
    SharedPreferences.setMockInitialValues({});
    await LyricsSourcesConfig.instance.resetToDefault();
    const song = Song(
        id: 'preview7fixture',
        title: 'Example track',
        artist: 'Test',
        album: 'Fixture',
        imageUrl: '',
        audioUrl: '',
        duration: Duration(seconds: 5));
    final line = LyricLine(
        timestamp: ms(100),
        endTimestamp: ms(1500),
        text: 'Red kite',
        words: [
          LyricWord(timestamp: ms(100), endTimestamp: ms(300), text: 'Red '),
          LyricWord(timestamp: ms(500), endTimestamp: ms(1500), text: 'kite'),
        ]);
    await DownloadLyricsStore().save(
        song,
        LyricsResult(
            provider: LyricsProvider.lrclib,
            match: LyricsMatch.recording,
            isSynced: true,
            syncedLines: [line]),
        stillDownloaded: () => true);
    final saved = (await DownloadLyricsStore().read(song))!.syncedLines.single;
    expect(saved.endTimestamp, ms(1500));
    expect(saved.words.map((w) => w.endTimestamp), [ms(300), ms(1500)]);
    final prefs = await SharedPreferences.getInstance();
    final key = prefs
        .getKeys()
        .singleWhere((key) => key.startsWith('download_lyrics_v1_'));
    final legacy = jsonDecode(prefs.getString(key)!) as Map;
    for (final lyric in legacy['lyrics']['lines'] as List) {
      for (final word in lyric['words'] as List) {
        (word as Map).remove('end');
      }
    }
    await prefs.setString(key, jsonEncode(legacy));
    final restored =
        (await DownloadLyricsStore().read(song))!.syncedLines.single;
    expect(restored.words.every((w) => w.endTimestamp == null), isTrue);
    expect(restored.wordEndAt(0), ms(500));
    expect(restored.wordEndAt(1), ms(1500));
  });
}

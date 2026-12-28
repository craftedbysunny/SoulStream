import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/lyrics_service.dart';

const _id = 'XYABC1200001';
const _meta = {
  'title': 'Fixture clouds',
  'artist': 'Fixture artist',
  'duration': 30
};
const _primary =
    '<tt><body><p begin="1s" end="3s"><span begin="1s" end="2s">Morning </span><span begin="2s" end="3s">light</span></p><p begin="4s" end="6s"><span begin="4s" end="5s">Quiet </span><span begin="5s" end="6s">river</span></p><p begin="7s" end="9s"><span begin="7s" end="8s">A little </span><span begin="8s" end="9s">lantern</span></p></body></tt>';
const _alternative =
    '<tt><body><p begin="1.1s" end="3s">Morning light</p><p begin="4s" end="6s">Quiet river</p><p begin="7s" end="9s">A little lantern</p></body></tt>';
http.Response _json(Object data) => http.Response(jsonEncode(data), 200,
    headers: {'Content-Type': 'application/json; charset=utf-8'});

Future<LyricsResult> _fetch(LyricsService service,
        {LyricsProvider? only, bool rankByRecording = false}) =>
    service.fetchLyrics(
        title: 'Fixture clouds',
        artist: 'Fixture artist',
        duration: const Duration(seconds: 30),
        videoId: 'a0123456789',
        only: only,
        rankByRecording: rankByRecording);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final config = LyricsSourcesConfig.instance;
  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'lyrics_sources_enabled_v1': ['lrcRed', 'betterLyrics', 'portato'],
      'lyrics_prioritize_syllable_v1': false,
    });
    await config.init();
  });
  LyricsService fixture(List<String> requests,
          {String alternative = _alternative,
          Map<String, Object>? metadata = _meta,
          int betterStatus = 200}) =>
      LyricsService(client: MockClient((r) async {
        requests.add(r.url.host);
        if (r.url.host == 'lrc.red') {
          if (r.url.path.endsWith('.ttml')) return http.Response(_primary, 200);
          return _json({
            'hits': [
              {'isrc': _id, ..._meta}
            ]
          });
        }
        if (r.url.host == 'api.betterlyrics.org') {
          if (betterStatus != 200) return http.Response('', betterStatus);
          return _json({
            'ttml': alternative,
            if (metadata != null) 'metadata': metadata
          });
        }
        return http.Response('', 404);
      }));

  test(
      'normal resolver finds independent exact line-timing alternative once; primary never replaced',
      () async {
    final requests = <String>[];
    final service = fixture(requests);
    final result = await _fetch(service);
    expect(result.provider, LyricsProvider.lrcRed);
    expect(result.requiredCreditLink?.host, 'lrc.red');
    expect(result.hasWords, isTrue);
    if (privatePrimaryLyricReview) {
      expect(requests.every((h) => h == 'lrc.red'), isTrue);
    } else {
      expect(result.nowPlayingPreview?.provider, LyricsProvider.betterLyrics);
      expect(result.nowPlayingPreview?.hasWords, isFalse);
      expect(result.nowPlayingPreview?.syncedLines.first.timestamp,
          const Duration(milliseconds: 1100));
      expect(requests.where((h) => h == 'api.betterlyrics.org'), hasLength(1));
      expect(requests.where((h) => h == 'lyrics-api.boidu.dev'), hasLength(1));
    }
    final count = requests.length;
    expect((await _fetch(service)).provider, LyricsProvider.lrcRed);
    expect(requests, hasLength(count));
  });
  test(
      'parallel ranking reuses already-started providers without duplicate requests',
      () async {
    final requests = <String>[];
    final result = await _fetch(fixture(requests), rankByRecording: true);
    expect(result.provider, LyricsProvider.lrcRed);
    if (!privatePrimaryLyricReview) {
      expect(result.nowPlayingPreview?.provider, LyricsProvider.betterLyrics);
    }
    expect(requests.where((h) => h == 'api.betterlyrics.org'), hasLength(1));
    expect(requests.where((h) => h == 'lyrics-api.boidu.dev'), hasLength(1));
  });
  test('single explicit provider does not trigger supplemental request',
      () async {
    final requests = <String>[];
    final result = await _fetch(fixture(requests), only: LyricsProvider.lrcRed);
    expect(result.nowPlayingPreview, same(result));
    expect(requests.every((h) => h == 'lrc.red'), isTrue);
  });
  test('429 stops extra provider calls and is not retried on cache hit',
      () async {
    final requests = <String>[];
    final service = fixture(requests, betterStatus: 429);
    expect((await _fetch(service)).nowPlayingPreview?.provider,
        LyricsProvider.lrcRed);
    expect(requests.where((h) => h == 'api.betterlyrics.org'),
        hasLength(privatePrimaryLyricReview ? 0 : 1));
    expect(requests, isNot(contains('lyrics-api.boidu.dev')));
    final count = requests.length;
    expect((await _fetch(service)).nowPlayingPreview?.provider,
        LyricsProvider.lrcRed);
    expect(requests, hasLength(count));
  });
  test('disabled alternatives do not get queried', () async {
    await config.toggle(LyricsProvider.betterLyrics);
    await config.toggle(LyricsProvider.portato);
    final requests = <String>[];
    final result = await _fetch(fixture(requests));
    expect(result.nowPlayingPreview, same(result));
    expect(requests.every((h) => h == 'lrc.red'), isTrue);
  });
  test('same recording with modest independent timing differences shows preview',
      () async {
    final alternative = _alternative.replaceFirst('1.1s', '1.45s');
    final result = await _fetch(fixture([], alternative: alternative));
    expect(result.provider, LyricsProvider.lrcRed);
    expect(result.requiredCreditLink?.host, 'lrc.red');
    expect(result.nowPlayingPreview?.provider, LyricsProvider.betterLyrics);
    expect(result.nowPlayingPreview?.needsCredit, isFalse);
    expect(result.nowPlayingPreview?.syncedLines.first.timestamp,
        const Duration(milliseconds: 1450));
  });
  test(
      'reject metadata-free, different line text, onset >750ms and missing explicit bounds',
      () async {
    for (final candidate in [
      (xml: _alternative, meta: null),
      (
        xml: _alternative.replaceFirst('Morning light', 'Different words'),
        meta: _meta
      ),
      (xml: _alternative.replaceFirst('1.1s', '1.9s'), meta: _meta),
      (xml: _alternative.replaceFirst(' end="3s"', ''), meta: _meta),
      (xml: _alternative, meta: {..._meta, 'duration': 50}),
    ]) {
      LyricsService.clearCache();
      final result = await _fetch(
          fixture([], alternative: candidate.xml, metadata: candidate.meta),
          rankByRecording: true);
      expect(result.provider, LyricsProvider.lrcRed);
      expect(result.nowPlayingPreview, same(result));
    }
  });
}

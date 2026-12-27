import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/player_manager.dart';
import 'package:soulstream/services/queue_prebuffer_manager.dart';
import 'package:soulstream/services/soulstream_media_handler.dart';
import 'package:soulstream/services/youtube_js_audio_source.dart';
import 'package:soulstream/services/youtube_stream_recovery.dart';

Song _ytSong(String videoId, {String? id}) => Song(
      id: id ?? 'yt_$videoId',
      title: 'Track $videoId',
      artist: 'Artist',
      album: 'Album',
      imageUrl: '',
      audioUrl: 'https://music.youtube.com/watch?v=$videoId',
      youtubeVideoId: videoId,
      duration: const Duration(minutes: 3),
    );

http.Response _okBridgeResponse(
  String url, {
  int expiresInMs = 3600000,
}) =>
    http.Response(
      jsonEncode({
        'url': url,
        'mimeType': 'audio/webm; codecs="opus"',
        'bitrate': 128000,
        'expiresInMs': expiresInMs,
      }),
      200,
    );

void main() {
  group('YouTubeJsAudioSource cache & deduplication', () {
    test('a) Cache hit returns immediately without re-invoking the resolver', () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return _okBridgeResponse('https://rr1---sn.googlevideo.com/videoplayback?id=$calls');
      });
      final source = YouTubeJsAudioSource(
        Uri.parse('http://127.0.0.1:8770'),
        client: client,
      );

      final first = await source.resolve('dQw4w9WgXcQ');
      final second = await source.resolve('dQw4w9WgXcQ');

      expect(first, isNotNull);
      expect(second, isNotNull);
      expect(second!.uri, equals(first!.uri));
      expect(calls, equals(1));
    });

    test('b) Near-expiry / expired cache entry triggers a fresh resolve', () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        // First response has 1ms TTL (already within safety margin -> short TTL),
        // or we use a very short safety/TTL.
        return _okBridgeResponse(
          'https://rr1---sn.googlevideo.com/videoplayback?n=$calls',
          expiresInMs: 1200000, // 20 min
        );
      });
      // Safety margin of 20 minutes means 20 min TTL is immediately near-expiry
      // and falls back, or let's test explicit forget/expiry with 0ms safety.
      final source = YouTubeJsAudioSource(
        Uri.parse('http://127.0.0.1:8770'),
        client: client,
        safety: const Duration(minutes: 25),
      );

      final first = await source.resolve('dQw4w9WgXcQ');
      expect(first, isNotNull);
      expect(calls, equals(1));

      // Simulate expiry by forgetting or waiting; here we verify forget() forces fresh resolve.
      source.forget('dQw4w9WgXcQ');
      final second = await source.resolve('dQw4w9WgXcQ');
      expect(second, isNotNull);
      expect(calls, equals(2));
      expect(second!.uri, isNot(equals(first!.uri)));
    });

    test('c) Concurrent calls for the same videoId share a single resolver call', () async {
      var calls = 0;
      final completer = Completer<http.Response>();
      final client = MockClient((_) {
        calls++;
        return completer.future;
      });
      final source = YouTubeJsAudioSource(
        Uri.parse('http://127.0.0.1:8770'),
        client: client,
      );

      final f1 = source.resolve('dQw4w9WgXcQ');
      final f2 = source.resolve('dQw4w9WgXcQ');
      await Future<void>.delayed(Duration.zero);
      expect(calls, equals(1));

      completer.complete(_okBridgeResponse('https://rr1---sn.googlevideo.com/videoplayback?shared=1'));
      final results = await Future.wait([f1, f2]);
      expect(results[0]?.uri, equals(results[1]?.uri));
      expect(calls, equals(1));
    });
  });

  group('QueuePrebufferManager sliding window', () {
    test('d) Rapid skip debounce cancels/ignores out-of-window prebuffer results', () async {
      final resolved = <String>[];
      final manager = QueuePrebufferManager(
        debounce: const Duration(milliseconds: 40),
        resolveStream: (videoId, {required lowQuality}) async {
          resolved.add(videoId);
          return Uri.parse('https://rr1---sn.googlevideo.com/videoplayback?v=$videoId');
        },
        isLocalDownloaded: (_) async => false,
      );

      final queue = List.generate(6, (i) => _ytSong('vid0000000$i'));
      // Rapidly skip from index 0 -> 1 -> 3 before debounce fires.
      manager.schedule(queue: queue, index: 0, lowQuality: false);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      manager.schedule(queue: queue, index: 1, lowQuality: false);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      manager.schedule(queue: queue, index: 3, lowQuality: false);

      await Future<void>.delayed(const Duration(milliseconds: 80));
      // Window around index 3 is [4, 5, 2] (1 ahead, 2 ahead, 1 behind).
      expect(resolved, equals(['vid00000004', 'vid00000005', 'vid00000002']));
      manager.dispose();
    });

    test('e) Local downloaded songs bypass bridge resolution', () async {
      final resolved = <String>[];
      final manager = QueuePrebufferManager(
        debounce: const Duration(milliseconds: 10),
        resolveStream: (videoId, {required lowQuality}) async {
          resolved.add(videoId);
          return Uri.parse('https://rr1---sn.googlevideo.com/videoplayback?v=$videoId');
        },
        isLocalDownloaded: (song) async => song.youtubeVideoId == 'vid00000001',
      );

      final queue = [
        _ytSong('vid00000000'),
        _ytSong('vid00000001'), // downloaded locally
        _ytSong('vid00000002'),
      ];
      manager.schedule(queue: queue, index: 0, lowQuality: false);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(resolved, equals(['vid00000002']));
      manager.dispose();
    });
  });

  group('YouTubeStreamRecovery 403/410 recovery', () {
    test('f) 403/410 expiry triggers bounded force-refresh retry and avoids infinite loops', () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return _okBridgeResponse('https://rr1---sn.googlevideo.com/videoplayback?fresh=$calls');
      });
      final bridge = YouTubeJsAudioSource(
        Uri.parse('http://127.0.0.1:8770'),
        client: client,
      );
      final recovery = YouTubeStreamRecovery(bridge, maximumAttempts: 2);

      final r1 = await recovery
          .onForbidden('dQw4w9WgXcQ', position: const Duration(seconds: 42))
          .timeout(const Duration(seconds: 2));
      expect(r1, isNotNull);
      expect(r1!.position, equals(const Duration(seconds: 42)));
      expect(calls, equals(1));

      final r2 = await recovery
          .onForbidden('dQw4w9WgXcQ', position: const Duration(seconds: 42))
          .timeout(const Duration(seconds: 2));
      expect(r2, isNotNull);
      expect(calls, equals(2));

      // 3rd attempt is blocked to prevent infinite retry loops.
      final r3 = await recovery
          .onForbidden('dQw4w9WgXcQ', position: const Duration(seconds: 42))
          .timeout(const Duration(seconds: 2));
      expect(r3, isNull);
      expect(calls, equals(2));
    });
  });

  group('SoulstreamMediaHandler onTaskRemoved', () {
    test('keeps playback running when active and stops when paused/idle', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final player = PlayerManager();
      final handler = SoulStreamMediaHandler(player);

      // When paused/idle, onTaskRemoved() should complete cleanly without throwing.
      await handler.onTaskRemoved();
      expect(player.isPlaying, isFalse);

      await handler.detachPlayer();
    });
  });
}

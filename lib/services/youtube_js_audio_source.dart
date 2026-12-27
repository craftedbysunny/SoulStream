import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'audio_sources.dart';

typedef _Resolved = ({ProviderAudio audio, Duration ttl});
typedef _Entry = ({DateTime expires, Future<_Resolved?> result});

/// Audio-only URLs resolved through the local youtubei.js bridge.
///
/// YouTube formats are lossy by nature, so this path does not apply the
/// FLAC/ALAC/WAV gate in [AudioSources] — Opus and AAC are expected here.
///
/// googlevideo URLs expire. A 403 means "resolve again", never "unavailable".
class YouTubeJsAudioSource {
  YouTubeJsAudioSource(
    this.base, {
    http.Client? client,
    this.safety = const Duration(minutes: 10),
    this.maximumEntries = 24,
  }) : _client = client ?? http.Client();

  final Uri base;
  final Duration safety;
  final int maximumEntries;
  final http.Client _client;
  final _cache = <(String, bool), _Entry>{};

  static final _videoId = RegExp(r'^[A-Za-z0-9_-]{11}$');

  bool get configured => base.host.isNotEmpty;

  Future<ProviderAudio?> resolve(String videoId, {bool lowQuality = false}) async =>
      (await _lookup(videoId, lowQuality))?.audio;

  void forget(String videoId) {
    _cache.remove((videoId, false));
    _cache.remove((videoId, true));
  }

  Future<({ProviderAudio audio, Duration position})?> reacquire(
    String videoId, {
    required Duration position,
    bool lowQuality = false,
  }) async {
    forget(videoId);
    for (var attempt = 0; attempt < 2; attempt++) {
      final audio = await resolve(videoId, lowQuality: lowQuality);
      if (audio != null) return (audio: audio, position: position);
      if (attempt == 0) await Future<void>.delayed(const Duration(milliseconds: 350));
    }
    return null;
  }

  Future<_Resolved?> _lookup(String videoId, bool lowQuality) {
    if (!configured || !_videoId.hasMatch(videoId)) return Future.value();
    final key = (videoId, lowQuality);
    final now = DateTime.now();
    final cached = _cache[key];
    if (cached != null && cached.expires.isAfter(now)) {
      // Touch for LRU ordering.
      _cache.remove(key);
      _cache[key] = cached;
      return cached.result;
    }
    _cache.remove(key);
    _evictStale(now);
    if (_cache.length >= maximumEntries) _cache.remove(_cache.keys.first);

    final result = _request(videoId, lowQuality).then<_Resolved?>((resolved) {
      if (resolved == null) {
        _cache.remove(key);
        return null;
      }
      _cache[key] = (expires: DateTime.now().add(resolved.ttl), result: Future.value(resolved));
      return resolved;
    }, onError: (Object error) {
      _cache.remove(key);
      throw error;
    });

    _cache[key] = (expires: DateTime.now().add(const Duration(seconds: 30)), result: result);
    return result;
  }

  Future<_Resolved?> _request(String videoId, bool lowQuality) async {
    final uri = base.replace(pathSegments: [
      ...base.pathSegments.where((segment) => segment.isNotEmpty),
      'audio',
      'resolve',
    ]);
    final response = await _client
        .post(uri,
            headers: const {'content-type': 'application/json'},
            body: jsonEncode({'videoId': videoId, 'lowQuality': lowQuality}))
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) {
      throw StateError('Audio bridge returned HTTP ${response.statusCode}');
    }

    final body = jsonDecode(utf8.decode(response.bodyBytes));
    if (body is! Map) return null;

    final raw = Uri.tryParse(body['url']?.toString() ?? '');
    if (raw == null ||
        raw.scheme != 'https' ||
        !raw.host.endsWith('.googlevideo.com') ||
        raw.userInfo.isNotEmpty ||
        raw.hasFragment) {
      return null;
    }
    final codec = _codec(body['mimeType']?.toString() ?? '');
    if (codec == null) return null;

    final reported = body['bitrate'];
    final ttl = Duration(milliseconds: (body['expiresInMs'] as num?)?.toInt() ?? 0);
    return (
      audio: (
        uri: raw,
        source: 'YouTube',
        codec: codec,
        bitrate: reported is num && reported > 0 ? reported.toInt() : null,
        bitDepth: null,
        sampleRate: null,
      ),
      ttl: ttl > safety
          ? ttl - safety
          : (ttl > const Duration(seconds: 30) ? ttl ~/ 2 : const Duration(seconds: 30)),
    );
  }

  void _evictStale(DateTime now) {
    _cache.removeWhere((_, entry) => !entry.expires.isAfter(now));
  }

  static String? _codec(String mimeType) => switch (mimeType) {
        final value when value.contains('opus') => 'Opus',
        final value when value.contains('mp4a') || value.contains('aac') => 'AAC',
        final value when value.contains('mp3') => 'MP3',
        _ => null,
      };

  void dispose() => _client.close();
}

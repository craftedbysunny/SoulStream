import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/song.dart';

class LegacySpotifyCanvasService {
  static const _origin = String.fromEnvironment(
    'SOULSTREAM_AUTO_MOODS_URL',
    defaultValue: 'https://soulstream-backend.soulstream-cf-backend.workers.dev',
  );

  static Uri? parseResponse(Object? value) {
    if (value is! Map || value['canvasUrl'] is! String ||
        value['trackUri'] is! String ||
        !RegExp(r'^spotify:track:[A-Za-z0-9]{22}$')
            .hasMatch(value['trackUri'] as String)) return null;
    final uri = Uri.tryParse(value['canvasUrl'] as String);
    if (uri == null || uri.scheme != 'https' ||
        uri.host != 'canvaz.scdn.co' || uri.port != 443 ||
        uri.userInfo.isNotEmpty || !uri.path.endsWith('.mp4')) return null;
    return uri;
  }

  static Future<Uri?> lookup(http.Client client, Song song, Duration duration) async =>
      (await lookupDetailed(client, song, duration)).uri;

  static Future<({Uri? uri, Duration? retryAfter})> lookupDetailed(
      http.Client client, Song song, Duration duration) async {
    // Prefer the actual recording artist, never an uploader/channel label.
    final artist = song.displayArtistCredits.firstOrNull?.name.trim() ?? '';
    if (song.isLocalDevice || song.isLiveRadio || song.isAsset ||
        song.title.trim().isEmpty || artist.isEmpty || duration.inSeconds <= 0) {
      debugPrint('Spotify Canvas: missing eligible recording metadata');
      return (uri: null, retryAfter: null);
    }
    final origin = Uri.tryParse(_origin);
    if (origin == null || origin.scheme != 'https' ||
        origin.host.isEmpty || origin.userInfo.isNotEmpty) {
      return (uri: null, retryAfter: null);
    }
    try {
      final request = http.Request('POST', origin.resolve('/v1/artwork/paxsenix/canvas'))
        ..followRedirects = false
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode({
          'provider': 'spotify',
          'title': song.title,
          'artist': artist,
          'album': song.album,
          'duration': duration.inSeconds,
        });
      final response = await client.send(request).timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) {
        debugPrint('Spotify Canvas: lookup HTTP ${response.statusCode}');
        final retry = response.statusCode == 429
            ? Duration(seconds: (int.tryParse(response.headers['retry-after'] ?? '') ?? 60).clamp(60, 120).toInt())
            : response.statusCode >= 500 ? const Duration(seconds: 15) : null;
        return (uri: null, retryAfter: retry);
      }
      final bytes = <int>[];
      await for (final chunk in response.stream.timeout(const Duration(seconds: 2))) {
        if (bytes.length + chunk.length > 8192) {
          return (uri: null, retryAfter: null);
        }
        bytes.addAll(chunk);
      }
      final uri = parseResponse(jsonDecode(utf8.decode(bytes)));
      if (uri == null) debugPrint('Spotify Canvas: unverified video response');
      return (uri: uri, retryAfter: null);
    } catch (_) {
      debugPrint('Spotify Canvas: lookup failed or timed out');
      return (uri: null, retryAfter: const Duration(seconds: 15));
    }
  }
}

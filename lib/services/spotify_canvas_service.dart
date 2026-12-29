import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/song.dart';

class SpotifyCanvasService {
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

  static Future<Uri?> lookup(http.Client client, Song song, Duration duration) async {
    if (song.isLocalDevice || song.isLiveRadio || song.isAsset ||
        song.artistIsUploader || song.title.trim().isEmpty ||
        song.artist.trim().isEmpty || duration.inSeconds <= 0) return null;
    final origin = Uri.tryParse(_origin);
    if (origin == null || origin.scheme != 'https' ||
        origin.host.isEmpty || origin.userInfo.isNotEmpty) return null;
    try {
      final request = http.Request('POST', origin.resolve('/v1/artwork/paxsenix/canvas'))
        ..followRedirects = false
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode({
          'provider': 'spotify',
          'title': song.title,
          'artist': song.artist,
          'album': song.album,
          'duration': duration.inSeconds,
        });
      final response = await client.send(request).timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) return null;
      final bytes = <int>[];
      await for (final chunk in response.stream.timeout(const Duration(seconds: 2))) {
        if (bytes.length + chunk.length > 8192) return null;
        bytes.addAll(chunk);
      }
      return parseResponse(jsonDecode(utf8.decode(bytes)));
    } catch (_) {
      return null;
    }
  }
}

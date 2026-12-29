import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/app_preferences.dart';
import 'package:soulstream/services/legacy_spotify_canvas_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Canvas is opt-in and persists the explicit setting', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = AppPreferences.instance;
    await prefs.init();
    expect(prefs.spotifyCanvas, isFalse);
    await prefs.setSpotifyCanvas(true);
    expect(prefs.spotifyCanvas, isTrue);
    await prefs.init();
    expect(prefs.spotifyCanvas, isTrue);
    await prefs.setSpotifyCanvas(false);
  });

  test('Canvas parser requires HTTPS Spotify host and valid track identity', () {
    final response = {
      'canvasUrl':'https://canvaz.scdn.co/synthetic.mp4',
      'trackUri':'spotify:track:abcdefghijklmnopqrstuv',
    };
    expect(LegacySpotifyCanvasService.parseResponse(response)?.host, 'canvaz.scdn.co');
    expect(LegacySpotifyCanvasService.parseResponse({...response,
      'canvasUrl':'https://example.org/synthetic.mp4'}),isNull);
    expect(LegacySpotifyCanvasService.parseResponse({...response,
      'trackUri':'spotify:artist:abcdefghijklmnopqrstuv'}),isNull);
  });

  test('Canvas lookup calls only the SoulStream server and carries no API key', () async {
    final client = MockClient((request) async {
      expect(request.method,'POST');
      expect(request.url.path,'/v1/artwork/paxsenix/canvas');
      expect(request.headers['Authorization'],isNull);
      expect(jsonDecode(request.body)['title'],'Synthetic song');
      return http.Response(jsonEncode({
        'canvasUrl':'https://canvaz.scdn.co/synthetic.mp4',
        'trackUri':'spotify:track:abcdefghijklmnopqrstuv',
      }),200);
    });
    const song = Song(id:'demo',title:'Synthetic song',artist:'Synthetic artist',
      album:'Synthetic album',imageUrl:'',audioUrl:'',duration:Duration(seconds:120));
    expect(await LegacySpotifyCanvasService.lookup(client,song,song.duration),isNotNull);
    client.close();
  });

  test('Canvas uses verified artist credits instead of uploader metadata', () async {
    final client = MockClient((request) async {
      expect(jsonDecode(request.body)['artist'], 'Verified artist');
      return http.Response('', 404);
    });
    const song = Song(id:'demo',title:'Synthetic song',artist:'Uploader',
      artistIsUploader:true, artistCredits:[RecordingArtistCredit(name:'Verified artist')],
      album:'Synthetic album',imageUrl:'',audioUrl:'',duration:Duration(seconds:120));
    expect(await LegacySpotifyCanvasService.lookup(client,song,song.duration),isNull);
    client.close();
  });

  test('Canvas backs off on quota and transient errors, not missing tracks', () async {
    const song = Song(id:'demo',title:'Synthetic song',artist:'Synthetic artist',
      album:'Synthetic album',imageUrl:'',audioUrl:'',duration:Duration(seconds:120));
    for (final result in [(429, 60), (503, 15), (404, 0)]) {
      final client = MockClient((_) async => http.Response('', result.$1));
      final lookup = await LegacySpotifyCanvasService.lookupDetailed(client, song, song.duration);
      expect(lookup.uri, isNull);
      expect(lookup.retryAfter?.inSeconds ?? 0, result.$2);
      client.close();
    }
  });
}

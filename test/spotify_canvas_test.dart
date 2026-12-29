import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/models/song.dart';
import 'package:soulstream/services/app_preferences.dart';
import 'package:soulstream/services/spotify_canvas_service.dart';

const song = Song(id:'demo',title:'Synthetic song (Official Video)',
  artist:'Verified artist',album:'Synthetic album',imageUrl:'',audioUrl:'',
  duration:Duration(seconds:120));
http.Response response(Object data) => http.Response(jsonEncode(data), 200);
Map<String,Object> track(String artist, String title, String album, String cover) =>
  {'title':title, 'artists':[{'name':artist}],
   'album':{'title':album,'videoCover':cover}};
const cover = 'abcdef12-3456-7890-abcd-ef1234567890';
const tidalUrl = 'https://resources.tidal.com/videos/abcdef12/3456/7890/abcd/ef1234567890/1280x1280.mp4';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SpotifyCanvasService.resetCache();
    SharedPreferences.setMockInitialValues({});
  });

  test('Canvas stays opt-in and persists the explicit setting', () async {
    final prefs = AppPreferences.instance;
    await prefs.init();
    expect(prefs.spotifyCanvas, isFalse);
    await prefs.setSpotifyCanvas(true);
    expect(prefs.spotifyCanvas, isTrue);
    await prefs.init();
    expect(prefs.spotifyCanvas, isTrue);
    await prefs.setSpotifyCanvas(false);
  });

  test('Spotify URI parser rejects foreign hosts and malformed identity', () {
    final result = {
      'canvasUrl':'https://canvaz.scdn.co/synthetic.mp4',
      'trackUri':'spotify:track:abcdefghijklmnopqrstuv',
    };
    expect(SpotifyCanvasService.parseResponse(result)?.host, 'canvaz.scdn.co');
    expect(SpotifyCanvasService.parseResponse({...result,'canvasUrl':'https://example.org/synthetic.mp4'}),isNull);
    expect(SpotifyCanvasService.parseResponse({...result,'trackUri':'spotify:artist:abcdefghijklmnopqrstuv'}),isNull);
  });

  test('v330 backend remains the first source, new providers only on miss', () async {
    int calls = 0;
    final client = MockClient((request) async {
      calls++;
      expect(request.url.path,'/v1/artwork/paxsenix/canvas');
      return response({'canvasUrl':'https://canvaz.scdn.co/v330.mp4',
        'trackUri':'spotify:track:abcdefghijklmnopqrstuv'});
    });
    expect((await SpotifyCanvasService.lookup(client,song,song.duration))?.path,'/v330.mp4');
    expect(calls,1);
    client.close();
  });

  test('Apple misses, Tidal rejects incorrect artist and edition, then returns a matching cover', () async {
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add(request.url.host);
      expect(request.headers['Authorization'], isNull);
      if (request.url.host == 'music.apple.com') return http.Response('',404);
      if (request.url.host == 'api.tidal.com') return response({'tracks':{'items':[
        track('Unrelated artist','Synthetic song','Synthetic album',cover),
        track('Verified artist','Synthetic song','Other album',cover),
        track('Verified artist','Synthetic song','Synthetic album',cover),
      ]}});
      fail('Unexpected provider request: '+request.url.host);
    });
    expect((await SpotifyCanvasService.lookup(client,song,song.duration,includeLegacy:false)).toString(),tidalUrl);
    expect(calls,['music.apple.com','api.tidal.com']);
    expect((await SpotifyCanvasService.lookup(client,song,song.duration,includeLegacy:false)).toString(),tidalUrl);
    expect(calls.length,2);
    client.close();
  });

  test('Apple editorial HLS artwork uses matching metadata and exposes alternate', () async {
    String segment(Object data) => base64Url.encode(utf8.encode(jsonEncode(data))).replaceAll('=','');
    final jwt = segment({'kid':'WebPlayKid'})+'.'+
      segment({'iss':'AMPWebPlay','exp':DateTime.now().add(const Duration(hours:1)).millisecondsSinceEpoch~/1000})+'.signature';
    final client = MockClient((request) async {
      if (request.url.host == 'music.apple.com' && request.url.path == '/us/browse') {
        return http.Response('<script src="/assets/index-abc.js"></script>',200);
      }
      if (request.url.host == 'music.apple.com') return http.Response(jwt,200);
      if (request.url.host == 'amp-api.music.apple.com') {
        expect(request.headers['Authorization'],'Bearer '+jwt);
        return response({'results':{'songs':{'data':[
          {'attributes':{'name':'Synthetic song','artistName':'Verified artist','albumName':'Synthetic album',
            'editorialVideo':{'motionDetailSquare':{'video':'https://video.mzstatic.com/test.m3u8'},
              'motionDetailTall':{'video':'https://video.mzstatic.com/alternate.m3u8'}}}},
        ]}}});
      }
      fail('Unexpected source');
    });
    final clip = await SpotifyCanvasService.lookupClip(client,song,song.duration,includeLegacy:false);
    expect(clip?.uri.path,'/test.m3u8');
    expect(clip?.alternate?.path,'/alternate.m3u8');
    client.close();
  });

  test('Community falls back only to a matched safe video and does not need Spotify login', () async {
    final client = MockClient((request) async {
      if (request.url.host == 'vivimusicanvas.mkmdevilmi.workers.dev') {
        return response({'items':[
          {'song':'Synthetic song','artist':'Verified artist','album':'Synthetic album','url':'https://127.0.0.1/no.mp4'},
          {'song':'Synthetic song','artist':'Wrong artist','album':'Synthetic album','url':'https://canvaz.scdn.co/no.mp4'},
          {'song':'Synthetic song','artist':'Verified artist','album':'Synthetic album','url':'https://canvaz.scdn.co/yes.mp4'},
        ]});
      }
      expect(request.url.host, anyOf('music.apple.com','api.tidal.com'));
      return http.Response('',404);
    });
    expect((await SpotifyCanvasService.lookup(client,song,song.duration,includeLegacy:false))?.path,'/yes.mp4');
    client.close();
  });

  test('Spotify fallback uses existing session only on Spotify and verifies track identity', () async {
    final client = MockClient((request) async {
      final host = request.url.host;
      if (host == 'api-partner.spotify.com') {
        expect(request.headers['Authorization'],'Bearer fixture-session');
        if (request.url.path == '/pathfinder/v1/query') return response({});
        expect(jsonDecode(request.body)['variables']['trackUri'],
            'spotify:track:abcdefghijklmnopqrstuv');
        return response({'data':{'trackUnion':{'canvas':{'url':'https://canvaz.scdn.co/fixture.mp4'}}}});
      }
      if (host == 'api.spotify.com') return response({'tracks':{'items':[
        {'name':'Synthetic song','artists':[{'name':'Wrong artist'}],
          'album':{'name':'Synthetic album'},'uri':'spotify:track:zzzzzzzzzzzzzzzzzzzzzz'},
        {'name':'Synthetic song','artists':[{'name':'Verified artist'}],
          'album':{'name':'Synthetic album'},'uri':'spotify:track:abcdefghijklmnopqrstuv'},
      ]}});
      expect(request.headers['Authorization'],isNull);
      return http.Response('',404);
    });
    final clip = await SpotifyCanvasService.lookupClip(client,song,song.duration,
      includeLegacy:false, spotifySession: () async => (bearer:'fixture-session',clientToken:'fixture-client'));
    expect(clip?.uri.path,'/fixture.mp4');
    client.close();
  });

  test('No lookup on uploader-only metadata, no extra requests after cancellation', () async {
    var calls = 0;
    final client = MockClient((_) async {calls++; return http.Response('',404);});
    const uploader = Song(id:'uploader',title:'Synthetic song',artist:'Uploader',
      album:'',imageUrl:'',audioUrl:'',duration:Duration(seconds:120),artistIsUploader:true);
    expect(await SpotifyCanvasService.lookup(client,uploader,uploader.duration),isNull);
    expect(await SpotifyCanvasService.lookupClip(client,song,song.duration,isActive:()=>false),isNull);
    expect(calls,0);
    client.close();
  });
}

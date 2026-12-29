import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/song.dart';
import 'spotify_cookie_service.dart';
import 'legacy_spotify_canvas_service.dart';

/// A video result from a catalog matched to the current recording.
class CanvasClip {
  const CanvasClip(this.uri, {this.alternate});
  final Uri uri;
  final Uri? alternate;
}

/// Multi-catalog artwork for the full player. No audio or playback changes.
/// Uses the existing Spotify sign-in, never a shared or embedded login secret.
class SpotifyCanvasService {
  static const _timeout = Duration(seconds: 4);
  static final _cache = <String, ({CanvasClip? clip, DateTime until})>{};
  static String? _appleBearer;
  static DateTime _appleExpiry = DateTime.fromMillisecondsSinceEpoch(0);
  static DateTime _appleRetry = DateTime.fromMillisecondsSinceEpoch(0);
  static List<dynamic>? _community;
  static DateTime _communityExpiry = DateTime.fromMillisecondsSinceEpoch(0);
  static final _spotifyId = RegExp(r'^spotify:track:[A-Za-z0-9]{22}$');
  static const _spotifyHash = '575138ab27cd5c1b3e54da54d0a7cc8d85485402de26340c2145f0f6bb5e7a9f';

  @visibleForTesting
  static void resetCache() {
    _cache.clear();
    _appleBearer = null;
    _appleExpiry = DateTime.fromMillisecondsSinceEpoch(0);
    _appleRetry = DateTime.fromMillisecondsSinceEpoch(0);
    _community = null;
    _communityExpiry = DateTime.fromMillisecondsSinceEpoch(0);
  }

  static Map<String, dynamic> _map(Object? data) =>
      data is Map<String, dynamic> ? data : const {};
  static List<dynamic> _list(Object? data) => data is List ? data : const [];
  static String _str(Object? data) => data is String ? data : '';
  static String _clean(String text) => text
      .replaceAll(RegExp(r'\((?:from|official|lyrical|video|audio)[^)]*\)|\[[^\]]*\]', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'\b(?:official music video|official video|official audio|lyrical|full song|4k video)\b', caseSensitive: false), ' ')
      .split(' | ').first.replaceAll(RegExp(r'\s+'), ' ').trim();
  static String _key(String s) => _clean(s).toLowerCase()
      .replaceAll(RegExp(r'[\s.,!?:;()\[\]{}|/_-]+'), ' ').trim();

  static bool _matches(Song song, String title, Iterable<String> artists,
      {String? album}) {
    final wantTitle = _key(song.title);
    if (wantTitle.isEmpty || _key(title) != wantTitle) return false;
    final want = song.displayArtistCredits.map((c) => _key(c.name)).where((s) => s.isNotEmpty).toList();
    final got = artists.map(_key).where((s) => s.isNotEmpty).toSet();
    if (want.isEmpty || got.isEmpty) return false;
    final joined = got.join(' ');
    if (!want.every((s) => got.contains(s) ||
        (' '+joined+' ').contains(' '+s+' '))) return false;
    final expected = _key(song.album);
    final received = _key(album ?? '');
    return expected.isEmpty || received.isEmpty || expected == received;
  }

  static bool _host(String host, String domain) =>
      host == domain || host.endsWith('.' + domain);
  static Uri? _video(Object? value) {
    final uri = Uri.tryParse(_str(value));
    if (uri == null || uri.scheme != 'https' || uri.port != 443 ||
        uri.userInfo.isNotEmpty || uri.host.isEmpty) return null;
    final host = uri.host;
    if (!(_host(host, 'scdn.co') || _host(host, 'spotifycdn.com') ||
        _host(host, 'mzstatic.com') || _host(host, 'apple.com') ||
        host == 'resources.tidal.com' ||
        host == 'vivimusicanvas.mkmdevilmi.workers.dev')) return null;
    final path = uri.path.toLowerCase();
    if (!path.endsWith('.mp4') && !path.endsWith('.m3u8')) return null;
    return uri;
  }

  static Uri? parseResponse(Object? value) {
    final data = _map(value);
    if (!_spotifyId.hasMatch(_str(data['trackUri']))) return null;
    final uri = _video(data['canvasUrl']);
    return uri != null && (_host(uri.host, 'scdn.co') ||
        _host(uri.host, 'spotifycdn.com')) ? uri : null;
  }

  static Future<List<int>?> _request(http.Client client, Uri uri,
      {Map<String, String> headers = const {}, Object? body, int limit = 1024 * 1024}) async {
    if (uri.scheme != 'https' || uri.port != 443 || uri.userInfo.isNotEmpty) return null;
    try {
      final req = http.Request(body == null ? 'GET' : 'POST', uri)
        ..followRedirects = false
        ..headers.addAll(headers);
      if (body is String) req.body = body;
      if (body is List<int>) req.bodyBytes = body;
      final resp = await client.send(req).timeout(_timeout);
      if (resp.statusCode != 200) {
        await resp.stream.listen((_) {}).cancel();
        return null;
      }
      final bytes = <int>[];
      await for (final block in resp.stream.timeout(_timeout)) {
        if (bytes.length + block.length > limit) return null;
        bytes.addAll(block);
      }
      return bytes;
    } catch (_) {
      return null;
    }
  }

  static Future<String?> _text(http.Client client, Uri uri,
      {Map<String, String> headers = const {}, Object? body, int limit = 1024 * 1024}) async {
    final data = await _request(client, uri, headers: headers, body: body, limit: limit);
    return data == null ? null : utf8.decode(data, allowMalformed: true);
  }
  static Future<Map<String, dynamic>> _json(http.Client client, Uri uri,
      {Map<String, String> headers = const {}, Object? body}) async {
    final data = await _text(client, uri, headers: headers, body: body);
    if (data == null) return const {};
    try { return _map(jsonDecode(data)); } catch (_) { return const {}; }
  }

  static String _term(Song s) => [_clean(s.title), s.displayArtist, _clean(s.album)]
      .where((v) => v.isNotEmpty).join(' ');
  static String _country() {
    final value = PlatformDispatcher.instance.locale.countryCode ?? 'US';
    return RegExp(r'^[A-Za-z]{2}$').hasMatch(value) ? value.toUpperCase() : 'US';
  }

  static Future<String?> _appleToken(http.Client client) async {
    final now = DateTime.now();
    if (_appleBearer != null && now.isBefore(_appleExpiry)) return _appleBearer;
    if (now.isBefore(_appleRetry)) return null;
    _appleRetry = now.add(const Duration(minutes: 15));
    final html = await _text(client, Uri.https('music.apple.com', '/us/browse'));
    if (html == null) return null;
    final paths = RegExp(r'/assets/index[A-Za-z0-9_~.-]*\.js').allMatches(html)
        .map((m) => m.group(0)!).toSet().take(4);
    for (final path in paths) {
      final script = await _text(client, Uri.https('music.apple.com', path), limit: 10 * 1024 * 1024);
      if (script == null) continue;
      for (final match in RegExp(r'ey[A-Za-z0-9_-]+\.ey[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+').allMatches(script)) {
        final jwt = match.group(0)!;
        try {
          final segments = jwt.split('.');
          final header = _map(jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(segments[0])))));
          final payload = _map(jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(segments[1])))));
          final isCatalog = _str(header['kid']).contains('WebPlayKid') ||
              _str(payload['iss']).contains('AMPWebPlay');
          final seconds = payload['exp'];
          if (!isCatalog || seconds is! num) continue;
          final expires = DateTime.fromMillisecondsSinceEpoch(seconds.toInt()*1000)
              .subtract(const Duration(minutes: 1));
          if (!now.isBefore(expires)) continue;
          _appleBearer = jwt;
          _appleExpiry = expires;
          return jwt;
        } catch (_) { continue; }
      }
    }
    return null;
  }

  static CanvasClip? _appleClip(Object? data) {
    final video = _map(data);
    final candidates = <Uri>[];
    for (final key in ['motionDetailSquare', 'motionSquareVideo1x1',
      'motionDetailRaw', 'motionDetailTall', 'motionTallVideo3x4']) {
      final asset = _map(video[key]);
      for (final field in ['video', 'videoUrl', 'hlsUrl', 'url']) {
        final uri = _video(asset[field]);
        if (uri != null && (_host(uri.host, 'mzstatic.com') || _host(uri.host, 'apple.com')) &&
            !candidates.contains(uri)) candidates.add(uri);
      }
    }
    return candidates.isEmpty ? null : CanvasClip(candidates.first,
        alternate: candidates.length > 1 ? candidates[1] : null);
  }

  static Future<CanvasClip?> _apple(http.Client client, Song song) async {
    final token = await _appleToken(client);
    if (token == null) return null;
    final base = '/v1/catalog/' + _country().toLowerCase();
    final headers = {'Authorization': 'Bearer '+token, 'Origin': 'https://music.apple.com',
      'Referer': 'https://music.apple.com/'};
    final result = await _json(client, Uri.https('amp-api.music.apple.com', base+'/search', {
      'term': _term(song), 'types': 'songs', 'limit':'10', 'extend':'editorialVideo',
      'include':'albums',
    }), headers: headers);
    final songs = _list(_map(_map(result['results'])['songs'])['data']);
    for (final row in songs) {
      final hit = _map(row);
      final attrs = _map(hit['attributes']);
      final album = _str(attrs['albumName']);
      if (!_matches(song, _str(attrs['name']), [_str(attrs['artistName'])], album: album)) continue;
      final inline = _appleClip(attrs['editorialVideo']);
      if (inline != null) return inline;
      final relations = _list(_map(_map(hit['relationships'])['albums'])['data']);
      final id = relations.isEmpty ? '' : _str(_map(relations.first)['id']);
      if (!RegExp(r'^\d+$').hasMatch(id)) continue;
      final record = await _json(client, Uri.https('amp-api.music.apple.com',
          base+'/albums/'+id, {'extend':'editorialVideo'}), headers: headers);
      final data = _list(record['data']);
      if (data.isEmpty) continue;
      final albumAttrs = _map(_map(data.first)['attributes']);
      if (album.isNotEmpty && _key(_str(albumAttrs['name'])) != _key(album)) continue;
      final clip = _appleClip(albumAttrs['editorialVideo']);
      if (clip != null) return clip;
    }
    return null;
  }

  static Future<CanvasClip?> _tidal(http.Client client, Song song) async {
    final result = await _json(client, Uri.https('api.tidal.com', '/v1/search', {
      'query':_term(song), 'limit':'10', 'types':'TRACKS', 'countryCode':_country(),
    }), headers: const {'X-Tidal-Token':'vNVdglQOjFJJGG2U'});
    for (final row in _list(_map(result['tracks'])['items'])) {
      final hit = _map(row);
      final album = _map(hit['album']);
      final artists = _list(hit['artists']).map((a)=>_str(_map(a)['name']));
      if (!_matches(song, _str(hit['title']), artists, album:_str(album['title']))) continue;
      final id = _str(album['videoCover']);
      if (!RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$').hasMatch(id)) continue;
      final uri = _video('https://resources.tidal.com/videos/'+id.replaceAll('-', '/')+'/1280x1280.mp4');
      if (uri != null) return CanvasClip(uri);
    }
    return null;
  }

  static Future<CanvasClip?> _communityLookup(http.Client client, Song song) async {
    final now = DateTime.now();
    if (_community == null || !now.isBefore(_communityExpiry)) {
      final response = await _json(client,
          Uri.https('vivimusicanvas.mkmdevilmi.workers.dev', '/canvas.json'));
      _community = response.isEmpty ? _community ?? [] : _list(response['items']);
      _communityExpiry = now.add(Duration(minutes: response.isEmpty ? 2 : 30));
    }
    for (final row in _community ?? const []) {
      final entry = _map(row);
      if (!_matches(song, _str(entry['song']), [_str(entry['artist'])], album: _str(entry['album']))) continue;
      final uri = _video(entry['url']);
      if (uri != null) return CanvasClip(uri);
    }
    return null;
  }

  static String? _trackUri(Map<String, dynamic> record) {
    final raw = _str(record['uri']);
    final value = raw.isNotEmpty ? raw : 'spotify:track:'+_str(record['id']);
    return _spotifyId.hasMatch(value) ? value : null;
  }
  static Future<String?> _spotifyTrack(http.Client client, Song song,
      Map<String, String> headers) async {
    final pf = await _json(client, Uri.https('api-partner.spotify.com', '/pathfinder/v1/query', {
      'operationName':'searchTracks',
      'variables':jsonEncode({'searchTerm':_term(song),'offset':0,'limit':10,
        'numberOfTopResults':5,'includeAudiobooks':false,'includePreReleases':false}),
      'extensions':jsonEncode({'persistedQuery':{'version':1,
        'sha256Hash':'bc1ca2fcd0ba1013a0fc88e6cc4f190af501851e3dafd3e1ef85840297694428'}}),
    }), headers:headers);
    final tracks = _list(_map(_map(_map(pf['data'])['searchV2'])['tracksV2'])['items']);
    for (final item in tracks) {
      final row = _map(_map(_map(item)['item'])['data']);
      final artists = _list(_map(row['artists'])['items']).map((a)=>
          _str(_map(_map(a)['profile'])['name']));
      if (!_matches(song, _str(row['name']), artists,
          album:_str(_map(row['albumOfTrack'])['name']))) continue;
      final uri = _trackUri(row);
      if (uri != null) return uri;
    }
    final result = await _json(client, Uri.https('api.spotify.com', '/v1/search', {
      'q':_term(song), 'type':'track', 'limit':'10',
    }), headers:headers);
    for (final item in _list(_map(result['tracks'])['items'])) {
      final row = _map(item);
      if (!_matches(song, _str(row['name']),
          _list(row['artists']).map((a)=>_str(_map(a)['name'])),
          album:_str(_map(row['album'])['name']))) continue;
      final uri = _trackUri(row);
      if (uri != null) return uri;
    }
    return null;
  }

  static Future<({String bearer, String? clientToken})?> _session() async {
    if (!await SpotifyCookieService.hasConnectedSession()) return null;
    final bearer = await SpotifyCookieService.getValidAccessToken(requireCurrentSession: true);
    if (bearer == null) return null;
    return (bearer: bearer, clientToken: await SpotifyCookieService.getSavedClientToken());
  }

  static Future<CanvasClip?> _spotify(http.Client client, Song song,
      Future<({String bearer, String? clientToken})?> Function() session) async {
    final auth = await session();
    if (auth == null) return null;
    final bearer = auth.bearer;
    final clientToken = auth.clientToken;
    final headers = {'Authorization':'Bearer '+bearer, 'Accept':'application/json',
      'App-platform':'WebPlayer', if (clientToken != null) 'Client-Token':clientToken};
    final track = await _spotifyTrack(client, song, headers);
    if (track == null) return null;
    final payload = jsonEncode({
      'operationName':'canvas', 'variables':{'trackUri':track},
      'extensions':{'persistedQuery':{'version':1, 'sha256Hash':_spotifyHash}},
    });
    final reply = await _json(client, Uri.https('api-partner.spotify.com', '/pathfinder/v2/query'),
      headers:{...headers, 'Content-Type':'application/json'}, body:payload);
    final canvas = _map(_map(_map(reply['data'])['trackUnion'])['canvas']);
    final uri = _video(canvas['url']);
    if (uri != null && (_host(uri.host,'scdn.co') || _host(uri.host,'spotifycdn.com'))) {
      return CanvasClip(uri);
    }
    // Legacy binary request uses the same already matched track identity.
    final item = utf8.encode(track);
    final bytes = await _request(client,
      Uri.https('spclient.wg.spotify.com', '/canvaz-cache/v0/canvases'),
      headers:{...headers, 'Accept':'application/protobuf', 'Content-Type':'application/protobuf'},
      body:<int>[10,item.length+2,10,item.length,...item], limit:256*1024);
    if (bytes == null) return null;
    final contents = latin1.decode(bytes);
    final found = RegExp(r'https://[A-Za-z0-9./_~%?=&-]+\.mp4').allMatches(contents)
        .map((m)=>_video(m.group(0))).whereType<Uri>()
        .where((u)=>_host(u.host,'scdn.co') || _host(u.host,'spotifycdn.com')).toSet();
    return found.length == 1 && contents.contains(track) ? CanvasClip(found.single) : null;
  }

  static Future<CanvasClip?> lookupClip(http.Client client, Song song,
      Duration duration, {bool Function()? isActive, bool includeLegacy = true,
      Future<({String bearer, String? clientToken})?> Function()? spotifySession}) async {
    bool active() => isActive?.call() ?? true;
    if (!active() || song.isLiveRadio || song.isAsset ||
        (song.isLocalDevice && song.downloadVideoId.isEmpty && song.youtubeVideoId.isEmpty) ||
        _key(song.title).isEmpty || song.displayArtistCredits.isEmpty) return null;
    final key = [includeLegacy, song.id, _key(song.title), _key(song.displayArtist), _key(song.album)].join('|');
    final now = DateTime.now();
    final cached = _cache[key];
    if (cached != null && now.isBefore(cached.until)) return cached.clip;
    // First preserve the v330 backend's known working recordings. The
    // independent catalogs only run when it has no matched playable clip.
    if (includeLegacy) {
      final result = await LegacySpotifyCanvasService.lookupDetailed(client, song, duration);
      if (!active()) return null;
      if (result.uri != null) {
        final clip = CanvasClip(result.uri!);
        if (_cache.length >= 64) _cache.remove(_cache.keys.first);
        _cache[key] = (clip:clip, until:now.add(const Duration(minutes:10)));
        return clip;
      }
    }
    // Independent sources: catalog motion artwork, video covers, community
    // index and the listener's own Spotify session. A miss never blocks audio.
    for (final provider in <Future<CanvasClip?> Function(http.Client, Song)>[
      _apple, _tidal, _communityLookup,
      (c, s) => _spotify(c, s, spotifySession ?? _session),
    ]) {
      if (!active()) return null;
      CanvasClip? clip;
      try {
        clip = await provider(client,song).timeout(const Duration(seconds: 10));
      } catch (_) { /* Decorative only: move on to the next provider. */ }
      if (!active()) return null;
      if (clip != null) {
        if (_cache.length >= 64) _cache.remove(_cache.keys.first);
        _cache[key] = (clip:clip, until:now.add(const Duration(minutes:10)));
        return clip;
      }
    }
    // Keep misses short: late album metadata changes the key and can retry.
    if (active()) {
      if (_cache.length >= 64) _cache.remove(_cache.keys.first);
      _cache[key] = (clip:null, until:now.add(const Duration(seconds:30)));
    }
    return null;
  }

  static Future<Uri?> lookup(http.Client client, Song song, Duration duration,
      {bool includeLegacy = true}) async =>
      (await lookupClip(client,song,duration,includeLegacy:includeLegacy))?.uri;
}

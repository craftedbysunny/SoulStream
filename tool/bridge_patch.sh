#!/usr/bin/env bash
# Creates the bridge files and inserts the recovery hook into player_manager.dart.
# Idempotent: safe to run twice.
set -euo pipefail

F=lib/services/player_manager.dart
[ -f "$F" ] || { echo "!! run this from the repo root"; exit 1; }
[ -f pubspec.yaml ] || { echo "!! run this from the repo root"; exit 1; }

mkdir -p bridge

# ---------------------------------------------------------------- bridge/package.json
if [ ! -f bridge/package.json ]; then
cat > bridge/package.json <<'EOF'
{
  "name": "soulstream-audio-bridge",
  "private": true,
  "type": "module",
  "engines": { "node": ">=20" },
  "dependencies": { "youtubei.js": "18.3.0" }
}
EOF
echo "created bridge/package.json"
fi

# ---------------------------------------------------------------- bridge/resolve-audio.js
if [ ! -f bridge/resolve-audio.js ]; then
cat > bridge/resolve-audio.js <<'EOF'
import http from 'node:http';
import { Innertube } from 'youtubei.js';

const PORT = Number(process.env.PORT ?? 8770);
const HOST = process.env.HOST ?? '0.0.0.0';
const CLIENTS = ['YTMUSIC', 'WEB', 'ANDROID'];
const TTL_MS = 5 * 60 * 1000;
const MAX_ENTRIES = 64;
const VIDEO_ID = /^[A-Za-z0-9_-]{11}$/;

const cache = new Map();
let yt = null;
let creating = null;

function session() {
  if (yt) return Promise.resolve(yt);
  if (!creating) {
    creating = Innertube.create({ retrieve_player: true, generate_session_locally: true })
      .then((instance) => (yt = instance))
      .finally(() => (creating = null));
  }
  return creating;
}

function remember(key, entry) {
  if (cache.size >= MAX_ENTRIES) cache.delete(cache.keys().next().value);
  cache.set(key, entry);
}

async function resolveAudio(videoId, low) {
  const key = `${videoId}:${low ? 'low' : 'high'}`;
  const hit = cache.get(key);
  if (hit && hit.expires > Date.now()) return hit;
  cache.delete(key);

  const innertube = await session();
  let last = null;

  for (const client of CLIENTS) {
    try {
      const info = await innertube.getInfo(videoId, { client });
      if (info.playability_status?.status !== 'OK') {
        last = new Error(`playability ${info.playability_status?.status}`);
        continue;
      }
      const format = info.chooseFormat({
        type: 'audio',
        quality: low ? 'bestefficiency' : 'best',
      });
      const url = await format.decipher(innertube.session.player);
      const parsed = new URL(url);
      if (parsed.protocol !== 'https:' || !parsed.hostname.endsWith('.googlevideo.com')) {
        last = new Error('non-googlevideo host');
        continue;
      }
      const serverExpiry = info.streaming_data?.expires?.getTime?.();
      const entry = {
        url,
        mimeType: format.mime_type,
        bitrate: format.average_bitrate ?? format.bitrate ?? null,
        itag: format.itag,
        expires: Math.min(Date.now() + TTL_MS, serverExpiry ?? Infinity),
      };
      if (entry.expires <= Date.now()) continue;
      remember(key, entry);
      return entry;
    } catch (error) {
      last = error;
    }
  }
  throw last ?? new Error('no audio format');
}

http.createServer(async (req, res) => {
  const send = (code, body) => {
    const payload = JSON.stringify(body);
    res.writeHead(code, {
      'content-type': 'application/json',
      'content-length': Buffer.byteLength(payload),
      'cache-control': 'no-store',
    });
    res.end(payload);
  };

  if (req.method === 'GET' && req.url === '/health') return send(200, { ok: true, session: yt !== null });
  if (req.method !== 'POST' || req.url !== '/audio/resolve') return send(404, { error: 'not found' });

  let raw = '';
  for await (const chunk of req) {
    raw += chunk;
    if (raw.length > 4096) return send(413, { error: 'body too large' });
  }

  let body;
  try { body = JSON.parse(raw || '{}'); } catch { return send(400, { error: 'invalid json' }); }
  if (!VIDEO_ID.test(body.videoId ?? '')) return send(400, { error: 'invalid videoId' });

  try {
    const entry = await resolveAudio(body.videoId, body.lowQuality === true);
    send(200, {
      url: entry.url,
      mimeType: entry.mimeType,
      bitrate: entry.bitrate,
      itag: entry.itag,
      expiresInMs: Math.max(0, entry.expires - Date.now()),
    });
  } catch {
    send(502, { error: 'resolve failed' });
  }
}).listen(PORT, HOST, () => console.log(`resolve-audio on http://${HOST}:${PORT}`));
EOF
echo "created bridge/resolve-audio.js"
fi

# ---------------------------------------------------------------- .gitignore
grep -qxF 'bridge/node_modules/' .gitignore 2>/dev/null || echo 'bridge/node_modules/' >> .gitignore

# ---------------------------------------------------------------- youtube_js_audio_source.dart
if [ ! -f lib/services/youtube_js_audio_source.dart ]; then
cat > lib/services/youtube_js_audio_source.dart <<'EOF'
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
    this.safety = const Duration(seconds: 45),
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
    final cached = _cache[key];
    if (cached != null && cached.expires.isAfter(DateTime.now())) return cached.result;
    _cache.remove(key);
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
      ttl: ttl > safety ? ttl - safety : const Duration(seconds: 30),
    );
  }

  static String? _codec(String mimeType) => switch (mimeType) {
        final value when value.contains('opus') => 'Opus',
        final value when value.contains('mp4a') || value.contains('aac') => 'AAC',
        final value when value.contains('mp3') => 'MP3',
        _ => null,
      };

  void dispose() => _client.close();
}
EOF
echo "created lib/services/youtube_js_audio_source.dart"
fi

# ---------------------------------------------------------------- youtube_stream_recovery.dart
if [ ! -f lib/services/youtube_stream_recovery.dart ]; then
cat > lib/services/youtube_stream_recovery.dart <<'EOF'
import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import 'audio_sources.dart';
import 'youtube_js_audio_source.dart';

/// Bridge address. Kept out of [AudioEndpoint] so the settings enum and its
/// UI stay untouched.
class YouTubeBridgeConfig {
  static const _key = 'soulstream_youtube_bridge_url';
  static const _builtIn = String.fromEnvironment('SOULSTREAM_YOUTUBE_BRIDGE_URL');

  static Future<Uri?> load() async {
    final prefs = await SharedPreferences.getInstance();
    return parse(prefs.getString(_key) ?? _builtIn);
  }

  static Future<void> save(Uri? uri) async {
    final prefs = await SharedPreferences.getInstance();
    if (uri == null) {
      await prefs.setString(_key, '');
      return;
    }
    final parsed = parse(uri.toString());
    if (parsed == null) throw ArgumentError('Invalid bridge address');
    await prefs.setString(_key, parsed.toString());
  }

  static Uri? parse(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        uri.host.isEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    final loopback = const {'localhost', '127.0.0.1', '::1'}.contains(uri.host);
    if (uri.scheme != 'https' &&
        !(uri.scheme == 'http' && (loopback || _private(uri.host)))) {
      return null;
    }
    return uri.replace(path: uri.pathSegments.where((segment) => segment.isNotEmpty).join('/'));
  }

  static bool _private(String host) {
    if (host.endsWith('.local')) return true;
    final parts = host.split('.').map(int.tryParse).toList();
    if (parts.length != 4 || parts.contains(null)) return false;
    final a = parts[0]!, b = parts[1]!;
    return a == 10 || (a == 192 && b == 168) || (a == 172 && b >= 16 && b <= 31);
  }
}

typedef RecoveryResult = ({ProviderAudio audio, Duration position});

/// Bounded 403 recovery: two attempts per track, then a cooldown.
class YouTubeStreamRecovery {
  YouTubeStreamRecovery(
    this.bridge, {
    this.maximumAttempts = 2,
    this.cooldown = const Duration(seconds: 20),
  });

  final YouTubeJsAudioSource bridge;
  final int maximumAttempts;
  final Duration cooldown;

  final _attempts = <String, int>{};
  final _blockedUntil = <String, DateTime>{};
  final _inFlight = <String, Future<RecoveryResult?>>{};

  bool available(String videoId) {
    final until = _blockedUntil[videoId];
    if (until != null && until.isAfter(DateTime.now())) return false;
    return (_attempts[videoId] ?? 0) < maximumAttempts;
  }

  void reset(String videoId) {
    _attempts.remove(videoId);
    _blockedUntil.remove(videoId);
  }

  Future<RecoveryResult?> onForbidden(
    String videoId, {
    required Duration position,
    bool lowQuality = false,
  }) {
    final running = _inFlight[videoId];
    if (running != null) return running;
    if (!available(videoId)) return Future.value();

    final used = (_attempts[videoId] ?? 0) + 1;
    _attempts[videoId] = used;

    final future = bridge
        .reacquire(videoId, position: position, lowQuality: lowQuality)
        .then((result) {
      if (result == null && used >= maximumAttempts) {
        _blockedUntil[videoId] = DateTime.now().add(cooldown);
      }
      return result;
    }).whenComplete(() => _inFlight.remove(videoId));

    _inFlight[videoId] = future;
    return future;
  }
}
EOF
echo "created lib/services/youtube_stream_recovery.dart"
fi

# ---------------------------------------------------------------- imports
if ! grep -q 'youtube_stream_recovery.dart' "$F"; then
  L=$(grep -n "import 'youtube_public_client.dart';" "$F" | head -1 | cut -d: -f1)
  [ -n "$L" ] || { echo "!! import anchor not found in $F"; exit 1; }
  awk -v n="$L" 'NR==n{print "import '\''youtube_js_audio_source.dart'\'';"; print "import '\''youtube_stream_recovery.dart'\'';"} {print}' "$F" > "$F.tmp" && mv "$F.tmp" "$F"
  echo "OK  imports inserted after line $L"
else
  echo "OK  imports already present"
fi

# ---------------------------------------------------------------- adapter block
if ! grep -q '_recoverFromForbidden' "$F"; then
  LAST=$(grep -n '^}' "$F" | tail -1 | cut -d: -f1)
  [ -n "$LAST" ] || { echo "!! could not find end of class"; exit 1; }
  cat > /tmp/ss_block.txt <<'EOF'
  // ---- Bridge recovery (403 only; inert when no bridge is configured) ----

  YouTubeJsAudioSource? _bridgeSource;
  YouTubeStreamRecovery? _recovery;
  Future<void>? _recoveryReady;

  Future<void> _initRecovery() async {
    final uri = await YouTubeBridgeConfig.load();
    if (uri == null) return;
    _bridgeSource = YouTubeJsAudioSource(uri);
    _recovery = YouTubeStreamRecovery(_bridgeSource!);
  }

  /// Current engine position, captured before the source is torn down.
  Duration get _enginePosition => /* FILL 1 */;

  /// Swap in the recovered source, then resume at the same spot.
  Future<void> _applyRecoveredSource(Uri uri, Duration position) async {
    /* FILL 2 */
  }

  Future<bool> _recoverFromForbidden(String videoId,
      {required bool lowQuality}) async {
    await (_recoveryReady ??= _initRecovery());
    final recovery = _recovery;
    if (recovery == null || !recovery.available(videoId)) return false;
    final recovered = await recovery.onForbidden(videoId,
        position: _enginePosition, lowQuality: lowQuality);
    if (recovered == null) return false;
    forgetYouTubeFormat(videoId, lowQuality: lowQuality);
    await _applyRecoveredSource(recovered.audio.uri, recovered.position);
    return true;
  }

EOF
  awk -v n="$LAST" 'NR==n{while ((getline line < "/tmp/ss_block.txt") > 0) print line} {print}' "$F" > "$F.tmp" && mv "$F.tmp" "$F"
  echo "OK  adapter block inserted before line $LAST (was the class end brace)"
else
  echo "OK  adapter block already present"
fi

# ---------------------------------------------------------------- dispose
if ! grep -q '_bridgeSource?.dispose()' "$F"; then
  L=$(grep -n 'super.dispose();' "$F" | head -1 | cut -d: -f1)
  if [ -n "$L" ]; then
    IND=$(sed -n "${L}p" "$F" | sed -E 's/^([[:space:]]*).*/\1/')
    awk -v n="$L" -v t="${IND}_bridgeSource?.dispose();" 'NR==n{print t} {print}' "$F" > "$F.tmp" && mv "$F.tmp" "$F"
    echo "OK  dispose line inserted above line $L"
  else
    echo "--  no super.dispose(); add _bridgeSource?.dispose() by hand"
  fi
else
  echo "OK  dispose already present"
fi

# ---------------------------------------------------------------- the hook
if ! grep -q '_recoverFromForbidden(videoId' "$F"; then
  L=$(grep -n 'forgetYouTubeFormat(' "$F" | head -1 | cut -d: -f1)
  if [ -n "$L" ]; then
    IND=$(sed -n "${L}p" "$F" | sed -E 's/^([[:space:]]*).*/\1/')
    awk -v n="$L" -v t="${IND}if (await _recoverFromForbidden(videoId, lowQuality: lowQuality)) return;" 'NR==n{print t} {print}' "$F" > "$F.tmp" && mv "$F.tmp" "$F"
    echo "OK  hook inserted above line $L"
    echo
    echo ">>> SHOW ME THESE LINES:"
    sed -n "$((L-8)),$((L+8))p" "$F" | cat -n
  else
    echo "!! no forgetYouTubeFormat( call in $F — hook not inserted"
  fi
else
  echo "OK  hook already present"
fi

echo
echo "Done. Next: flutter analyze, fix the two FILL bodies."

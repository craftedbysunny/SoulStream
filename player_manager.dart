import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:soulstream/services/audio_sources.dart';
import 'package:soulstream/services/youtube_js_audio_source.dart';

/// Bridge address. Same storage shape as the other optional endpoints, but
/// kept out of [AudioEndpoint] so the settings enum and its UI stay as-is.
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
    // A bridge on the LAN is plain http; anything else must be https.
    if (uri.scheme != 'https' && !(uri.scheme == 'http' && (loopback || _private(uri.host)))) {
      return null;
    }
    return uri.replace(
        path: uri.pathSegments.where((segment) => segment.isNotEmpty).join('/'));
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

/// Bounded 403 recovery. Two attempts per track, then a cooldown so a track
/// that is genuinely gone stops re-hitting the bridge on every resume.
/// Concurrent 403s for the same track share one in-flight resolve.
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

  /// Call when a track starts playing cleanly, so the budget is fresh.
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

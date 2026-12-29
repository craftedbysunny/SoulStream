import 'dart:async';
import 'package:flutter/services.dart';
import '../models/song.dart';

/// Explicit optional runtime for a production package; the existing preview
/// flag also remains available for isolated device tests. Neither downloads
/// model weights nor changes the saved AutoMix preference.
const originalAutoMixDeviceTest = bool.fromEnvironment(
  'SOULSTREAM_ORIGINAL_AUTOMIX_OPTIONAL_RUNTIME',
  defaultValue: false,
) || bool.fromEnvironment(
  'SOULSTREAM_ORIGINAL_AUTOMIX_DEVICE_TEST',
  defaultValue: false,
);

/// Snapshot of the optional, on-device model installation. Reading status is
/// local-only. Only an explicit download button invokes downloadModels.
class OriginalAutoMixModelStatus {
  const OriginalAutoMixModelStatus({
    this.supported = false, this.present = false, this.downloading = false,
    this.downloadedBytes = 0, this.totalBytes = 342364305, this.error,
  });
  final bool supported, present, downloading;
  final int downloadedBytes, totalBytes;
  final String? error;

  double get progress => totalBytes <= 0
      ? 0.0 : (downloadedBytes / totalBytes).clamp(0.0, 1.0).toDouble();
  factory OriginalAutoMixModelStatus.fromMap(Map? raw) {
    int count(String key, int fallback) {
      final value = raw?[key];
      return value is int && value >= 0 ? value : fallback;
    }
    return OriginalAutoMixModelStatus(
      supported: raw?['supported'] == true,
      present: raw?['present'] == true,
      downloading: raw?['downloading'] == true,
      downloadedBytes: count('downloadedBytes', 0),
      totalBytes: count('totalBytes', 342364305),
      error: raw?['error'] is String ? raw!['error'] as String : null,
    );
  }
}

class OriginalAutoMixModelControl {
  const OriginalAutoMixModelControl();
  static const _channel = MethodChannel('com.soulstream.app/original_automix');

  Future<OriginalAutoMixModelStatus> status() async {
    try {
      return OriginalAutoMixModelStatus.fromMap(
        await _channel.invokeMapMethod<String, dynamic>('status'));
    } on MissingPluginException {
      return const OriginalAutoMixModelStatus();
    } on PlatformException {
      return const OriginalAutoMixModelStatus();
    }
  }
  Future<void> download() => _channel.invokeMethod<void>('downloadModels');
  Future<void> cancelDownload() => _channel.invokeMethod<void>('cancelDownload');
  Future<void> remove() => _channel.invokeMethod<void>('removeModels');
}

class OriginalAutoMixPlan {
  OriginalAutoMixPlan(this.token, this.path, this.start, this.length,
      this.incomingStart, this.incomingEnd, this.releaseEnd,
      this.sourceMap, this.targetMap, this.outgoing, this.incoming);
  final String token, path;
  final Duration start, length;
  final double incomingStart, incomingEnd, releaseEnd;
  final List<double> sourceMap, targetMap;
  final Song outgoing, incoming;
  static const _sampleRate = 44100;
  static Duration frames(num value) =>
      Duration(microseconds: (value * 1000000 / _sampleRate).round());
  Duration sourcePosition(Duration pairPosition) {
    final target = incomingStart +
        (pairPosition - start).inMicroseconds / 1000000;
    return Duration(microseconds:
        (_interpolate(targetMap, sourceMap, target) * 1000000).round());
  }
  Duration renderedPosition(Duration sourcePosition) {
    final target = _interpolate(sourceMap, targetMap,
        sourcePosition.inMicroseconds / 1000000);
    return start + Duration(
        microseconds: ((target - incomingStart) * 1000000).round());
  }
  static double _interpolate(List<double> x, List<double> y, double v) {
    if (v <= x.first) return y.first;
    for (var i = 1; i < x.length; ++i) {
      if (v <= x[i]) {
        final span = x[i] - x[i - 1];
        return span <= 0 ? y[i] :
            y[i - 1] + (v - x[i - 1]) / span * (y[i] - y[i - 1]);
      }
    }
    return y.last;
  }
  static OriginalAutoMixPlan? parse(Map raw, Song a, Song b) {
    if (raw['accepted'] != true) return null;
    try {
    final s = (raw['sourceMap'] as List).map((v) => (v as num).toDouble()).toList();
    final t = (raw['targetMap'] as List).map((v) => (v as num).toDouble()).toList();
    if (s.length < 2 || s.length > 51 || s.length != t.length ||
        !s.first.isFinite || !t.first.isFinite || raw['transitionFrames'] is! num ||
        !(raw['transitionFrames'] as num).isFinite || (raw['transitionFrames'] as num) <= 0) return null;
    for (var i = 1; i < s.length; i++) {
      if (!s[i].isFinite || !t[i].isFinite ||
          s[i] < s[i - 1] || t[i] < t[i - 1]) return null;
    }
    final token = raw['token'], path = raw['path'];
    if (token is! String || !RegExp(r'^[a-f0-9]{32}$').hasMatch(token) ||
        path is! String || !path.startsWith('/')) return null;
    final transitionStart = raw['transitionStartFrame'] as num;
    final warpStart = (raw['incomingWarpStart'] as num).toDouble();
    final warpEnd = (raw['incomingWarpEnd'] as num).toDouble();
    final releaseEnd = (raw['releaseTargetEnd'] as num).toDouble();
    if (!transitionStart.isFinite || transitionStart < 0 ||
        !warpStart.isFinite || !warpEnd.isFinite || !releaseEnd.isFinite ||
        warpStart < 0 || warpEnd <= warpStart || releaseEnd < warpEnd) return null;
    return OriginalAutoMixPlan(token, path,
      frames(transitionStart),
      frames(raw['transitionFrames'] as num),
      warpStart, warpEnd, releaseEnd, s, t, a, b);
    } on TypeError {
      return null;
    } on ArgumentError {
      return null;
    }
  }
}

class OriginalAutoMixCoordinator {
  OriginalAutoMixCoordinator({bool deviceTestEnabled = originalAutoMixDeviceTest})
      : _deviceTestEnabled = deviceTestEnabled;
  final bool _deviceTestEnabled;
  static const _channel = MethodChannel('com.soulstream.app/original_automix');
  int _generation = 0;
  bool _pending = false;
  OriginalAutoMixPlan? _ready;
  bool _modelVerified = false;
  bool get modelVerified => _modelVerified;
  void updateInstalledStatus(bool present) {
    _modelVerified = present;
  }
  OriginalAutoMixPlan? get ready => _ready;

  // The upstream engine requires source PCM. This preparer never downloads
  // material, and does not read an online stream or change queue identity.
  bool eligible(Song a, Song b) => _deviceTestEnabled &&
      a.isLocalDevice && b.isLocalDevice && !a.isYouTube && !b.isYouTube &&
      !a.isLiveRadio && !b.isLiveRadio;

  Future<void> prepare(Song a, Song b, String performance) async {
    if (!eligible(a, b) || _pending || _ready != null) return;
    final token = ++_generation;
    _pending = true;
    try {
      final status = await _channel.invokeMapMethod<String, dynamic>('status');
      if (token != _generation) return;
      _modelVerified = status?['present'] == true;
      if (!_modelVerified) return;
      final map = await _channel.invokeMapMethod<String, dynamic>('prepare',
          {'outgoing': a.audioUrl, 'incoming': b.audioUrl, 'performance': performance});
      if (map == null) return;
      final result = OriginalAutoMixPlan.parse(map, a, b);
      if (token != _generation) {
        if (result != null) await discard(result);
        return;
      }
      _ready = result;
    } on PlatformException {
      // Exact original engine unavailable: existing playback remains in charge.
    } on MissingPluginException {
      // Unsupported platform, no feature activation.
    } finally {
      if (token == _generation) _pending = false;
    }
  }

  OriginalAutoMixPlan? takeIfReady(Song a, Song b, Duration position) {
    final plan = _ready;
    if (plan == null || !identical(plan.outgoing, a) ||
        !identical(plan.incoming, b) || position < plan.start ||
        position > plan.start + const Duration(milliseconds: 150)) return null;
    _ready = null;
    return plan;
  }
  Future<void> discard(OriginalAutoMixPlan p) async {
    try { await _channel.invokeMethod<void>('discard', {'token': p.token}); }
    catch (_) { /* bounded app-private cache cleanup occurs on disposal. */ }
  }
  void cancel() {
    if (!_deviceTestEnabled && !_pending && _ready == null) return;
    _generation++;
    _pending = false;
    final old = _ready;
    _ready = null;
    unawaited(_channel.invokeMethod<void>('cancel').catchError((Object _) {}));
    if (old != null) unawaited(discard(old));
  }
}

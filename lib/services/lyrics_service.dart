import 'dart:async';
import 'dart:convert';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/foundation.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    show YoutubeExplode;

import 'youtube_public_client.dart';

part 'lyrics_formats.dart';
part 'lyrics_providers.dart';

// The historical private visual review is archived separately. Public source
// must never activate its attribution bypass, regardless of build defines.
const privatePrimaryLyricReview = false;

enum LyricsProvider {
  lrcRed('lrc.red', 'Recording match • syllable and word timings'),
  biniLyrics('BiniLyrics', 'Apple timings matched to the recording'),
  betterLyrics('BetterLyrics', 'Word timing from the Better Lyrics catalogue'),
  portato('BetterLyrics Portato', 'QQ Music karaoke timings'),
  lyricsPlus('LyricsPlus', 'Syllable timing from community mirrors'),
  unison('Unison', 'Lyrics contributed by listeners'),
  youtubeCaptions('YouTube captions', 'Captions for the exact video'),
  youtubeMusic('YouTube Music', 'Lyrics tab for the playing video'),
  kugou('KuGou', 'Line timing across languages'),
  lrclib('LRCLIB', 'Line timing by track or catalogue search'),
  genius('Genius', 'Plain text fallback from song pages'),
  paxsenixApple('PaxSenix: Apple Music', 'Synchronized lyrics'),
  paxsenixSpotify('PaxSenix: Spotify', 'Synchronized lyrics'),
  paxsenixMusixmatch('PaxSenix: Musixmatch', 'Synchronized lyrics'),
  simpMusic('SimpMusic', 'Synchronized lyrics for the exact video');

  final String label;
  final String subtitle;
  const LyricsProvider(this.label, this.subtitle);
}

class LyricsSourcesConfig extends ChangeNotifier {
  LyricsSourcesConfig._();
  static final instance = LyricsSourcesConfig._();

  static const _orderKey = 'lyrics_sources_order_v1';
  static const _enabledKey = 'lyrics_sources_enabled_v1';
  static const _prioritizeSyllableKey = 'lyrics_prioritize_syllable_v1';

  List<LyricsProvider> _order = List.of(LyricsProvider.values);
  List<LyricsProvider> get order => List.unmodifiable(_order);

  Set<LyricsProvider> _enabled = Set.of(LyricsProvider.values);
  Set<LyricsProvider> get enabled => Set.unmodifiable(_enabled);
  bool isEnabled(LyricsProvider p) => _enabled.contains(p);

  bool _prioritizeSyllable = true;
  bool get prioritizeSyllable => _prioritizeSyllable;

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedOrder = prefs.getStringList(_orderKey);
      final savedEnabled = prefs.getStringList(_enabledKey);
      LyricsProvider? parse(String name) {
        if (name == 'lrclibExact' || name == 'lrclibSearch') {
          return LyricsProvider.lrclib;
        }
        for (final p in LyricsProvider.values) {
          if (p.name == name) return p;
        }
        return null;
      }

      // Respect explicit choices, including a user disabling all sources.
      _order = {
        ...?savedOrder?.map(parse).whereType<LyricsProvider>(),
        ...LyricsProvider.values,
      }.toList();
      _enabled = savedEnabled == null
          ? Set.of(LyricsProvider.values)
          : savedEnabled.map(parse).whereType<LyricsProvider>().toSet();
      if (_enabled.isNotEmpty && savedOrder != null) {
        _enabled
            .addAll(_order.where((p) => !savedOrder.map(parse).contains(p)));
      }
      LyricsService.clearCache();

      _prioritizeSyllable = prefs.getBool(_prioritizeSyllableKey) ?? true;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _orderKey,
        _order.map((e) => e.name).toList(),
      );
      await prefs.setStringList(
        _enabledKey,
        _enabled.map((e) => e.name).toList(),
      );
      await prefs.setBool(_prioritizeSyllableKey, _prioritizeSyllable);
    } catch (_) {}
  }

  Future<void> reorder(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= _order.length) return;
    if (newIndex > oldIndex) newIndex -= 1;
    if (newIndex < 0 || newIndex >= _order.length || oldIndex == newIndex) {
      return;
    }
    final item = _order.removeAt(oldIndex);
    _order.insert(newIndex, item);
    LyricsService.clearCache();
    notifyListeners();
    await _save();
  }

  Future<void> toggle(LyricsProvider p) async {
    if (_enabled.contains(p)) {
      _enabled.remove(p);
    } else {
      _enabled.add(p);
    }
    LyricsService.clearCache();
    notifyListeners();
    await _save();
  }

  Future<void> setPrioritizeSyllable(bool v) async {
    if (_prioritizeSyllable == v) return;
    _prioritizeSyllable = v;
    LyricsService.clearCache();
    notifyListeners();
    await _save();
  }

  Future<void> resetToDefault() async {
    _order = List.of(LyricsProvider.values);
    _enabled = Set.of(LyricsProvider.values);
    _prioritizeSyllable = true;
    LyricsService.clearCache();
    notifyListeners();
    await _save();
  }
}

class LyricWord {
  final Duration timestamp;
  final String text;

  /// Absolute provider-supplied end, not an estimated syllable duration.
  final Duration? endTimestamp;

  const LyricWord({
    required this.timestamp,
    required this.text,
    this.endTimestamp,
  });
}

class LyricLine {
  final Duration timestamp;
  final String text;
  final List<LyricWord> words;
  // Optional explicit provider boundary, never inferred from lyric length.
  final Duration? endTimestamp;

  // Only explicit, unambiguous source annotations. Blank lines, music
  // symbols, an ordinary "[Intro]", or time gaps are not evidence that
  // vocals are absent.
  static final _instrumentalAnnotation = RegExp(
    r'^(?:\[\s*instrumental(?:\s+(?:break|intro|outro|interlude|solo|music))?\s*\]|\(\s*instrumental(?:\s+(?:break|intro|outro|interlude|solo|music))?\s*\))$',
    caseSensitive: false,
  );

  bool get isInstrumentalMarker =>
      _instrumentalAnnotation.hasMatch(text.trim());

  bool get hasWordTiming {
    if (isInstrumentalMarker ||
        words.isEmpty ||
        timestamp < Duration.zero ||
        text.trim().isEmpty ||
        words.first.timestamp < timestamp ||
        words.map((word) => word.text).join().trim() != text.trim() ||
        (endTimestamp != null && endTimestamp! <= timestamp)) {
      return false;
    }
    var observedInterval = endTimestamp != null &&
        words.any((word) => word.timestamp < endTimestamp!);
    Duration? next;
    for (var i = words.length - 1; i >= 0; i--) {
      final word = words[i];
      if (i + 1 < words.length) {
        final following = words[i + 1].timestamp;
        if (word.timestamp > following) return false;
        if (word.timestamp < following) next = following;
      }
      final lineEnd = endTimestamp;
      if (lineEnd != null &&
          (word.timestamp > lineEnd ||
              (word.timestamp == lineEnd && word.text.trim().isNotEmpty))) {
        return false;
      }
      if (next != null) observedInterval = true;
      final end = word.endTimestamp;
      if (end != null) {
        if (end <= word.timestamp ||
            (lineEnd != null && end > lineEnd) ||
            (next != null && end > next)) {
          return false;
        }
        observedInterval = true;
      }
    }
    // A lone explicit fragment with an observed end genuinely has an
    // interval. A lone timestamp alone supplies only line timing.
    return observedInterval;
  }

  /// Next actually supplied onset (skips simultaneous fragments).
  Duration? nextDistinctWordStart(int index) {
    if (index < 0 || index >= words.length) return null;
    for (var i = index + 1; i < words.length; i++) {
      if (words[i].timestamp > words[index].timestamp)
        return words[i].timestamp;
    }
    return null;
  }

  /// Prefer a provider-supplied absolute end. Otherwise use the next distinct
  /// observed onset or a known line end. No synthetic terminal duration.
  Duration? wordEndAt(int index) {
    if (index < 0 || index >= words.length || !hasWordTiming) return null;
    final word = words[index];
    final end =
        word.endTimestamp ?? nextDistinctWordStart(index) ?? endTimestamp;
    return end != null && end > word.timestamp ? end : null;
  }

  const LyricLine({
    required this.timestamp,
    required this.text,
    this.words = const [],
    this.endTimestamp,
  });
}

/// Evidence returned by the provider, independent of the timing format.
enum LyricsMatch { query, metadata, recording }

class LyricsResult {
  final LyricsMatch match;
  final List<LyricLine> syncedLines;
  final String plainLyrics;
  final bool isSynced;
  final LyricsProvider? provider;
  final String credit;
  final Uri? link;
  final Uri? authorLink;
  final bool _instrumentalTrack;

  /// Only an explicit flag carried by the exact matched recording and
  /// containing no conflicting lyrics. No title-based inference.
  bool get verifiedInstrumentalTrack =>
      _instrumentalTrack &&
      provider == LyricsProvider.lrclib &&
      match == LyricsMatch.recording &&
      syncedLines.isEmpty &&
      plainLyrics.trim().isEmpty;

  bool verifiedInstrumentalAt(Duration position, {Duration? trackDuration}) {
    if (match != LyricsMatch.recording || position < Duration.zero)
      return false;
    if (verifiedInstrumentalTrack) {
      return trackDuration != null &&
          trackDuration >= const Duration(seconds: 1) &&
          position < trackDuration;
    }
    return LyricsService.verifiedInstrumentalAt(
      syncedLines,
      position,
      trackDuration: trackDuration,
    );
  }

  /// A display cue indicates either a source-verified instrumental
  /// section or a known inter-line interval. The latter is NOT proof
  /// from audio that no vocals are present; never use it for metadata.
  bool displayGapCueAt(Duration position, {Duration? trackDuration}) {
    if (verifiedInstrumentalAt(position, trackDuration: trackDuration)) {
      return true;
    }
    return match == LyricsMatch.recording &&
        isSynced &&
        LyricsService.displayGapCueAt(
          syncedLines,
          position,
          trackDuration: trackDuration,
        );
  }

  /// A visual waiting cue before the current synced document's first
  /// actual lyric onset. This is not audio-based instrumental recognition.
  bool displayIntroCueAt(Duration position, {Duration? trackDuration}) {
    if (!isSynced ||
        position < Duration.zero ||
        (trackDuration != null &&
            (trackDuration <= Duration.zero || position >= trackDuration))) {
      return false;
    }
    Duration? first;
    for (final line in syncedLines) {
      if (!LyricsService._isGapSungLine(line) || line.timestamp < Duration.zero)
        continue;
      if (first == null || line.timestamp < first) first = line.timestamp;
    }
    return first != null &&
        first > const Duration(milliseconds: 500) &&
        (trackDuration == null || first <= trackDuration) &&
        position < first;
  }

  /// Estimated *visual* transition only, never evidence of a vocal end
  /// or of instrumental audio. Exact source cues always take precedence.
  bool estimatedDisplayGapCueAt(Duration position, {Duration? trackDuration}) =>
      match == LyricsMatch.recording &&
      isSynced &&
      !displayGapCueAt(position, trackDuration: trackDuration) &&
      LyricsService.estimatedDisplayGapCueAt(syncedLines, position,
          trackDuration: trackDuration);

  // Optional in-memory compact-only recording alternative. The primary
  // result remains intact for expanded lyrics and required attribution.
  final LyricsResult? compactAlternative;

  /// Now Playing keeps the available synchronized lyric preview. Prefer a
  /// verified independent alternative when present; otherwise retain the
  /// original result. Dedicated Lyrics retains source attribution.
  LyricsResult? get compactPreview => nowPlayingPreview;

  LyricsResult? get nowPlayingPreview {
    if (!needsCredit) return this;
    final candidate = compactAlternative;
    if (candidate == null) return this;
    return LyricsService._equivalentCreditOptional(candidate, this) &&
            LyricsSourcesConfig.instance.isEnabled(candidate.provider!)
        ? candidate
        : this;
  }

  // These two catalogues require links where their lyrics are displayed.
  // BiniLyrics can resolve its documents directly through lrc.red.
  String get creditLabel => switch (link?.host) {
        'lrc.red' => 'lrc.red',
        'unison.betterlyrics.org' => 'Lyrics from Unison',
        _ => switch (provider) {
            LyricsProvider.lrcRed => 'lrc.red',
            LyricsProvider.unison => 'Lyrics from Unison',
            _ => '',
          },
      };
  Uri? get requiredCreditLink => switch (creditLabel) {
        'lrc.red' => link?.host == 'lrc.red' ? link : Uri.https('lrc.red', '/'),
        'Lyrics from Unison' => link?.host == 'unison.betterlyrics.org'
            ? link
            : Uri.https('unison.betterlyrics.org', '/'),
        _ => null,
      };
  bool get needsCredit => creditLabel.isNotEmpty;

  bool get hasWords => syncedLines.any((line) => line.hasWordTiming);
  int get _rank =>
      match.index * 3 +
      (hasWords
          ? 2
          : isSynced
              ? 1
              : 0);

  LyricsResult attributed(
    LyricsProvider source, {
    String? by,
    Uri? url,
    Uri? author,
    LyricsMatch? confidence,
  }) =>
      LyricsResult(
        syncedLines: syncedLines,
        plainLyrics: plainLyrics,
        isSynced: isSynced,
        provider: source,
        match: confidence ?? match,
        credit: by ?? credit,
        link: url ?? link,
        authorLink: author ?? authorLink,
        compactAlternative: compactAlternative,
        verifiedInstrumentalTrack: verifiedInstrumentalTrack,
      );

  const LyricsResult({
    this.match = LyricsMatch.query,
    this.syncedLines = const [],
    this.plainLyrics = '',
    this.isSynced = false,
    this.provider,
    this.credit = '',
    this.link,
    this.authorLink,
    this.compactAlternative,
    bool verifiedInstrumentalTrack = false,
  }) : _instrumentalTrack = verifiedInstrumentalTrack;

  bool get isEmpty =>
      !verifiedInstrumentalTrack &&
      syncedLines.isEmpty &&
      plainLyrics.trim().isEmpty;
}

typedef _Track = ({
  String title,
  String artist,
  String album,
  int seconds,
  String videoId
});
typedef CaptionLookup = Future<LyricsResult> Function(String videoId);
typedef MusicLookup = Future<http.Response> Function(
    String endpoint, Map<String, Object?> fields);

class LyricsService {
  LyricsService({this.client, this.captions, this.music});

  final http.Client? client;
  final CaptionLookup? captions;
  final MusicLookup? music;
  static final _cache = <(_Track, LyricsProvider?, bool), LyricsResult>{};
  static int _revision = 0;
  int _request = 0;
  http.Client? _active;
  int? _transientFailureRequest;

  static void clearCache() {
    _revision++;
    _cache.clear();
  }

  void cancel() {
    _request++;
    _active?.close();
    _active = null;
  }

  Future<LyricsResult> fetchLyrics({
    required String title,
    required String artist,
    String album = '',
    Duration duration = Duration.zero,
    String videoId = '',
    LyricsProvider? only,
    bool refresh = false,
    bool rankByRecording = false,
    bool retryTransient = false,
    bool Function()? shouldRetry,
  }) async {
    final expectedRequest = _request + 1;
    final revision = _revision;
    Future<LyricsResult> attempt(bool fresh) => _fetchLyricsOnce(
          title: title,
          artist: artist,
          album: album,
          duration: duration,
          videoId: videoId,
          only: only,
          refresh: fresh,
          rankByRecording: rankByRecording,
        );
    final first = await attempt(refresh);
    if (!retryTransient ||
        !first.isEmpty ||
        _request != expectedRequest ||
        _revision != revision ||
        _transientFailureRequest != expectedRequest ||
        !(shouldRetry?.call() ?? true)) return first;
    // Only one delayed retry for transient transport/server errors; no
    // retry for a normal no-lyrics response or rate-limited provider.
    await Future<void>.delayed(const Duration(seconds: 2));
    if (_request != expectedRequest ||
        _revision != revision ||
        !(shouldRetry?.call() ?? true)) return first;
    return attempt(true);
  }

  Future<LyricsResult> _fetchLyricsOnce({
    required String title,
    required String artist,
    required String album,
    required Duration duration,
    required String videoId,
    required LyricsProvider? only,
    required bool refresh,
    required bool rankByRecording,
  }) async {
    cancel();
    _transientFailureRequest = null;
    final track = (
      title: title.trim(),
      artist: artist.trim(),
      album: album.trim(),
      seconds: (duration.inMilliseconds / 1000).round(),
      videoId: RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(videoId) ? videoId : '',
    );
    final key = (track, only, rankByRecording);
    final config = LyricsSourcesConfig.instance;
    final eligible = config.order.where((p) {
      if (!config.isEnabled(p) || (only != null && p != only)) return false;
      if (p == LyricsProvider.youtubeCaptions ||
          p == LyricsProvider.youtubeMusic || p == LyricsProvider.simpMusic) {
        return track.videoId.isNotEmpty;
      }
      return track.title.isNotEmpty && track.artist.isNotEmpty;
    }).toList();
    if (eligible.isEmpty) return const LyricsResult();
    final available = <LyricsResult>[
      for (final entry in _cache.entries)
        if (entry.key.$1 == track) entry.value,
    ];
    final cached = _cache[key];
    if (!refresh && cached != null) {
      if (cached.verifiedInstrumentalTrack &&
          available.any(
              (item) => !item.isEmpty && !item.verifiedInstrumentalTrack)) {
        return const LyricsResult();
      }
      return _withCompactAlternative(cached, available, config);
    }

    final id = _request;
    final revision = _revision;
    final local = client ?? (_active = http.Client());
    final sources = _LyricsSources(local, track, captions, music);
    final preferWords = rankByRecording || config.prioritizeSyllable;
    Future<LyricsResult> lookup(LyricsProvider source) async {
      try {
        final result = normalizeTimedResult(
            await sources.get(source).timeout(const Duration(seconds: 4)));
        if (result.isEmpty) return const LyricsResult();
        if (track.seconds > 0 && result.syncedLines.isNotEmpty) {
          final limit = Duration(seconds: track.seconds + 1);
          if (result.syncedLines.last.timestamp > limit ||
              result.syncedLines.any((l) =>
                  (l.endTimestamp != null && l.endTimestamp! > limit) ||
                  l.words.any((w) =>
                      w.timestamp > limit ||
                      (w.endTimestamp != null && w.endTimestamp! > limit)))) {
            return const LyricsResult();
          }
        }
        final exactVideo = source == LyricsProvider.youtubeCaptions ||
            source == LyricsProvider.youtubeMusic;
        final attributed = result.attributed(source,
            confidence: exactVideo ? LyricsMatch.recording : result.match);
        if (id == _request && revision == _revision) available.add(attributed);
        return attributed;
      } catch (error) {
        sources.noteTransportFailure(error);
        // A missing or malformed document is still a miss.
        return const LyricsResult();
      }
    }

    // Reuse the same request future even if ranking has already consumed or
    // discarded its pending slot, without requesting a provider twice.
    final attempted = <LyricsProvider, Future<LyricsResult>>{};
    Future<LyricsResult> lookupOnce(LyricsProvider source) =>
        attempted.putIfAbsent(source, () => lookup(source));

    Future<LyricsResult> remember(LyricsResult result) async {
      if (result.verifiedInstrumentalTrack &&
          available.any(
              (item) => !item.isEmpty && !item.verifiedInstrumentalTrack)) {
        return const LyricsResult();
      }
      result = _withCompactAlternative(result, available, config);
      // Only the normal multi-source resolver may supplement the inline
      // preview. A manually selected single provider is never auto-expanded.
      // The expanded primary remains untouched and all normal request,
      // cancellation, enablement and rate-limit protections still apply.
      if (!privatePrimaryLyricReview &&
          only == null &&
          result.needsCredit &&
          result.isSynced &&
          result.match == LyricsMatch.recording &&
          identical(result.nowPlayingPreview, result)) {
        final budget = Stopwatch()..start();
        const maximum = Duration(seconds: 4);
        for (final source in eligible.where((p) =>
            p == LyricsProvider.betterLyrics || p == LyricsProvider.portato)) {
          if (id != _request ||
              revision != _revision ||
              sources.rateLimited ||
              !config.isEnabled(source)) break;
          final remaining = maximum - budget.elapsed;
          if (remaining <= Duration.zero) break;
          try {
            await lookupOnce(source).timeout(remaining);
          } on TimeoutException {
            // Don't extend the shared supplemental budget or retry.
            break;
          }
          result = _withCompactAlternative(result, available, config);
          if (result.nowPlayingPreview?.hasWords == true) break;
        }
        result = _withCompactAlternative(result, available, config);
      }
      if (id != _request || revision != _revision) return const LyricsResult();
      if (!result.isEmpty && id == _request && revision == _revision) {
        if (_cache.length >= 80) _cache.remove(_cache.keys.first);
        _cache[key] = result;
      }
      return result;
    }

    try {
      // Limit parallel reads and break ties in configured order, never by
      // response speed. A weaker karaoke match cannot mask an exact video.
      var best = const LyricsResult();
      var instrumental = const LyricsResult();
      final unverified = <LyricsResult>[];
      final pending = <LyricsProvider, Future<LyricsResult>>{};
      bool useful(LyricsProvider p) {
        if (p == LyricsProvider.genius) return best.isEmpty;
        return best.match != LyricsMatch.recording ||
            !best.isSynced ||
            _wordSource(p);
      }

      for (var i = 0; i < eligible.length; i++) {
        if (id != _request || revision != _revision)
          return const LyricsResult();
        final p = eligible[i];
        if (!useful(p)) {
          pending.remove(p);
          continue;
        }
        pending.putIfAbsent(p, () => lookupOnce(p));
        if (preferWords) {
          for (final next in eligible.skip(i + 1)) {
            if (pending.length >= 3) break;
            if (next != LyricsProvider.genius && useful(next)) {
              pending.putIfAbsent(next, () => lookupOnce(next));
            }
          }
        }
        final result = await pending.remove(p)!;
        if (id != _request || revision != _revision)
          return const LyricsResult();
        if (result.isEmpty) continue;
        if (result.verifiedInstrumentalTrack) {
          // Keep the flag only as a last resort. Continue the same
          // providers a lyric miss would have checked.
          instrumental = result;
          continue;
        }
        // Some direct endpoints return only the document. A successful HTTP
        // lookup alone doesn't establish that it is this recording.
        if (rankByRecording && result.match == LyricsMatch.query) {
          if (result.isSynced) unverified.add(result);
          continue;
        }
        if (!preferWords ||
            (result.match == LyricsMatch.recording && result.hasWords)) {
          return await remember(result);
        }
        if (best.isEmpty || result._rank > best._rank) best = result;
      }
      if (best.isSynced && !best.hasWords) {
        for (final candidate in unverified) {
          if (candidate.hasWords && _sameTimeline(candidate, best)) {
            return await remember(candidate);
          }
        }
      }
      return await remember(best.isEmpty ? instrumental : best);
    } finally {
      if (client == null) local.close();
      if (_request == id) {
        _active = null;
        if (revision == _revision &&
            sources.hadTransientFailure &&
            !sources.rateLimited) {
          _transientFailureRequest = id;
        }
      }
    }
  }

  // Never replace the expanded primary result. Compare completed candidates
  // for this exact track key, including bounded supplemental lookups in
  // ordinary builds only.
  static LyricsResult _withCompactAlternative(LyricsResult primary,
      List<LyricsResult> available, LyricsSourcesConfig config) {
    if (!primary.needsCredit || !primary.isSynced) return primary;
    LyricsResult? alternate;
    for (final candidate in [
      if (primary.compactAlternative != null) primary.compactAlternative!,
      ...available,
    ]) {
      if (candidate.needsCredit ||
          !candidate.isSynced ||
          candidate.syncedLines.isEmpty ||
          candidate.provider == null ||
          !config.isEnabled(candidate.provider!)) continue;
      // Only an exact video source is independently exact. Other
      // 'recording' evidence can be metadata+duration, so also compare the
      // actual lyric timeline to the primary result before displaying it.
      final exactVideo = candidate.match == LyricsMatch.recording &&
          (candidate.provider == LyricsProvider.youtubeCaptions ||
              candidate.provider == LyricsProvider.youtubeMusic);
      final equivalent = _equivalentCreditOptional(candidate, primary);
      final proven = equivalent ||
          exactVideo ||
          (candidate.match != LyricsMatch.query &&
              primary.match != LyricsMatch.query &&
              _sameTimeline(candidate, primary));
      if (!proven) continue;
      final previousEquivalent =
          alternate != null && _equivalentCreditOptional(alternate, primary);
      if (alternate == null ||
          (equivalent && !previousEquivalent) ||
          (equivalent == previousEquivalent &&
              candidate._rank > alternate._rank)) {
        alternate = candidate;
      }
    }
    return LyricsResult(
        match: primary.match,
        syncedLines: primary.syncedLines,
        plainLyrics: primary.plainLyrics,
        isSynced: primary.isSynced,
        provider: primary.provider,
        credit: primary.credit,
        link: primary.link,
        authorLink: primary.authorLink,
        compactAlternative: alternate,
        verifiedInstrumentalTrack: primary.verifiedInstrumentalTrack);
  }

  /// Only already-authorized Better Lyrics/Portato results are eligible
  /// here: their API docs request a project link, already supplied in About,
  /// rather than mandatory screen attribution. Do not assume an open API
  /// or a permissive source-code license authorizes removal of rights
  /// notices. YouTube/other ambiguous third-party sources aren't selected.
  static bool _equivalentCreditOptional(
      LyricsResult candidate, LyricsResult primary) {
    if (candidate.needsCredit ||
        !candidate.isSynced ||
        !{LyricsProvider.betterLyrics, LyricsProvider.portato}
            .contains(candidate.provider) ||
        candidate.match != LyricsMatch.recording ||
        primary.match != LyricsMatch.recording) {
      return false;
    }
    final a = primary.syncedLines;
    final b = candidate.syncedLines;
    if (a.length < 3 || a.length != b.length) return false;
    String normalize(String text) =>
        text.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
    // Independent synchronized providers can differ by a fraction of a beat.
    // Keep exact recording/line identity and each source's own timing.
    bool close(Duration x, Duration y) =>
        (x - y).abs() <= const Duration(milliseconds: 750);
    final distinct = <String>{};
    for (var i = 0; i < a.length; i++) {
      final original = a[i], alternate = b[i];
      final text = normalize(original.text);
      if (text != normalize(alternate.text) ||
          !close(original.timestamp, alternate.timestamp)) return false;
      if (text.isNotEmpty && !original.isInstrumentalMarker) distinct.add(text);
      // Do not change an explicit instrumental annotation's exact bounds
      // or choose a compact copy that introduces/removes its evidence.
      if (original.isInstrumentalMarker != alternate.isInstrumentalMarker ||
          (original.isInstrumentalMarker &&
              (original.timestamp != alternate.timestamp ||
                  original.endTimestamp != alternate.endTimestamp))) {
        return false;
      }
      // Do not lose a verified gap or an explicitly timed sung interval.
      if (original.endTimestamp != null &&
          (alternate.endTimestamp == null ||
              !close(original.endTimestamp!, alternate.endTimestamp!)))
        return false;
      final originalEnd = _completeSungLineEnd(original);
      final alternateEnd = _completeSungLineEnd(alternate);
      if (originalEnd != null &&
          (alternateEnd == null || !close(originalEnd, alternateEnd))) {
        return false;
      }
      // Blank timestamps can delimit a genuine gap; don't shift them.
      if (text.isEmpty && original.timestamp != alternate.timestamp) {
        return false;
      }
      // Each alternative supplies its own verified timing. Matching line text
      // and onset plus identity/end evidence is sufficient for the single
      // inline row; do not copy primary timing or invent missing word cues.
    }
    return distinct.length >= 3;
  }

  // Metadata-free karaoke can still improve a verified line transcript.
  // Require matching text and timing at distinct points across the track.
  static bool _sameTimeline(LyricsResult candidate, LyricsResult reference) {
    final punctuation = RegExp(r'[^\p{L}\p{M}\p{N}]', unicode: true);
    String normalize(String text) =>
        text.toLowerCase().replaceAll(punctuation, '');
    final lines = reference.syncedLines;
    final words = candidate.syncedLines;
    if (lines.length < 3 || words.length < 3) return false;
    final matched = <String>{};
    var index = 0;
    var count = 0;
    for (final line in lines) {
      final time = line.timestamp.inMilliseconds;
      while (index < words.length &&
          words[index].timestamp.inMilliseconds < time - 1200) {
        index++;
      }
      if (index == words.length) break;
      final text = normalize(line.text);
      if (text.isEmpty) continue;
      for (var i = index;
          i < words.length && words[i].timestamp.inMilliseconds <= time + 1200;
          i++) {
        if (normalize(words[i].text) != text) continue;
        matched.add(text);
        count++;
        index = i + 1;
        break;
      }
    }
    return matched.length >= 3 &&
        count * 4 >= lines.length * 3 &&
        count * 4 >= words.length * 3;
  }

  static bool _wordSource(LyricsProvider p) =>
      p == LyricsProvider.lrcRed ||
      p == LyricsProvider.biniLyrics ||
      p == LyricsProvider.betterLyrics ||
      p == LyricsProvider.portato ||
      p == LyricsProvider.lyricsPlus ||
      p == LyricsProvider.unison;

  /// LyricsPlus v2 line and word offsets are absolute milliseconds; its
  /// documented duration field is a relative duration in milliseconds.
  static Duration? _plusEnd(num start, Object? duration) {
    if (duration is! num ||
        !duration.isFinite ||
        duration <= 0 ||
        start + duration > 86400000) return null;
    final end = (start + duration).round();
    return end > start.round() ? Duration(milliseconds: end) : null;
  }

  static bool _validPlusDuration(num start, Object? value) =>
      value == null || value == 0 || _plusEnd(start, value) != null;

  static LyricsResult parseLyricsPlus(Object? data) {
    if (data is! Map || data['lyrics'] is! List) return const LyricsResult();
    final lines = <LyricLine>[];
    for (final entry in (data['lyrics'] as List).whereType<Map>()) {
      final time = entry['time'];
      final text = entry['text'];
      if (time is! num ||
          !time.isFinite ||
          time < 0 ||
          time > 86400000 ||
          text is! String ||
          text.trim().isEmpty) {
        continue;
      }
      final words = <LyricWord>[];
      var validTiming = _validPlusDuration(time, entry['duration']);
      final segments = entry['syllabus'];
      if (segments is List) {
        for (final segment in segments.whereType<Map>()) {
          final start = segment['time'];
          final word = segment['text'];
          if (start is num &&
              start.isFinite &&
              start >= 0 &&
              start <= 86400000 &&
              word is String) {
            if (!_validPlusDuration(start, segment['duration']))
              validTiming = false;
            words.add(LyricWord(
              timestamp: Duration(milliseconds: start.round()),
              text: word,
              endTimestamp: _plusEnd(start, segment['duration']),
            ));
          } else {
            validTiming = false;
          }
        }
      }
      final clean = normalizeTimedLine(LyricLine(
        timestamp: Duration(milliseconds: time.round()),
        text: text.trim(),
        words: words,
        endTimestamp: _plusEnd(time, entry['duration']),
      ));
      if (clean.text.isEmpty) continue;
      lines.add(LyricLine(
        timestamp: clean.timestamp,
        text: clean.text,
        endTimestamp: clean.endTimestamp,
        words: validTiming && clean.hasWordTiming
            ? List.unmodifiable(clean.words)
            : const [],
      ));
    }
    lines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return LyricsResult(syncedLines: lines, isSynced: lines.isNotEmpty);
  }

  // Only syntactically valid time tags are considered metadata. Ordinary
  // section labels, years, numbers and spoken clock times remain lyric text.
  static final _lineTag = RegExp(r'^\[(\d{1,3}):([0-5]\d)(?:\.(\d{1,3}))?\]');
  static final _wordTag =
      RegExp(r'<(?:(\d{1,2}):)?(\d{1,3}):([0-5]\d)\.(\d{1,3})>');

  static Duration _lineTagTime(Match m) => Duration(
      minutes: int.parse(m[1]!),
      seconds: int.parse(m[2]!),
      milliseconds: int.parse((m[3] ?? '').padRight(3, '0')));
  static Duration _wordTagTime(Match m) => Duration(
      hours: int.parse(m[1] ?? '0'),
      minutes: int.parse(m[2]!),
      seconds: int.parse(m[3]!),
      milliseconds: int.parse(m[4]!.padRight(3, '0')));

  static bool _sameOffset(Duration a, Duration b) =>
      (a - b).abs() <= const Duration(milliseconds: 5);

  /// Remove leaked provider markup only when the structured timing supplies
  /// evidence that the exact token represents that timing. Do not strip an
  /// arbitrary bracketed clock time embedded in the actual lyric.
  static LyricLine normalizeTimedLine(LyricLine line) {
    String clean(String input, Duration expected, Set<Duration> offsets,
        {bool trim = false}) {
      var value = input;
      final leading = value.trimLeft();
      final first = _lineTag.firstMatch(leading);
      if (first != null && _sameOffset(_lineTagTime(first), expected)) {
        // A repeated leading stamp is also metadata if it is one of the
        // known offsets. Preserve a different bracketed clock as lyric text.
        value = leading;
        while (true) {
          final tag = _lineTag.firstMatch(value);
          if (tag == null) break;
          // Multiple leading fractional stamps are LRC metadata once the
          // first one is corroborated by the structured line time.
          if (tag[3] == null &&
              !offsets.any((at) => _sameOffset(_lineTagTime(tag), at))) break;
          value = value.substring(tag.end).trimLeft();
        }
      }
      value = value.replaceAllMapped(
          _wordTag,
          (tag) => offsets.any((at) => _sameOffset(_wordTagTime(tag), at))
              ? ''
              : tag[0]!);
      return trim ? value.trim() : value;
    }

    final offsets = {
      line.timestamp,
      if (line.endTimestamp != null) line.endTimestamp!,
      ...line.words.map((w) => w.timestamp),
      ...line.words
          .where((w) => w.endTimestamp != null)
          .map((w) => w.endTimestamp!),
    };
    final text = clean(line.text, line.timestamp, offsets, trim: true);
    final tags = _wordTag.allMatches(line.text).toList(growable: false);
    final enhanced = tags.isEmpty ? null : tags.first;
    // Some providers wrap an entire ELRC sequence in a timed span.
    final orderedChain = tags.length >= 2 &&
        (_wordTagTime(tags.first) - line.timestamp).abs() <=
            const Duration(seconds: 2) &&
        List.generate(tags.length - 1, (i) => i)
            .every((i) => _wordTagTime(tags[i]) <= _wordTagTime(tags[i + 1]));
    if (enhanced != null &&
        line.text.substring(0, enhanced.start).trim().isEmpty &&
        (orderedChain ||
            (line.words.isEmpty &&
                _sameOffset(_wordTagTime(enhanced), line.timestamp)))) {
      final at = line.timestamp;
      final seconds = (at.inSeconds % 60).toString().padLeft(2, '0');
      final ms = (at.inMilliseconds % 1000).toString().padLeft(3, '0');
      final parsed = parseLrc('[${at.inMinutes}:$seconds.$ms]${line.text}');
      if (parsed.isNotEmpty) {
        final recovered = parsed.first;
        final words = [
          for (final word in recovered.words)
            LyricWord(
              timestamp: word.timestamp,
              text: word.text,
              endTimestamp: line.words
                      .where((original) =>
                          original.timestamp == word.timestamp &&
                          original.endTimestamp != null &&
                          clean(original.text, original.timestamp, offsets,
                                  trim: true) ==
                              word.text.trim())
                      .firstOrNull
                      ?.endTimestamp ??
                  word.endTimestamp,
            ),
        ];
        return _validatedTimedLine(LyricLine(
          timestamp: recovered.timestamp,
          text: recovered.text,
          words: words,
          endTimestamp: line.endTimestamp ?? recovered.endTimestamp,
        ));
      }
    }
    final words = <LyricWord>[
      for (final word in line.words)
        LyricWord(
            timestamp: word.timestamp,
            text: clean(word.text, word.timestamp, offsets),
            endTimestamp: word.endTimestamp),
    ];
    return _validatedTimedLine(LyricLine(
      timestamp: line.timestamp,
      text: text,
      words: words,
      endTimestamp: line.endTimestamp,
    ));
  }

  static LyricLine _validatedTimedLine(LyricLine line) {
    final end = line.endTimestamp;
    return LyricLine(
      timestamp: line.timestamp,
      text: line.text,
      words: line.hasWordTiming ? List.unmodifiable(line.words) : const [],
      endTimestamp: end != null && end > line.timestamp ? end : null,
    );
  }

  /// Apply to provider results (including previously stored synced lyrics)
  /// without changing line/word offsets, matching evidence, or attribution.
  static LyricsResult normalizeTimedResult(LyricsResult result) {
    if (result.syncedLines.isEmpty) return result;
    // Earlier LRCLIB saves could retain a second leading LRC marker in text.
    // Re-parse this specific format alongside the stored original timestamp
    // so the previously lost repeated line timing is restored (not guessed).
    String lineTag(Duration at) {
      final seconds = at.inSeconds % 60;
      return '[${at.inMinutes}:${seconds.toString().padLeft(2, '0')}.'
          '${(at.inMilliseconds % 1000).toString().padLeft(3, '0')}]';
    }

    final lines = <LyricLine>[
      for (final line in result.syncedLines)
        if (result.provider == LyricsProvider.lrclib &&
            line.words.isEmpty &&
            _lineTag.firstMatch(line.text.trimLeft())?[3] != null)
          ...parseLrc('${lineTag(line.timestamp)}${line.text}')
        else
          normalizeTimedLine(line),
    ]..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    final sameTranscript = result.plainLyrics.trim() ==
        result.syncedLines.map((l) => l.text).join('\n').trim();
    return LyricsResult(
      match: result.match,
      syncedLines: lines,
      plainLyrics: sameTranscript
          ? lines.map((l) => l.text).join('\n')
          : result.plainLyrics,
      isSynced: result.isSynced,
      provider: result.provider,
      credit: result.credit,
      link: result.link,
      authorLink: result.authorLink,
      compactAlternative: result.compactAlternative,
    );
  }

  /// Parse every leading LRC timestamp. Enhanced LRC word tags are explicit
  /// absolute times, not inferred syllable timings. A repeated line with
  /// earlier word timestamps retains only the valid line-level timing.
  static List<LyricLine> parseLrc(String lrc) {
    if (lrc.trim().isEmpty) return const [];
    final parsed = <LyricLine>[];
    final gapMarkers = <Duration>{};
    for (final rawLine in lrc.split('\n')) {
      var body = rawLine.trimLeft();
      final stamps = <Duration>[];
      while (true) {
        final tag = _lineTag.firstMatch(body);
        if (tag == null) break;
        stamps.add(_lineTagTime(tag));
        final rest = body.substring(tag.end);
        final next = _lineTag.firstMatch(rest.trimLeft());
        // An adjacent timestamp is a repeated LRC line; after a separating
        // space an un-fractioned clock like [12:34] may be the actual lyric.
        if (rest != rest.trimLeft() && next != null && next[3] == null) {
          body = rest.trimLeft();
          break;
        }
        body = rest.trimLeft();
      }
      if (stamps.isEmpty) continue;
      final tags = _wordTag.allMatches(body).toList(growable: false);
      final text = body.replaceAll(_wordTag, '').trim();
      if (text.isEmpty) {
        gapMarkers.addAll(stamps);
        continue;
      }
      final enhanced = <LyricWord>[];
      Duration? closingEnd;
      final orderedTags = List.generate(
        tags.isEmpty ? 0 : tags.length - 1,
        (i) => i,
      ).every((i) => _wordTagTime(tags[i]) <= _wordTagTime(tags[i + 1]));
      // A non-timed prefix or descending tag sequence cannot be assigned
      // fabricated word timing. An empty marker explicitly closes the
      // preceding syllable; a normal marker is the next observed onset.
      if (orderedTags &&
          tags.isNotEmpty &&
          body.substring(0, tags.first.start).trim().isEmpty) {
        for (var i = 0; i < tags.length; i++) {
          final tag = tags[i];
          final end = i + 1 < tags.length ? tags[i + 1].start : body.length;
          final token = body.substring(tag.end, end);
          final at = _wordTagTime(tag);
          if (token.trim().isEmpty) {
            if (enhanced.isNotEmpty) {
              final previous = enhanced.removeLast();
              final suppliedEnd = at > previous.timestamp
                  ? previous.endTimestamp ?? at
                  : previous.endTimestamp;
              enhanced.add(LyricWord(
                timestamp: previous.timestamp,
                text: previous.text + token,
                endTimestamp: suppliedEnd,
              ));
              if (i == tags.length - 1) closingEnd = suppliedEnd;
            }
          } else {
            enhanced.add(LyricWord(timestamp: at, text: token));
          }
        }
      }
      if (enhanced.isNotEmpty) {
        final first = enhanced.first;
        enhanced[0] = LyricWord(
            timestamp: first.timestamp,
            text: first.text.trimLeft(),
            endTimestamp: first.endTimestamp);
        final last = enhanced.last;
        enhanced[enhanced.length - 1] = LyricWord(
            timestamp: last.timestamp,
            text: last.text.trimRight(),
            endTimestamp: last.endTimestamp);
      }
      for (final timestamp in stamps.toSet()) {
        final line = LyricLine(
            timestamp: timestamp,
            text: text,
            words: enhanced,
            endTimestamp: closingEnd);
        // Never shift absolute ELRC markers to manufacture a second timeline.
        // A repeated or malformed line cannot inherit another take's end.
        final explicitMarker = line.isInstrumentalMarker &&
            enhanced.isNotEmpty &&
            enhanced.first.timestamp >= timestamp &&
            enhanced.map((w) => w.text).join().trim() == text &&
            closingEnd != null &&
            closingEnd > timestamp;
        parsed.add(line.hasWordTiming
            ? _validatedTimedLine(line)
            : LyricLine(
                timestamp: timestamp,
                text: text,
                endTimestamp: explicitMarker ? closingEnd : null));
      }
    }
    parsed.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    if (gapMarkers.isEmpty) return parsed;
    // Preserve explicit silent LRC markers as metadata without adding
    // visible empty rows or altering preexisting lyric styles.
    final markers = gapMarkers.toList()..sort();
    var marker = 0;
    return [
      for (var i = 0; i < parsed.length; i++)
        () {
          final line = parsed[i];
          while (marker < markers.length && markers[marker] <= line.timestamp) {
            marker++;
          }
          final next = i + 1 < parsed.length ? parsed[i + 1].timestamp : null;
          final gap = marker < markers.length &&
                  (next == null || markers[marker] < next)
              ? markers[marker]
              : null;
          final end = gap == null || line.isInstrumentalMarker
              ? line.endTimestamp
              : line.endTimestamp == null || gap < line.endTimestamp!
                  ? gap
                  : line.endTimestamp;
          return _validatedTimedLine(LyricLine(
            timestamp: line.timestamp,
            text: line.text,
            words: line.words,
            endTimestamp: end,
          ));
        }(),
    ];
  }

  /// True only for an explicitly labeled bounded instrumental section.
  /// An unlabeled gap, silence cue, empty line or inferred audio signal
  /// cannot authorize the effect. All known sung intervals must be disjoint.
  static bool verifiedInstrumentalAt(
    List<LyricLine> lines,
    Duration position, {
    Duration? trackDuration,
  }) {
    if (position < Duration.zero ||
        (trackDuration != null && position >= trackDuration)) return false;
    bool actualLyric(LyricLine line) =>
        !line.isInstrumentalMarker &&
        line.text.trim().isNotEmpty &&
        !RegExp(r'^[♪♫♬♩♭♮♯\s]+$').hasMatch(line.text.trim());
    for (final marker in lines) {
      if (!marker.isInstrumentalMarker ||
          marker.timestamp < Duration.zero ||
          position < marker.timestamp) continue;
      final start = marker.timestamp;
      // Only a provider-supplied marker end, next actual line onset, or
      // known track completion can bound the explicitly labeled section.
      var end = marker.endTimestamp;
      if (end == null) {
        for (final line in lines) {
          if (!actualLyric(line) || line.timestamp <= start) continue;
          if (end == null || line.timestamp < end) end = line.timestamp;
        }
        end ??= trackDuration;
      }
      if (end == null ||
          end - start < const Duration(seconds: 1) ||
          position >= end ||
          (trackDuration != null && end > trackDuration)) continue;
      final bound = end;
      var conflicts = false;
      for (final line in lines) {
        if (!actualLyric(line)) continue;
        // A sung line beginning inside the label cannot be instrumental,
        // even when its precise vocal tail is unknown.
        if (line.timestamp >= start && line.timestamp < bound) {
          conflicts = true;
          break;
        }
        final lineEnd = line.endTimestamp;
        if (line.timestamp < start && lineEnd != null && lineEnd > start) {
          conflicts = true;
          break;
        }
        for (var i = 0; i < line.words.length; i++) {
          final word = line.words[i];
          // Check actual provider onsets and explicit ends even if a
          // malformed line makes word interpolation unusable.
          final wordEnd = word.endTimestamp ?? line.wordEndAt(i);
          if ((word.timestamp >= start && word.timestamp < bound) ||
              (word.timestamp < start && wordEnd != null && wordEnd > start)) {
            conflicts = true;
            break;
          }
        }
        if (conflicts) break;
      }
      if (!conflicts) return true;
    }
    return false;
  }

  /// Actual displayed sung lines, not annotations or musical-note-only
  /// text. Treat whole-line bracketed stage labels as ambiguous rather
  /// than fabricating a singing onset from them.
  static bool _isGapSungLine(LyricLine line) {
    final text = line.text.trim();
    if (line.isInstrumentalMarker ||
        text.isEmpty ||
        RegExp(r'^[♪♫♬♩♭♮♯🎵🎶🎼\s\uFE0F]+$', unicode: true).hasMatch(text)) {
      return false;
    }
    return !RegExp(
            r'^\[(?:intro|outro|chorus|verse(?:\s+\d+)?|bridge|interlude|break|pre-chorus|post-chorus|silence|music)\]$',
            caseSensitive: false)
        .hasMatch(text);
  }

  /// The provider's explicit end for a complete sung line. Word-only
  /// data may establish this only when the text is fully covered and
  /// every nonempty fragment of the terminal onset has a supplied end.
  /// The next word's onset is never treated as a completed sung line.
  static Duration? _completeSungLineEnd(LyricLine line) {
    if (!_isGapSungLine(line) || line.timestamp < Duration.zero) return null;
    if (line.words.isNotEmpty && !line.hasWordTiming) return null;
    final declared = line.endTimestamp;
    if (declared != null) {
      if (declared <= line.timestamp) return null;
      // Explicit full-line ends (including a provider's actual blank
      // timestamp) are intentionally later than, or equal to, word ends.
      if (line.words.any((word) =>
          word.timestamp > declared ||
          (word.endTimestamp != null && word.endTimestamp! > declared))) {
        return null;
      }
      return declared;
    }

    if (!line.hasWordTiming) return null;
    final nonempty = line.words.where((word) => word.text.trim().isNotEmpty);
    if (nonempty.isEmpty) return null;
    final last = nonempty.last.timestamp;
    Duration? end;
    for (final word in nonempty) {
      if (word.timestamp != last) continue;
      final supplied = word.endTimestamp;
      if (supplied == null || supplied <= last) return null;
      if (end == null || supplied > end) end = supplied;
    }
    return end != null && end > line.timestamp ? end : null;
  }

  /// A temporary lyric-display cue between two actually timed sung lines.
  /// No claim of verified instrumental audio is made for this case.
  /// Both edges must be source-supplied: complete previous sung end and
  /// next actual lyric start, strictly more than 500ms apart. It never
  /// uses a syllable pause, guessed duration, intro or unbounded outro.
  static bool displayGapCueAt(
    List<LyricLine> lines,
    Duration position, {
    Duration? trackDuration,
  }) {
    if (verifiedInstrumentalAt(lines, position, trackDuration: trackDuration)) {
      return true;
    }
    if (position < Duration.zero ||
        (trackDuration != null && position >= trackDuration)) return false;

    // Locate adjacent actual sung onsets, independent of decorative rows
    // and source list ordering. Same-onset simultaneous lines all count.
    Duration? previousStart, nextStart;
    for (final line in lines) {
      if (!_isGapSungLine(line) || line.timestamp < Duration.zero) continue;
      final start = line.timestamp;
      if (start <= position) {
        if (previousStart == null || start > previousStart)
          previousStart = start;
      } else {
        if (nextStart == null || start < nextStart) nextStart = start;
      }
    }
    if (previousStart == null ||
        nextStart == null ||
        (trackDuration != null && nextStart > trackDuration)) return false;

    Duration? previousEnd;
    for (final line in lines) {
      if (!_isGapSungLine(line) || line.timestamp != previousStart) continue;
      final end = _completeSungLineEnd(line);
      // A simultaneous singing line without a genuine end leaves the
      // complete vocal tail unknown; suppress the cue.
      if (end == null) return false;
      if (previousEnd == null || end > previousEnd) previousEnd = end;
    }
    if (previousEnd == null ||
        position < previousEnd ||
        nextStart - previousEnd <= const Duration(milliseconds: 500))
      return false;

    // Known overlapping vocals from another source row or fragment can
    // invalidate this interval. Check the whole proposed gap, not merely
    // the current instant, and do not trim it into a fabricated cue.
    for (final line in lines) {
      if (!_isGapSungLine(line)) continue;
      if (line.timestamp >= previousEnd && line.timestamp < nextStart) {
        return false;
      }
      final lineEnd = line.endTimestamp;
      if (line.timestamp < previousEnd &&
          lineEnd != null &&
          lineEnd > previousEnd) return false;
      for (var i = 0; i < line.words.length; i++) {
        final word = line.words[i];
        final wordEnd = word.endTimestamp ?? line.wordEndAt(i);
        if ((word.timestamp >= previousEnd && word.timestamp < nextStart) ||
            (word.timestamp < previousEnd &&
                wordEnd != null &&
                wordEnd > previousEnd)) return false;
      }
    }
    return true;
  }

  /// A deliberately short, estimated visual transition when only actual
  /// line onsets are present. It is NOT a measured vocal end, not a
  /// timing annotation, and must never be persisted as instrumental metadata.
  static bool estimatedDisplayGapCueAt(
    List<LyricLine> lines,
    Duration position, {
    Duration? trackDuration,
  }) {
    if (position < Duration.zero ||
        (trackDuration != null && position >= trackDuration) ||
        displayGapCueAt(lines, position, trackDuration: trackDuration)) {
      return false;
    }
    Duration? previous, next;
    for (final line in lines) {
      if (!_isGapSungLine(line) || line.timestamp < Duration.zero) continue;
      final start = line.timestamp;
      if (start <= position && (previous == null || start > previous)) {
        previous = start;
      }
      if (start > position && (next == null || start < next)) next = start;
    }
    if (previous == null ||
        next == null ||
        (trackDuration != null && next > trackDuration) ||
        next - previous < const Duration(seconds: 7) ||
        position < next - const Duration(seconds: 1)) {
      return false;
    }
    final previousLines = lines
        .where((line) => _isGapSungLine(line) && line.timestamp == previous);
    // Simultaneous rows, even line-only rows, mean a less certain visual
    // transition. An explicit but malformed end is not "missing" evidence.
    if (previousLines.length != 1 ||
        previousLines.single.words.isNotEmpty ||
        previousLines.single.endTimestamp != null) return false;
    for (final line in lines) {
      // An annotation within this interval must retain its own semantics;
      // never combine inferred visuals with an overlapping explicit marker.
      if (!_isGapSungLine(line) &&
          line.timestamp >= previous &&
          line.timestamp < next) return false;
      if (line.timestamp < previous &&
          line.endTimestamp != null &&
          line.endTimestamp! > previous) return false;
      for (var i = 0; i < line.words.length; i++) {
        final word = line.words[i];
        final end = word.endTimestamp ?? line.wordEndAt(i);
        if (line.timestamp < previous &&
            (word.timestamp >= previous || (end != null && end > previous)))
          return false;
      }
    }
    return true;
  }

  /// Returns the index of the active lyric line for [position], or -1 if none yet.
  static int activeLineIndex(List<LyricLine> lines, Duration position) {
    int active = -1;
    for (int i = 0; i < lines.length; i++) {
      if (lines[i].timestamp <= position) {
        active = i;
      } else {
        break;
      }
    }
    if (active >= 0 &&
        (lines[active].isInstrumentalMarker ||
            (lines[active].endTimestamp != null &&
                position >= lines[active].endTimestamp!))) return -1;
    return active;
  }
}

import 'dart:math' as math;

import '../models/song.dart';
import 'liked_song_identity.dart';

final _spaces = RegExp(r'\s+');
final _topic = RegExp(r'\s*[-–—]\s*topic$');
final _vevo = RegExp(r'vevo$');
final _contributors = RegExp(r'\s*(?:[,;]|\bfeat\.?\s+|\bft\.?\s+|\s+&\s+)\s*');
final _upload = RegExp(
  r'\s*(?:[\[(]|[-–—|])\s*(?:(?:official|full)\s+)?'
  r'(?:music video|audio|video|lyrics? video|lyrics?|lyrical video|visuali[sz]er)'
  r'\s*[\])]?(?:\s*[\[(](?:hd|4k)[\])])?$',
);

String artistName(String value) {
  final name = value
      .toLowerCase()
      .replaceAll(_spaces, ' ')
      .trim()
      .replaceFirst(_topic, '')
      .replaceFirst(_vevo, '')
      .trim();
  return const {
        'unknown',
        'unknown artist',
        'youtube',
        'youtube music',
        'various artists',
      }.contains(name)
      ? ''
      : name;
}

List<String> credits(String artist) =>
    artistName(artist)
        .split(_contributors)
        .map(artistName)
        .where((name) => name.isNotEmpty)
        .toList(growable: false);

// Catalog IDs identify the first credit only. A guest may legitimately
// match another recording's lead even when the two lead IDs differ.
final _catalogId = RegExp(r'^[\w-]+$');
bool sharesCredit(String aId, List<String> a, String bId, List<String> b) {
  if (aId.isNotEmpty && aId == bId) return true;
  if (a.isEmpty || b.isEmpty) return false;
  if (a.first == b.first && _catalogId.hasMatch(aId) && _catalogId.hasMatch(bId)) {
    return a.skip(1).any(b.contains);
  }
  return a.any(b.contains);
}

String recordingTitle(String raw) => raw
    .trim()
    .toLowerCase()
    .replaceAll(_spaces, ' ')
    .replaceFirst(_upload, '')
    .trim();

/// Keep editions (live, remixes) and scripts. A bare title isn't an identity.
String recordingKey(Song song) {
  final artist = artistName(song.artist);
  final title = recordingTitle(song.title);
  return artist.isEmpty || title.isEmpty
      ? 'id:${song.youtubeVideoId.isEmpty ? song.id : song.youtubeVideoId}'
      : '$artist\u0000$title';
}

/// Only use explicit descriptors. Most catalog tracks have no trustworthy
/// energy information. Unknown is neutral, never a guessed tempo.
final _soft = RegExp(
  r'\b(acoustic|unplugged|piano|mellow|soft|ballad|lo[ -]?fi|lullaby|chill|ambient)\b',
);
final _bold = RegExp(
  r'\b(dance|edm|techno|workout|party|disco|metal|festival|club|upbeat)\b',
);
int texture(Song song) {
  final text = '${song.title} ${song.moodTag} ${song.album}'.toLowerCase();
  return (_bold.hasMatch(text) ? 1 : 0) - (_soft.hasMatch(text) ? 1 : 0);
}

class _Track {
  _Track(this.song, this.rank)
    : artists = credits(song.artist),
      energy = texture(song);
  final Song song;
  final int rank;
  final List<String> artists;
  final int energy;
  late final key = recordingKey(song);

  bool sharesArtist(_Track other) =>
      sharesCredit(song.artistId, artists, other.song.artistId, other.artists);

  bool sameAlbum(_Track other) =>
      song.albumId.isNotEmpty && song.albumId == other.song.albumId;
}

/// One queue only. Nothing here is persisted, sent to a model, or used to
/// infer that loading a song is an endorsement.
class SessionDiscovery {
  final _cooldown = <String, int>{};
  Song? _lastAccepted;

  void reset() {
    _cooldown.clear();
    _lastAccepted = null;
  }

  /// A deliberate, early Next during a healthy auto pick is a short-lived
  /// correction. Never punish a failed load, a seek or an interrupted play.
  bool leave(
    Song song, {
    required bool manualNext,
    required bool automatic,
    required Duration position,
    required Duration duration,
    required bool healthy,
  }) {
    if (!healthy || duration.inSeconds < 40) return false;
    _cooldown.updateAll((_, turns) => turns - 1);
    _cooldown.removeWhere((_, turns) => turns <= 0);
    if (manualNext &&
        automatic &&
        position.inSeconds >= 2 &&
        position.inSeconds < 20 &&
        position * 4 < duration) {
      for (final artist in credits(song.artist)) {
        _cooldown[artist] = 4;
      }
      return true;
    }
    if (position * 3 >= duration * 2) {
      _lastAccepted = song;
      for (final artist in credits(song.artist)) {
        _cooldown.remove(artist);
      }
    }
    return false;
  }

  Song radioSeed(Song current) =>
      credits(current.artist).any(_cooldown.containsKey)
      ? _lastAccepted ?? current
      : current;

  /// Candidates must already be catalog-eligible and related to the seed.
  /// Recompute each marginal choice against the prefix we just selected.
  List<Song> plan({
    required Song seed,
    required Iterable<Song> candidates,
    Iterable<Song> trail = const [],
    Iterable<Song> exclude = const [],
    Iterable<Song> history = const [],
    Iterable<Song> favorites = const [],
    int limit = 4,
  }) {
    final anchor = _Track(seed, 0);
    final accepted = _lastAccepted == null ? null : _Track(_lastAccepted!, 0);
    final window = [for (final s in trail) _Track(s, 0), anchor];
    final heard = history.take(36).map(recordingKey).toSet();
    final liked = favorites
        .take(60)
        .expand((song) => credits(song.artist))
        .toSet();
    final used = {recordingKey(seed), ...exclude.map(recordingKey)};
    final ids = {likedSongIdentity(seed), ...exclude.map(likedSongIdentity)};
    final pool = <_Track>[];
    for (final song in candidates.take(48)) {
      if (ids.add(likedSongIdentity(song)) && used.add(recordingKey(song))) {
        pool.add(_Track(song, pool.length));
      }
    }
    final result = <Song>[];
    while (pool.isNotEmpty && result.length < limit) {
      final last = window.last;
      var best = 0;
      var bestScore = double.negativeInfinity;
      for (var i = 0; i < pool.length; i++) {
        final c = pool[i];
        // A high radio position remains useful with sparse credits.
        var score = 26 / (1 + c.rank * .18);
        if (c.sharesArtist(anchor)) score += 11;
        if (c.sameAlbum(anchor)) score += 10;
        if (accepted != null && c.sharesArtist(accepted)) score += 4;
        if (c.artists.any(liked.contains)) score += 5;
        if (heard.contains(c.key)) score -= 24;
        if (c.artists.any(_cooldown.containsKey)) score -= 60;
        if (last.energy != 0) score += last.energy * c.energy * 18;
        if (c.energy != 0 && c.energy == anchor.energy) score += 4;
        for (var back = 0; back < 4 && back < window.length; back++) {
          final prior = window[window.length - 1 - back];
          if (!prior.sharesArtist(c)) continue;
          final sameLead =
              c.artists.isNotEmpty && c.artists.first == prior.artists.firstOrNull;
          // A guest credit can connect two different lead artists.
          if (back == 0 && !sameLead) score += 6;
          if (sameLead) score -= const [19, 13, 8, 4][back];
        }
        if (score > bestScore) {
          best = i;
          bestScore = score;
        }
      }
      final next = pool.removeAt(best);
      result.add(next.song);
      window.add(next);
    }
    return result;
  }
}

/// A bag of actual queue entries. No catalog requests, list mutations or
/// permanent ordering. Sample a bounded set for very large offline libraries.
class ShuffleCycle {
  ShuffleCycle([math.Random? random]) : _random = random ?? math.Random();
  final math.Random _random;
  final _visited = Set<Song>.identity();

  void reset() => _visited.clear();

  Set<Song> snapshot() => Set<Song>.identity()..addAll(_visited);
  void restore(Iterable<Song> songs) {
    _visited..clear()..addAll(songs);
  }

  int next(
    List<Song> queue,
    int index, {
    required Set<Song> automatic,
    Set<Song> pinned = const {},
    bool allowRepeat = true,
  }) {
    if (queue.length < 2) return queue.isEmpty || !allowRepeat ? -1 : 0;
    final current = queue[index];
    _visited.add(current);
    for (var i = index + 1; i < queue.length; i++) {
      if (pinned.contains(queue[i]) && !_visited.contains(queue[i])) return i;
    }
    final start = _random.nextInt(queue.length);
    for (var pass = 0; pass < 2; pass++) {
      final manual = <int>[];
      final generated = <int>[];
      for (var offset = 0; offset < queue.length; offset++) {
        final i = (start + offset) % queue.length;
        if (i == index || _visited.contains(queue[i])) continue;
        if (automatic.contains(queue[i])) {
          if (generated.length < 24) generated.add(i);
        } else {
          manual.add(i);
          if (manual.length == 24) break;
        }
      }
      final available = manual.isEmpty ? generated : manual;
      if (available.isNotEmpty) {
        final lead = credits(current.artist).firstOrNull;
        final energy = texture(current);
        var winner = available.first;
        var high = double.negativeInfinity;
        for (final i in available) {
          final s = queue[i];
          final score =
              _random.nextDouble() +
              .6 * texture(s) * energy -
              (lead != null && credits(s.artist).firstOrNull == lead
                  ? .85
                  : 0) -
              (s.id == current.id ? 3 : 0);
          if (score > high) {
            winner = i;
            high = score;
          }
        }
        return winner;
      }
      if (!allowRepeat) return -1;
      _visited.clear();
      _visited.add(current);
    }
    return (index + 1) % queue.length;
  }
}

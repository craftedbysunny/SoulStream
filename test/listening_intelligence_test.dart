import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/disliked_tracks.dart';
import 'package:soulstream/services/home_recommendations.dart';
import 'package:soulstream/services/soul/catalog.dart';
import 'package:soulstream/services/soul/listening_memory.dart';
import 'package:soulstream/services/soul/ranking.dart';
import 'package:soulstream/services/soul/taste.dart';

import 'soul_ranking_test.dart' show a, b, now, radio, v;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await DislikedTracks.instance.ready;
  });

  const evening = DayPart.evening;
  final other = v(114, 'Another', 'North');
  test('five opens without a completion cannot seed radio or teach an artist',
      () {
    final taste = SoulTaste(
        enabled: true,
        part: evening,
        memory: ListeningMemory(),
        history: [a.toSong()],
        count: (_) => 5);
    expect(requestsFor(taste).single.source, SoulSource.chart);
    expect(taste.byName, isEmpty);
    expect(taste.recent, contains(a.videoId));
  });
  test('a raw start teaches Home no positive artist evidence', () {
    expect(HomeEvidence(history: [a.toSong()]).score(other), 0);
  });
  test('a healthy skip cancels a searched seed even with five raw starts', () {
    final memory = ListeningMemory()
      ..record(a.videoId, evening, completed: false);
    final t = SoulTaste(
        enabled: true,
        part: evening,
        memory: memory,
        history: [a.toSong()],
        searches: [a.toSong()],
        count: (_) => 5);
    expect(t.affinity(other.toSong(), credits(other.channelTitle)), 0);
    expect(t.skipIds, contains(a.videoId));
  });
  test(
      'two different finishes can steer the first radio over an older favorite',
      () {
    final memory = ListeningMemory()
      ..record(b.videoId, DayPart.morning, completed: true)
      ..record(a.videoId, evening, completed: true)
      ..record(other.videoId, evening, completed: true);
    final t = SoulTaste(
        enabled: true,
        part: evening,
        memory: memory,
        favorites: [b.toSong()],
        history: [other.toSong(), a.toSong(), b.toSong()]);
    expect(requestsFor(t).first.key, other.videoId);
    expect(requestsFor(t).map((r) => r.key), contains(b.videoId));
  });
  test(
      'radio rejects an unambiguous conflicting lead ID, not a genuine new artist',
      () {
    final t = SoulTaste(
        enabled: true,
        part: evening,
        memory: ListeningMemory(),
        favorites: [a.toSong()]);
    final page = SoulRanking(t, SoulMoment(now)).build([
      radio(a, [
        v(900, 'Wrong', 'North', artistId: 'UChomonym'),
        v(901, 'Right', 'Harbor')
      ])
    ]);
    expect(page.rows.values.expand((items) => items).map((p) => p.item.title),
        ['Right']);
  });

}
